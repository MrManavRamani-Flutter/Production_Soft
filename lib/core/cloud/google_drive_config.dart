/// Dedicated Google Drive sync configuration (account-agnostic).
/// Supply Desktop OAuth credentials via `--dart-define`:
/// - `GOOGLE_DESKTOP_CLIENT_ID`
/// - `GOOGLE_DESKTOP_CLIENT_SECRET`
abstract final class GoogleDriveConfig {
  static const String desktopClientId = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_ID',
    defaultValue: '',
  );

  static const String desktopClientSecret = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_SECRET',
    defaultValue: '',
  );

  /// Dedicated authorized Gmail account for Production Pulse Google Drive Sync.
  /// Any other Gmail account is rejected immediately on Desktop & Mobile.
  static const String allowedDriveEmail = 'productionpulsee@gmail.com';

  static bool isAllowedEmail(String? email) =>
      email != null && email.trim().toLowerCase() == allowedDriveEmail.toLowerCase();

  /// Least-privilege scope: access only files/folders created by Production Pulse.
  static const List<String> scopes = [
    'https://www.googleapis.com/auth/drive.file',
  ];

  static const String rootFolderName = 'ProductionPulse_Backups';
  static const String liveSyncFolder = 'LiveSync';
  static const String activityLogsFolder = 'ActivityLogs';
  static const String dailyFolder = 'Daily';
  static const String weeklyFolder = 'Weekly';
  static const String monthlyFolder = 'Monthly';
  static const String yearlyFolder = 'Yearly';

  static const String latestBackupFile = 'pp_latest.enc';
  static const String metaFile = 'pp_meta.json';
  static const String usersFile = 'pp_users.enc';

  static const Duration autoBackupInterval = Duration(hours: 12);

  static bool get hasDesktopCredentials =>
      desktopClientId.trim().isNotEmpty && desktopClientSecret.trim().isNotEmpty;
}

