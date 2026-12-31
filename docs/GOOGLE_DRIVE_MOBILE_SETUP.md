# Google Drive Sync & Mobile Viewer Setup Guide

This guide connects **Production Pulse** across **Windows, macOS, Android, and iOS** using a dedicated Google account with least-privilege `drive.file` access.

## 1. Create a Dedicated Gmail Account
1. Create a new Gmail specifically for factory backups (e.g. `productionpulse.factory@gmail.com`).
2. Enable 2-Step Verification and store recovery details safely.

## 2. Create Google Cloud Project & Enable Drive API
1. Open [Google Cloud Console](https://console.cloud.google.com/).
2. Create a new project named **Production Pulse**.
3. Go to **APIs & Services → Library** and enable **Google Drive API**.

## 3. Configure OAuth Consent Screen & Publish App
1. Go to **APIs & Services → OAuth consent screen**.
2. Choose **External** user type.
3. Fill App name (`Production Pulse`), support email, and developer contact email.
4. Add scope: `https://www.googleapis.com/auth/drive.file`.
5. Save and **Publish App** (or add your dedicated Gmail under **Test Users** during testing).

## 4. Create the 3 OAuth Clients
Go to **APIs & Services → Credentials → Create Credentials → OAuth client ID**:

### A. Desktop Client (Windows & macOS)
- Application type: **Desktop app**
- Name: `Production Pulse Desktop`
- Save the generated **Client ID** and **Client Secret**.

### B. Android Client
- Application type: **Android**
- Package name: `com.productionpulse.production_pulse`
- SHA-1 fingerprint: run `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android` (or your release keystore SHA-1).

### C. iOS Client
- Application type: **iOS**
- Bundle ID: `com.productionpulse.productionPulse`
- Copy the **Client ID** and reversed client ID (`com.googleusercontent.apps.<id>`) into `ios/Runner/Info.plist`:
  - `GIDClientID`
  - `CFBundleURLSchemes`

## 5. Add GitHub Actions Secrets
In your GitHub repository go to **Settings → Secrets and variables → Actions** and add:
- `GOOGLE_DESKTOP_CLIENT_ID`
- `GOOGLE_DESKTOP_CLIENT_SECRET`
- `ANDROID_DEBUG_KEYSTORE_B64` (optional: `base64 -i ~/.android/debug.keystore | pbcopy`)

Both `.github/workflows/windows-release.yml` and `.github/workflows/build_mobile_macos_releases.yml` automatically inject these via `--dart-define`.

## 6. Desktop Master Activation
1. Open Production Pulse on Windows or macOS.
2. Go to **Settings → Drive Sync & Users**.
3. Click **Connect Google Drive** and sign in with your dedicated Gmail.
4. Set a strong **Backup Encryption Passphrase** and click **Save Key** (use the exact same passphrase on Mobile).
5. Click **Upload Now (Desktop Master)**.
   - Drive folder structure created:
     - `ProductionPulse_Backups/LiveSync/` (`pp_latest.enc`, `pp_meta.json`, `pp_users.enc`)
     - `ProductionPulse_Backups/Daily/YYYY/MM/`
     - `ProductionPulse_Backups/Weekly/YYYY/`
     - `ProductionPulse_Backups/Monthly/YYYY/`
     - `ProductionPulse_Backups/Yearly/`
     - `ProductionPulse_Backups/ActivityLogs/`
6. Auto-backup runs every **2 hours** while Desktop is open.
7. Under **Users & Roles**, create Mobile Viewer accounts (`MOBILE_VIEWER` or `MOBILE_KHATA_VIEWER` with allowed Khatas) and click **Upload Now** to push `pp_users.enc`.

## 7. Mobile Read-Only Viewer Activation (Android / iOS)
1. Install the app on Android/iOS.
2. Tap **Connect Google Drive** and sign in with the same dedicated Gmail.
3. The app automatically restores the latest encrypted Desktop backup and user registry, then prompts **Mobile Sign In**.
4. First login binds that user's account to the phone (`boundDeviceId`). To move to a new phone, use **Reset Device** from Desktop **Users & Roles**.
5. Pull down on any tab (`Overview`, `Machines`, `Reports`) to sync the latest Desktop backup.

> **Safety Note:** The Google Drive client is strictly non-destructive (zero delete methods). Local **Clear Data** never deletes Google Drive backups.

