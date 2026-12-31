import 'dart:async';
import 'dart:convert';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import 'google_drive_config.dart';

/// Non-destructive Google Drive v3 client wrapper.
/// Intentionally exposes NO delete methods so remote archives & backups can never be wiped.
class GoogleDriveService {
  static const Duration _apiTimeout = Duration(seconds: 60);
  static final Map<String, String> _folderCache = {};

  static void clearFolderCache() => _folderCache.clear();

  final drive.DriveApi _api;

  GoogleDriveService(http.Client client) : _api = drive.DriveApi(client);

  /// Finds or creates a nested folder path (e.g. `['ProductionPulse_Backups', 'Daily', '2026', '12']`).
  Future<String> ensureFolderPath(List<String> segments) async {
    String? parentId;
    for (final name in segments) {
      parentId = await _findOrCreateFolder(name, parentId: parentId);
    }
    return parentId!;
  }

  String _escapeQueryValue(String raw) =>
      raw.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  Future<String> _findOrCreateFolder(String name, {String? parentId}) async {
    final cacheKey = '${parentId ?? "ROOT"}/$name';
    final cached = _folderCache[cacheKey];
    if (cached != null) return cached;
    final escaped = _escapeQueryValue(name);
    final parentClause = parentId == null ? "'root' in parents" : "'$parentId' in parents";
    final q = "name = '$escaped' and mimeType = 'application/vnd.google-apps.folder' and $parentClause and trashed = false";
    final found = await _api.files.list(q: q, spaces: 'drive', $fields: 'files(id, name)').timeout(_apiTimeout);
    if (found.files != null && found.files!.isNotEmpty && found.files!.first.id != null) {
      final id = found.files!.first.id!;
      _folderCache[cacheKey] = id;
      return id;
    }
    final meta = drive.File()
      ..name = name
      ..mimeType = 'application/vnd.google-apps.folder'
      ..parents = parentId == null ? null : [parentId];
    final created = await _api.files.create(meta, $fields: 'id').timeout(_apiTimeout);
    final id = created.id!;
    _folderCache[cacheKey] = id;
    return id;
  }

  /// Creates or updates a file inside [folderId] by exact [fileName].
  Future<String> upsertBytes({
    required String folderId,
    required String fileName,
    required List<int> bytes,
    String mimeType = 'application/octet-stream',
  }) async {
    final existingId = await findFileId(folderId: folderId, fileName: fileName);
    final media = drive.Media(Stream.value(bytes), bytes.length, contentType: mimeType);
    if (existingId != null) {
      final updated = await _api.files.update(drive.File()..name = fileName, existingId, uploadMedia: media, $fields: 'id').timeout(_apiTimeout);
      return updated.id ?? existingId;
    }
    final meta = drive.File()
      ..name = fileName
      ..parents = [folderId];
    final created = await _api.files.create(meta, uploadMedia: media, $fields: 'id').timeout(_apiTimeout);
    return created.id!;
  }

  Future<String?> findFileId({
    required String folderId,
    required String fileName,
  }) async {
    final escaped = _escapeQueryValue(fileName);
    final q = "name = '$escaped' and '$folderId' in parents and trashed = false";
    final found = await _api.files.list(q: q, spaces: 'drive', $fields: 'files(id, name)').timeout(_apiTimeout);
    if (found.files == null || found.files!.isEmpty) return null;
    return found.files!.first.id;
  }

  Future<String?> downloadText({
    required String folderId,
    required String fileName,
  }) async {
    final fileId = await findFileId(folderId: folderId, fileName: fileName);
    if (fileId == null) return null;
    return downloadTextById(fileId);
  }

  Future<String> downloadTextById(String fileId) async {
    final media = await (_api.files.get(
      fileId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    )).timeout(_apiTimeout) as drive.Media;
    final bytes = <int>[];
    await for (final chunk in media.stream.timeout(_apiTimeout)) {
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes);
  }

  Future<List<drive.File>> listFiles(String folderId) async {
    final q = "'$folderId' in parents and trashed = false and mimeType != 'application/vnd.google-apps.folder'";
    final res = await _api.files.list(
      q: q,
      spaces: 'drive',
      orderBy: 'modifiedTime desc',
      pageSize: 100,
      $fields: 'files(id, name, modifiedTime, size)',
    ).timeout(_apiTimeout);
    return res.files ?? const [];
  }

  /// Ensures root `ProductionPulse_Backups/` + `LiveSync/` + `ActivityLogs/` exist
  /// using cached parent lookup to avoid redundant Drive API roundtrips.
  Future<({String rootId, String liveSyncId, String logsId})> ensureCoreFolders() async {
    final rootId = await _findOrCreateFolder(GoogleDriveConfig.rootFolderName);
    final liveSyncId = await _findOrCreateFolder(GoogleDriveConfig.liveSyncFolder, parentId: rootId);
    final logsId = await _findOrCreateFolder(GoogleDriveConfig.activityLogsFolder, parentId: rootId);
    return (rootId: rootId, liveSyncId: liveSyncId, logsId: logsId);
  }
}

