import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../core/database/app_database.dart';
import '../core/utils/password_hasher.dart';
import '../models/auth_user.dart';
import '../models/custom_role.dart';

/// Authentication, session persistence, and idle/sleep auto-logout provider.
class AuthProvider extends ChangeNotifier {
  static const String defaultUsername = 'OMMAVTAR36';
  static const String defaultPassword = 'OMMAVTAR36';
  static const String defaultOwnerUsername = 'OWNER';
  static const String defaultOwnerPassword = 'OWNER';

  static bool isLockedRoleId(String roleId) {
    final norm = UserRoles.normalize(roleId);
    return norm == UserRoles.ownerAdmin || norm == UserRoles.owner;
  }

  static bool isProtectedAccount(String username) {
    final u = username.trim().toUpperCase();
    return u == defaultUsername || u == defaultOwnerUsername || u == 'ADMIN';
  }

  static const String _keyUsers = 'auth_users_v1';
  static const String _keyRoles = 'auth_roles_v1';
  static const String _keySession = 'auth_session_v1';
  static const String _keyTimeoutMinutes = 'auth_session_timeout_minutes';

  final AppDatabase _db;
  List<AuthUser> _users = [];
  List<CustomRole> _roles = CustomRole.defaults();
  AuthUser? _currentUser;
  int _sessionTimeoutMinutes = 5;
  bool _isLoading = true;
  DateTime? _lastPausedAt;
  String? _lastLoginError;

  AuthProvider({AppDatabase? db}) : _db = db ?? AppDatabase.instance {
    initialize();
  }

  bool get isLoading => _isLoading;
  bool get isAuthenticated => _currentUser != null;
  AuthUser? get currentUser => _currentUser;
  List<AuthUser> get users => List.unmodifiable(_users);
  List<CustomRole> get roles => List.unmodifiable(_roles);
  int get sessionTimeoutMinutes => _sessionTimeoutMinutes;
  String? get lastLoginError => _lastLoginError;

  CustomRole? findRole(String roleId) {
    final norm = UserRoles.normalize(roleId);
    return _roles.where((r) => UserRoles.normalize(r.id) == norm || r.id == roleId).firstOrNull;
  }

  String roleLabel(String roleId) {
    final found = findRole(roleId);
    if (found != null && found.name.trim().isNotEmpty) return found.name;
    return UserRoles.label(roleId);
  }

  Future<void> _saveRoles() async {
    await _db.setAuthValue(_keyRoles, jsonEncode(_roles.map((r) => r.toJson()).toList()));
  }

  Future<void> addRole(CustomRole role) async {
    final cleanName = role.name.trim();
    if (cleanName.isEmpty) throw StateError('Role name cannot be empty.');
    if (_roles.any((r) => r.name.trim().toLowerCase() == cleanName.toLowerCase())) {
      throw StateError('Role "$cleanName" already exists.');
    }
    final id = role.id.trim().isEmpty
        ? 'CUSTOM_${cleanName.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]+'), '_')}_${DateTime.now().millisecondsSinceEpoch % 10000}'
        : role.id.trim().toUpperCase();
    _roles = [..._roles, role.copyWith(id: id, name: cleanName, isSystem: false)];
    await _saveRoles();
    notifyListeners();
  }

  Future<void> updateRole(CustomRole updated) async {
    if (isLockedRoleId(updated.id)) {
      throw StateError('Developer and Owner are locked default roles and cannot be changed.');
    }
    final cleanName = updated.name.trim();
    if (cleanName.isEmpty) throw StateError('Role name cannot be empty.');
    final idx = _roles.indexWhere((r) => r.id == updated.id);
    if (idx == -1) return;
    if (_roles.any((r) => r.id != updated.id && r.name.trim().toLowerCase() == cleanName.toLowerCase())) {
      throw StateError('Role "$cleanName" already exists.');
    }
    _roles[idx] = updated.copyWith(name: cleanName);
    await _saveRoles();
    notifyListeners();
  }

  Future<void> deleteRole(String roleId) async {
    final idx = _roles.indexWhere((r) => r.id == roleId);
    if (idx == -1) return;
    if (isLockedRoleId(_roles[idx].id) || _roles[idx].isSystem) {
      throw StateError('Built-in and locked default roles cannot be deleted.');
    }
    _roles = _roles.where((r) => r.id != roleId).toList();
    await _saveRoles();
    notifyListeners();
  }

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
      final rawRoles = await _db.getAuthValue(_keyRoles);
      if (rawRoles != null && rawRoles.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawRoles);
          if (decoded is List) {
            final loaded = decoded
                .whereType<Map>()
                .map((m) => CustomRole.fromJson(Map<String, dynamic>.from(m)))
                .toList();
            for (final def in CustomRole.defaults()) {
              if (!loaded.any((r) => r.id == def.id)) {
                loaded.add(def);
              }
            }
            _roles = loaded;
          }
        } catch (e) {
          debugPrint('AuthProvider roles decode error: $e');
        }
      }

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
            role: UserRoles.ownerAdmin,
            createdAt: DateTime.now(),
          ),
          AuthUser(
            id: 'user_owner_default',
            username: defaultOwnerUsername,
            password: PasswordHasher.hash(defaultOwnerPassword),
            displayName: 'Owner',
            role: UserRoles.owner,
            canViewUsers: true,
            createdAt: DateTime.now(),
          ),
          AuthUser(
            id: 'user_admin_default',
            username: 'admin',
            password: PasswordHasher.hash('admin123'),
            displayName: 'Developer',
            role: UserRoles.ownerAdmin,
            createdAt: DateTime.now(),
          ),
        ];
        await _saveUsers();
      } else {
        var migrated = false;
        _users = _users.map((u) {
          var next = u;
          if (!PasswordHasher.isHashed(next.password)) {
            migrated = true;
            next = next.copyWith(password: PasswordHasher.hash(next.password));
          }
          if (isProtectedAccount(next.username) && (next.email.isNotEmpty || next.phone.isNotEmpty)) {
            migrated = true;
            next = next.copyWith(email: '', phone: '');
          }
          return next;
        }).toList();
        if (!_users.any((u) => u.username.toUpperCase() == defaultOwnerUsername)) {
          _users.add(
            AuthUser(
              id: 'user_owner_default',
              username: defaultOwnerUsername,
              password: PasswordHasher.hash(defaultOwnerPassword),
              displayName: 'Owner',
              role: UserRoles.owner,
              canViewProduction: true,
              canViewMachines: true,
              canViewOperators: true,
              canViewAmounts: true,
              canViewReports: true,
              canViewUsers: true,
              createdAt: DateTime.now(),
            ),
          );
          migrated = true;
        }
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
    String? deviceId,
    String? deviceName,
  }) async {
    _lastLoginError = null;
    final cleanUser = username.trim().toUpperCase();
    final cleanPass = password.trim();

    final idx = _users.indexWhere((u) => u.username.trim().toUpperCase() == cleanUser);
    if (idx == -1) {
      _lastLoginError = 'User not found.';
      return false;
    }
    final candidate = _users[idx];
    if (!candidate.isActive) {
      _lastLoginError = 'Account disabled by Admin.';
      return false;
    }
    if (!PasswordHasher.verify(cleanPass, candidate.password)) {
      _lastLoginError = 'Incorrect password.';
      return false;
    }
    if (deviceId != null && deviceId.trim().isNotEmpty) {
      final cleanDev = deviceId.trim();
      final bound = candidate.boundDeviceId?.trim();
      if (bound != null && bound.isNotEmpty && bound != cleanDev) {
        _lastLoginError = 'This account is locked to another device.';
        return false;
      }
    }

    final now = DateTime.now();
    final user = candidate.copyWith(
      lastLogin: now,
      lastActiveAt: now,
      boundDeviceId: (deviceId != null && deviceId.trim().isNotEmpty && (candidate.boundDeviceId == null || candidate.boundDeviceId!.isEmpty))
          ? deviceId.trim()
          : candidate.boundDeviceId,
      deviceName: (deviceName != null && deviceName.trim().isNotEmpty)
          ? deviceName.trim()
          : candidate.deviceName,
    );
    _users[idx] = user;
    await _saveUsers();

    _currentUser = user;
    if (rememberMe) {
      await _db.setAuthValue(_keySession, jsonEncode(user.toJson()));
    }
    notifyListeners();
    return true;
  }

  /// Adds a new user (case-insensitive duplicate username guard).
  Future<void> addUser({
    required String username,
    required String password,
    required String displayName,
    required String role,
    String email = '',
    String phone = '',
    List<String> allowedKhatas = const [],
    bool isActive = true,
    bool canViewUsers = false,
  }) async {
    final cleanUser = username.trim().toUpperCase();
    if (cleanUser.isEmpty) throw StateError('Username cannot be empty.');
    if (password.trim().length < 4) throw StateError('Password must be at least 4 characters.');
    if (_users.any((u) => u.username.trim().toUpperCase() == cleanUser)) {
      throw StateError('Username "$cleanUser" already exists.');
    }
    final roleDef = findRole(role);
    final user = AuthUser(
      id: 'user_${DateTime.now().microsecondsSinceEpoch}',
      username: cleanUser,
      password: PasswordHasher.hash(password.trim()),
      displayName: displayName.trim().isEmpty ? cleanUser : displayName.trim(),
      email: email.trim(),
      phone: phone.trim(),
      role: UserRoles.normalize(role),
      allowedKhatas: allowedKhatas,
      isActive: isActive,
      canViewUsers: canViewUsers || (roleDef?.canViewUsers ?? false),
      canViewProduction: roleDef?.canViewProduction ?? true,
      canViewMachines: roleDef?.canViewMachines ?? true,
      canViewOperators: roleDef?.canViewOperators ?? true,
      canViewAmounts: roleDef?.canViewAmounts ?? true,
      canViewReports: roleDef?.canViewReports ?? true,
      createdAt: DateTime.now(),
    );
    _users = [..._users, user];
    await _saveUsers();
    notifyListeners();
  }

  Future<void> updateUser(AuthUser updated, {String? newPlainPassword}) async {
    final idx = _users.indexWhere((u) => u.id == updated.id);
    if (idx == -1) return;
    final cleanUser = updated.username.trim().toUpperCase();
    if (_users.any((u) => u.id != updated.id && u.username.trim().toUpperCase() == cleanUser)) {
      throw StateError('Username "$cleanUser" already exists.');
    }
    final next = updated.copyWith(
      username: cleanUser,
      role: UserRoles.normalize(updated.role),
      updatedAt: DateTime.now(),
      password: (newPlainPassword != null && newPlainPassword.trim().length >= 4)
          ? PasswordHasher.hash(newPlainPassword.trim())
          : _users[idx].password,
    );
    _users[idx] = next;
    if (_currentUser?.id == next.id) {
      if (!next.isActive) {
        await logout();
        return;
      }
      _currentUser = next;
      await _db.setAuthValue(_keySession, jsonEncode(next.toJson()));
    }
    await _saveUsers();
    notifyListeners();
  }

  /// Updates the signed-in user's profile fields (safe self-service profile edit).
  Future<void> updateOwnProfile({
    required String displayName,
    String? email,
    String? phone,
  }) async {
    final curr = _currentUser;
    if (curr == null) throw StateError('Not signed in.');
    final cleanName = displayName.trim();
    if (cleanName.isEmpty) throw StateError('Display name cannot be empty.');
    final nextEmail = (email ?? curr.email).trim();
    final nextPhone = (phone ?? curr.phone).trim();
    if (email != null && nextEmail.isNotEmpty && (!nextEmail.contains('@') || !nextEmail.contains('.'))) {
      throw StateError('Please enter a valid Email ID.');
    }
    if (phone != null && nextPhone.isNotEmpty && nextPhone.replaceAll(RegExp(r'\D'), '').length < 10) {
      throw StateError('Please enter a valid Phone Number (min 10 digits).');
    }
    final parts = <String>[];
    if (curr.displayName != cleanName) parts.add('Display Name: "${curr.displayName}" → "$cleanName"');
    if (curr.email != nextEmail) parts.add('Email updated');
    if (curr.phone != nextPhone) parts.add('Phone updated');
    final summary = parts.isEmpty ? 'Profile saved' : parts.join(' • ');
    await updateUser(curr.copyWith(
      displayName: cleanName,
      email: nextEmail,
      phone: nextPhone,
      lastUpdateSummary: summary,
    ));
  }

  /// Changes the signed-in user's password only after verifying old password & re-enter match.
  Future<void> changeOwnPassword({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final curr = _currentUser;
    if (curr == null) throw StateError('Not signed in.');
    final oldClean = oldPassword.trim();
    final newClean = newPassword.trim();
    final confirmClean = confirmPassword.trim();
    if (!PasswordHasher.verify(oldClean, curr.password)) {
      throw StateError('Old password is incorrect.');
    }
    if (newClean.length < 4) {
      throw StateError('New password must be at least 4 characters.');
    }
    if (newClean != confirmClean) {
      throw StateError('New password and confirm password do not match.');
    }
    await updateUser(
      curr.copyWith(lastUpdateSummary: 'Password changed'),
      newPlainPassword: newClean,
    );
  }

  Future<void> toggleUserActive(String userId) async {
    final idx = _users.indexWhere((u) => u.id == userId);
    if (idx == -1) return;
    if (isProtectedAccount(_users[idx].username)) {
      throw StateError('Default Developer and Owner accounts cannot be disabled.');
    }
    await updateUser(_users[idx].copyWith(isActive: !_users[idx].isActive));
  }

  Future<void> resetUserDeviceLock(String userId) async {
    final idx = _users.indexWhere((u) => u.id == userId);
    if (idx == -1) return;
    await updateUser(_users[idx].copyWith(clearBoundDevice: true));
  }

  Future<void> deleteUser(String userId) async {
    final idx = _users.indexWhere((u) => u.id == userId);
    if (idx == -1) return;
    if (isProtectedAccount(_users[idx].username)) {
      throw StateError('Default Developer and Owner accounts cannot be deleted.');
    }
    _users = _users.where((u) => u.id != userId).toList();
    if (_currentUser?.id == userId) {
      await logout();
    }
    await _saveUsers();
    notifyListeners();
  }

  /// Merges remote self-service profile/password updates from Drive into Desktop's
  /// registry without letting Mobile override admin-controlled roles or active flags.
  Future<void> mergeRemoteUsersForDesktop(List<AuthUser> remoteUsers) async {
    if (remoteUsers.isEmpty) return;
    var changed = false;
    final updated = List<AuthUser>.from(_users);
    for (final r in remoteUsers) {
      final clean = r.username.trim().toUpperCase();
      final idx = updated.indexWhere((u) => u.username.trim().toUpperCase() == clean);
      if (idx == -1) continue;
      final local = updated[idx];
      final remoteNewer = r.updatedAt != null &&
          (local.updatedAt == null || r.updatedAt!.isAfter(local.updatedAt!));
      final nextActive = (local.lastActiveAt == null ||
              (r.lastActiveAt != null && r.lastActiveAt!.isAfter(local.lastActiveAt!)))
          ? (r.lastActiveAt ?? local.lastActiveAt)
          : local.lastActiveAt;
      final nextBound = (local.boundDeviceId == null || local.boundDeviceId!.isEmpty)
          ? r.boundDeviceId
          : local.boundDeviceId;
      final nextDevName = (local.deviceName == null || local.deviceName!.isEmpty)
          ? r.deviceName
          : local.deviceName;
      if (remoteNewer ||
          nextActive != local.lastActiveAt ||
          nextBound != local.boundDeviceId ||
          nextDevName != local.deviceName) {
        updated[idx] = local.copyWith(
          displayName: remoteNewer ? r.displayName : local.displayName,
          email: remoteNewer && r.email.isNotEmpty ? r.email : local.email,
          phone: remoteNewer && r.phone.isNotEmpty ? r.phone : local.phone,
          password: remoteNewer && PasswordHasher.isHashed(r.password) ? r.password : local.password,
          updatedAt: remoteNewer ? r.updatedAt : local.updatedAt,
          lastUpdateSummary: remoteNewer ? (r.lastUpdateSummary ?? local.lastUpdateSummary) : local.lastUpdateSummary,
          lastActiveAt: nextActive,
          boundDeviceId: nextBound,
          deviceName: nextDevName,
        );
        changed = true;
      }
    }
    if (!changed) return;
    _users = updated;
    if (_currentUser != null) {
      final match = _users.where((u) => u.id == _currentUser!.id).firstOrNull;
      if (match != null) {
        _currentUser = match;
        await _db.setAuthValue(_keySession, jsonEncode(match.toJson()));
      }
    }
    await _saveUsers();
    notifyListeners();
  }

  /// Syncs remote user registry on Mobile and kicks out active session if disabled.
  Future<void> replaceUsersFromSync(List<AuthUser> synced) async {
    if (synced.isEmpty) return;
    _users = synced.map((u) => PasswordHasher.isHashed(u.password) ? u : u.copyWith(password: PasswordHasher.hash(u.password))).toList();
    await _saveUsers();
    if (_currentUser != null) {
      final match = _users.where((u) => u.id == _currentUser!.id || u.username.toUpperCase() == _currentUser!.username.toUpperCase()).firstOrNull;
      if (match == null || !match.isActive) {
        await logout();
        return;
      }
      _currentUser = match;
      await _db.setAuthValue(_keySession, jsonEncode(match.toJson()));
    }
    notifyListeners();
  }

  /// Records synced Mobile device binding & last active time onto Desktop user registry.
  Future<void> recordSyncedDevice(
    String username,
    String deviceId,
    String deviceName,
    DateTime activeAt,
  ) async {
    final clean = username.trim().toUpperCase();
    final idx = _users.indexWhere((u) => u.username.trim().toUpperCase() == clean);
    if (idx == -1) return;
    final u = _users[idx];
    final nextActive = (u.lastActiveAt == null || activeAt.isAfter(u.lastActiveAt!)) ? activeAt : u.lastActiveAt;
    final nextBound = (u.boundDeviceId == null || u.boundDeviceId!.isEmpty) ? deviceId : u.boundDeviceId;
    final nextDevName = deviceName.trim().isNotEmpty ? deviceName.trim() : u.deviceName;
    if (nextActive == u.lastActiveAt && nextBound == u.boundDeviceId && nextDevName == u.deviceName) return;
    _users[idx] = u.copyWith(
      boundDeviceId: nextBound,
      deviceName: nextDevName,
      lastActiveAt: nextActive,
    );
    await _saveUsers();
    notifyListeners();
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

