import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import '../core/database/schema/db_schema.dart';

/// Immutable OOP domain model representing a Karigar / Machine Operator.
class OperatorProfile {
  final int? id;
  final String name;
  final String phone;
  final String gender;
  final List<String> assignedMachines; // Format: "Khata::M-01"
  final bool isActive;
  final String notes;

  const OperatorProfile({
    this.id,
    required this.name,
    this.phone = '',
    this.gender = 'Male',
    this.assignedMachines = const [],
    this.isActive = true,
    this.notes = '',
  });

  static String machineKey(String khata, String machineNo) =>
      '${khata.trim()}::${machineNo.trim().toUpperCase()}';

  bool isAssignedTo(String khata, String machineNo) {
    final target = machineKey(khata, machineNo).toLowerCase();
    return assignedMachines.any((m) => m.trim().toLowerCase() == target);
  }

  OperatorProfile copyWith({
    int? id,
    String? name,
    String? phone,
    String? gender,
    List<String>? assignedMachines,
    bool? isActive,
    String? notes,
  }) {
    return OperatorProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      gender: gender ?? this.gender,
      assignedMachines: assignedMachines ?? this.assignedMachines,
      isActive: isActive ?? this.isActive,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) OperatorCols.id: id,
      OperatorCols.name: name.trim().toUpperCase(),
      OperatorCols.phone: phone.trim(),
      OperatorCols.gender: gender.trim(),
      OperatorCols.assignedMachines: jsonEncode(assignedMachines),
      OperatorCols.isActive: isActive ? 1 : 0,
      OperatorCols.notes: notes.trim(),
    };
  }

  factory OperatorProfile.fromMap(Map<String, dynamic> map) {
    List<String> machines = const [];
    final raw = map[OperatorCols.assignedMachines];
    if (raw is List) {
      machines = raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
    } else if (raw is String && raw.trim().isNotEmpty) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('[')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is List) {
            machines = decoded.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
          }
        } catch (e) {
          debugPrint('Operator assignedMachines JSON fallback: $e');
          machines = trimmed.split(',').map((e) => e.trim()).where((s) => s.isNotEmpty).toList();
        }
      } else {
        machines = trimmed.split(',').map((e) => e.trim()).where((s) => s.isNotEmpty).toList();
      }
    }
    return OperatorProfile(
      id: (map[OperatorCols.id] as num?)?.toInt(),
      name: (map[OperatorCols.name] ?? '').toString().trim().toUpperCase(),
      phone: (map[OperatorCols.phone] ?? '').toString().trim(),
      gender: (map[OperatorCols.gender] ?? 'Male').toString().trim(),
      assignedMachines: machines,
      isActive: ((map[OperatorCols.isActive] as num?)?.toInt() ?? 1) == 1,
      notes: (map[OperatorCols.notes] ?? '').toString().trim(),
    );
  }
}

