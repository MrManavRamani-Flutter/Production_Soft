import '../core/database/schema/db_schema.dart';

/// Immutable OOP domain model representing a Khata (production department/account).
class KhataAccount {
  final int? id;
  final String name;
  final String area;
  final int displayOrder;
  final String colorHex;
  final bool isActive;
  final String notes;

  const KhataAccount({
    this.id,
    required this.name,
    this.area = '',
    this.displayOrder = 0,
    this.colorHex = '#2563EB',
    this.isActive = true,
    this.notes = '',
  });

  KhataAccount copyWith({
    int? id,
    String? name,
    String? area,
    int? displayOrder,
    String? colorHex,
    bool? isActive,
    String? notes,
  }) {
    return KhataAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      area: area ?? this.area,
      displayOrder: displayOrder ?? this.displayOrder,
      colorHex: colorHex ?? this.colorHex,
      isActive: isActive ?? this.isActive,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) KhataCols.id: id,
      KhataCols.name: name.trim(),
      KhataCols.area: area.trim(),
      KhataCols.displayOrder: displayOrder,
      KhataCols.colorHex: colorHex.trim(),
      KhataCols.isActive: isActive ? 1 : 0,
      KhataCols.notes: notes.trim(),
    };
  }

  factory KhataAccount.fromMap(Map<String, dynamic> map) {
    return KhataAccount(
      id: (map[KhataCols.id] as num?)?.toInt(),
      name: (map[KhataCols.name] ?? '').toString().trim(),
      area: (map[KhataCols.area] ?? '').toString().trim(),
      displayOrder: (map[KhataCols.displayOrder] as num?)?.toInt() ?? 0,
      colorHex: (map[KhataCols.colorHex] ?? '#2563EB').toString().trim(),
      isActive: ((map[KhataCols.isActive] as num?)?.toInt() ?? 1) == 1,
      notes: (map[KhataCols.notes] ?? '').toString().trim(),
    );
  }
}

