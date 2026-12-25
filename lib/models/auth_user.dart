/// Authenticated operator model for Production Pulse.
class AuthUser {
  final String id;
  final String username;
  final String password;
  final String displayName;
  final String role;
  final bool isActive;
  final DateTime createdAt;
  final DateTime? lastLogin;

  const AuthUser({
    required this.id,
    required this.username,
    required this.password,
    required this.displayName,
    this.role = 'admin',
    this.isActive = true,
    required this.createdAt,
    this.lastLogin,
  });

  AuthUser copyWith({
    String? id,
    String? username,
    String? password,
    String? displayName,
    String? role,
    bool? isActive,
    DateTime? createdAt,
    DateTime? lastLogin,
  }) {
    return AuthUser(
      id: id ?? this.id,
      username: username ?? this.username,
      password: password ?? this.password,
      displayName: displayName ?? this.displayName,
      role: role ?? this.role,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      lastLogin: lastLogin ?? this.lastLogin,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'password': password,
        'displayName': displayName,
        'role': role,
        'isActive': isActive,
        'createdAt': createdAt.toIso8601String(),
        'lastLogin': lastLogin?.toIso8601String(),
      };

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: (json['id'] as String?) ?? 'user_ommavtar36',
      username: (json['username'] as String?) ?? 'OMMAVTAR36',
      password: (json['password'] as String?) ?? 'OMMAVTAR36',
      displayName: (json['displayName'] as String?) ?? 'OM MAVTAR',
      role: (json['role'] as String?) ?? 'admin',
      isActive: json['isActive'] as bool? ?? true,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      lastLogin: json['lastLogin'] != null
          ? DateTime.tryParse(json['lastLogin'] as String)
          : null,
    );
  }
}

