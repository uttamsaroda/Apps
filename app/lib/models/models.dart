class QueuedFile {
  final String name;
  final String url;
  final int sizeBytes;
  final String uploadedAt;
  final List<String> targetEmails; // Empty = send to all 'To' recipients
  bool selected; // Whether included in the next send

  QueuedFile({
    required this.name,
    this.url = '',
    required this.sizeBytes,
    required this.uploadedAt,
    List<String>? targetEmails,
    this.selected = true,
  }) : targetEmails = targetEmails ?? [];

  bool get isDriveLink => sizeBytes > 18 * 1024 * 1024;

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  factory QueuedFile.fromJson(Map<String, dynamic> json) => QueuedFile(
        name: json['name']?.toString() ?? '',
        url: json['url']?.toString() ?? '',
        sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
        uploadedAt: json['uploaded_at']?.toString() ?? '',
        targetEmails: List<String>.from(json['target_emails'] ?? const []),
        selected: json['selected'] ?? true,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'url': url,
        'size_bytes': sizeBytes,
        'uploaded_at': uploadedAt,
        'target_emails': targetEmails,
        'selected': selected,
      };
}

class EmailQueue {
  String senderName;
  String subject;
  String body;
  String signature;
  bool useHtmlEmail;
  String emailTheme; // 'indigo' | 'corporate' | 'dark'
  String reportLang; // 'bn' | 'en' | 'both'
  bool dripDelayEnabled;
  int dripDelaySeconds;
  bool zipProtectEnabled;
  String zipPassword;
  List<String> to;
  List<String> cc;
  List<String> bcc;
  List<QueuedFile> files;
  bool clearQueueAfterSend;
  bool deleteR2AfterSend;
  String updatedAt;

  EmailQueue({
    this.senderName = 'Meta Monjurul',
    this.subject = 'Daily Automated Delivery',
    this.body = '',
    this.signature = 'Best regards,\nMeta Monjurul',
    this.useHtmlEmail = true,
    this.emailTheme = 'indigo',
    this.reportLang = 'bn',
    this.dripDelayEnabled = false,
    this.dripDelaySeconds = 5,
    this.zipProtectEnabled = false,
    this.zipPassword = '',
    List<String>? to,
    List<String>? cc,
    List<String>? bcc,
    List<QueuedFile>? files,
    this.clearQueueAfterSend = true,
    this.deleteR2AfterSend = false,
    this.updatedAt = '',
  })  : to = to ?? [],
        cc = cc ?? [],
        bcc = bcc ?? [],
        files = files ?? [];

  factory EmailQueue.fromJson(Map<String, dynamic> json) => EmailQueue(
        senderName: json['sender_name']?.toString() ?? 'Meta Monjurul',
        subject: json['subject']?.toString() ?? '',
        body: json['body']?.toString() ?? '',
        signature: json['signature']?.toString() ?? '',
        useHtmlEmail: json['use_html_email'] ?? true,
        emailTheme: json['email_theme']?.toString() ?? 'indigo',
        reportLang: json['report_lang']?.toString() ?? 'bn',
        dripDelayEnabled: json['drip_delay_enabled'] ?? false,
        dripDelaySeconds: (json['drip_delay_seconds'] as num?)?.toInt() ?? 5,
        zipProtectEnabled: json['zip_protect_enabled'] ?? false,
        zipPassword: json['zip_password']?.toString() ?? '',
        to: List<String>.from(json['to'] ?? const []),
        cc: List<String>.from(json['cc'] ?? const []),
        bcc: List<String>.from(json['bcc'] ?? const []),
        files: (json['files'] as List<dynamic>? ?? const [])
            .map((e) => QueuedFile.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        clearQueueAfterSend: json['clear_queue_after_send'] ?? true,
        deleteR2AfterSend: json['delete_r2_after_send'] ?? false,
        updatedAt: json['updated_at']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'sender_name': senderName,
        'subject': subject,
        'body': body,
        'signature': signature,
        'use_html_email': useHtmlEmail,
        'email_theme': emailTheme,
        'report_lang': reportLang,
        'drip_delay_enabled': dripDelayEnabled,
        'drip_delay_seconds': dripDelaySeconds,
        'zip_protect_enabled': zipProtectEnabled,
        'zip_password': zipPassword,
        'to': to,
        'cc': cc,
        'bcc': bcc,
        'files': files.map((f) => f.toJson()).toList(),
        'clear_queue_after_send': clearQueueAfterSend,
        'delete_r2_after_send': deleteR2AfterSend,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
}

class SavedContact {
  final String name;
  final String email;
  final String group;

  SavedContact({required this.name, required this.email, this.group = ''});

  factory SavedContact.fromJson(Map<String, dynamic> json) => SavedContact(
        name: json['name']?.toString() ?? '',
        email: json['email']?.toString() ?? '',
        group: json['group']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'email': email,
        'group': group,
      };
}

class SendLogEntry {
  final String timestamp;
  final String status;
  final String trigger;
  final String subject;
  final int recipientsCount;
  final List<String> filesSent;
  final List<QueuedFile> deliveredFiles;
  final String message;
  final String trackId;

  SendLogEntry({
    required this.timestamp,
    required this.status,
    required this.trigger,
    required this.subject,
    required this.recipientsCount,
    required this.filesSent,
    List<QueuedFile>? deliveredFiles,
    required this.message,
    this.trackId = '',
  }) : deliveredFiles = deliveredFiles ?? [];

  factory SendLogEntry.fromJson(Map<String, dynamic> json) {
    final rawDelivered = json['delivered_files'] as List<dynamic>? ?? const [];
    final parsedDelivered = rawDelivered
        .whereType<Map>()
        .map((e) => QueuedFile.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return SendLogEntry(
      timestamp: json['timestamp']?.toString() ?? '',
      status: json['status']?.toString() ?? 'unknown',
      trigger: json['trigger']?.toString() ?? 'workflow_dispatch',
      subject: json['subject']?.toString() ?? '',
      recipientsCount: (json['recipients_count'] as num?)?.toInt() ?? 0,
      filesSent: List<String>.from(json['files_sent'] ?? const []),
      deliveredFiles: parsedDelivered,
      message: json['message']?.toString() ?? '',
      trackId: json['track_id']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp,
        'status': status,
        'trigger': trigger,
        'subject': subject,
        'recipients_count': recipientsCount,
        'files_sent': filesSent,
        'delivered_files': deliveredFiles.map((f) => f.toJson()).toList(),
        'message': message,
        'track_id': trackId,
      };
}

class AppSettings {
  final String githubOwner;
  final String githubRepo;
  final String githubBranch;
  final String githubToken;
  final bool darkMode;
  final String reportLang; // 'bn' | 'en' | 'both'
  final String geminiApiKey;

  AppSettings({
    this.githubOwner = '',
    this.githubRepo = '',
    this.githubBranch = 'main',
    this.githubToken = '',
    this.darkMode = true,
    this.reportLang = 'bn',
    this.geminiApiKey = '',
  });

  bool get isGitHubConfigured =>
      githubOwner.trim().isNotEmpty &&
      githubRepo.trim().isNotEmpty &&
      githubToken.trim().isNotEmpty;

  AppSettings copyWith({
    String? githubOwner,
    String? githubRepo,
    String? githubBranch,
    String? githubToken,
    bool? darkMode,
    String? reportLang,
    String? geminiApiKey,
  }) =>
      AppSettings(
        githubOwner: githubOwner ?? this.githubOwner,
        githubRepo: githubRepo ?? this.githubRepo,
        githubBranch: githubBranch ?? this.githubBranch,
        githubToken: githubToken ?? this.githubToken,
        darkMode: darkMode ?? this.darkMode,
        reportLang: reportLang ?? this.reportLang,
        geminiApiKey: geminiApiKey ?? this.geminiApiKey,
      );
}

class SlotMessage {
  final String subject;
  final String body;

  const SlotMessage({this.subject = '', this.body = ''});

  bool get isNotEmpty => subject.trim().isNotEmpty || body.trim().isNotEmpty;

  factory SlotMessage.fromJson(Map<String, dynamic> json) => SlotMessage(
        subject: json['subject']?.toString() ?? '',
        body: json['body']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'subject': subject,
        'body': body,
      };
}

class OneTimeSchedule {
  final String id;
  final String date; // YYYY-MM-DD
  final String time; // HH:mm
  final List<String> recipients;
  final String subject;
  final String body;
  final List<String> files;
  bool sent;

  OneTimeSchedule({
    required this.id,
    required this.date,
    required this.time,
    List<String>? recipients,
    this.subject = '',
    this.body = '',
    List<String>? files,
    this.sent = false,
  })  : recipients = recipients ?? [],
        files = files ?? [];

  factory OneTimeSchedule.fromJson(Map<String, dynamic> json) => OneTimeSchedule(
        id: json['id']?.toString() ?? '${json['date']}_${json['time']}',
        date: json['date']?.toString() ?? '',
        time: json['time']?.toString() ?? '09:00',
        recipients: List<String>.from(json['recipients'] ?? const []),
        subject: json['subject']?.toString() ?? '',
        body: json['body']?.toString() ?? '',
        files: List<String>.from(json['files'] ?? const []),
        sent: json['sent'] ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'time': time,
        'recipients': recipients,
        'subject': subject,
        'body': body,
        'files': files,
        'sent': sent,
      };
}

class UserSchedule {
  bool enabled;
  List<String> times; // Unlimited daily HH:mm slots
  Map<String, List<String>> slotTargets; // Optional per-slot recipient emails
  Map<String, SlotMessage> slotMessages; // Optional per-slot custom subject & body
  Map<String, List<String>> slotFiles; // Optional per-slot selected file keys
  List<OneTimeSchedule> oneTimeSchedules; // Specific calendar date + time schedules
  String pauseUntil; // Optional YYYY-MM-DD Holiday/Pause mode
  bool keepFilesForReuse; // Keep files in Storage across schedules
  String timezone;
  List<int> days; // 1=Mon .. 7=Sun
  String lastSentDate;
  List<String> sentSlotsToday;
  String lastTriggeredAt;
  String githubOwner;
  String githubRepo;
  String githubBranch;
  String githubToken;

  UserSchedule({
    this.enabled = false,
    List<String>? times,
    Map<String, List<String>>? slotTargets,
    Map<String, SlotMessage>? slotMessages,
    Map<String, List<String>>? slotFiles,
    List<OneTimeSchedule>? oneTimeSchedules,
    this.pauseUntil = '',
    this.keepFilesForReuse = false,
    this.timezone = 'Asia/Dhaka',
    List<int>? days,
    this.lastSentDate = '',
    List<String>? sentSlotsToday,
    this.lastTriggeredAt = '',
    this.githubOwner = '',
    this.githubRepo = '',
    this.githubBranch = 'main',
    this.githubToken = '',
  })  : times = times ?? ['09:00'],
        slotTargets = slotTargets ?? {},
        slotMessages = slotMessages ?? {},
        slotFiles = slotFiles ?? {},
        oneTimeSchedules = oneTimeSchedules ?? [],
        days = days ?? [1, 2, 3, 4, 5, 6, 7],
        sentSlotsToday = sentSlotsToday ?? [];

  factory UserSchedule.fromJson(Map<String, dynamic> json) {
    final rawTimes = json['times'] as List<dynamic>?;
    final parsedTimes = rawTimes != null && rawTimes.isNotEmpty
        ? rawTimes.map((e) => e.toString()).toList()
        : [json['time']?.toString() ?? '09:00'];
    final rawTargets = json['slot_targets'] as Map<String, dynamic>? ?? const {};
    final parsedTargets = <String, List<String>>{};
    rawTargets.forEach((k, v) {
      if (v is List) {
        parsedTargets[k] = v.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
      }
    });
    final rawMsgs = json['slot_messages'] as Map<String, dynamic>? ?? const {};
    final parsedMsgs = <String, SlotMessage>{};
    rawMsgs.forEach((k, v) {
      if (v is Map) {
        parsedMsgs[k] = SlotMessage.fromJson(Map<String, dynamic>.from(v));
      }
    });
    final rawFiles = json['slot_files'] as Map<String, dynamic>? ?? const {};
    final parsedFiles = <String, List<String>>{};
    rawFiles.forEach((k, v) {
      if (v is List) {
        parsedFiles[k] = v.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
      }
    });
    final rawOneTime = json['one_time_schedules'] as List<dynamic>? ?? const [];
    final parsedOneTime = rawOneTime
        .whereType<Map>()
        .map((e) => OneTimeSchedule.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return UserSchedule(
      enabled: json['enabled'] ?? false,
      times: parsedTimes,
      slotTargets: parsedTargets,
      slotMessages: parsedMsgs,
      slotFiles: parsedFiles,
      oneTimeSchedules: parsedOneTime,
      pauseUntil: json['pause_until']?.toString() ?? '',
      keepFilesForReuse: json['keep_files_for_reuse'] ?? false,
      timezone: json['timezone']?.toString() ?? 'Asia/Dhaka',
      days: List<int>.from(json['days'] ?? const [1, 2, 3, 4, 5, 6, 7]),
      lastSentDate: json['last_sent_date']?.toString() ?? '',
      sentSlotsToday: List<String>.from(json['sent_slots_today'] ?? const []),
      lastTriggeredAt: json['last_triggered_at']?.toString() ?? '',
      githubOwner: json['github_owner']?.toString() ?? '',
      githubRepo: json['github_repo']?.toString() ?? '',
      githubBranch: json['github_branch']?.toString() ?? 'main',
      githubToken: json['github_token']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'times': times,
        'slot_targets': slotTargets,
        'slot_messages': slotMessages.map((k, v) => MapEntry(k, v.toJson())),
        'slot_files': slotFiles,
        'one_time_schedules': oneTimeSchedules.map((e) => e.toJson()).toList(),
        'pause_until': pauseUntil,
        'keep_files_for_reuse': keepFilesForReuse,
        'timezone': timezone,
        'days': days,
        'last_sent_date': lastSentDate,
        'sent_slots_today': sentSlotsToday,
        'last_triggered_at': lastTriggeredAt,
        'github_owner': githubOwner,
        'github_repo': githubRepo,
        'github_branch': githubBranch,
        'github_token': githubToken,
      };
}

class SavedCampaign {
  final String id;
  final String name;
  final String senderName;
  final String subject;
  final String body;
  final String signature;
  final bool useHtmlEmail;
  final String emailTheme;
  final List<String> to;
  final List<String> cc;
  final List<String> bcc;
  final List<String> fileNames; // Storage keys of selected files
  final String createdAt;

  SavedCampaign({
    required this.id,
    required this.name,
    this.senderName = '',
    this.subject = '',
    this.body = '',
    this.signature = '',
    this.useHtmlEmail = true,
    this.emailTheme = 'indigo',
    List<String>? to,
    List<String>? cc,
    List<String>? bcc,
    List<String>? fileNames,
    this.createdAt = '',
  })  : to = to ?? [],
        cc = cc ?? [],
        bcc = bcc ?? [],
        fileNames = fileNames ?? [];

  factory SavedCampaign.fromJson(Map<String, dynamic> json) => SavedCampaign(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Untitled Preset',
        senderName: json['sender_name']?.toString() ?? '',
        subject: json['subject']?.toString() ?? '',
        body: json['body']?.toString() ?? '',
        signature: json['signature']?.toString() ?? '',
        useHtmlEmail: json['use_html_email'] ?? true,
        emailTheme: json['email_theme']?.toString() ?? 'indigo',
        to: List<String>.from(json['to'] ?? const []),
        cc: List<String>.from(json['cc'] ?? const []),
        bcc: List<String>.from(json['bcc'] ?? const []),
        fileNames: List<String>.from(json['file_names'] ?? const []),
        createdAt: json['created_at']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sender_name': senderName,
        'subject': subject,
        'body': body,
        'signature': signature,
        'use_html_email': useHtmlEmail,
        'email_theme': emailTheme,
        'to': to,
        'cc': cc,
        'bcc': bcc,
        'file_names': fileNames,
        'created_at': createdAt,
      };
}
