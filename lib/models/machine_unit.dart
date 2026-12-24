import '../core/database/schema/db_schema.dart';

/// Immutable OOP domain model representing a single embroidery machine in a Khata.
class MachineUnit {
  final int? id;
  final String machineNo;
  final String name;
  final String khataName;
  final int headCapacity;
  final String defaultOperator;
  final bool isActive;
  final String notes;

  const MachineUnit({
    this.id,
    required this.machineNo,
    this.name = '',
    required this.khataName,
    this.headCapacity = 12,
    this.defaultOperator = '',
    this.isActive = true,
    this.notes = '',
  });

  String get compositeKey =>
      '${khataName.trim().toLowerCase()}|${machineNo.trim().toUpperCase()}';

  MachineUnit copyWith({
    int? id,
    String? machineNo,
    String? name,
    String? khataName,
    int? headCapacity,
    String? defaultOperator,
    bool? isActive,
    String? notes,
  }) {
    return MachineUnit(
      id: id ?? this.id,
      machineNo: machineNo ?? this.machineNo,
      name: name ?? this.name,
      khataName: khataName ?? this.khataName,
      headCapacity: headCapacity ?? this.headCapacity,
      defaultOperator: defaultOperator ?? this.defaultOperator,
      isActive: isActive ?? this.isActive,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) MachineCols.id: id,
      MachineCols.machineNo: machineNo.trim().toUpperCase(),
      MachineCols.name: name.trim().isEmpty ? machineNo.trim().toUpperCase() : name.trim(),
      MachineCols.khataName: khataName.trim(),
      MachineCols.headCapacity: headCapacity <= 0 ? 12 : headCapacity,
      MachineCols.defaultOperator: defaultOperator.trim().toUpperCase(),
      MachineCols.isActive: isActive ? 1 : 0,
      MachineCols.notes: notes.trim(),
    };
  }

  factory MachineUnit.fromMap(Map<String, dynamic> map) {
    final mNo = (map[MachineCols.machineNo] ?? '').toString().trim().toUpperCase();
    return MachineUnit(
      id: (map[MachineCols.id] as num?)?.toInt(),
      machineNo: mNo,
      name: (map[MachineCols.name] ?? mNo).toString().trim(),
      khataName: (map[MachineCols.khataName] ?? '').toString().trim(),
      headCapacity: (map[MachineCols.headCapacity] as num?)?.toInt() ?? 12,
      defaultOperator: (map[MachineCols.defaultOperator] ?? '').toString().trim().toUpperCase(),
      isActive: ((map[MachineCols.isActive] as num?)?.toInt() ?? 1) == 1,
      notes: (map[MachineCols.notes] ?? '').toString().trim(),
    );
  }
}

