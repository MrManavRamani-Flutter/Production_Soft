import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'google_drive_config.dart';

class _BearerAuthClient extends http.BaseClient {
  final http.Client _inner;
  final Map<String, String> _headers;

  _BearerAuthClient(this._inner, this._headers);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_headers);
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

  final FlutterSecureStorage _storage;
  final GoogleSignIn _googleSignIn;
  http.Client? _activeClient;
  String? _connectedEmail;

  GoogleDriveAuthService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(),
        _googleSignIn = GoogleSignIn(scopes: GoogleDriveConfig.scopes);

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
    await _storage.write(key: _keySyncPassphrase, value: passphrase.trim());
  }

  Future<bool> restoreSession() async {
    try {
      _connectedEmail = await _storage.read(key: _keyConnectedEmail);
      if (isMobilePlatform) {
        final account = await _googleSignIn.signInSilently();
        if (account == null) return false;
        final headers = await account.authHeaders;
        _connectedEmail = account.email;
        _activeClient = _BearerAuthClient(http.Client(), headers);
        await _storage.write(key: _keyConnectedEmail, value: account.email);
        return true;
      }

      if (!GoogleDriveConfig.hasDesktopCredentials) return false;
      final raw = await _storage.read(key: _keyDesktopCreds);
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
      final headers = await account.authHeaders;
      _connectedEmail = account.email;
      await _storage.write(key: _keyConnectedEmail, value: account.email);
      _activeClient = _BearerAuthClient(http.Client(), headers);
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
    _connectedEmail ??= 'Connected Google Account';
    await _storage.write(key: _keyConnectedEmail, value: _connectedEmail);
    return authClient;
  }

  Future<http.Client?> getClient() async {
    if (isMobilePlatform) {
      try {
        final account = _googleSignIn.currentUser ?? await _googleSignIn.signInSilently();
        if (account != null) {
          final headers = await account.authHeaders;
          _connectedEmail = account.email;
          _activeClient?.close();
          _activeClient = _BearerAuthClient(http.Client(), headers);
          return _activeClient;
        }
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
    await _storage.delete(key: _keyDesktopCreds);
    await _storage.delete(key: _keyConnectedEmail);
  }

  Future<void> _persistDesktopCreds(AccessCredentials creds) async {
    final json = jsonEncode({
      'type': creds.accessToken.type,
      'data': creds.accessToken.data,
      'expiry': creds.accessToken.expiry.toIso8601String(),
      'refreshToken': creds.refreshToken,
    });
    await _storage.write(key: _keyDesktopCreds, value: json);
  }
}

