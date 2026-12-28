import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../models/khata_account.dart';
import '../../models/machine_unit.dart';
import '../../models/operator_profile.dart';
import '../../models/production_entry.dart';
import '../utils/date_parse_utils.dart';
import 'schema/db_schema.dart';

/// Moves production entries matching [khataName] (with optional [machineNo]) or [operatorName]
/// into Recycle Bin and deletes them from [DbTables.production]. Returns moved entry count.
Future<int> moveProductionEntriesToTrashInTxn(
  Transaction txn, {
  String? khataName,
  String? machineNo,
  String? operatorName,
}) async {
  final clauses = <String>[];
  final args = <Object>[];
  if (khataName != null && khataName.trim().isNotEmpty) {
    clauses.add('LOWER(TRIM(${ProductionCols.khataName})) = ?');
    args.add(khataName.trim().toLowerCase());
  }
  if (machineNo != null && machineNo.trim().isNotEmpty) {
    clauses.add('UPPER(TRIM(${ProductionCols.machineNo})) = ?');
    args.add(machineNo.trim().toUpperCase());
  }
  if (operatorName != null && operatorName.trim().isNotEmpty) {
    clauses.add('UPPER(TRIM(${ProductionCols.operatorName})) = ?');
    args.add(operatorName.trim().toUpperCase());
  }
  if (clauses.isEmpty) return 0;

  final prodRows = await txn.query(
    DbTables.production,
    where: clauses.join(' AND '),
    whereArgs: args,
  );
  if (prodRows.isEmpty) return 0;

  final nowIso = DateTime.now().toIso8601String();
  final batch = txn.batch();
  var removed = 0;
  for (final r in prodRows) {
    final entry = ProductionEntry.fromMap(r);
    batch.insert(DbTables.trash, {
      TrashCols.entryType: DbTables.production,
      TrashCols.title:
          '${DateParseUtils.formatDmy(entry.date)} • ${entry.khataName} • ${entry.machineNo} (${entry.shift})',
      TrashCols.payload: jsonEncode(entry.toMap()),
      TrashCols.deletedAt: nowIso,
    });
    if (entry.id != null) {
      batch.delete(DbTables.production, where: '${ProductionCols.id} = ?', whereArgs: [entry.id]);
      removed++;
    }
  }
  await batch.commit(noResult: true);
  return removed;
}

/// Removes [machine] from [DbTables.machines], strips its assignment from operators
/// (recording operator names + IDs for mismatch-free restore), and writes it to Recycle Bin.
Future<int> moveMachineToTrashInTxn(
  Transaction txn,
  MachineUnit machine, {
  bool deleteProductionEntries = false,
}) async {
  final khata = machine.khataName.trim();
  final mNo = machine.machineNo.trim().toUpperCase();
  final assignedOpIds = <int>[];
  final assignedOpNames = <String>[];

  if (khata.isNotEmpty && mNo.isNotEmpty) {
    final targetKey = OperatorProfile.machineKey(khata, mNo).toLowerCase();
    final opRows = await txn.query(DbTables.operators);
    for (final r in opRows) {
      final op = OperatorProfile.fromMap(r);
      if (op.assignedMachines.any((k) => k.trim().toLowerCase() == targetKey)) {
        if (op.id != null) assignedOpIds.add(op.id!);
        if (op.name.trim().isNotEmpty) assignedOpNames.add(op.name.trim().toUpperCase());
        final updated = op.assignedMachines
            .where((k) => k.trim().toLowerCase() != targetKey)
            .toList();
        await txn.update(
          DbTables.operators,
          {OperatorCols.assignedMachines: jsonEncode(updated)},
          where: '${OperatorCols.id} = ?',
          whereArgs: [op.id],
        );
      }
    }
  }

  final removedEntries = (deleteProductionEntries && khata.isNotEmpty && mNo.isNotEmpty)
      ? await moveProductionEntriesToTrashInTxn(txn, khataName: khata, machineNo: mNo)
      : 0;

  final payloadMap = machine.toMap()
    ..remove(MachineCols.id)
    ..['assigned_operator_ids'] = assignedOpIds
    ..['assigned_operator_names'] = assignedOpNames;
  final suffix = removedEntries > 0 ? ' (+$removedEntries entries)' : '';
  await txn.insert(DbTables.trash, {
    TrashCols.entryType: DbTables.machines,
    TrashCols.title: 'Machine • $khata • $mNo (${machine.headCapacity} Heads)$suffix',
    TrashCols.payload: jsonEncode(payloadMap),
    TrashCols.deletedAt: DateTime.now().toIso8601String(),
  });
  if (machine.id != null) {
    await txn.delete(DbTables.machines, where: '${MachineCols.id} = ?', whereArgs: [machine.id]);
  }
  return removedEntries;
}

/// Removes [op] from [DbTables.operators], clears matching `default_operator` on machines
/// (recording those machine keys for mismatch-free restore), and writes it to Recycle Bin.
Future<int> moveOperatorToTrashInTxn(
  Transaction txn,
  OperatorProfile op, {
  bool deleteProductionEntries = false,
}) async {
  final opName = op.name.trim().toUpperCase();
  final defaultMachineKeys = <String>[];
  if (opName.isNotEmpty) {
    final mRows = await txn.query(
      DbTables.machines,
      where: 'UPPER(TRIM(${MachineCols.defaultOperator})) = ?',
      whereArgs: [opName],
    );
    for (final r in mRows) {
      final kh = (r[MachineCols.khataName] ?? '').toString().trim();
      final mNo = (r[MachineCols.machineNo] ?? '').toString().trim().toUpperCase();
      if (kh.isNotEmpty && mNo.isNotEmpty) {
        defaultMachineKeys.add(OperatorProfile.machineKey(kh, mNo));
      }
      await txn.update(
        DbTables.machines,
        {MachineCols.defaultOperator: ''},
        where: '${MachineCols.id} = ?',
        whereArgs: [r[MachineCols.id]],
      );
    }
  }

  final removedEntries = (deleteProductionEntries && opName.isNotEmpty)
      ? await moveProductionEntriesToTrashInTxn(txn, operatorName: opName)
      : 0;

  final payloadMap = op.toMap()
    ..remove(OperatorCols.id)
    ..['default_operator_machine_keys'] = defaultMachineKeys;
  final suffix = removedEntries > 0 ? ' (+$removedEntries entries)' : '';
  await txn.insert(DbTables.trash, {
    TrashCols.entryType: DbTables.operators,
    TrashCols.title: 'Operator • $opName$suffix',
    TrashCols.payload: jsonEncode(payloadMap),
    TrashCols.deletedAt: DateTime.now().toIso8601String(),
  });
  if (op.id != null) {
    await txn.delete(DbTables.operators, where: '${OperatorCols.id} = ?', whereArgs: [op.id]);
  }
  return removedEntries;
}

/// Restores a deleted [KhataAccount] from Recycle Bin payload.
Future<void> restoreKhataFromTrashPayload(
  Transaction txn,
  Map<String, dynamic> payload,
) async {
  final raw = KhataAccount.fromMap(payload).copyWith(id: null);
  final canonical = DbSchema.canonicalKhataName(raw.name);
  final khata = raw.copyWith(name: canonical);
  await txn.insert(DbTables.khatas, khata.toMap()..remove(KhataCols.id));
}

/// Restores a deleted [MachineUnit] row (and its former operator assignments)
/// from Recycle Bin JSON payload inside an active SQLite transaction.
Future<void> restoreMachineFromTrashPayload(
  Transaction txn,
  Map<String, dynamic> payload,
) async {
  final rawMachine = MachineUnit.fromMap(payload).copyWith(id: null);
  final rawKhata = rawMachine.khataName.trim();
  final mNo = rawMachine.machineNo.trim().toUpperCase();
  final khataRows = await txn.query(DbTables.khatas);
  final canonicalKhata = khataRows
          .map((r) => (r[KhataCols.name] ?? '').toString().trim())
          .where((n) => n.toLowerCase() == rawKhata.toLowerCase())
          .firstOrNull ??
      rawKhata;
  final machine = rawMachine.copyWith(khataName: canonicalKhata, machineNo: mNo);
  await txn.insert(DbTables.machines, machine.toMap()..remove(MachineCols.id));

  final rawOpNames = payload['assigned_operator_names'];
  final rawOpIds = payload['assigned_operator_ids'];
  final hasNames = rawOpNames is List && rawOpNames.isNotEmpty;
  final hasIds = rawOpIds is List && rawOpIds.isNotEmpty;
  if ((hasNames || hasIds) && canonicalKhata.isNotEmpty && mNo.isNotEmpty) {
    final key = OperatorProfile.machineKey(canonicalKhata, mNo);
    final keyLower = key.toLowerCase();
    final nameSet = hasNames
        ? rawOpNames.map((n) => n.toString().trim().toUpperCase()).where((n) => n.isNotEmpty).toSet()
        : const <String>{};
    final idSet = hasIds
        ? rawOpIds.map((item) => item is num ? item.toInt() : int.tryParse(item.toString())).whereType<int>().toSet()
        : const <int>{};
    for (final r in await txn.query(DbTables.operators)) {
      final op = OperatorProfile.fromMap(r);
      final matched = nameSet.contains(op.name.trim().toUpperCase()) ||
          (!hasNames && op.id != null && idSet.contains(op.id));
      if (!matched || op.id == null) continue;
      if (!op.assignedMachines.any((k) => k.trim().toLowerCase() == keyLower)) {
        final updated = [...op.assignedMachines, key]..sort();
        await txn.update(
          DbTables.operators,
          {OperatorCols.assignedMachines: jsonEncode(updated)},
          where: '${OperatorCols.id} = ?',
          whereArgs: [op.id],
        );
      }
    }
  }
}

/// Restores a deleted [OperatorProfile] and any cleared machine `default_operator` fields.
Future<void> restoreOperatorFromTrashPayload(
  Transaction txn,
  Map<String, dynamic> payload,
) async {
  final raw = OperatorProfile.fromMap(payload).copyWith(id: null);
  final opName = raw.name.trim().toUpperCase();
  final op = raw.copyWith(name: opName);
  await txn.insert(DbTables.operators, op.toMap()..remove(OperatorCols.id));

  final rawKeys = payload['default_operator_machine_keys'];
  if (rawKeys is List && rawKeys.isNotEmpty && opName.isNotEmpty) {
    final keySet = rawKeys.map((k) => k.toString().trim().toLowerCase()).where((k) => k.isNotEmpty).toSet();
    for (final r in await txn.query(DbTables.machines)) {
      final kh = (r[MachineCols.khataName] ?? '').toString().trim();
      final mNo = (r[MachineCols.machineNo] ?? '').toString().trim().toUpperCase();
      final key = OperatorProfile.machineKey(kh, mNo).toLowerCase();
      final currentDef = (r[MachineCols.defaultOperator] ?? '').toString().trim();
      if (keySet.contains(key) && currentDef.isEmpty) {
        await txn.update(
          DbTables.machines,
          {MachineCols.defaultOperator: opName},
          where: '${MachineCols.id} = ?',
          whereArgs: [r[MachineCols.id]],
        );
      }
    }
  }
}

/// Restores a single Recycle Bin item (`khatas`, `machines`, `operators`, or `production_entries`).
Future<void> restoreSingleTrashInTxn(
  Transaction txn,
  int trashId,
  String entryType,
  Map<String, dynamic> payload,
) async {
  if (entryType == DbTables.khatas) {
    final k = KhataAccount.fromMap(payload);
    final key = DbSchema.canonicalKhataName(k.name).toLowerCase();
    for (final r in await txn.query(DbTables.khatas)) {
      final existing = DbSchema.canonicalKhataName((r[KhataCols.name] ?? '').toString()).toLowerCase();
      if (existing == key) throw StateError('Khata "${k.name}" already exists.');
    }
    await restoreKhataFromTrashPayload(txn, payload);
  } else if (entryType == DbTables.machines) {
    final m = MachineUnit.fromMap(payload);
    final key = '${m.khataName.trim().toLowerCase()}::${m.machineNo.trim().toUpperCase()}';
    for (final r in await txn.query(DbTables.machines)) {
      final ek =
          '${(r[MachineCols.khataName] ?? '').toString().trim().toLowerCase()}::${(r[MachineCols.machineNo] ?? '').toString().trim().toUpperCase()}';
      if (ek == key) throw StateError('Machine "${m.khataName} • ${m.machineNo}" already exists.');
    }
    await restoreMachineFromTrashPayload(txn, payload);
  } else if (entryType == DbTables.operators) {
    final o = OperatorProfile.fromMap(payload);
    final key = o.name.trim().toUpperCase();
    for (final r in await txn.query(DbTables.operators)) {
      if ((r[OperatorCols.name] ?? '').toString().trim().toUpperCase() == key) {
        throw StateError('Operator "$key" already exists.');
      }
    }
    await restoreOperatorFromTrashPayload(txn, payload);
  } else {
    final entry = ProductionEntry.fromMap(payload).copyWith(id: null);
    if (!entry.isSample) {
      final prodRows = await txn.query(
        DbTables.production,
        where: '${ProductionCols.isSample} = 0 AND UPPER(${ProductionCols.machineNo}) = ?',
        whereArgs: [entry.machineNo.trim().toUpperCase()],
      );
      for (final r in prodRows) {
        if (ProductionEntry.fromMap(r).slotKey == entry.slotKey) {
          throw StateError(
            'Duplicate slot: ${DateParseUtils.formatDmy(entry.date)} • ${entry.khataName} • ${entry.machineNo} (${entry.shift}) already exists.',
          );
        }
      }
    }
    await txn.insert(DbTables.production, entry.toMap()..remove(ProductionCols.id));
  }
  await txn.delete(DbTables.trash, where: '${TrashCols.id} = ?', whereArgs: [trashId]);
}

int _trashRestorePriority(String entryType) {
  if (entryType == DbTables.khatas) return 0;
  if (entryType == DbTables.machines) return 1;
  if (entryType == DbTables.operators) return 2;
  return 3;
}

/// Safely decodes a Recycle Bin JSON payload string into a map; returns `null` if corrupt.
Map<String, dynamic>? tryDecodeTrashPayload(Object? raw) {
  try {
    final decoded = jsonDecode((raw ?? '').toString());
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    return null;
  } catch (e) {
    debugPrint('Corrupt trash payload skipped: $e');
    return null;
  }
}

/// Restores all non-conflicting Recycle Bin items (`khatas` -> `machines` -> `operators` -> `production_entries`).
Future<int> restoreAllTrashInTxn(Transaction txn) async {
  final rows = await txn.query(DbTables.trash, orderBy: '${TrashCols.id} ASC');
  final sortedRows = List<Map<String, dynamic>>.from(rows)
    ..sort((a, b) {
      final ta = _trashRestorePriority((a[TrashCols.entryType] ?? DbTables.production).toString());
      final tb = _trashRestorePriority((b[TrashCols.entryType] ?? DbTables.production).toString());
      if (ta != tb) return ta.compareTo(tb);
      return ((a[TrashCols.id] as num?)?.toInt() ?? 0).compareTo((b[TrashCols.id] as num?)?.toInt() ?? 0);
    });
  final existingKhatas = <String>{
    for (final r in await txn.query(DbTables.khatas))
      DbSchema.canonicalKhataName((r[KhataCols.name] ?? '').toString()).toLowerCase(),
  };
  final existingMachines = <String>{
    for (final r in await txn.query(DbTables.machines))
      '${(r[MachineCols.khataName] ?? '').toString().trim().toLowerCase()}::${(r[MachineCols.machineNo] ?? '').toString().trim().toUpperCase()}',
  };
  final existingOps = <String>{
    for (final r in await txn.query(DbTables.operators))
      (r[OperatorCols.name] ?? '').toString().trim().toUpperCase(),
  };
  final existingSlots = <String>{
    for (final r in await txn.query(DbTables.production))
      if (!ProductionEntry.fromMap(r).isSample) ProductionEntry.fromMap(r).slotKey,
  };

  var restored = 0;
  for (final r in sortedRows) {
    final trashId = (r[TrashCols.id] as num?)?.toInt();
    final entryType = (r[TrashCols.entryType] ?? DbTables.production).toString();
    final payload = tryDecodeTrashPayload(r[TrashCols.payload]);
    if (payload == null) continue;
    if (entryType == DbTables.khatas) {
      final k = KhataAccount.fromMap(payload);
      if (!existingKhatas.add(DbSchema.canonicalKhataName(k.name).toLowerCase())) continue;
      await restoreKhataFromTrashPayload(txn, payload);
    } else if (entryType == DbTables.machines) {
      final m = MachineUnit.fromMap(payload);
      final key = '${m.khataName.trim().toLowerCase()}::${m.machineNo.trim().toUpperCase()}';
      if (!existingMachines.add(key)) continue;
      await restoreMachineFromTrashPayload(txn, payload);
    } else if (entryType == DbTables.operators) {
      final o = OperatorProfile.fromMap(payload);
      if (!existingOps.add(o.name.trim().toUpperCase())) continue;
      await restoreOperatorFromTrashPayload(txn, payload);
    } else {
      final entry = ProductionEntry.fromMap(payload).copyWith(id: null);
      if (!entry.isSample && !existingSlots.add(entry.slotKey)) continue;
      await txn.insert(DbTables.production, entry.toMap()..remove(ProductionCols.id));
    }
    if (trashId != null) {
      await txn.delete(DbTables.trash, where: '${TrashCols.id} = ?', whereArgs: [trashId]);
    }
    restored++;
  }
  return restored;
}
