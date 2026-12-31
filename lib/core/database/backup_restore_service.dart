import 'dart:convert';
import 'package:flutter/foundation.dart' show compute;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../models/app_preferences.dart';
import '../../models/khata_account.dart';
import '../../models/machine_unit.dart';
import '../../models/operator_profile.dart';
import '../../models/production_entry.dart';
import '../constants/app_strings.dart';
import '../utils/calculation_engine.dart';
import '../utils/date_parse_utils.dart';
import 'app_database.dart';
import 'schema/db_schema.dart';

/// Backup verification summary returned before any destructive restore runs.
class BackupPreview {
  final bool isValid;
  final String error;
  final String version;
  final String exportedAt;
  final int khataCount;
  final int machineCount;
  final int operatorCount;
  final int productionCount;
  final int trashCount;
  final bool hasSettings;

  const BackupPreview({
    required this.isValid,
    this.error = '',
    this.version = '',
    this.exportedAt = '',
    this.khataCount = 0,
    this.machineCount = 0,
    this.operatorCount = 0,
    this.productionCount = 0,
    this.trashCount = 0,
    this.hasSettings = false,
  });
}

String _encodePrettyJson(Map<String, dynamic> payload) =>
    const JsonEncoder.withIndent('  ').convert(payload);

/// Handles JSON export, legacy .json/.db conversion, integrity verification,
/// Smart Merge, and Full Overwrite restores using typed [DbSchema] keys.
class BackupRestoreService {
  final AppDatabase _appDb;

  BackupRestoreService(this._appDb);

  Future<String> exportBackupJson() async {
    final khatas = await _appDb.getKhatas();
    final machines = await _appDb.getMachines();
    final operators = await _appDb.getOperators();
    final entries = await _appDb.getProductionEntries();
    final prefs = await _appDb.getPreferences();
    final trash = await _appDb.getTrashItems();
    final db = await _appDb.database;
    final authRows = await db.query(DbTables.auth);

    final payload = {
      BackupKeys.app: AppStrings.appTitle,
      BackupKeys.version: AppStrings.appVersion,
      BackupKeys.exportedAt: DateTime.now().toIso8601String(),
      BackupKeys.khatas: khatas.map((k) => k.toMap()).toList(),
      BackupKeys.machines: machines.map((m) => m.toMap()).toList(),
      BackupKeys.operators: operators.map((o) => o.toMap()).toList(),
      BackupKeys.production: entries.map((e) => e.toMap()).toList(),
      BackupKeys.settings: prefs.toMap(),
      BackupKeys.trash: trash,
      BackupKeys.auth: authRows
          .where((r) => r[AuthCols.key] != 'auth_session_v1')
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
    };
    return compute(_encodePrettyJson, payload);
  }

  /// Reads an old or current SQLite `.db` file read-only and converts it to backup JSON.
  Future<String> convertSqliteFileToJson(String dbPath) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final db = await openDatabase(dbPath, options: OpenDatabaseOptions(readOnly: true));
    try {
      final tblRows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
      );
      final present = tblRows.map((r) => (r['name'] ?? '').toString()).toSet();

      Future<List<Map<String, dynamic>>> readFirst(List<String> names) async {
        for (final name in names) {
          if (present.contains(name)) {
            final rows = await db.query(name);
            return rows.map((e) => Map<String, dynamic>.from(e)).toList();
          }
        }
        return const [];
      }

      final khatas = await readFirst([DbTables.khatas, BackupKeys.legacyAccounts]);
      final machines = await readFirst([DbTables.machines]);
      final operators = await readFirst([DbTables.operators, BackupKeys.legacyEmployees]);
      final production = await readFirst([
        DbTables.production,
        BackupKeys.legacyProduction,
        BackupKeys.legacyRecords,
      ]);
      final settingsRows = await readFirst([DbTables.settings, BackupKeys.legacySettings]);

      final payload = {
        BackupKeys.app: 'Production Pulse',
        BackupKeys.version: 'Legacy SQLite (.db)',
        BackupKeys.exportedAt: DateTime.now().toIso8601String(),
        BackupKeys.khatas: khatas,
        BackupKeys.machines: machines,
        BackupKeys.operators: operators,
        BackupKeys.production: production,
        if (settingsRows.isNotEmpty) BackupKeys.settings: settingsRows.first,
      };
      return await compute(_encodePrettyJson, payload);
    } finally {
      await db.close();
    }
  }

  static Map<String, dynamic>? _unwrapRoot(String jsonString) {
    final decoded = jsonDecode(jsonString);
    if (decoded is List) {
      return {BackupKeys.production: decoded};
    }
    if (decoded is Map) {
      final raw = Map<String, dynamic>.from(decoded);
      if (raw['data'] is Map &&
          !raw.containsKey(BackupKeys.production) &&
          !raw.containsKey(BackupKeys.legacyProduction) &&
          !raw.containsKey(BackupKeys.legacyRecords)) {
        return Map<String, dynamic>.from(raw['data'] as Map);
      }
      final hasKnownList = raw.containsKey(BackupKeys.khatas) ||
          raw.containsKey(BackupKeys.legacyAccounts) ||
          raw.containsKey(BackupKeys.machines) ||
          raw.containsKey(BackupKeys.operators) ||
          raw.containsKey(BackupKeys.legacyEmployees) ||
          raw.containsKey(BackupKeys.production) ||
          raw.containsKey(BackupKeys.legacyProduction) ||
          raw.containsKey(BackupKeys.legacyRecords) ||
          raw.containsKey('entries') ||
          raw.containsKey('rows') ||
          raw.containsKey('production') ||
          raw.containsKey(BackupKeys.settings) ||
          raw.containsKey(BackupKeys.legacySettings) ||
          raw.containsKey(BackupKeys.trash);
      if (!hasKnownList &&
          (raw.containsKey(ProductionCols.machineNo) ||
              raw.containsKey('machineNo') ||
              raw.containsKey(ProductionCols.totalStitch) ||
              raw.containsKey('totalStitch'))) {
        return {BackupKeys.production: [raw]};
      }
      return raw;
    }
    return null;
  }

  static List _pickList(Map<String, dynamic> data, List<String> keys) {
    for (final k in keys) {
      final val = data[k];
      if (val is List) return val;
    }
    return const [];
  }

  static BackupPreview _verifyIntegritySync(String jsonString) {
    try {
      final data = _unwrapRoot(jsonString);
      if (data == null) {
        return const BackupPreview(isValid: false, error: 'Root must be a JSON object or array.');
      }
      final khatas = _pickList(data, [BackupKeys.khatas, BackupKeys.legacyAccounts]);
      final machines = _pickList(data, [BackupKeys.machines]);
      final operators = _pickList(data, [BackupKeys.operators, BackupKeys.legacyEmployees]);
      final production = _pickList(data, [
        BackupKeys.production,
        BackupKeys.legacyProduction,
        BackupKeys.legacyRecords,
        'entries',
        'rows',
        'production',
      ]);
      final trash = _pickList(data, [BackupKeys.trash]);
      final khataCount = khatas.whereType<Map>().length;
      final machineCount = machines.whereType<Map>().length;
      final operatorCount = operators.whereType<Map>().length;
      final prodCount = production.whereType<Map>().length;
      final trashCount = trash.whereType<Map>().length;
      final hasSettings = data[BackupKeys.settings] is Map || data[BackupKeys.legacySettings] is Map;
      final total = khataCount + machineCount + operatorCount + prodCount + trashCount;
      if (total == 0 && !hasSettings) {
        return const BackupPreview(
          isValid: false,
          error: 'No Khata, Machine, Operator, or Production data found in file.',
        );
      }
      return BackupPreview(
        isValid: true,
        version: (data[BackupKeys.version] ?? 'Legacy').toString(),
        exportedAt: (data[BackupKeys.exportedAt] ?? data['backup_timestamp'] ?? '').toString(),
        khataCount: khataCount,
        machineCount: machineCount,
        operatorCount: operatorCount,
        productionCount: prodCount,
        trashCount: trashCount,
        hasSettings: hasSettings,
      );
    } catch (e) {
      return BackupPreview(isValid: false, error: 'Invalid backup JSON: $e');
    }
  }

  BackupPreview verifyIntegrity(String jsonString) => _verifyIntegritySync(jsonString);

  Future<BackupPreview> verifyIntegrityAsync(String jsonString) =>
      compute(_verifyIntegritySync, jsonString);

  int _toInt(dynamic raw, int fallback) {
    if (raw == null) return fallback;
    if (raw is num) return raw.toInt();
    final cleaned = raw.toString().replaceAll(',', '').trim();
    return int.tryParse(cleaned) ?? double.tryParse(cleaned)?.toInt() ?? fallback;
  }

  double _toDouble(dynamic raw, double fallback) {
    if (raw == null) return fallback;
    if (raw is num) return raw.toDouble();
    final cleaned = raw.toString().replaceAll(',', '').trim();
    return double.tryParse(cleaned) ?? fallback;
  }

  Future<void> restoreFromJson(String jsonString, {bool merge = false}) async {
    final data = await compute(_unwrapRoot, jsonString);
    if (data == null) {
      throw const FormatException('Invalid backup JSON root.');
    }

    final db = await _appDb.database;
    final effectiveMerge = merge;
    AppPreferences activePrefs = await _appDb.getPreferences();

    await db.transaction((txn) async {
      if (!effectiveMerge) {
        await txn.delete(DbTables.khatas);
        await txn.delete(DbTables.machines);
        await txn.delete(DbTables.operators);
        await txn.delete(DbTables.production);
        await txn.delete(DbTables.settings);
        await txn.delete(DbTables.trash);
        await txn.delete(DbTables.auth, where: '${AuthCols.key} = ?', whereArgs: ['auth_session_v1']);
      }

      // 1. Khatas
      final existingKhataIds = <String, int>{};
      final existingMachineIds = <String, int>{};
      final existingOpIds = <String, int>{};
      if (effectiveMerge) {
        for (final r in await txn.query(DbTables.khatas, columns: [KhataCols.id, KhataCols.name])) {
          existingKhataIds[(r[KhataCols.name] ?? '').toString().trim().toLowerCase()] = (r[KhataCols.id] as num).toInt();
        }
        for (final r in await txn.query(DbTables.machines, columns: [MachineCols.id, MachineCols.khataName, MachineCols.machineNo])) {
          existingMachineIds['${(r[MachineCols.khataName] ?? '').toString().trim().toLowerCase()}|${(r[MachineCols.machineNo] ?? '').toString().trim().toUpperCase()}'] =
              (r[MachineCols.id] as num).toInt();
        }
        for (final r in await txn.query(DbTables.operators, columns: [OperatorCols.id, OperatorCols.name])) {
          existingOpIds[(r[OperatorCols.name] ?? '').toString().trim().toUpperCase()] = (r[OperatorCols.id] as num).toInt();
        }
      }

      final masterBatch = txn.batch();
      final seenKhatas = <String>{};
      for (final raw in _pickList(data, [BackupKeys.khatas, BackupKeys.legacyAccounts])) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        var name = (m[KhataCols.name] ?? m['account_name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        name = DbSchema.canonicalKhataName(name);
        if (!seenKhatas.add(name.toLowerCase())) continue;
        final khata = KhataAccount(
          name: name,
          area: (m[KhataCols.area] ?? '').toString().trim(),
          displayOrder: _toInt(m[KhataCols.displayOrder], 0),
          colorHex: (m[KhataCols.colorHex] ?? '#2563EB').toString().trim(),
          isActive: _toInt(m[KhataCols.isActive], 1) == 1,
          notes: (m[KhataCols.notes] ?? '').toString().trim(),
        );
        final exId = existingKhataIds[name.toLowerCase()];
        if (effectiveMerge && exId != null) {
          masterBatch.update(DbTables.khatas, khata.toMap()..remove(KhataCols.id), where: '${KhataCols.id} = ?', whereArgs: [exId]);
        } else {
          masterBatch.insert(DbTables.khatas, khata.toMap()..remove(KhataCols.id), conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }

      // 2. Machines
      final seenMachines = <String>{};
      for (final raw in _pickList(data, [BackupKeys.machines])) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final mNo = (m[MachineCols.machineNo] ?? m['machineNo'] ?? '').toString().trim().toUpperCase();
        if (mNo.isEmpty) continue;
        final khata = DbSchema.canonicalKhataName(
          (m[MachineCols.khataName] ?? m['account_name'] ?? m['accountName'] ?? '').toString(),
        );
        if (khata.isEmpty) continue;
        final mk = '${khata.toLowerCase()}|$mNo';
        if (!seenMachines.add(mk)) continue;
        final machine = MachineUnit(
          machineNo: mNo,
          name: (m[MachineCols.name] ?? mNo).toString().trim(),
          khataName: khata,
          headCapacity: _toInt(m[MachineCols.headCapacity], 12),
          defaultOperator: (m[MachineCols.defaultOperator] ?? '').toString().trim(),
          isActive: _toInt(m[MachineCols.isActive], 1) == 1,
          notes: (m[MachineCols.notes] ?? '').toString().trim(),
        );
        final exId = existingMachineIds[mk];
        if (effectiveMerge && exId != null) {
          masterBatch.update(DbTables.machines, machine.toMap()..remove(MachineCols.id), where: '${MachineCols.id} = ?', whereArgs: [exId]);
        } else {
          masterBatch.insert(DbTables.machines, machine.toMap()..remove(MachineCols.id), conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }

      // 3. Operators (filter out non-operator legacy staff if role is present and not operator)
      final seenOps = <String>{};
      for (final raw in _pickList(data, [BackupKeys.operators, BackupKeys.legacyEmployees])) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final role = (m['role'] ?? 'Operator').toString().trim().toLowerCase();
        if (role.isNotEmpty && role != 'operator' && role != 'machine operator') {
          continue;
        }
        final name = (m[OperatorCols.name] ?? m['employee_name'] ?? '').toString().trim().toUpperCase();
        if (name.isEmpty) continue;
        seenOps.add(name);
        final rawOp = OperatorProfile.fromMap({
          ...m,
          OperatorCols.name: name,
        });
        final normalizedMachines = rawOp.assignedMachines.map((entry) {
          final parts = entry.split('::');
          if (parts.length == 2) {
            return OperatorProfile.machineKey(DbSchema.canonicalKhataName(parts[0]), parts[1]);
          }
          return entry;
        }).toSet().toList()
          ..sort();
        final op = rawOp.copyWith(assignedMachines: normalizedMachines);
        final exId = existingOpIds[name];
        if (effectiveMerge && exId != null) {
          masterBatch.update(DbTables.operators, op.toMap()..remove(OperatorCols.id), where: '${OperatorCols.id} = ?', whereArgs: [exId]);
        } else {
          masterBatch.insert(DbTables.operators, op.toMap()..remove(OperatorCols.id), conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await masterBatch.commit(noResult: true);

      // 4. Settings
      final rawSettings = data[BackupKeys.settings] ?? data[BackupKeys.legacySettings];
      if (!effectiveMerge) {
        if (rawSettings is Map) {
          final sMap = Map<String, dynamic>.from(rawSettings);
          activePrefs = AppPreferences.fromMap({
            ...sMap,
            SettingsCols.accentColorHex: sMap[SettingsCols.accentColorHex] ?? sMap['theme_color_hex'] ?? '#2563EB',
            SettingsCols.themeMode: sMap[SettingsCols.themeMode] ??
                (_toInt(sMap['is_dark_mode'], 1) == 1 ? 'dark' : 'light'),
            SettingsCols.lowStitchThreshold:
                sMap[SettingsCols.lowStitchThreshold] ?? sMap['low_production_stitch_threshold'] ?? 300000,
            SettingsCols.editPin: sMap[SettingsCols.editPin] ?? sMap['edit_password'] ?? '1234',
          });
        } else {
          activePrefs = const AppPreferences();
        }
        await txn.insert(DbTables.settings, activePrefs.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }

      // 5. Production Entries (normalize legacy emb_cal keys & slot deduplication)
      final seenSlots = <String>{};
      final seenSamples = <String>{};
      if (effectiveMerge) {
        final curRows = await txn.query(DbTables.production);
        for (final r in curRows) {
          final existing = ProductionEntry.fromMap(r);
          if (existing.isSample) {
            seenSamples.add(
              '${existing.slotKey}|${existing.designNo.toUpperCase()}|${existing.calculationMethod}|${existing.totalStitch}|${existing.meter.toStringAsFixed(2)}|${existing.operatorName.toUpperCase()}',
            );
          } else {
            seenSlots.add(existing.slotKey);
          }
        }
      }

      final prodBatch = txn.batch();
      final autoMasterBatch = txn.batch();
      var hasAutoMasters = false;
      for (final raw in _pickList(data, [
        BackupKeys.production,
        BackupKeys.legacyProduction,
        BackupKeys.legacyRecords,
        'entries',
        'rows',
        'production',
      ])) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final khata = DbSchema.canonicalKhataName(
          (m[ProductionCols.khataName] ?? m['account_name'] ?? m['accountName'] ?? '').toString(),
        );
        final mNo = (m[ProductionCols.machineNo] ?? m['machineNo'] ?? '').toString().trim().toUpperCase();
        if (khata.isEmpty || mNo.isEmpty) continue;

        final kLow = khata.toLowerCase();
        if (!seenKhatas.contains(kLow) && !existingKhataIds.containsKey(kLow)) {
          seenKhatas.add(kLow);
          hasAutoMasters = true;
          autoMasterBatch.insert(
            DbTables.khatas,
            KhataAccount(name: khata).toMap()..remove(KhataCols.id),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        final mk = '$kLow|$mNo';
        if (!seenMachines.contains(mk) && !existingMachineIds.containsKey(mk)) {
          seenMachines.add(mk);
          hasAutoMasters = true;
          autoMasterBatch.insert(
            DbTables.machines,
            MachineUnit(
              machineNo: mNo,
              name: mNo,
              khataName: khata,
              headCapacity: _toInt(m[ProductionCols.heads], 12),
            ).toMap()
              ..remove(MachineCols.id),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        final opName = (m[ProductionCols.operatorName] ?? m['operatorName'] ?? '').toString().trim().toUpperCase();
        if (opName.isNotEmpty &&
            opName != 'NONE' &&
            !seenOps.contains(opName) &&
            !existingOpIds.containsKey(opName)) {
          seenOps.add(opName);
          hasAutoMasters = true;
          autoMasterBatch.insert(
            DbTables.operators,
            OperatorProfile(
              name: opName,
              assignedMachines: [OperatorProfile.machineKey(khata, mNo)],
            ).toMap()
              ..remove(OperatorCols.id),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }

        final parsedDate = DateParseUtils.parseFlexible((m[ProductionCols.date] ?? '').toString()) ?? DateTime.now();
        final rawShift = (m[ProductionCols.shift] ?? 'Day').toString().trim().toLowerCase();
        final shift = rawShift == 'night' ? 'Night' : 'Day';
        final rawMethod = (m[ProductionCols.calcMethod] ?? m['calculationMethod'] ?? ProductionEntry.methodStitch).toString().trim();
        final calcMethod = rawMethod.toLowerCase().contains('meter')
            ? ProductionEntry.methodMeter
            : ProductionEntry.methodStitch;
        final meter = _toDouble(m[ProductionCols.meter], 0.0);
        final stitch = _toInt(m[ProductionCols.totalStitch] ?? m['totalStitch'], 0);
        final notes = (m[ProductionCols.notes] ?? '').toString().trim();
        final explicitBreakdown = _toInt(m[ProductionCols.isBreakdown] ?? m['isBreakdown'], 0) == 1;
        final isBreakdown = explicitBreakdown ||
            (calcMethod == ProductionEntry.methodStitch &&
                stitch == 0 &&
                meter <= 0 &&
                (notes.toUpperCase().contains('OFF') || notes.toUpperCase().contains('BANDH')));
        final isSample = _toInt(m[ProductionCols.isSample] ?? m['isSample'], 0) == 1;
        final heads = _toInt(m[ProductionCols.heads], 12);
        final rate = _toDouble(m[ProductionCols.rate], 1.25);
        final calc = CalculationEngine.calculate(
          totalStitch: stitch,
          rate: rate,
          heads: heads,
          stitchDivider: activePrefs.stitchDivider,
          formulaMode: activePrefs.stitchFormulaMode,
          calculationMethod: calcMethod,
          meter: meter,
          isBreakdown: isBreakdown,
        );

        final entry = ProductionEntry(
          date: parsedDate,
          createdAt: DateTime.tryParse((m[ProductionCols.createdAt] ?? m['createdAt'] ?? '').toString()) ?? parsedDate,
          khataName: khata,
          machineNo: mNo,
          shift: shift,
          operatorName: (m[ProductionCols.operatorName] ?? m['operatorName'] ?? '').toString().trim().toUpperCase(),
          frame: (m[ProductionCols.frame] ?? '').toString().trim(),
          threadBreakCount: _toInt(m[ProductionCols.threadBreak] ?? m['threadBreakingCount'], 0),
          totalStitch: (isBreakdown || calcMethod == ProductionEntry.methodMeter) ? 0 : stitch,
          finalStitch: _toDouble(m[ProductionCols.finalStitch], 0.0) > 0
              ? _toDouble(m[ProductionCols.finalStitch], 0.0)
              : calc.finalStitch,
          designNo: (m[ProductionCols.designNo] ?? m['designNo'] ?? '').toString().trim().toUpperCase(),
          embTime: (m[ProductionCols.embTime] ?? m['embDesignTime'] ?? '00:00').toString().trim(),
          calculationMethod: calcMethod,
          meter: meter,
          itemType: (m[ProductionCols.itemType] ?? m['itemType'] ?? '').toString().trim().toUpperCase(),
          heads: heads,
          rate: rate,
          amount: _toDouble(m[ProductionCols.amount], 0.0) > 0
              ? _toDouble(m[ProductionCols.amount], 0.0)
              : calc.baseAmount,
          finalAmount: _toDouble(m[ProductionCols.finalAmount], 0.0) > 0
              ? _toDouble(m[ProductionCols.finalAmount], 0.0)
              : calc.finalAmount,
          isBreakdown: isBreakdown,
          isSample: isSample,
          notes: notes,
        );

        if (isSample) {
          final smpKey =
              '${entry.slotKey}|${entry.designNo.toUpperCase()}|${entry.calculationMethod}|${entry.totalStitch}|${entry.meter.toStringAsFixed(2)}|${entry.operatorName.toUpperCase()}';
          if (!seenSamples.add(smpKey)) continue;
        } else if (!seenSlots.add(entry.slotKey)) {
          continue;
        }
        prodBatch.insert(DbTables.production, entry.toMap()..remove(ProductionCols.id));
      }
      if (hasAutoMasters) {
        await autoMasterBatch.commit(noResult: true);
      }
      await prodBatch.commit(noResult: true);

      // 6. Trash items: replace on Full Overwrite, deduplicated merge on Smart Merge
      final existingTrashByDate = <String>{};
      final existingTrashByPayload = <String>{};
      if (effectiveMerge) {
        for (final r in await txn.query(DbTables.trash)) {
          final eType = (r[TrashCols.entryType] ?? '').toString();
          final ttl = (r[TrashCols.title] ?? '').toString();
          final delAt = (r[TrashCols.deletedAt] ?? '').toString().trim();
          final pStr = (r[TrashCols.payload] ?? '').toString();
          if (delAt.isNotEmpty) existingTrashByDate.add('$eType|$ttl|$delAt');
          existingTrashByPayload.add('$eType|$ttl|$pStr');
        }
      }
      final trashBatch = txn.batch();
      for (final raw in _pickList(data, [BackupKeys.trash])) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw)..remove(TrashCols.id);
        final payloadStr = (m[TrashCols.payload] ?? '').toString();
        if (payloadStr.trim().isEmpty) continue;
        final entryType = (m[TrashCols.entryType] ?? DbTables.production).toString();
        final title = (m[TrashCols.title] ?? 'Deleted Entry').toString();
        final rawDeletedAt = (m[TrashCols.deletedAt] ?? '').toString().trim();
        final pKey = '$entryType|$title|$payloadStr';
        if (effectiveMerge) {
          if (rawDeletedAt.isNotEmpty) {
            final dKey = '$entryType|$title|$rawDeletedAt';
            if (!existingTrashByDate.add(dKey)) continue;
            existingTrashByPayload.add(pKey);
          } else {
            if (!existingTrashByPayload.add(pKey)) continue;
          }
        }
        trashBatch.insert(DbTables.trash, {
          TrashCols.entryType: entryType,
          TrashCols.title: title,
          TrashCols.payload: payloadStr,
          TrashCols.deletedAt: rawDeletedAt.isNotEmpty ? rawDeletedAt : DateTime.now().toIso8601String(),
        });
      }
      await trashBatch.commit(noResult: true);

      // 7. Auth settings (Full Overwrite only so Smart Merge never clobbers auth)
      if (!effectiveMerge) {
        for (final raw in _pickList(data, [BackupKeys.auth])) {
          if (raw is! Map) continue;
          final k = (raw[AuthCols.key] ?? '').toString();
          final v = (raw[AuthCols.value] ?? '').toString();
          if (k.isEmpty || k == 'auth_session_v1') continue;
          await txn.insert(
            DbTables.auth,
            {AuthCols.key: k, AuthCols.value: v},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });
  }
}

