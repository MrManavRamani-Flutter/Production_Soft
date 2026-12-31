/// Role constants supported across Desktop Master and Mobile Read-Only Viewer.
abstract final class UserRoles {
  static const String ownerAdmin = 'OWNER_ADMIN'; // Display label: Developer
  static const String owner = 'OWNER'; // Mobile view only default role
  static const String desktopOperator = 'DESKTOP_OPERATOR';
  static const String mobileViewer = 'MOBILE_VIEWER';
  static const String mobileKhataViewer = 'MOBILE_KHATA_VIEWER';

  static const List<String> all = [
    ownerAdmin,
    owner,
    desktopOperator,
    mobileViewer,
    mobileKhataViewer,
  ];

  static String normalize(String raw) {
    final upper = raw.trim().toUpperCase();
    if (upper == 'ADMIN' || upper == 'DEVELOPER' || upper == ownerAdmin) return ownerAdmin;
    if (upper == owner) return owner;
    if (upper == desktopOperator) return desktopOperator;
    if (upper == mobileViewer) return mobileViewer;
    if (upper == mobileKhataViewer) return mobileKhataViewer;
    return upper.isEmpty ? mobileViewer : upper;
  }

  static String label(String role) => switch (normalize(role)) {
        ownerAdmin => 'Developer',
        owner => 'Owner',
        desktopOperator => 'Desktop Operator',
        mobileViewer => 'Mobile Viewer (All Khatas)',
        mobileKhataViewer => 'Mobile Khata Viewer',
        _ => role,
      };
}

/// Authenticated user model supporting Desktop roles, Mobile viewer scoping,
/// remote active/disable control, and optional single-device lock.
class AuthUser {
  final String id;
  final String username;
  final String password;
  final String displayName;
  final String email;
  final String phone;
  final String role;
  final bool isActive;
  final bool canViewUsers;
  final bool canViewProduction;
  final bool canViewMachines;
  final bool canViewOperators;
  final bool canViewAmounts;
  final bool canViewReports;
  final List<String> allowedKhatas;
  final String? boundDeviceId;
  final String? deviceName;
  final DateTime createdAt;
  final DateTime? lastLogin;
  final DateTime? lastActiveAt;
  final DateTime? updatedAt;
  final String? lastUpdateSummary;

  const AuthUser({
    required this.id,
    required this.username,
    required this.password,
    required this.displayName,
    this.email = '',
    this.phone = '',
    this.role = UserRoles.ownerAdmin,
    this.isActive = true,
    this.canViewUsers = false,
    this.canViewProduction = true,
    this.canViewMachines = true,
    this.canViewOperators = true,
    this.canViewAmounts = true,
    this.canViewReports = true,
    this.allowedKhatas = const [],
    this.boundDeviceId,
    this.deviceName,
    required this.createdAt,
    this.lastLogin,
    this.lastActiveAt,
    this.updatedAt,
    this.lastUpdateSummary,
  });

  String get normalizedRole => UserRoles.normalize(role);
  bool get isAdmin => normalizedRole == UserRoles.ownerAdmin;
  bool get isMobileKhataScoped => normalizedRole == UserRoles.mobileKhataViewer;
  bool get canViewUsersList =>
      normalizedRole == UserRoles.ownerAdmin ||
      normalizedRole == UserRoles.desktopOperator ||
      canViewUsers;

  bool canAccessKhata(String khataName) {
    if (!isMobileKhataScoped) return true;
    final target = khataName.trim().toLowerCase();
    return allowedKhatas.any((k) => k.trim().toLowerCase() == target);
  }

  AuthUser copyWith({
    String? id,
    String? username,
    String? password,
    String? displayName,
    String? email,
    String? phone,
    String? role,
    bool? isActive,
    bool? canViewUsers,
    bool? canViewProduction,
    bool? canViewMachines,
    bool? canViewOperators,
    bool? canViewAmounts,
    bool? canViewReports,
    List<String>? allowedKhatas,
    String? boundDeviceId,
    bool clearBoundDevice = false,
    String? deviceName,
    DateTime? createdAt,
    DateTime? lastLogin,
    DateTime? lastActiveAt,
    DateTime? updatedAt,
    String? lastUpdateSummary,
  }) {
    return AuthUser(
      id: id ?? this.id,
      username: username ?? this.username,
      password: password ?? this.password,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      isActive: isActive ?? this.isActive,
      canViewUsers: canViewUsers ?? this.canViewUsers,
      canViewProduction: canViewProduction ?? this.canViewProduction,
      canViewMachines: canViewMachines ?? this.canViewMachines,
      canViewOperators: canViewOperators ?? this.canViewOperators,
      canViewAmounts: canViewAmounts ?? this.canViewAmounts,
      canViewReports: canViewReports ?? this.canViewReports,
      allowedKhatas: allowedKhatas ?? this.allowedKhatas,
      boundDeviceId: clearBoundDevice ? null : (boundDeviceId ?? this.boundDeviceId),
      deviceName: clearBoundDevice ? null : (deviceName ?? this.deviceName),
      createdAt: createdAt ?? this.createdAt,
      lastLogin: lastLogin ?? this.lastLogin,
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastUpdateSummary: lastUpdateSummary ?? this.lastUpdateSummary,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'password': password,
        'displayName': displayName,
        'email': email,
        'phone': phone,
        'role': role,
        'isActive': isActive,
        'canViewUsers': canViewUsers,
        'canViewProduction': canViewProduction,
        'canViewMachines': canViewMachines,
        'canViewOperators': canViewOperators,
        'canViewAmounts': canViewAmounts,
        'canViewReports': canViewReports,
        'allowedKhatas': allowedKhatas,
        'boundDeviceId': boundDeviceId,
        'deviceName': deviceName,
        'createdAt': createdAt.toIso8601String(),
        'lastLogin': lastLogin?.toIso8601String(),
        'lastActiveAt': lastActiveAt?.toIso8601String(),
        'updatedAt': updatedAt?.toIso8601String(),
        'lastUpdateSummary': lastUpdateSummary,
      };

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final rawKhatas = json['allowedKhatas'];
    final khatas = rawKhatas is List
        ? rawKhatas.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList()
        : const <String>[];
    final bound = (json['boundDeviceId'] as String?)?.trim();
    return AuthUser(
      id: (json['id'] as String?) ?? 'user_ommavtar36',
      username: (json['username'] as String?) ?? 'OMMAVTAR36',
      password: (json['password'] as String?) ?? 'OMMAVTAR36',
      displayName: (json['displayName'] as String?) ?? 'OM MAVTAR',
      email: (json['email'] as String?)?.trim() ?? '',
      phone: (json['phone'] as String?)?.trim() ?? '',
      role: (json['role'] as String?) ?? UserRoles.ownerAdmin,
      isActive: json['isActive'] as bool? ?? true,
      canViewUsers: json['canViewUsers'] as bool? ?? false,
      canViewProduction: json['canViewProduction'] as bool? ?? true,
      canViewMachines: json['canViewMachines'] as bool? ?? true,
      canViewOperators: json['canViewOperators'] as bool? ?? true,
      canViewAmounts: json['canViewAmounts'] as bool? ?? true,
      canViewReports: json['canViewReports'] as bool? ?? true,
      allowedKhatas: khatas,
      boundDeviceId: (bound == null || bound.isEmpty) ? null : bound,
      deviceName: (json['deviceName'] as String?)?.trim(),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      lastLogin: json['lastLogin'] != null ? DateTime.tryParse(json['lastLogin'] as String) : null,
      lastActiveAt: json['lastActiveAt'] != null ? DateTime.tryParse(json['lastActiveAt'] as String) : null,
      updatedAt: json['updatedAt'] != null ? DateTime.tryParse(json['updatedAt'] as String) : null,
      lastUpdateSummary: (json['lastUpdateSummary'] as String?)?.trim().isEmpty == true
          ? null
          : (json['lastUpdateSummary'] as String?)?.trim(),
    );
  }
}
