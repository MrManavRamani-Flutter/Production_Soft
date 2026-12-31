import 'dart:async';
import 'dart:convert';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import 'google_drive_config.dart';

/// Non-destructive Google Drive v3 client wrapper.
/// Intentionally exposes NO delete methods so remote archives & backups can never be wiped.
class GoogleDriveService {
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

  Future<String> _findOrCreateFolder(String name, {String? parentId}) async {
    final escaped = name.replaceAll("'", r"\'");
    final parentClause = parentId == null ? "'root' in parents" : "'$parentId' in parents";
    final q = "name = '$escaped' and mimeType = 'application/vnd.google-apps.folder' and $parentClause and trashed = false";
    final found = await _api.files.list(q: q, spaces: 'drive', $fields: 'files(id, name)');
    if (found.files != null && found.files!.isNotEmpty && found.files!.first.id != null) {
      return found.files!.first.id!;
    }
    final meta = drive.File()
      ..name = name
      ..mimeType = 'application/vnd.google-apps.folder'
      ..parents = parentId == null ? null : [parentId];
    final created = await _api.files.create(meta, $fields: 'id');
    return created.id!;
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
      final updated = await _api.files.update(drive.File()..name = fileName, existingId, uploadMedia: media, $fields: 'id');
      return updated.id ?? existingId;
    }
    final meta = drive.File()
      ..name = fileName
      ..parents = [folderId];
    final created = await _api.files.create(meta, uploadMedia: media, $fields: 'id');
    return created.id!;
  }

  Future<String?> findFileId({
    required String folderId,
    required String fileName,
  }) async {
    final escaped = fileName.replaceAll("'", r"\'");
    final q = "name = '$escaped' and '$folderId' in parents and trashed = false";
    final found = await _api.files.list(q: q, spaces: 'drive', $fields: 'files(id, name)');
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
    final media = await _api.files.get(
      fileId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    ) as drive.Media;
    final bytes = <int>[];
    await for (final chunk in media.stream) {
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
    );
    return res.files ?? const [];
  }

  /// Ensures root `ProductionPulse_Backups/` + `LiveSync/` + `ActivityLogs/` exist.
  Future<({String rootId, String liveSyncId, String logsId})> ensureCoreFolders() async {
    final rootId = await ensureFolderPath([GoogleDriveConfig.rootFolderName]);
    final liveSyncId = await ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.liveSyncFolder]);
    final logsId = await ensureFolderPath([GoogleDriveConfig.rootFolderName, GoogleDriveConfig.activityLogsFolder]);
    return (rootId: rootId, liveSyncId: liveSyncId, logsId: logsId);
  }
}

