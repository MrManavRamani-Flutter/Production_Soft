/// Customizable role definition controlling display name, mobile-only mode,
/// and default view permissions assigned to users.
class CustomRole {
  final String id;
  final String name;
  final bool isSystem;
  final bool isMobileOnly;
  final bool canViewProduction;
  final bool canViewMachines;
  final bool canViewOperators;
  final bool canViewAmounts;
  final bool canViewReports;
  final bool canViewUsers;

  const CustomRole({
    required this.id,
    required this.name,
    this.isSystem = false,
    this.isMobileOnly = true,
    this.canViewProduction = true,
    this.canViewMachines = true,
    this.canViewOperators = true,
    this.canViewAmounts = true,
    this.canViewReports = true,
    this.canViewUsers = false,
  });

  CustomRole copyWith({
    String? id,
    String? name,
    bool? isSystem,
    bool? isMobileOnly,
    bool? canViewProduction,
    bool? canViewMachines,
    bool? canViewOperators,
    bool? canViewAmounts,
    bool? canViewReports,
    bool? canViewUsers,
  }) =>
      CustomRole(
        id: id ?? this.id,
        name: name ?? this.name,
        isSystem: isSystem ?? this.isSystem,
        isMobileOnly: isMobileOnly ?? this.isMobileOnly,
        canViewProduction: canViewProduction ?? this.canViewProduction,
        canViewMachines: canViewMachines ?? this.canViewMachines,
        canViewOperators: canViewOperators ?? this.canViewOperators,
        canViewAmounts: canViewAmounts ?? this.canViewAmounts,
        canViewReports: canViewReports ?? this.canViewReports,
        canViewUsers: canViewUsers ?? this.canViewUsers,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'isSystem': isSystem,
        'isMobileOnly': isMobileOnly,
        'canViewProduction': canViewProduction,
        'canViewMachines': canViewMachines,
        'canViewOperators': canViewOperators,
        'canViewAmounts': canViewAmounts,
        'canViewReports': canViewReports,
        'canViewUsers': canViewUsers,
      };

  factory CustomRole.fromJson(Map<String, dynamic> json) => CustomRole(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        isSystem: json['isSystem'] as bool? ?? false,
        isMobileOnly: json['isMobileOnly'] as bool? ?? true,
        canViewProduction: json['canViewProduction'] as bool? ?? true,
        canViewMachines: json['canViewMachines'] as bool? ?? true,
        canViewOperators: json['canViewOperators'] as bool? ?? true,
        canViewAmounts: json['canViewAmounts'] as bool? ?? true,
        canViewReports: json['canViewReports'] as bool? ?? true,
        canViewUsers: json['canViewUsers'] as bool? ?? false,
      );

  /// Built-in default roles seeded automatically on first launch.
  static List<CustomRole> defaults() => const [
        CustomRole(
          id: 'OWNER_ADMIN',
          name: 'Developer',
          isSystem: true,
          isMobileOnly: false,
          canViewProduction: true,
          canViewMachines: true,
          canViewOperators: true,
          canViewAmounts: true,
          canViewReports: true,
          canViewUsers: true,
        ),
        CustomRole(
          id: 'OWNER',
          name: 'Owner',
          isSystem: true,
          isMobileOnly: true,
          canViewProduction: true,
          canViewMachines: true,
          canViewOperators: true,
          canViewAmounts: true,
          canViewReports: true,
          canViewUsers: true,
        ),
        CustomRole(
          id: 'DESKTOP_OPERATOR',
          name: 'Desktop Operator',
          isSystem: true,
          isMobileOnly: false,
          canViewProduction: true,
          canViewMachines: true,
          canViewOperators: true,
          canViewAmounts: true,
          canViewReports: true,
          canViewUsers: true,
        ),
        CustomRole(
          id: 'MOBILE_VIEWER',
          name: 'Mobile Viewer (All Khatas)',
          isSystem: true,
          isMobileOnly: true,
          canViewProduction: true,
          canViewMachines: true,
          canViewOperators: true,
          canViewAmounts: true,
          canViewReports: true,
          canViewUsers: false,
        ),
        CustomRole(
          id: 'MOBILE_KHATA_VIEWER',
          name: 'Mobile Khata Viewer',
          isSystem: true,
          isMobileOnly: true,
          canViewProduction: true,
          canViewMachines: true,
          canViewOperators: true,
          canViewAmounts: true,
          canViewReports: true,
          canViewUsers: false,
        ),
      ];
}

