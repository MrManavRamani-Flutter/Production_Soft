import 'dart:convert';
import 'package:http/http.dart' as http;

import '../constants/app_strings.dart';

class AppUpdateInfo {
  final String latestTag;
  final String releaseUrl;
  final String notes;

  const AppUpdateInfo({
    required this.latestTag,
    required this.releaseUrl,
    this.notes = '',
  });
}

/// Non-blocking GitHub Releases update checker (5s timeout, silent offline fallback).
abstract final class AppUpdateService {
  static const String latestReleaseApi =
      'https://api.github.com/repos/MrManavRamani-Flutter/Production_Soft/releases/latest';

  static Future<AppUpdateInfo?> checkForUpdate({http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final res = await c
          .get(Uri.parse(latestReleaseApi), headers: const {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      final map = jsonDecode(res.body);
      if (map is! Map) return null;
      final tag = (map['tag_name'] ?? '').toString().trim();
      final url = (map['html_url'] ?? '').toString().trim();
      if (tag.isEmpty || url.isEmpty) return null;
      if (!_isNewerVersion(tag, AppStrings.appVersion)) return null;
      return AppUpdateInfo(
        latestTag: tag,
        releaseUrl: url,
        notes: (map['name'] ?? '').toString().trim(),
      );
    } catch (_) {
      return null;
    } finally {
      if (client == null) c.close();
    }
  }

  static bool _isNewerVersion(String remoteTag, String localVersion) {
    List<int> parse(String raw) {
      final cleaned = raw.replaceFirst(RegExp(r'^[vV]'), '').split('-').first;
      return cleaned.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    }

    final r = parse(remoteTag);
    final l = parse(localVersion);
    if (r.isEmpty || r.every((x) => x == 0)) return false;
    final len = r.length > l.length ? r.length : l.length;
    for (int i = 0; i < len; i++) {
      final rv = i < r.length ? r[i] : 0;
      final lv = i < l.length ? l[i] : 0;
      if (rv > lv) return true;
      if (rv < lv) return false;
    }
    return false;
  }
}

