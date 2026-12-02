# Gmail Automation Suite (Flutter Desktop Setup EXE + Android Release APK)

Cross-platform **Flutter** Gmail automation control panel with **Firebase Authentication** (Registration, Login, Forgot Password), Team Drive's UI/UX design system, dedicated **File Queue** tab (with Dio upload progress bar + Windows drag-and-drop), permanently embedded & hidden **v19 Cloudflare R2** (`gmail/` folder), and **two separate GitHub Actions workflows**:

1. **`.github/workflows/gmail-automation.yml`** — 100% self-contained Gmail automation workflow (`workflow_dispatch`, zero external repo files). Triggered by **cron-job.org** or in-app **Send Now / Instant Send Mail / Retry Send**. Sends Bangla Telegram/Discord delivery reports with recipient emails, sent file names, Drive links, and failure reasons.
2. **`.github/workflows/build-release.yml`** — Builds **Android Release APK** (`app-release.apk`), **Windows Setup EXE Installer** (`GmailAutomation-Setup-1.0.0.exe`), and Portable `.zip` with your custom logo icon and publishes to **GitHub Releases**.

## Quick Setup

1. **Firebase Auth Setup**:
   - In Firebase Console → **Authentication → Sign-in method** → enable **Email/Password**.
   - Go to **Project Settings → General → Web API Key** and copy the key.
   - Add it to **GitHub Repo → Settings → Secrets → Actions** as `FIREBASE_API_KEY`.
2. **Gmail & Optional Telegram Secrets** (in GitHub Repo Secrets):
   - Required: `GMAIL_CLIENT_ID`, `GMAIL_CLIENT_SECRET`, `GMAIL_REFRESH_TOKEN`
   - Optional Alerts: `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID` (or `DISCORD_WEBHOOK_URL`)
3. **Build APK & Setup EXE**:
   - Run **Actions → Build Release APK and Windows Setup EXE** (or push tag `v1.0.0`) to download `app-release.apk` and `GmailAutomation-Setup-1.0.0.exe` from **Releases**.
4. **Set Schedule on `cron-job.org`**:
   - URL: `https://api.github.com/repos/<OWNER>/<REPO>/actions/workflows/gmail-automation.yml/dispatches`
   - Method: `POST` | Headers: `Authorization: Bearer <PAT>`, `Accept: application/vnd.github+json`, `Content-Type: application/json` | Body: `{"ref":"main"}`
