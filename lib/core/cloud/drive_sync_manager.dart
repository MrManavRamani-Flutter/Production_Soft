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

/// Metadata stored in `LiveSync/pp_meta.json`.
class DriveSyncMeta {
  final String version;
  final String updatedAt;
  final int entryCount;
  final int khataCount;
  final int machineCount;
  final String sourcePlatform;

  const DriveSyncMeta({
    required this.version,
    required this.updatedAt,
    required this.entryCount,
    required this.khataCount,
    required this.machineCount,
    required this.sourcePlatform,
  });

  Map<String, dynamic> toJson() => {
        'version': version,
        'updatedAt': updatedAt,
        'entryCount': entryCount,
        'khataCount': khataCount,
        'machineCount': machineCount,
        'sourcePlatform': sourcePlatform,
      };

  factory DriveSyncMeta.fromJson(Map<String, dynamic> json) => DriveSyncMeta(
        version: (json['version'] ?? '').toString(),
        updatedAt: (json['updatedAt'] ?? '').toString(),
        entryCount: (json['entryCount'] as num?)?.toInt() ?? 0,
        khataCount: (json['khataCount'] as num?)?.toInt() ?? 0,
        machineCount: (json['machineCount'] as num?)?.toInt() ?? 0,
        sourcePlatform: (json['sourcePlatform'] ?? '').toString(),
      );
}

/// Coordinates Desktop Master uploads (LiveSync + Daily/Weekly/Monthly/Yearly archives)
/// and Mobile Read-Only restores + ActivityLogs writes.
class DriveSyncManager extends ChangeNotifier {
  final GoogleDriveAuthService authService;
  bool _syncing = false;
  String? _lastError;
  DateTime? _lastSyncAt;
  DriveSyncMeta? _remoteMeta;
  List<UserActivityLog> _activityLogs = const [];

  DriveSyncManager({GoogleDriveAuthService? authService})
      : authService = authService ?? GoogleDriveAuthService();

  bool get isSyncing => _syncing;
  String? get lastError => _lastError;
  DateTime? get lastSyncAt => _lastSyncAt;
  DriveSyncMeta? get remoteMeta => _remoteMeta;
  List<UserActivityLog> get activityLogs => List.unmodifiable(_activityLogs);
  bool get isConnected => authService.isConnected;
  String? get connectedEmail => authService.connectedEmail;

  Future<bool> init() async {
    final ok = await authService.restoreSession();
    notifyListeners();
    return ok;
  }

  Future<void> connectGoogleDrive() async {
    _lastError = null;
    notifyListeners();
    try {
      await authService.signIn();
      notifyListeners();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> disconnectGoogleDrive() async {
    await authService.signOut();
    _remoteMeta = null;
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
    notifyListeners();
    try {
      final client = await authService.getClient();
      if (client == null) throw StateError('Google Drive is not connected.');
      final driveSvc = GoogleDriveService(client);
      final folders = await driveSvc.ensureCoreFolders();
      final passphrase = await authService.getSyncPassphrase();

      if (mergeRemoteFirst) {
        final remoteEnc = await driveSvc.downloadText(
          folderId: folders.liveSyncId,
          fileName: GoogleDriveConfig.latestBackupFile,
        );
        if (remoteEnc != null && remoteEnc.trim().isNotEmpty) {
          final remoteJson = CryptoBackupService.decrypt(remoteEnc, passphrase: passphrase);
          await state.restoreBackupJson(remoteJson, merge: true);
        }
      }

      // Preserve any newer self-service Mobile profile/password updates before overwriting pp_users.enc
      try {
        final remoteUsersEnc = await driveSvc.downloadText(
          folderId: folders.liveSyncId,
          fileName: GoogleDriveConfig.usersFile,
        );
        if (remoteUsersEnc != null && remoteUsersEnc.trim().isNotEmpty) {
          final remoteUsersJson = CryptoBackupService.decrypt(remoteUsersEnc, passphrase: passphrase);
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

      final backupJson = await state.backupService.exportBackupJson();
      final encBackup = CryptoBackupService.encrypt(backupJson, passphrase: passphrase);
      final usersJson = jsonEncode(auth.users.map((u) => u.toJson()).toList());
      final encUsers = CryptoBackupService.encrypt(usersJson, passphrase: passphrase);
      final now = DateTime.now();
      final meta = DriveSyncMeta(
        version: '1.2.0',
        updatedAt: now.toIso8601String(),
        entryCount: state.entries.length,
        khataCount: state.khatas.length,
        machineCount: state.machines.length,
        sourcePlatform: Platform.operatingSystem,
      );

      await driveSvc.upsertBytes(
        folderId: folders.liveSyncId,
        fileName: GoogleDriveConfig.latestBackupFile,
        bytes: utf8.encode(encBackup),
      );
      await driveSvc.upsertBytes(
        folderId: folders.liveSyncId,
        fileName: GoogleDriveConfig.usersFile,
        bytes: utf8.encode(encUsers),
      );
      await driveSvc.upsertBytes(
        folderId: folders.liveSyncId,
        fileName: GoogleDriveConfig.metaFile,
        bytes: utf8.encode(jsonEncode(meta.toJson())),
        mimeType: 'application/json',
      );

      if (includeArchives) {
        final year = DateFormat('yyyy').format(now);
        final month = DateFormat('MM').format(now);
        final day = DateFormat('yyyy-MM-dd').format(now);
        final week = ((int.parse(DateFormat('D').format(now)) - 1) ~/ 7 + 1).toString().padLeft(2, '0');
        final encBytes = utf8.encode(encBackup);

        final dailyId = await driveSvc.ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.dailyFolder, year, month]);
        await driveSvc.upsertBytes(folderId: dailyId, fileName: 'pp_daily_$day.enc', bytes: encBytes);

        final weeklyId = await driveSvc.ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.weeklyFolder, year]);
        await driveSvc.upsertBytes(folderId: weeklyId, fileName: 'pp_week_${year}_W$week.enc', bytes: encBytes);

        final monthlyId = await driveSvc.ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.monthlyFolder, year]);
        await driveSvc.upsertBytes(folderId: monthlyId, fileName: 'pp_month_${year}_$month.enc', bytes: encBytes);

        final yearlyId = await driveSvc.ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.yearlyFolder]);
        await driveSvc.upsertBytes(folderId: yearlyId, fileName: 'pp_year_$year.enc', bytes: encBytes);
      }

      _remoteMeta = meta;
      _lastSyncAt = now;
    } catch (e) {
      _lastError = e.toString();
      rethrow;
    } finally {
      _syncing = false;
      notifyListeners();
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
    notifyListeners();
    try {
      final client = await authService.getClient();
      if (client == null) return false;
      final driveSvc = GoogleDriveService(client);
      final folders = await driveSvc.ensureCoreFolders();
      final passphrase = await authService.getSyncPassphrase();

      final metaText = await driveSvc.downloadText(
        folderId: folders.liveSyncId,
        fileName: GoogleDriveConfig.metaFile,
      );
      final persistedMetaAt = await authService.getLastRestoredMetaUpdatedAt();
      if (metaText != null && metaText.trim().isNotEmpty) {
        final nextMeta = DriveSyncMeta.fromJson(jsonDecode(metaText) as Map<String, dynamic>);
        final knownAt = _remoteMeta?.updatedAt ?? persistedMetaAt;
        if (onlyIfNewer && knownAt != null && nextMeta.updatedAt == knownAt) {
          return false;
        }
        _remoteMeta = nextMeta;
      }

      final encUsers = await driveSvc.downloadText(
        folderId: folders.liveSyncId,
        fileName: GoogleDriveConfig.usersFile,
      );
      if (encUsers != null && encUsers.trim().isNotEmpty) {
        final usersJson = CryptoBackupService.decrypt(encUsers, passphrase: passphrase);
        final decoded = jsonDecode(usersJson);
        if (decoded is List) {
          final users = decoded
              .whereType<Map>()
              .map((m) => AuthUser.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          await auth.replaceUsersFromSync(users);
        }
      }

      final encBackup = await driveSvc.downloadText(
        folderId: folders.liveSyncId,
        fileName: GoogleDriveConfig.latestBackupFile,
      );
      if (encBackup == null || encBackup.trim().isEmpty) return false;
      final backupJson = CryptoBackupService.decrypt(encBackup, passphrase: passphrase);
      await state.restoreBackupJson(backupJson, merge: false, allowWhenReadOnly: true);
      if (_remoteMeta != null && _remoteMeta!.updatedAt.isNotEmpty) {
        await authService.setLastRestoredMetaUpdatedAt(_remoteMeta!.updatedAt);
      }
      _lastSyncAt = DateTime.now();
      return true;
    } catch (e) {
      _lastError = e.toString();
      debugPrint('DriveSyncManager pullLatestFromDrive error: $e');
      return false;
    } finally {
      _syncing = false;
      notifyListeners();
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
      _lastError = null;
      return true;
    } catch (e) {
      _lastError = e.toString();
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
      _lastError = e.toString();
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
      _lastError = e.toString();
      debugPrint('DriveSyncManager refreshActivityLogs error: $e');
      return const [];
    }
  }
}

