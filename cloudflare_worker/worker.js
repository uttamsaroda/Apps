// * v20 R2 gateway + per-user 2 GB quota + ?stats=1 + Email Open Tracking + Cloudflare Cron Scheduler!
// - Bind your EXISTING R2 bucket as MEDIA_BUCKET or MY_BUCKET.
// - Add a Cron Trigger in Cloudflare Dashboard -> Worker -> Settings -> Triggers -> Cron Triggers:
// */10 * * * *
// Every 5 minutes, scheduled() checks every user's gmail/<uid>/schedule.json and triggers their
// GitHub Actions gmail-automation.yml workflow_dispatch right on time!
//
const PROTOCOL = 'r2-delete-v1';
const PUBLIC_BASE_URL = '';
const USER_QUOTA_BYTES = 2 * 1024 * 1024 * 1024; // 2 GB per user
const PIXEL_GIF = Uint8Array.from([71,73,70,56,57,97,1,0,1,0,128,0,0,0,0,0,255,255,255,33,249,4,1,0,0,0,0,44,0,0,0,0,1,0,1,0,0,2,2,68,1,0,59]);
const CORS = {'Access-Control-Allow-Origin':'*','Access-Control-Allow-Methods':'GET, HEAD, POST, DELETE, OPTIONS','Access-Control-Allow-Headers':'Content-Type, X-File-Name, X-File-Type, X-R2-Delete-Protocol','Access-Control-Max-Age':'86400'};
const json=(data,status=200)=>new Response(JSON.stringify(data),{status,headers:{...CORS,'Content-Type':'application/json','Cache-Control':'no-store'}});
const validKey=key=>typeof key==='string'&&key.length>0&&!key.includes('\0');

async function sumPrefixBytes(bucket,prefix){
 let usedBytes=0,objectCount=0,cursor;
 do{const list=await bucket.list({prefix:prefix||undefined,cursor,limit:1000});for(const o of list.objects){usedBytes+=o.size||0;objectCount++;}cursor=list.truncated?list.cursor:undefined;}while(cursor);
 return {usedBytes,objectCount};
}

function getLocalClock(now, timeZone){
 const tz = timeZone || 'Asia/Dhaka';
 try {
  const parts = new Intl.DateTimeFormat('en-GB', {
   timeZone: tz,
   year: 'numeric', month: '2-digit', day: '2-digit',
   hour: '2-digit', minute: '2-digit', weekday: 'short', hour12: false
  }).formatToParts(now);
  const map = Object.fromEntries(parts.map(p => [p.type, p.value]));
  const dayMap = { Mon:1, Tue:2, Wed:3, Thu:4, Fri:5, Sat:6, Sun:7 };
  return {
   dateStr: `${map.year}-${map.month}-${map.day}`,
   hour: Number(map.hour) % 24,
   minute: Number(map.minute),
   weekday: dayMap[map.weekday] || 1,
  };
 } catch (_) {
  return {
   dateStr: now.toISOString().slice(0, 10),
   hour: now.getUTCHours(),
   minute: now.getUTCMinutes(),
   weekday: ((now.getUTCDay() + 6) % 7) + 1,
  };
 }
}

async function runScheduledChecks(bucket){
 const now = new Date();
 let cursor;
 const scheduleKeys = [];
 do {
  const list = await bucket.list({ prefix: 'gmail/', cursor, limit: 1000 });
  for (const o of list.objects) {
   if (o.key.endsWith('/schedule.json')) scheduleKeys.push(o.key);
  }
  cursor = list.truncated ? list.cursor : undefined;
 } while (cursor);

 for (const key of scheduleKeys) {
  try {
   const obj = await bucket.get(key);
   if (!obj) continue;
   const sched = await obj.json();
   if (!sched || !sched.enabled) continue;
   const owner = String(sched.github_owner || '').trim();
   const repo = String(sched.github_repo || '').trim();
   const token = String(sched.github_token || '').trim();
   const branch = String(sched.github_branch || 'main').trim() || 'main';
   if (!owner || !repo || !token) continue;

   const clock = getLocalClock(now, sched.timezone || 'Asia/Dhaka');

   // Holiday / Pause Mode: skip all triggers while local date <= pause_until
   const pauseUntil = String(sched.pause_until || '').trim();
   if (pauseUntil && clock.dateStr <= pauseUntil) continue;

   const nowMin = clock.hour * 60 + clock.minute;
   const uidMatch = key.match(/^gmail\/([^/]+)\/schedule\.json$/);
   const uid = uidMatch ? uidMatch[1] : '';
   const dispatchUrl = `https://api.github.com/repos/${owner}/${repo}/actions/workflows/gmail-automation.yml/dispatches`;

   // 1) Check One-Time Specific Date Schedules first
   let matchedOneTime = null;
   if (Array.isArray(sched.one_time_schedules)) {
    for (const item of sched.one_time_schedules) {
     if (!item || item.sent || String(item.date || '').trim() !== clock.dateStr) continue;
     const [oh, om] = String(item.time || '').split(':').map(Number);
     if (Number.isNaN(oh) || Number.isNaN(om)) continue;
     const diff = nowMin - (oh * 60 + om);
     if (diff >= 0 && diff <= 10) {
      matchedOneTime = item;
      break;
     }
    }
   }

   if (matchedOneTime) {
    const resp = await fetch(dispatchUrl, {
     method: 'POST',
     headers: {
      'Authorization': `Bearer ${token}`,
      'Accept': 'application/vnd.github+json',
      'Content-Type': 'application/json',
      'User-Agent': 'GmailAuto-Scheduler',
     },
     body: JSON.stringify({
      ref: branch,
      inputs: {
       ...(uid ? { user_id: uid } : {}),
       slot_time: `${matchedOneTime.date} ${matchedOneTime.time}`,
       override_to: Array.isArray(matchedOneTime.recipients) ? matchedOneTime.recipients.join(',') : '',
       override_subject: String(matchedOneTime.subject || ''),
       override_body: String(matchedOneTime.body || ''),
       override_files: Array.isArray(matchedOneTime.files) ? matchedOneTime.files.join(',') : '',
       keep_files: sched.keep_files_for_reuse ? 'true' : 'false',
      },
     }),
    });
    if (resp.status === 204 || (resp.status >= 200 && resp.status < 300)) {
     matchedOneTime.sent = true;
     sched.last_triggered_at = now.toISOString();
     await bucket.put(key, JSON.stringify(sched, null, 2), {
      httpMetadata: { contentType: 'application/json' },
     });
    }
    continue;
   }

   // 2) Check Daily Recurring Slots
   const days = Array.isArray(sched.days) && sched.days.length ? sched.days : [1,2,3,4,5,6,7];
   if (!days.includes(clock.weekday)) continue;

   const slots = (Array.isArray(sched.times) && sched.times.length ? sched.times : [sched.time || '09:00']);
   const sentToday = sched.last_sent_date === clock.dateStr && Array.isArray(sched.sent_slots_today)
    ? [...sched.sent_slots_today]
    : [];

   let matchedSlot = '';
   for (const slot of slots) {
    const cleanSlot = String(slot || '').trim();
    if (!cleanSlot || sentToday.includes(cleanSlot)) continue;
    const [th, tm] = cleanSlot.split(':').map(Number);
    if (Number.isNaN(th) || Number.isNaN(tm)) continue;
    const diff = nowMin - (th * 60 + tm);
    if (diff >= 0 && diff <= 10) {
     matchedSlot = cleanSlot;
     break;
    }
   }
   if (!matchedSlot) continue;

   const slotMsg = sched.slot_messages?.[matchedSlot] || {};
   const resp = await fetch(dispatchUrl, {
    method: 'POST',
    headers: {
     'Authorization': `Bearer ${token}`,
     'Accept': 'application/vnd.github+json',
     'Content-Type': 'application/json',
     'User-Agent': 'GmailAuto-Scheduler',
    },
    body: JSON.stringify({
     ref: branch,
     inputs: {
      ...(uid ? { user_id: uid } : {}),
      slot_time: matchedSlot,
      override_to: Array.isArray(sched.slot_targets?.[matchedSlot]) ? sched.slot_targets[matchedSlot].join(',') : '',
      override_subject: String(slotMsg.subject || ''),
      override_body: String(slotMsg.body || ''),
      override_files: Array.isArray(sched.slot_files?.[matchedSlot]) ? sched.slot_files[matchedSlot].join(',') : '',
      keep_files: sched.keep_files_for_reuse ? 'true' : 'false',
     },
    }),
   });

   if (resp.status === 204 || (resp.status >= 200 && resp.status < 300)) {
    sentToday.push(matchedSlot);
    sched.last_sent_date = clock.dateStr;
    sched.sent_slots_today = sentToday;
    sched.last_triggered_at = now.toISOString();
    await bucket.put(key, JSON.stringify(sched, null, 2), {
     httpMetadata: { contentType: 'application/json' },
    });
   }
  } catch (_) {}
 }
}

export default {
 async scheduled(event, env, ctx){
  const bucket = env.MEDIA_BUCKET || env.MY_BUCKET;
  if (!bucket) return;
  ctx.waitUntil(runScheduledChecks(bucket));
 },

 async fetch(request,env,ctx){
  if(request.method==='OPTIONS')return new Response(null,{status:204,headers:CORS});
  const bucket=env.MEDIA_BUCKET||env.MY_BUCKET;if(!bucket)return json({error:'R2 bucket binding (MEDIA_BUCKET or MY_BUCKET) is missing'},500);
  const endpoint=new URL(request.url);
  try{
   // Email open tracking pixel: GET /track/<uid>/<trackId>.gif
   if(request.method==='GET'&&endpoint.pathname.startsWith('/track/')){
    const m=endpoint.pathname.match(/^\/track\/([a-zA-Z0-9_-]+)\/([a-zA-Z0-9_-]+)\.gif$/);
    if(m){
     const openKey=m[1]==='default'?`gmail/opens/${m[2]}.json`:`gmail/${m[1]}/opens/${m[2]}.json`;
     const recordOpen=async()=>{
      let prev={open_count:0};
      try{const existing=await bucket.get(openKey);if(existing)prev=await existing.json();}catch(_){}
      const now=new Date().toISOString();
      const updated={opened:true,open_count:(prev.open_count||0)+1,first_opened_at:prev.first_opened_at||now,last_opened_at:now};
      await bucket.put(openKey,JSON.stringify(updated),{httpMetadata:{contentType:'application/json'}});
     };
     if(ctx&&typeof ctx.waitUntil==='function')ctx.waitUntil(recordOpen());else await recordOpen();
    }
    return new Response(PIXEL_GIF,{status:200,headers:{...CORS,'Content-Type':'image/gif','Cache-Control':'no-store, no-cache, must-revalidate, max-age=0'}});
   }
   // AI Email Writer Proxy: POST /ai-write (uses Worker secret GEMINI_API_KEY)
   if(request.method==='POST'&&endpoint.pathname==='/ai-write'){
    const apiKey=String(env.GEMINI_API_KEY||'').trim();
    if(!apiKey)return json({error:'Set GEMINI_API_KEY in Cloudflare Worker secrets, or enter your own free Gemini API key in App Settings.'},503);
    const body=await request.json().catch(()=>({}));
    const topic=String(body.topic||'').trim();
    const language=String(body.language||'en').trim()==='bn'?'Bengali (বাংলা)':'English';
    const tone=String(body.tone||'Professional').trim();
    const existingDraft=String(body.existingDraft||'').trim();
    const polishMode=Boolean(body.polishMode)&&existingDraft.length>0;
    if(!polishMode&&!topic)return json({error:'Topic is required'},400);
    const prompt=polishMode
     ?`Rewrite and polish the following rough email draft in ${language} with a ${tone} tone. Return ONLY valid JSON {"subject":"...","body":"..."}.\nExtra note: ${topic}\nDraft:\n${existingDraft}`
     :`Write a clear, well-structured email in ${language} with a ${tone} tone about the topic below. Omit sign-off signature. Return ONLY valid JSON {"subject":"...","body":"..."}.\nTopic: ${topic}`;
    let gRes=await fetch(`https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=${encodeURIComponent(apiKey)}`,{
     method:'POST',
     headers:{'Content-Type':'application/json'},
     body:JSON.stringify({contents:[{parts:[{text:prompt}]}],generationConfig:{responseMimeType:'application/json',temperature:0.65}})
    });
    if(gRes.status===404){gRes=await fetch(`https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-flash-lite:generateContent?key=${encodeURIComponent(apiKey)}`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({contents:[{parts:[{text:prompt}]}],generationConfig:{responseMimeType:'application/json',temperature:0.65}})});}
    if(!gRes.ok){const t=await gRes.text();return json({error:`Gemini API error (${gRes.status}): ${t.slice(0,220)}`},502);}
    const gData=await gRes.json();
    let raw=String(gData?.candidates?.[0]?.content?.parts?.[0]?.text||'').trim();
    raw=raw.replace(/^```[a-zA-Z]*\s*/,'').replace(/\s*```$/,'');
    const parsed=JSON.parse(raw);
    return json({subject:String(parsed.subject||'').trim(),body:String(parsed.body||'').trim()});
   }
   if(request.method==='POST'){
    const key=(request.headers.get('X-File-Name')||'').replace(/^\/+/, '');
    if(!validKey(key))return json({error:'X-File-Name header required'},400);
    const m=key.match(/^(gmail\/[^/]+\/).+/);
    if(m && !key.endsWith('.json')){
     const incoming=Number(request.headers.get('Content-Length')||0);
     const {usedBytes}=await sumPrefixBytes(bucket,m[1]);
     if(usedBytes+incoming>USER_QUOTA_BYTES)return json({error:'Storage limit exceeded',usedBytes,totalBytes:USER_QUOTA_BYTES},413);
    }
    await bucket.put(key,request.body,{httpMetadata:{contentType:request.headers.get('X-File-Type')||'application/octet-stream'}});
    const base=(PUBLIC_BASE_URL||endpoint.origin).replace(/\/+$/,'');return json({url:`${base}/${key.split('/').map(encodeURIComponent).join('/')}`,key});
   }
   if(request.method==='DELETE'){
    let key,sourceUrl='';
    if(request.headers.get('X-R2-Delete-Protocol')===PROTOCOL){
     const body=await request.json();sourceUrl=body.url;
     if(typeof sourceUrl!=='string')return json({error:'A media URL is required'},400);
     const media=new URL(sourceUrl);
     const allowed=new Set([endpoint.origin,...(PUBLIC_BASE_URL?[new URL(PUBLIC_BASE_URL).origin]:[]),...String(env.R2_PUBLIC_ORIGINS||'').split(',').map(x=>x.trim()).filter(Boolean)]);
     if(!['http:','https:'].includes(media.protocol)||media.username||media.password||!allowed.has(media.origin))return json({error:'Media URL is not on this gateway. Set PUBLIC_BASE_URL / R2_PUBLIC_ORIGINS only for aliases of this SAME bucket.'},409);
     key=decodeURIComponent(media.pathname.replace(/^\/+/,''));
    }else{
     const header=request.headers.get('X-File-Name');
     key=header!==null?header.replace(/^\/+/, ''):decodeURIComponent(endpoint.pathname.replace(/^\/+/,''));
    }
    if(!validKey(key))return json({error:'An exact object key is required'},400);
    const before=await bucket.head(key);
    if(before)await bucket.delete(key);
    if(await bucket.head(key))return json({error:'R2 object still exists; deletion was not verified',key},502);
    if(ctx&&typeof caches!=='undefined'){
     const origins=new Set([endpoint.origin]);if(sourceUrl)origins.add(new URL(sourceUrl).origin);
     const paths=[...origins].map(origin=>`${origin}/${key.split('/').map(encodeURIComponent).join('/')}`);
     ctx.waitUntil(Promise.all(paths.map(u=>caches.default.delete(new Request(u)).catch(()=>false))));
    }
    return json({ok:true,deleteProtocol:PROTOCOL,absent:true,key,sourceUrl,removed:!!before});
   }
   if(request.method==='GET'||request.method==='HEAD'){
    const key=decodeURIComponent(endpoint.pathname.replace(/^\/+/,''));
    if(!key){
     if(request.method==='GET'&&endpoint.searchParams.get('stats')==='1'){
      const prefix=endpoint.searchParams.get('prefix')||'';
      const {usedBytes,objectCount}=await sumPrefixBytes(bucket,prefix);
      return json({ok:true,usedBytes,totalBytes:USER_QUOTA_BYTES,freeBytes:Math.max(0,USER_QUOTA_BYTES-usedBytes),objectCount});
     }
     return json({ok:true,service:'zedge r2 gateway',deleteProtocol:PROTOCOL,cronScheduler:true});
    }
    const obj=request.method==='HEAD'?await bucket.head(key):await bucket.get(key);
    if(!obj)return json({error:'not found'},404);
    const headers=new Headers(CORS);obj.writeHttpMetadata(headers);headers.set('etag',obj.httpEtag);headers.set('Cache-Control','no-cache, max-age=0, must-revalidate');
    return new Response(request.method==='HEAD'?null:obj.body,{headers});
   }
   return json({error:'method not allowed'},405);
  }catch(e){return json({error:e instanceof Error?e.message:'R2 request failed'},500);}
 }
};
