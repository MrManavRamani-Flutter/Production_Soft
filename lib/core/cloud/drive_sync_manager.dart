import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../models/auth_user.dart';
import '../../models/user_activity_log.dart';
import '../../providers/auth_provider.dart';
import '../../providers/production_state.dart';
import 'crypto_backup_service.dart';
import 'google_drive_auth_service.dart';
import 'google_drive_config.dart';
import 'google_drive_service.dart';

String _decryptPayloadIsolate(({String enc, String passphrase}) job) =>
    CryptoBackupService.decrypt(job.enc, passphrase: job.passphrase);

(String, String) _encryptPairIsolate(({String backupJson, String usersJson, String passphrase}) job) => (
      CryptoBackupService.encrypt(job.backupJson, passphrase: job.passphrase),
      CryptoBackupService.encrypt(job.usersJson, passphrase: job.passphrase),
    );

/// Metadata stored in `LiveSync/pp_meta.json`.
class DriveSyncMeta {
  final String version;
  final String updatedAt;
  final String updatedBy;
  final int entryCount;
  final int khataCount;
  final int machineCount;
  final String sourcePlatform;

  const DriveSyncMeta({
    required this.version,
    required this.updatedAt,
    this.updatedBy = '',
    required this.entryCount,
    required this.khataCount,
    required this.machineCount,
    required this.sourcePlatform,
  });

  Map<String, dynamic> toJson() => {
        'version': version,
        'updatedAt': updatedAt,
        'updatedBy': updatedBy,
        'entryCount': entryCount,
        'khataCount': khataCount,
        'machineCount': machineCount,
        'sourcePlatform': sourcePlatform,
      };

  factory DriveSyncMeta.fromJson(Map<String, dynamic> json) => DriveSyncMeta(
        version: (json['version'] ?? '').toString(),
        updatedAt: (json['updatedAt'] ?? '').toString(),
        updatedBy: (json['updatedBy'] ?? '').toString(),
        entryCount: (json['entryCount'] as num?)?.toInt() ?? 0,
        khataCount: (json['khataCount'] as num?)?.toInt() ?? 0,
        machineCount: (json['machineCount'] as num?)?.toInt() ?? 0,
        sourcePlatform: (json['sourcePlatform'] ?? '').toString(),
      );
}

/// Coordinates Desktop Master uploads (LiveSync + Daily/Weekly/Monthly/Yearly archives)
/// and Mobile Read-Only restores + ActivityLogs writes.
class DriveSyncManager extends ChangeNotifier {
  static const Duration backupCooldown = Duration(minutes: 2);

  final GoogleDriveAuthService authService;
  bool _syncing = false;
  bool _isOffline = false;
  bool _hasPendingUserBackup = false;
  bool _skipAutoRestore = false;
  int _pendingLogsCount = 0;
  String? _lastError;
  String? _progressLabel;
  double _progress = 0.0;
  int _progressStep = 0;
  int _progressTotalSteps = 0;
  DateTime? _lastSyncAt;
  String? _lastBackupBy;
  DateTime? _cooldownUntil;
  DriveSyncMeta? _remoteMeta;
  DriveSyncMeta? _newBackupNotice;
  List<UserActivityLog> _activityLogs = const [];

  DriveSyncManager({GoogleDriveAuthService? authService})
      : authService = authService ?? GoogleDriveAuthService();

  bool get isSyncing => _syncing;
  bool get isOffline => _isOffline;
  bool get hasPendingUserBackup => _hasPendingUserBackup;
  bool get skipAutoRestore => _skipAutoRestore;
  int get pendingLogsCount => _pendingLogsCount;
  String? get lastError => _lastError;
  String? get progressLabel => _progressLabel;
  double get progress => _progress;
  int get progressStep => _progressStep;
  int get progressTotalSteps => _progressTotalSteps;
  DateTime? get lastSyncAt => _lastSyncAt;

  /// Returns `true` when [itemTime] was created/updated at or before the last Cloud backup/restore.
  bool isItemSynced(DateTime? itemTime) {
    final last = _lastSyncAt;
    if (last == null || itemTime == null) return false;
    return !itemTime.isAfter(last);
  }

  String _formatError(Object e) {
    if (e is TimeoutException) {
      return 'Google Drive request timed out. Please check your internet connection and try again.';
    }
    return e.toString();
  }

  void _setStep(int step, int total, String label) {
    _progressStep = step.clamp(0, total);
    _progressTotalSteps = total;
    _progress = total <= 0 ? 0.0 : (step / total).clamp(0.0, 1.0);
    _progressLabel = label;
    notifyListeners();
  }

  void _resetProgress() {
    _syncing = false;
    _progressLabel = null;
    _progress = 0.0;
    _progressStep = 0;
    _progressTotalSteps = 0;
    notifyListeners();
  }
  String? get lastBackupBy => _lastBackupBy;
  DriveSyncMeta? get remoteMeta => _remoteMeta;
  DriveSyncMeta? get newBackupNotice => _newBackupNotice;
  List<UserActivityLog> get activityLogs => List.unmodifiable(_activityLogs);
  bool get isConnected => authService.isConnected;
  String? get connectedEmail => authService.connectedEmail;

  Duration get cooldownRemaining {
    final until = _cooldownUntil;
    if (until == null) return Duration.zero;
    final rem = until.difference(DateTime.now());
    return rem.isNegative ? Duration.zero : rem;
  }

  bool get isInCooldown => cooldownRemaining > Duration.zero;

  Duration? get nextAutoBackupIn {
    final base = _lastSyncAt;
    if (base == null) return GoogleDriveConfig.autoBackupInterval;
    final next = base.add(GoogleDriveConfig.autoBackupInterval);
    final rem = next.difference(DateTime.now());
    return rem.isNegative ? Duration.zero : rem;
  }

  void dismissNewBackupNotice() {
    if (_newBackupNotice == null) return;
    _newBackupNotice = null;
    notifyListeners();
  }

  /// Checks whether internet access is currently reachable for Google Drive.
  Future<bool> checkOnline() async {
    if (kIsWeb) {
      _isOffline = false;
      return true;
    }
    try {
      final result = await InternetAddress.lookup('www.googleapis.com')
          .timeout(const Duration(seconds: 3));
      final online = result.isNotEmpty && result.first.rawAddress.isNotEmpty;
      if (_isOffline != !online) {
        _isOffline = !online;
        notifyListeners();
      }
      return online;
    } catch (_) {
      if (!_isOffline) {
        _isOffline = true;
        notifyListeners();
      }
      return false;
    }
  }

  /// Marks that a local user profile/password update still needs to sync to Drive.
  Future<void> markPendingUserBackup(bool pending) async {
    _hasPendingUserBackup = pending;
    await authService.setPendingUserBackup(pending);
    notifyListeners();
  }

  /// Queues a Mobile activity log when offline so it uploads automatically when online.
  Future<void> queuePendingActivityLog(UserActivityLog log) async {
    final existing = await authService.getPendingActivityLogs();
    final next = [...existing, log.toJson()];
    final trimmed = next.length > 50 ? next.sublist(next.length - 50) : next;
    await authService.setPendingActivityLogs(trimmed);
    _pendingLogsCount = trimmed.length;
    notifyListeners();
  }

  /// Flushes any pending Mobile user profile/password backup and queued activity logs.
  /// Returns `true` when there is nothing left pending.
  Future<bool> flushPendingMobileBackup(AuthProvider auth) async {
    final pendingUsers = _hasPendingUserBackup || await authService.getPendingUserBackup();
    final pendingLogs = await authService.getPendingActivityLogs();
    _hasPendingUserBackup = pendingUsers;
    _pendingLogsCount = pendingLogs.length;

    if (!pendingUsers && pendingLogs.isEmpty) {
      return true;
    }
    final online = await checkOnline();
    if (!online || !isConnected) {
      notifyListeners();
      return false;
    }

    var allDone = true;
    if (pendingUsers) {
      try {
        final ok = await uploadUsersOnly(auth);
        if (ok) {
          _hasPendingUserBackup = false;
          await authService.setPendingUserBackup(false);
        } else {
          allDone = false;
        }
      } catch (e) {
        _lastError = e.toString();
        allDone = false;
      }
    }

    if (pendingLogs.isNotEmpty) {
      final remaining = <Map<String, dynamic>>[];
      for (final raw in pendingLogs) {
        try {
          await writeActivityLog(UserActivityLog.fromJson(raw));
        } catch (_) {
          remaining.add(raw);
        }
      }
      await authService.setPendingActivityLogs(remaining);
      _pendingLogsCount = remaining.length;
      if (remaining.isNotEmpty) allDone = false;
    }
    notifyListeners();
    return allDone;
  }

  /// Blocks automatic restore/auto-backup after a manual Clear Local Data until
  /// the user explicitly triggers Restore or re-enables Auto Backup & Sync.
  Future<void> setSkipAutoRestore(bool skip) async {
    _skipAutoRestore = skip;
    await authService.setSkipAutoRestore(skip);
    notifyListeners();
  }

  Future<bool> init() async {
    _hasPendingUserBackup = await authService.getPendingUserBackup();
    _skipAutoRestore = await authService.getSkipAutoRestore();
    _lastSyncAt = await authService.getLastBackupAt();
    _lastBackupBy = await authService.getLastBackupBy();
    _pendingLogsCount = (await authService.getPendingActivityLogs()).length;
    await checkOnline();
    final ok = await authService.restoreSession();
    notifyListeners();
    return ok;
  }

  Future<void> connectGoogleDrive() async {
    _lastError = null;
    GoogleDriveService.clearFolderCache();
    notifyListeners();
    try {
      await authService.signIn();
      notifyListeners();
    } catch (e) {
      _lastError = _formatError(e);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> disconnectGoogleDrive() async {
    GoogleDriveService.clearFolderCache();
    await authService.signOut();
    _remoteMeta = null;
    _lastError = null;
    notifyListeners();
  }

  /// Desktop ONLY: Uploads encrypted `pp_latest.enc`, `pp_meta.json`, `pp_users.enc`
  /// plus organized `Daily/YYYY/MM/`, `Weekly/YYYY/`, `Monthly/YYYY/`, `Yearly/` archives.
  Future<void> uploadDesktopBackup({
    required ProductionState state,
    required AuthProvider auth,
    bool mergeRemoteFirst = false,
    bool includeArchives = true,
  }) async {
    if (GoogleDriveAuthService.isMobilePlatform) {
      throw StateError('Mobile viewer cannot upload production backups.');
    }
    if (_syncing) return;
    _syncing = true;
    _lastError = null;
    final totalSteps = 6 + (mergeRemoteFirst ? 1 : 0) + (includeArchives ? 5 : 0);
    var step = 0;
    _setStep(++step, totalSteps, 'Connecting Google Drive...');
    try {
      final client = await authService.getClient();
      if (client == null) throw StateError('Google Drive is not connected.');
      final driveSvc = GoogleDriveService(client);
      _setStep(++step, totalSteps, 'Preparing Drive folders...');
      final folders = await driveSvc.ensureCoreFolders().timeout(const Duration(seconds: 75));
      final passphrase = await authService.getSyncPassphrase();

      if (mergeRemoteFirst) {
        _setStep(++step, totalSteps, 'Merging remote backup...');
        final remoteEnc = await driveSvc
            .downloadText(
              folderId: folders.liveSyncId,
              fileName: GoogleDriveConfig.latestBackupFile,
            )
            .timeout(const Duration(seconds: 75));
        if (remoteEnc != null && remoteEnc.trim().isNotEmpty) {
          final remoteJson = await compute(
            _decryptPayloadIsolate,
            (enc: remoteEnc, passphrase: passphrase),
          );
          await state.restoreBackupJson(remoteJson, merge: true);
        }
      }

      // Preserve any newer self-service Mobile profile/password updates before overwriting pp_users.enc
      try {
        _setStep(++step, totalSteps, 'Syncing user updates...');
        final remoteUsersEnc = await driveSvc
            .downloadText(
              folderId: folders.liveSyncId,
              fileName: GoogleDriveConfig.usersFile,
            )
            .timeout(const Duration(seconds: 60));
        if (remoteUsersEnc != null && remoteUsersEnc.trim().isNotEmpty) {
          final remoteUsersJson = await compute(
            _decryptPayloadIsolate,
            (enc: remoteUsersEnc, passphrase: passphrase),
          );
          final decoded = jsonDecode(remoteUsersJson);
          if (decoded is List) {
            final remoteUsers = decoded
                .whereType<Map>()
                .map((m) => AuthUser.fromJson(Map<String, dynamic>.from(m)))
                .toList();
            await auth.mergeRemoteUsersForDesktop(remoteUsers);
          }
        }
      } catch (e) {
        debugPrint('DriveSyncManager remote users merge skipped: $e');
      }

      _setStep(++step, totalSteps, 'Encrypting backup (${state.entries.length} entries)...');
      final backupJson = await state.backupService.exportBackupJson();
      final usersJson = jsonEncode(auth.users.map((u) => u.toJson()).toList());
      final encryptedPair = await compute(
        _encryptPairIsolate,
        (backupJson: backupJson, usersJson: usersJson, passphrase: passphrase),
      );
      final encBackup = encryptedPair.$1;
      final encUsers = encryptedPair.$2;
      final now = DateTime.now();
      final byUser = auth.currentUser?.displayName.isNotEmpty == true
          ? '${auth.currentUser!.displayName} (@${auth.currentUser!.username})'
          : (auth.currentUser?.username ?? 'Desktop');
      final meta = DriveSyncMeta(
        version: '1.2.0',
        updatedAt: now.toIso8601String(),
        updatedBy: byUser,
        entryCount: state.entries.length,
        khataCount: state.khatas.length,
        machineCount: state.machines.length,
        sourcePlatform: Platform.operatingSystem,
      );

      _setStep(++step, totalSteps, 'Uploading LiveSync backup...');
      await Future.wait([
        driveSvc.upsertBytes(
          folderId: folders.liveSyncId,
          fileName: GoogleDriveConfig.latestBackupFile,
          bytes: utf8.encode(encBackup),
        ),
        driveSvc.upsertBytes(
          folderId: folders.liveSyncId,
          fileName: GoogleDriveConfig.usersFile,
          bytes: utf8.encode(encUsers),
        ),
        driveSvc.upsertBytes(
          folderId: folders.liveSyncId,
          fileName: GoogleDriveConfig.metaFile,
          bytes: utf8.encode(jsonEncode(meta.toJson())),
          mimeType: 'application/json',
        ),
      ]).timeout(const Duration(seconds: 90));

      if (includeArchives) {
        _setStep(++step, totalSteps, 'Preparing archive folders...');
        final year = DateFormat('yyyy').format(now);
        final month = DateFormat('MM').format(now);
        final day = DateFormat('yyyy-MM-dd').format(now);
        final week = ((int.parse(DateFormat('D').format(now)) - 1) ~/ 7 + 1).toString().padLeft(2, '0');
        final encBytes = utf8.encode(encBackup);

        final folderIds = await Future.wait([
          driveSvc.ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.dailyFolder, year, month]),
          driveSvc.ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.weeklyFolder, year]),
          driveSvc.ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.monthlyFolder, year]),
          driveSvc.ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.yearlyFolder]),
        ]).timeout(const Duration(seconds: 90));

        await Future.wait([
          driveSvc.upsertBytes(folderId: folderIds[0], fileName: 'pp_daily_$day.enc', bytes: encBytes).then((_) {
            _setStep(++step, totalSteps, 'Uploaded Daily archive...');
          }),
          driveSvc.upsertBytes(folderId: folderIds[1], fileName: 'pp_week_${year}_W$week.enc', bytes: encBytes).then((_) {
            _setStep(++step, totalSteps, 'Uploaded Weekly archive...');
          }),
          driveSvc.upsertBytes(folderId: folderIds[2], fileName: 'pp_month_${year}_$month.enc', bytes: encBytes).then((_) {
            _setStep(++step, totalSteps, 'Uploaded Monthly archive...');
          }),
          driveSvc.upsertBytes(folderId: folderIds[3], fileName: 'pp_year_$year.enc', bytes: encBytes).then((_) {
            _setStep(++step, totalSteps, 'Uploaded Yearly archive...');
          }),
        ]).timeout(const Duration(seconds: 90));
      }

      _setStep(totalSteps, totalSteps, 'Backup complete!');
      _remoteMeta = meta;
      _lastSyncAt = now;
      _lastBackupBy = byUser;
      _cooldownUntil = now.add(backupCooldown);
      await authService.setLastBackupInfo(now, byUser);
    } catch (e) {
      _lastError = _formatError(e);
      if (e is TimeoutException) {
        throw StateError(_lastError!);
      }
      rethrow;
    } finally {
      _resetProgress();
    }
  }

  /// Restores the latest encrypted Desktop backup & user registry from `LiveSync/`.
  Future<bool> pullLatestFromDrive({
    required ProductionState state,
    required AuthProvider auth,
    bool onlyIfNewer = false,
  }) async {
    if (_syncing) return false;
    _syncing = true;
    _lastError = null;
    const totalSteps = 7;
    var step = 0;
    _setStep(++step, totalSteps, 'Connecting Google Drive...');
    try {
      final client = await authService.getClient();
      if (client == null) return false;
      final driveSvc = GoogleDriveService(client);
      _setStep(++step, totalSteps, 'Checking Drive folders...');
      final folders = await driveSvc.ensureCoreFolders().timeout(const Duration(seconds: 75));
      final passphrase = await authService.getSyncPassphrase();

      _setStep(++step, totalSteps, 'Reading backup metadata...');
      final metaText = await driveSvc
          .downloadText(
            folderId: folders.liveSyncId,
            fileName: GoogleDriveConfig.metaFile,
          )
          .timeout(const Duration(seconds: 60));
      final persistedMetaAt = await authService.getLastRestoredMetaUpdatedAt();
      if (metaText != null && metaText.trim().isNotEmpty) {
        final nextMeta = DriveSyncMeta.fromJson(jsonDecode(metaText) as Map<String, dynamic>);
        final knownAt = _remoteMeta?.updatedAt ?? persistedMetaAt;
        if (onlyIfNewer && knownAt != null && nextMeta.updatedAt == knownAt) {
          return false;
        }
        _remoteMeta = nextMeta;
      }

      _setStep(++step, totalSteps, 'Syncing user accounts...');
      final encUsers = await driveSvc
          .downloadText(
            folderId: folders.liveSyncId,
            fileName: GoogleDriveConfig.usersFile,
          )
          .timeout(const Duration(seconds: 60));
      if (encUsers != null && encUsers.trim().isNotEmpty) {
        final usersJson = await compute(
          _decryptPayloadIsolate,
          (enc: encUsers, passphrase: passphrase),
        );
        final decoded = jsonDecode(usersJson);
        if (decoded is List) {
          final users = decoded
              .whereType<Map>()
              .map((m) => AuthUser.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          await auth.replaceUsersFromSync(users);
        }
      }

      _setStep(++step, totalSteps, 'Downloading encrypted backup...');
      final encBackup = await driveSvc
          .downloadText(
            folderId: folders.liveSyncId,
            fileName: GoogleDriveConfig.latestBackupFile,
          )
          .timeout(const Duration(seconds: 90));
      if (encBackup == null || encBackup.trim().isEmpty) return false;
      _setStep(++step, totalSteps, 'Decrypting & restoring database...');
      final backupJson = await compute(
        _decryptPayloadIsolate,
        (enc: encBackup, passphrase: passphrase),
      );
      await state.restoreBackupJson(backupJson, merge: false, allowWhenReadOnly: true);
      if (_remoteMeta != null && _remoteMeta!.updatedAt.isNotEmpty) {
        await authService.setLastRestoredMetaUpdatedAt(_remoteMeta!.updatedAt);
      }
      if (_skipAutoRestore) {
        _skipAutoRestore = false;
        await authService.setSkipAutoRestore(false);
      }
      _setStep(totalSteps, totalSteps, 'Restore complete!');
      _lastSyncAt = DateTime.now();
      if (_remoteMeta != null) {
        _lastBackupBy = _remoteMeta!.updatedBy;
        await authService.setLastBackupInfo(
          DateTime.tryParse(_remoteMeta!.updatedAt) ?? _lastSyncAt!,
          _remoteMeta!.updatedBy,
        );
        _newBackupNotice = _remoteMeta;
      }
      return true;
    } catch (e) {
      _lastError = _formatError(e);
      debugPrint('DriveSyncManager pullLatestFromDrive error: $e');
      return false;
    } finally {
      _resetProgress();
    }
  }

  /// Uploads ONLY the encrypted user registry (`LiveSync/pp_users.enc`) without touching
  /// production backup data. Used after self-service profile/password updates on Mobile.
  /// Returns `true` when uploaded, `false` if Drive client is unavailable.
  Future<bool> uploadUsersOnly(AuthProvider auth) async {
    try {
      final client = await authService.getClient();
      if (client == null) {
        _lastError = 'Google Drive session unavailable.';
        notifyListeners();
        return false;
      }
      final driveSvc = GoogleDriveService(client);
      final folders = await driveSvc.ensureCoreFolders();
      final passphrase = await authService.getSyncPassphrase();
      final usersJson = jsonEncode(auth.users.map((u) => u.toJson()).toList());
      final encUsers = CryptoBackupService.encrypt(usersJson, passphrase: passphrase);
      await driveSvc.upsertBytes(
        folderId: folders.liveSyncId,
        fileName: GoogleDriveConfig.usersFile,
        bytes: utf8.encode(encUsers),
      );
      _isOffline = false;
      _hasPendingUserBackup = false;
      await authService.setPendingUserBackup(false);
      _lastError = null;
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = _formatError(e);
      notifyListeners();
      rethrow;
    }
  }

  /// Desktop helper: pulls and merges remote self-service profile/password changes
  /// from `LiveSync/pp_users.enc` and refreshes `ActivityLogs/` without touching
  /// local production entries.
  Future<bool> syncUsersAndChangesFromDrive(AuthProvider auth) async {
    try {
      final client = await authService.getClient();
      if (client == null) return false;
      final driveSvc = GoogleDriveService(client);
      final folders = await driveSvc.ensureCoreFolders();
      final passphrase = await authService.getSyncPassphrase();
      final encUsers = await driveSvc.downloadText(
        folderId: folders.liveSyncId,
        fileName: GoogleDriveConfig.usersFile,
      );
      if (encUsers != null && encUsers.trim().isNotEmpty) {
        final usersJson = CryptoBackupService.decrypt(encUsers, passphrase: passphrase);
        final decoded = jsonDecode(usersJson);
        if (decoded is List) {
          final remoteUsers = decoded
              .whereType<Map>()
              .map((m) => AuthUser.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          await auth.mergeRemoteUsersForDesktop(remoteUsers);
        }
      }
      await refreshActivityLogs(bindDevicesTo: auth);
      _lastError = null;
      return true;
    } catch (e) {
      _lastError = _formatError(e);
      debugPrint('DriveSyncManager syncUsersAndChangesFromDrive error: $e');
      notifyListeners();
      return false;
    }
  }

  /// Mobile writes lightweight login/active-time metadata JSON to `ActivityLogs/`.
  Future<void> writeActivityLog(UserActivityLog log) async {
    try {
      final client = await authService.getClient();
      if (client == null) return;
      final driveSvc = GoogleDriveService(client);
      final folders = await driveSvc.ensureCoreFolders();
      final day = DateFormat('yyyy-MM-dd').format(log.lastActiveAt);
      final isOverwriteEvent = log.eventType == ActivityEventTypes.heartbeatActive;
      final fileName = isOverwriteEvent
          ? 'log_${day}_${log.username}_${log.deviceId}.json'
          : 'log_${day}_${log.username}_${log.deviceId}_${log.eventType}_${log.id}.json';
      await driveSvc.upsertBytes(
        folderId: folders.logsId,
        fileName: fileName,
        bytes: utf8.encode(jsonEncode(log.toJson())),
        mimeType: 'application/json',
      );
    } catch (e) {
      debugPrint('DriveSyncManager writeActivityLog error: $e');
    }
  }

  /// Desktop reads `ActivityLogs/` and optionally binds first seen `deviceId` to locked users.
  Future<List<UserActivityLog>> refreshActivityLogs({AuthProvider? bindDevicesTo}) async {
    try {
      final client = await authService.getClient();
      if (client == null) return const [];
      final driveSvc = GoogleDriveService(client);
      final folders = await driveSvc.ensureCoreFolders();
      final files = await driveSvc.listFiles(folders.logsId);
      final logs = <UserActivityLog>[];
      for (final f in files.take(50)) {
        if (f.id == null) continue;
        try {
          final text = await driveSvc.downloadTextById(f.id!);
          final map = jsonDecode(text);
          if (map is Map) {
            final log = UserActivityLog.fromJson(Map<String, dynamic>.from(map));
            logs.add(log);
            if (bindDevicesTo != null &&
                log.eventType == ActivityEventTypes.loginSuccess &&
                log.deviceId.isNotEmpty) {
              await bindDevicesTo.recordSyncedDevice(log.username, log.deviceId, log.deviceName, log.lastActiveAt);
            }
          }
        } catch (e) {
          debugPrint('Skipped invalid activity log ${f.name}: $e');
        }
      }
      logs.sort((a, b) => b.lastActiveAt.compareTo(a.lastActiveAt));
      _activityLogs = logs;
      notifyListeners();
      return logs;
    } catch (e) {
      _lastError = _formatError(e);
      debugPrint('DriveSyncManager refreshActivityLogs error: $e');
      return const [];
    }
  }
}

