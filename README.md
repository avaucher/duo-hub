# Duo Hub

A private two-person Android daily-use app (**Flutter**, Material 3 dynamic colors, CHF) backed by a single private **Google Sheet ("Trix")**, powered by a free **Cloudflare Worker** + **Firebase Cloud Messaging (FCM)** + **GitHub Actions** 1-tap APK releases.

## Live Deployment
- **Google Sheet ("Trix"):** [Duo Hub (Google Sheets)](https://docs.google.com/spreadsheets/d/1tzBEfHInttYHJGurKRXMUxpXibcUIR7BLO9osiUwSRs/edit) (`1tzBEfHInttYHJGurKRXMUxpXibcUIR7BLO9osiUwSRs`)
- **Cloudflare Worker API:** `https://duo-hub-api.duo-hub-worker.workers.dev`
- **Private GitHub Repo:** `git@github.com:avaucher/duo-hub.git`
- **Local Secrets Backup (gitignored in `.secrets/`):** Keep `duo-hub-release.jks` (Android signing key) and `tokens.json` (personal pairing tokens, admin token, keystore password) backed up in a password manager.

## How Sync, Notifications & Archiving Work
- **Direct Sheet edits:** The app pulls fresh data from Google Sheets whenever it opens/resumes, on pull-to-refresh/Sync, and after every write. If adding a brand-new row manually in Sheets, put any unique non-empty value in column A (`id`).
- **Notifications (event-driven, no Sheet polling):** Instant FCM push notifications fire when a partner logs/updates items via the app or when GitHub Actions publishes a new APK release (`POST /admin/release`). Daily task due-date reminders + FX rate refresh run via Cloudflare Cron at `06:30 UTC` (`07:30 CET` / `08:30 CEST`).
- **Archiving:** A weekly Sunday cron (`02:00 UTC`) moves `done` **Groceries** and **Tasks** older than 30 days into the `Archive` tab. **`Expenses` and `Notes` are never auto-archived**, so the running CHF balance and full history stay intact.
- **GitHub PAT (`GITHUB_TOKEN` Worker secret):** Read-only fine-grained PAT on `avaucher/duo-hub` used by the Worker to stream private release APKs for 1-tap phone updates. Rotate anytime via `cd worker && npx wrangler secret put GITHUB_TOKEN`.
- **Shipping updates:** Bump `version:` in `app/pubspec.yaml`, commit, then `git tag vX.Y.Z && git push origin main vX.Y.Z`. Patch bumps show a banner; minor/major bumps require updating. Worker changes under `worker/` auto-deploy on push to `main` via `.github/workflows/deploy-worker.yml` once `CLOUDFLARE_API_TOKEN` is set in GitHub Actions secrets (or deploy manually via `cd worker && npm run deploy`).

---

## Accounts & Services to Set Up (All Free Tier, No Credit Card)

1. **GitHub (Private Repo)**
   - Recommended repo name: **`duo-hub`** (set visibility to **Private**).
   - Create a fine-grained Personal Access Token (PAT) scoped **only** to `duo-hub` with `Contents: Read-only` (used by your Cloudflare Worker to stream the private release APK on 1-tap update).
2. **Google Cloud + Firebase (Same Google Account)**
   - Go to [Firebase Console](https://console.firebase.google.com/) → **Add project** (e.g. `duo-hub-app`, disable Google Analytics).
   - Add an **Android app** with package name **`com.duohub.duo_hub`** and download `google-services.json`.
   - In **Project Settings → Service accounts → Generate new private key**, download the JSON key (this single Service Account handles both Google Sheets and FCM push!).
   - In [Google Cloud Console → APIs & Services → Library](https://console.cloud.google.com/apis/library) (same project), enable **Google Sheets API**.
   - Open your **Duo Hub** Google Sheet → click **Share** → share as **Editor** with the Service Account's `client_email` (`firebase-adminsdk-...@duo-hub-app.iam.gserviceaccount.com`).
3. **Cloudflare (Free Account — No Credit Card Required)**
   - Sign up at [dash.cloudflare.com](https://dash.cloudflare.com/) (Workers Free tier includes 100k requests/day, KV storage, and Cron Triggers).

---

## Step-by-Step Deployment

### 1. Push Code to Your Private GitHub Repo
```bash
cd /home/alain/dev/antigravity_projects/random/duo-hub
git init
git add .
git commit -m "Initial Duo Hub monorepo"
git branch -M main
git remote add origin git@github.com:<YOUR_GITHUB_USER>/duo-hub.git
git push -u origin main
```

### 2. Deploy the Cloudflare Worker (`worker/`)
```bash
cd worker
npm install
npx wrangler login
npx wrangler kv namespace create DUO_HUB_KV
```
Copy the returned KV namespace `id` and your GitHub `owner/duo-hub` into `worker/wrangler.toml`, then deploy once to get your Worker URL (`https://duo-hub-api.<subdomain>.workers.dev`):
```bash
npx wrangler deploy
```

Generate your two personal pairing tokens + CI admin token:
```bash
node ../scripts/generate-pairing-codes.mjs https://duo-hub-api.<subdomain>.workers.dev
```
Set all required Worker secrets (run inside `worker/`):
```bash
echo "1tzBEfHInttYHJGurKRXMUxpXibcUIR7BLO9osiUwSRs" | npx wrangler secret put SPREADSHEET_ID
npx wrangler secret put GOOGLE_SERVICE_ACCOUNT_JSON < /path/to/service-account.json
echo "<your-firebase-project-id>" | npx wrangler secret put FCM_PROJECT_ID
echo "<your-github-readonly-pat>" | npx wrangler secret put GITHUB_TOKEN
# Plus PARTNER_A_TOKEN, PARTNER_B_TOKEN, ADMIN_TOKEN printed by generate-pairing-codes.mjs
```

### 3. Configure GitHub Actions Release Signing & Secrets
Generate a permanent Android signing keystore once (so future 1-tap APK updates install cleanly over older versions without uninstalling):
```bash
keytool -genkey -v -keystore duo-hub-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias duohub
base64 -w 0 duo-hub-release.jks   # -> ANDROID_KEYSTORE_B64
base64 -w 0 google-services.json  # -> GOOGLE_SERVICES_JSON_B64
```
In GitHub → `duo-hub` → **Settings → Secrets and variables → Actions**, add:
- `ANDROID_KEYSTORE_B64`, `ANDROID_KEY_ALIAS` (`duohub`), `ANDROID_KEY_PASSWORD`, `ANDROID_STORE_PASSWORD`
- `GOOGLE_SERVICES_JSON_B64`
- `WORKER_URL` (`https://duo-hub-api.<subdomain>.workers.dev`)
- `ADMIN_TOKEN` (from `generate-pairing-codes.mjs`)

### 4. Cut Your First Release (`v1.0.0`) & Pair Both Phones
```bash
git tag v1.0.0
git push origin v1.0.0
```
1. GitHub Actions builds `duo-hub-v1.0.0.apk`, attaches it to a private GitHub Release, and updates `Config.latest_version` in your Google Sheet.
2. Download the initial APK from GitHub Releases (or open `https://duo-hub-api.<subdomain>.workers.dev/download/latest.apk?token=<YOUR_TOKEN>` in Android Chrome).
3. Open **Duo Hub**, paste or scan your pairing JSON (`{ "url": "...", "token": "..." }`) once per phone.
4. For all future releases (`git tag v1.0.1 && git push origin v1.0.1` or `v1.1.0`):
   - **Patch bump** (`1.0.1`): both phones see a non-blocking update banner with 1-tap install.
   - **Minor/major bump** (`1.1.0`): both phones show a blocking update screen with 1-tap install until updated.

---

## Running Tests Locally
```bash
cd worker && node --test test/*.test.ts
```
