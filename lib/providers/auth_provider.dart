import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../core/database/app_database.dart';
import '../core/utils/password_hasher.dart';
import '../models/auth_user.dart';

/// Authentication, session persistence, and idle/sleep auto-logout provider.
class AuthProvider extends ChangeNotifier {
  static const String defaultUsername = 'OMMAVTAR36';
  static const String defaultPassword = 'OMMAVTAR36';

  static const String _keyUsers = 'auth_users_v1';
  static const String _keySession = 'auth_session_v1';
  static const String _keyTimeoutMinutes = 'auth_session_timeout_minutes';

  final AppDatabase _db;
  List<AuthUser> _users = [];
  AuthUser? _currentUser;
  int _sessionTimeoutMinutes = 5;
  bool _isLoading = true;
  DateTime? _lastPausedAt;

  AuthProvider({AppDatabase? db}) : _db = db ?? AppDatabase.instance {
    initialize();
  }

  bool get isLoading => _isLoading;
  bool get isAuthenticated => _currentUser != null;
  AuthUser? get currentUser => _currentUser;
  List<AuthUser> get users => List.unmodifiable(_users);
  int get sessionTimeoutMinutes => _sessionTimeoutMinutes;

  String get masterPassword {
    final master = _users.firstWhere(
      (u) => u.username.toUpperCase() == defaultUsername,
      orElse: () => AuthUser(
        id: 'user_ommavtar36',
        username: defaultUsername,
        password: PasswordHasher.hash(defaultPassword),
        displayName: 'OM MAVTAR',
        role: 'admin',
        createdAt: DateTime.now(),
      ),
    );
    return master.password;
  }

  Future<void> initialize() async {
    _isLoading = true;
    _users = [];
    _currentUser = null;
    notifyListeners();

    try {
      final rawUsers = await _db.getAuthValue(_keyUsers);
      if (rawUsers != null && rawUsers.isNotEmpty) {
        final decoded = jsonDecode(rawUsers);
        if (decoded is List) {
          _users = decoded
              .whereType<Map>()
              .map((m) => AuthUser.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }

      if (_users.isEmpty) {
        _users = [
          AuthUser(
            id: 'user_ommavtar36',
            username: defaultUsername,
            password: PasswordHasher.hash(defaultPassword),
            displayName: 'OM MAVTAR',
            role: 'admin',
            createdAt: DateTime.now(),
          ),
          AuthUser(
            id: 'user_admin_default',
            username: 'admin',
            password: PasswordHasher.hash('admin123'),
            displayName: 'Administrator',
            role: 'admin',
            createdAt: DateTime.now(),
          ),
        ];
        await _saveUsers();
      } else {
        var migrated = false;
        _users = _users.map((u) {
          if (!PasswordHasher.isHashed(u.password)) {
            migrated = true;
            return u.copyWith(password: PasswordHasher.hash(u.password));
          }
          return u;
        }).toList();
        if (!_users.any((u) => u.username.toUpperCase() == defaultUsername)) {
          _users.insert(
            0,
            AuthUser(
              id: 'user_ommavtar36',
              username: defaultUsername,
              password: PasswordHasher.hash(defaultPassword),
              displayName: 'OM MAVTAR',
              role: 'admin',
              createdAt: DateTime.now(),
            ),
          );
          migrated = true;
        }
        if (migrated) await _saveUsers();
      }

      final rawTimeout = await _db.getAuthValue(_keyTimeoutMinutes);
      if (rawTimeout != null) {
        _sessionTimeoutMinutes = int.tryParse(rawTimeout) ?? 5;
      }

      final rawSession = await _db.getAuthValue(_keySession);
      if (rawSession != null && rawSession.isNotEmpty) {
        final sessionUser =
            AuthUser.fromJson(Map<String, dynamic>.from(jsonDecode(rawSession)));
        final match = _users.where((u) => u.id == sessionUser.id).toList();
        if (match.isNotEmpty && match.first.isActive) {
          _currentUser = match.first;
        }
      }
    } catch (e) {
      debugPrint('AuthProvider initialize error: $e');
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> _saveUsers() async {
    await _db.setAuthValue(
      _keyUsers,
      jsonEncode(_users.map((u) => u.toJson()).toList()),
    );
  }

  bool verifyPassword(String enteredPassword) {
    final clean = enteredPassword.trim();
    if (clean.isEmpty) return false;
    if (_currentUser != null && PasswordHasher.verify(clean, _currentUser!.password)) {
      return true;
    }
    return PasswordHasher.verify(clean, masterPassword);
  }

  Future<bool> login(
    String username,
    String password, {
    bool rememberMe = true,
  }) async {
    final cleanUser = username.trim().toUpperCase();
    final cleanPass = password.trim();

    final matched = _users.where(
      (u) =>
          u.username.trim().toUpperCase() == cleanUser &&
          PasswordHasher.verify(cleanPass, u.password) &&
          u.isActive,
    );

    if (matched.isEmpty) return false;

    final user = matched.first.copyWith(lastLogin: DateTime.now());
    final idx = _users.indexWhere((u) => u.id == user.id);
    if (idx != -1) {
      _users[idx] = user;
      await _saveUsers();
    }

    _currentUser = user;
    if (rememberMe) {
      await _db.setAuthValue(_keySession, jsonEncode(user.toJson()));
    }
    notifyListeners();
    return true;
  }

  Future<void> logout() async {
    _currentUser = null;
    await _db.removeAuthValue(_keySession);
    notifyListeners();
  }

  Future<bool> changeMasterPassword(
    String currentPassword,
    String newPassword,
  ) async {
    final cleanCurr = currentPassword.trim();
    if (cleanCurr.isEmpty || !PasswordHasher.verify(cleanCurr, masterPassword)) return false;
    final cleanNew = newPassword.trim();
    if (cleanNew.length < 4) return false;

    final idx =
        _users.indexWhere((u) => u.username.toUpperCase() == defaultUsername);
    if (idx != -1) {
      _users[idx] = _users[idx].copyWith(password: PasswordHasher.hash(cleanNew));
      if (_currentUser?.id == _users[idx].id) {
        _currentUser = _users[idx];
        await _db.setAuthValue(_keySession, jsonEncode(_currentUser!.toJson()));
      }
      await _saveUsers();
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<void> setSessionTimeoutMinutes(int minutes) async {
    _sessionTimeoutMinutes = minutes;
    await _db.setAuthValue(_keyTimeoutMinutes, minutes.toString());
    notifyListeners();
  }

  void onAppPaused() {
    _lastPausedAt = DateTime.now();
  }

  Future<void> onAppResumed() async {
    final paused = _lastPausedAt;
    _lastPausedAt = null;
    if (paused == null) return;
    final elapsed = DateTime.now().difference(paused);
    if (elapsed >= _idleTimeout && _currentUser != null) {
      await logout();
    }
  }

  Duration get _idleTimeout {
    if (_sessionTimeoutMinutes < 0) return const Duration(days: 365);
    if (_sessionTimeoutMinutes == 0) return const Duration(seconds: 15);
    return Duration(minutes: _sessionTimeoutMinutes);
  }
}

