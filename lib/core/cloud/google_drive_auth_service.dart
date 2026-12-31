import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../database/app_database.dart';
import 'google_drive_config.dart';

/// Injects fresh Google OAuth headers per request so a single client instance
/// can be safely shared across concurrent calls without closing in-flight requests.
class _DynamicBearerAuthClient extends http.BaseClient {
  final http.Client _inner;
  final Future<Map<String, String>> Function() _headerProvider;

  _DynamicBearerAuthClient(this._inner, this._headerProvider);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final headers = await _headerProvider();
    request.headers.addAll(headers);
    return _inner.send(request);
  }
}

/// 4-platform Google Drive OAuth manager:
/// - Desktop (Windows/macOS): loopback OAuth via `googleapis_auth` + `url_launcher`, persisted in `FlutterSecureStorage`.
/// - Mobile (Android/iOS): `google_sign_in` with `drive.file` scope.
class GoogleDriveAuthService {
  static const String defaultPassphrase = 'PRODUCTION_PULSE_SYNC_KEY_V1';
  static const String _keyDesktopCreds = 'pp_gdrive_desktop_creds_v1';
  static const String _keyConnectedEmail = 'pp_gdrive_connected_email_v1';
  static const String _keySyncPassphrase = 'pp_gdrive_sync_passphrase_v1';
  static const String _keyLastMetaUpdatedAt = 'pp_gdrive_last_meta_v1';
  static const String _keyAutoBackupEnabled = 'pp_gdrive_auto_sync_12h_v1';
  static const String _keyPendingUserBackup = 'pp_pending_user_backup_v1';
  static const String _keyPendingLogs = 'pp_pending_activity_logs_v1';
  static const String _keySkipAutoRestore = 'pp_skip_auto_restore_v1';
  static const String _keyLastBackupAt = 'pp_gdrive_last_backup_at_v1';
  static const String _keyLastBackupBy = 'pp_gdrive_last_backup_by_v1';

  final FlutterSecureStorage _storage;
  final GoogleSignIn _googleSignIn;
  http.Client? _activeClient;
  String? _connectedEmail;

  GoogleDriveAuthService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              mOptions: MacOsOptions(usesDataProtectionKeychain: false),
            ),
        _googleSignIn = GoogleSignIn(scopes: GoogleDriveConfig.scopes);

  /// Reads from SecureStorage, falling back to local DB auth store if macOS Keychain
  /// throws `-34018` (missing entitlement on ad-hoc signed builds).
  Future<String?> _readKey(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e) {
      debugPrint('SecureStorage read fallback ($key): $e');
      return AppDatabase.instance.getAuthValue(key);
    }
  }

  Future<void> _writeKey(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (e) {
      debugPrint('SecureStorage write fallback ($key): $e');
      await AppDatabase.instance.setAuthValue(key, value);
    }
  }

  Future<void> _deleteKey(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (e) {
      debugPrint('SecureStorage delete fallback ($key): $e');
    }
    try {
      await AppDatabase.instance.setAuthValue(key, '');
    } catch (_) {}
  }

  static bool get isMobilePlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  String? get connectedEmail => _connectedEmail;
  bool get isConnected => _activeClient != null;

  Future<String> getSyncPassphrase({String fallback = defaultPassphrase}) async {
    try {
      final stored = await _storage.read(key: _keySyncPassphrase);
      if (stored != null && stored.trim().isNotEmpty) return stored.trim();
    } catch (e) {
      debugPrint('SecureStorage passphrase read error: $e');
    }
    return fallback;
  }

  Future<bool> isUsingCustomPassphrase() async {
    try {
      final stored = await _storage.read(key: _keySyncPassphrase);
      return stored != null && stored.trim().isNotEmpty && stored.trim() != defaultPassphrase;
    } catch (_) {
      return false;
    }
  }

  Future<String?> getLastRestoredMetaUpdatedAt() async {
    try {
      final v = await _storage.read(key: _keyLastMetaUpdatedAt);
      return (v != null && v.trim().isNotEmpty) ? v.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> setLastRestoredMetaUpdatedAt(String updatedAt) async {
    try {
      await _storage.write(key: _keyLastMetaUpdatedAt, value: updatedAt.trim());
    } catch (e) {
      debugPrint('SecureStorage meta write error: $e');
    }
  }

  Future<void> setSyncPassphrase(String passphrase) async {
    await _writeKey(_keySyncPassphrase, passphrase.trim());
  }

  Future<bool> getAutoBackupEnabled() async {
    try {
      final v = await _storage.read(key: _keyAutoBackupEnabled);
      if (v == null || v.isEmpty) return true;
      return v == 'true';
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutoBackupEnabled(bool enabled) async {
    try {
      await _storage.write(key: _keyAutoBackupEnabled, value: enabled ? 'true' : 'false');
    } catch (e) {
      debugPrint('SecureStorage autoBackup write error: $e');
    }
  }

  Future<bool> getPendingUserBackup() async {
    try {
      final v = await _storage.read(key: _keyPendingUserBackup);
      return v == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> setPendingUserBackup(bool pending) async {
    try {
      await _storage.write(key: _keyPendingUserBackup, value: pending ? 'true' : 'false');
    } catch (e) {
      debugPrint('SecureStorage pendingBackup write error: $e');
    }
  }

  Future<List<Map<String, dynamic>>> getPendingActivityLogs() async {
    try {
      final raw = await _storage.read(key: _keyPendingLogs);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> setPendingActivityLogs(List<Map<String, dynamic>> logs) async {
    try {
      await _storage.write(key: _keyPendingLogs, value: jsonEncode(logs));
    } catch (e) {
      debugPrint('SecureStorage pendingLogs write error: $e');
    }
  }

  Future<bool> getSkipAutoRestore() async {
    try {
      final v = await _storage.read(key: _keySkipAutoRestore);
      return v == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> setSkipAutoRestore(bool skip) async {
    try {
      await _storage.write(key: _keySkipAutoRestore, value: skip ? 'true' : 'false');
    } catch (e) {
      debugPrint('SecureStorage skipAutoRestore write error: $e');
    }
  }

  Future<DateTime?> getLastBackupAt() async {
    try {
      final raw = await _storage.read(key: _keyLastBackupAt);
      return (raw != null && raw.trim().isNotEmpty) ? DateTime.tryParse(raw.trim()) : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> getLastBackupBy() async {
    try {
      final raw = await _storage.read(key: _keyLastBackupBy);
      return (raw != null && raw.trim().isNotEmpty) ? raw.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> setLastBackupInfo(DateTime at, String by) async {
    try {
      await _storage.write(key: _keyLastBackupAt, value: at.toIso8601String());
      await _storage.write(key: _keyLastBackupBy, value: by.trim());
    } catch (e) {
      debugPrint('SecureStorage lastBackup write error: $e');
    }
  }

  Future<bool> restoreSession() async {
    try {
      _connectedEmail = await _readKey(_keyConnectedEmail);
      if (isMobilePlatform) {
        final account = await _googleSignIn.signInSilently();
        if (account == null) return false;
        _connectedEmail = account.email;
        _activeClient ??= _DynamicBearerAuthClient(http.Client(), _mobileAuthHeaders);
        await _writeKey(_keyConnectedEmail, account.email);
        return true;
      }

      if (!GoogleDriveConfig.hasDesktopCredentials) return false;
      final raw = await _readKey(_keyDesktopCreds);
      if (raw == null || raw.isEmpty) return false;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final creds = AccessCredentials(
        AccessToken(
          (map['type'] ?? 'Bearer').toString(),
          (map['data'] ?? '').toString(),
          DateTime.parse(map['expiry'].toString()).toUtc(),
        ),
        map['refreshToken'] as String?,
        GoogleDriveConfig.scopes,
      );
      final clientId = ClientId(
        GoogleDriveConfig.desktopClientId,
        GoogleDriveConfig.desktopClientSecret,
      );
      final autoClient = autoRefreshingClient(clientId, creds, http.Client());
      _activeClient = autoClient;
      autoClient.credentialUpdates.listen((updated) => _persistDesktopCreds(updated));
      if (_connectedEmail == null || _connectedEmail == 'Connected Google Account') {
        await _fetchAndPersistDesktopEmail(autoClient);
      }
      return true;
    } catch (e) {
      debugPrint('GoogleDriveAuthService restoreSession error: $e');
      return false;
    }
  }

  Future<http.Client> signIn() async {
    if (isMobilePlatform) {
      final account = await _googleSignIn.signIn();
      if (account == null) {
        throw StateError('Google sign-in cancelled.');
      }
      _connectedEmail = account.email;
      await _writeKey(_keyConnectedEmail, account.email);
      _activeClient ??= _DynamicBearerAuthClient(http.Client(), _mobileAuthHeaders);
      return _activeClient!;
    }

    if (!GoogleDriveConfig.hasDesktopCredentials) {
      throw StateError(
        'Missing GOOGLE_DESKTOP_CLIENT_ID / GOOGLE_DESKTOP_CLIENT_SECRET (--dart-define).',
      );
    }
    final clientId = ClientId(
      GoogleDriveConfig.desktopClientId,
      GoogleDriveConfig.desktopClientSecret,
    );
    final authClient = await clientViaUserConsent(
      clientId,
      GoogleDriveConfig.scopes,
      (url) async {
        final uri = Uri.parse(url);
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      },
    );
    _activeClient = authClient;
    await _persistDesktopCreds(authClient.credentials);
    authClient.credentialUpdates.listen((updated) => _persistDesktopCreds(updated));
    await _fetchAndPersistDesktopEmail(authClient);
    _connectedEmail ??= 'Connected Google Account';
    await _writeKey(_keyConnectedEmail, _connectedEmail!);
    return authClient;
  }

  Future<Map<String, String>> _mobileAuthHeaders() async {
    final account = _googleSignIn.currentUser ?? await _googleSignIn.signInSilently();
    if (account == null) {
      throw StateError('Google session expired. Please reconnect Google Drive.');
    }
    _connectedEmail = account.email;
    return account.authHeaders;
  }

  Future<void> _fetchAndPersistDesktopEmail(http.Client client) async {
    try {
      final about = await drive.DriveApi(client).about.get($fields: 'user(emailAddress)');
      final email = about.user?.emailAddress?.trim();
      if (email != null && email.isNotEmpty) {
        _connectedEmail = email;
        await _writeKey(_keyConnectedEmail, email);
      }
    } catch (e) {
      debugPrint('GoogleDriveAuthService email fetch skipped: $e');
    }
  }

  Future<http.Client?> getClient() async {
    if (isMobilePlatform) {
      try {
        final account = _googleSignIn.currentUser ?? await _googleSignIn.signInSilently();
        if (account == null) return null;
        _connectedEmail = account.email;
        _activeClient ??= _DynamicBearerAuthClient(http.Client(), _mobileAuthHeaders);
        return _activeClient;
      } catch (e) {
        debugPrint('GoogleDriveAuthService mobile token refresh error: $e');
      }
      return null;
    }
    if (_activeClient != null) return _activeClient;
    final ok = await restoreSession();
    return ok ? _activeClient : null;
  }

  Future<void> signOut() async {
    try {
      if (isMobilePlatform) {
        await _googleSignIn.signOut();
      }
    } catch (e) {
      debugPrint('Google signOut error: $e');
    }
    _activeClient?.close();
    _activeClient = null;
    _connectedEmail = null;
    await _deleteKey(_keyDesktopCreds);
    await _deleteKey(_keyConnectedEmail);
  }

  Future<void> _persistDesktopCreds(AccessCredentials creds) async {
    final json = jsonEncode({
      'type': creds.accessToken.type,
      'data': creds.accessToken.data,
      'expiry': creds.accessToken.expiry.toIso8601String(),
      'refreshToken': creds.refreshToken,
    });
    await _writeKey(_keyDesktopCreds, json);
  }
}

