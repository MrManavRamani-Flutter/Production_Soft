import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../models/app_preferences.dart';
import '../../models/khata_account.dart';
import '../../models/machine_unit.dart';
import '../../models/operator_profile.dart';
import '../../models/production_entry.dart';
import '../utils/date_parse_utils.dart';
import 'schema/db_schema.dart';
import 'trash_helper.dart';

/// Singleton SQLite database manager for Production Pulse.
/// Every SQL statement strictly references [DbTables] and typed column classes.
class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  Database? _db;
  Future<Database>? _openFuture;
  String? _overridePath;

  /// When `true` (Mobile Viewer), direct local mutations throw [StateError].
  /// Google Drive sync restores temporarily bypass this via [runAllowingRestore].
  bool isReadOnlyMode = false;

  void _assertWritable() {
    if (isReadOnlyMode) {
      throw StateError('Database is in Read-Only mode on Mobile Viewer.');
    }
  }

  /// Allows unit tests to isolate database storage into a temporary directory.
  void configureTestPath(String? path) {
    _overridePath = path;
  }

  Future<void> closeForTest() async {
    if (_openFuture != null) {
      try {
        await _openFuture;
      } catch (_) {}
      _openFuture = null;
    }
    await _db?.close();
    _db = null;
  }

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    final inflight = _openFuture;
    if (inflight != null) return inflight;
    final future = _openDatabase();
    _openFuture = future;
    try {
      _db = await future;
      return _db!;
    } finally {
      _openFuture = null;
    }
  }

  Future<Database> _openDatabase() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    final String dbPath;
    if (_overridePath != null) {
      dbPath = _overridePath!;
    } else {
      final dir = await getApplicationSupportDirectory();
      if (!await dir.exists()) await dir.create(recursive: true);
      dbPath = p.join(dir.path, DbSchema.databaseFileName);
    }

    return openDatabase(
      dbPath,
      version: DbSchema.databaseVersion,
      onConfigure: (db) async {
        try {
          await db.rawQuery('PRAGMA journal_mode = WAL');
          await db.execute('PRAGMA synchronous = NORMAL');
        } catch (_) {}
      },
      onCreate: (db, _) => _createTables(db),
      onUpgrade: (db, _, __) => _createTables(db),
      onOpen: (db) => _normalizeAndMergeKhatas(db),
    );
  }

  Future<void> _createTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbTables.auth} (
        ${AuthCols.key} TEXT PRIMARY KEY,
        ${AuthCols.value} TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbTables.khatas} (
        ${KhataCols.id} INTEGER PRIMARY KEY AUTOINCREMENT,
        ${KhataCols.name} TEXT NOT NULL UNIQUE,
        ${KhataCols.area} TEXT DEFAULT '',
        ${KhataCols.displayOrder} INTEGER NOT NULL DEFAULT 0,
        ${KhataCols.colorHex} TEXT NOT NULL DEFAULT '#2563EB',
        ${KhataCols.isActive} INTEGER NOT NULL DEFAULT 1,
        ${KhataCols.notes} TEXT DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbTables.machines} (
        ${MachineCols.id} INTEGER PRIMARY KEY AUTOINCREMENT,
        ${MachineCols.machineNo} TEXT NOT NULL,
        ${MachineCols.name} TEXT DEFAULT '',
        ${MachineCols.khataName} TEXT NOT NULL,
        ${MachineCols.headCapacity} INTEGER NOT NULL DEFAULT 12,
        ${MachineCols.defaultOperator} TEXT DEFAULT '',
        ${MachineCols.isActive} INTEGER NOT NULL DEFAULT 1,
        ${MachineCols.notes} TEXT DEFAULT '',
        UNIQUE(${MachineCols.khataName}, ${MachineCols.machineNo})
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbTables.operators} (
        ${OperatorCols.id} INTEGER PRIMARY KEY AUTOINCREMENT,
        ${OperatorCols.name} TEXT NOT NULL UNIQUE,
        ${OperatorCols.phone} TEXT DEFAULT '',
        ${OperatorCols.gender} TEXT DEFAULT 'Male',
        ${OperatorCols.assignedMachines} TEXT DEFAULT '[]',
        ${OperatorCols.isActive} INTEGER NOT NULL DEFAULT 1,
        ${OperatorCols.notes} TEXT DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbTables.production} (
        ${ProductionCols.id} INTEGER PRIMARY KEY AUTOINCREMENT,
        ${ProductionCols.date} TEXT NOT NULL,
        ${ProductionCols.createdAt} TEXT NOT NULL,
        ${ProductionCols.khataName} TEXT NOT NULL,
        ${ProductionCols.machineNo} TEXT NOT NULL,
        ${ProductionCols.shift} TEXT NOT NULL,
        ${ProductionCols.operatorName} TEXT DEFAULT '',
        ${ProductionCols.frame} TEXT DEFAULT '',
        ${ProductionCols.threadBreak} INTEGER NOT NULL DEFAULT 0,
        ${ProductionCols.totalStitch} INTEGER NOT NULL DEFAULT 0,
        ${ProductionCols.finalStitch} REAL NOT NULL DEFAULT 0.0,
        ${ProductionCols.designNo} TEXT DEFAULT '',
        ${ProductionCols.embTime} TEXT DEFAULT '00:00',
        ${ProductionCols.calcMethod} TEXT NOT NULL DEFAULT 'Stitch',
        ${ProductionCols.meter} REAL NOT NULL DEFAULT 0.0,
        ${ProductionCols.itemType} TEXT DEFAULT '',
        ${ProductionCols.heads} INTEGER NOT NULL DEFAULT 12,
        ${ProductionCols.rate} REAL NOT NULL DEFAULT 1.25,
        ${ProductionCols.amount} REAL NOT NULL DEFAULT 0.0,
        ${ProductionCols.finalAmount} REAL NOT NULL DEFAULT 0.0,
        ${ProductionCols.isBreakdown} INTEGER NOT NULL DEFAULT 0,
        ${ProductionCols.isSample} INTEGER NOT NULL DEFAULT 0,
        ${ProductionCols.notes} TEXT DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbTables.settings} (
        ${SettingsCols.id} INTEGER PRIMARY KEY,
        ${SettingsCols.companyName} TEXT NOT NULL DEFAULT 'Production Pulse',
        ${SettingsCols.currencySymbol} TEXT NOT NULL DEFAULT '₹',
        ${SettingsCols.stitchDivider} REAL NOT NULL DEFAULT 1000.0,
        ${SettingsCols.stitchFormulaMode} TEXT NOT NULL DEFAULT 'DIVIDE_THEN_MULTIPLY',
        ${SettingsCols.defaultRate} REAL NOT NULL DEFAULT 1.25,
        ${SettingsCols.defaultHeads} INTEGER NOT NULL DEFAULT 12,
        ${SettingsCols.availableRates} TEXT DEFAULT '[]',
        ${SettingsCols.availableHeads} TEXT DEFAULT '[]',
        ${SettingsCols.designItems} TEXT DEFAULT '[]',
        ${SettingsCols.lowStitchThreshold} INTEGER NOT NULL DEFAULT 300000,
        ${SettingsCols.themeMode} TEXT NOT NULL DEFAULT 'dark',
        ${SettingsCols.accentColorHex} TEXT NOT NULL DEFAULT '#2563EB',
        ${SettingsCols.fontScale} REAL NOT NULL DEFAULT 1.0,
        ${SettingsCols.uiDensity} TEXT NOT NULL DEFAULT 'standard',
        ${SettingsCols.borderRadius} REAL NOT NULL DEFAULT 8.0,
        ${SettingsCols.dateFormat} TEXT NOT NULL DEFAULT 'dd-MM-yyyy',
        ${SettingsCols.numberFormat} TEXT NOT NULL DEFAULT 'en_IN',
        ${SettingsCols.editPin} TEXT NOT NULL DEFAULT '1234',
        ${SettingsCols.rankingFields} TEXT DEFAULT '[]',
        ${SettingsCols.pdfColumnsJson} TEXT DEFAULT '',
        ${SettingsCols.hotkeysJson} TEXT DEFAULT '{}'
      )
    ''');

    // Safely migrate existing app_settings tables missing v4/v5 columns
    final settingsInfo = await db.rawQuery('PRAGMA table_info(${DbTables.settings})');
    final existingSettingsCols = settingsInfo.map((r) => (r['name'] ?? '').toString()).toSet();
    if (!existingSettingsCols.contains(SettingsCols.rankingFields)) {
      await db.execute("ALTER TABLE ${DbTables.settings} ADD COLUMN ${SettingsCols.rankingFields} TEXT DEFAULT '[]'");
    }
    if (!existingSettingsCols.contains(SettingsCols.pdfColumnsJson)) {
      await db.execute("ALTER TABLE ${DbTables.settings} ADD COLUMN ${SettingsCols.pdfColumnsJson} TEXT DEFAULT ''");
    }
    if (!existingSettingsCols.contains(SettingsCols.hotkeysJson)) {
      await db.execute("ALTER TABLE ${DbTables.settings} ADD COLUMN ${SettingsCols.hotkeysJson} TEXT DEFAULT '{}'");
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DbTables.trash} (
        ${TrashCols.id} INTEGER PRIMARY KEY AUTOINCREMENT,
        ${TrashCols.entryType} TEXT NOT NULL,
        ${TrashCols.title} TEXT NOT NULL,
        ${TrashCols.payload} TEXT NOT NULL,
        ${TrashCols.deletedAt} TEXT NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_prod_date ON ${DbTables.production}(${ProductionCols.date})',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_prod_slot ON ${DbTables.production}(${ProductionCols.khataName}, ${ProductionCols.machineNo}, ${ProductionCols.shift})',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_prod_op ON ${DbTables.production}(${ProductionCols.operatorName})',
    );

    await _normalizeAndMergeKhatas(db);
  }

  /// Ensures `400` / `400 Area` -> `400`, `250` / `250 Area` -> `250`, and `Beads Khatu` -> `Beads`
  /// are merged cleanly across khatas, machines, operators, and production entries.
  Future<void> _normalizeAndMergeKhatas(Database db) async {
    final kRows = await db.query(
      DbTables.khatas,
      orderBy: '${KhataCols.displayOrder} ASC, ${KhataCols.id} ASC',
    );
    final needsKhataFix = kRows.any((r) {
      final name = (r[KhataCols.name] ?? '').toString();
      return DbSchema.canonicalKhataName(name) != name;
    });

    final mRows = await db.query(DbTables.machines);
    final needsMachineFix = mRows.any((r) {
      final k = (r[MachineCols.khataName] ?? '').toString();
      return DbSchema.canonicalKhataName(k) != k;
    });

    final pRows = await db.rawQuery(
      'SELECT DISTINCT ${ProductionCols.khataName} FROM ${DbTables.production}',
    );
    final needsProdFix = pRows.any((r) {
      final k = (r[ProductionCols.khataName] ?? '').toString();
      return DbSchema.canonicalKhataName(k) != k;
    });

    final oRows = await db.query(DbTables.operators);
    final needsOpFix = oRows.any((r) {
      final raw = (r[OperatorCols.assignedMachines] ?? '').toString();
      return raw.toLowerCase().contains('area::') || raw.toLowerCase().contains('khatu::');
    });

    if (!needsKhataFix && !needsMachineFix && !needsProdFix && !needsOpFix) return;

    await db.transaction((txn) async {
      // 1. Merge Khatas (delete duplicates before renaming to satisfy UNIQUE constraint)
      if (needsKhataFix) {
        final keptByCanonical = <String, int>{};
        final toDelete = <int>[];
        final toUpdate = <(int, String)>[];
        for (final r in kRows) {
          final id = (r[KhataCols.id] as num).toInt();
          final rawName = (r[KhataCols.name] ?? '').toString();
          final canonical = DbSchema.canonicalKhataName(rawName);
          final key = canonical.toLowerCase();
          if (!keptByCanonical.containsKey(key)) {
            keptByCanonical[key] = id;
            if (rawName != canonical) {
              toUpdate.add((id, canonical));
            }
          } else {
            toDelete.add(id);
          }
        }
        for (final id in toDelete) {
          await txn.delete(DbTables.khatas, where: '${KhataCols.id} = ?', whereArgs: [id]);
        }
        for (final u in toUpdate) {
          await txn.update(
            DbTables.khatas,
            {KhataCols.name: u.$2},
            where: '${KhataCols.id} = ?',
            whereArgs: [u.$1],
          );
        }
      }

      // 2. Merge / Normalize Machines (delete duplicates before renaming)
      if (needsMachineFix) {
        final seenMachines = <String>{};
        final toDelete = <int>[];
        final toUpdate = <(int, String)>[];
        for (final r in mRows) {
          final id = (r[MachineCols.id] as num).toInt();
          final rawKhata = (r[MachineCols.khataName] ?? '').toString();
          final canonical = DbSchema.canonicalKhataName(rawKhata);
          final mNo = (r[MachineCols.machineNo] ?? '').toString().trim().toUpperCase();
          final key = '${canonical.toLowerCase()}|$mNo';
          if (seenMachines.add(key)) {
            if (rawKhata != canonical) {
              toUpdate.add((id, canonical));
            }
          } else {
            toDelete.add(id);
          }
        }
        for (final id in toDelete) {
          await txn.delete(DbTables.machines, where: '${MachineCols.id} = ?', whereArgs: [id]);
        }
        for (final u in toUpdate) {
          await txn.update(
            DbTables.machines,
            {MachineCols.khataName: u.$2},
            where: '${MachineCols.id} = ?',
            whereArgs: [u.$1],
          );
        }
      }

      // 3. Normalize Production Entries
      if (needsProdFix) {
        for (final r in pRows) {
          final rawKhata = (r[ProductionCols.khataName] ?? '').toString();
          final canonical = DbSchema.canonicalKhataName(rawKhata);
          if (rawKhata != canonical) {
            await txn.update(
              DbTables.production,
              {ProductionCols.khataName: canonical},
              where: '${ProductionCols.khataName} = ?',
              whereArgs: [rawKhata],
            );
          }
        }
      }

      // 4. Normalize Operator Assigned Machines
      if (needsOpFix) {
        for (final r in oRows) {
          final id = (r[OperatorCols.id] as num).toInt();
          final op = OperatorProfile.fromMap(r);
          final normalized = op.assignedMachines.map((m) {
            final parts = m.split('::');
            if (parts.length == 2) {
              return OperatorProfile.machineKey(
                DbSchema.canonicalKhataName(parts[0]),
                parts[1],
              );
            }
            return m;
          }).toSet().toList()
            ..sort();
          await txn.update(
            DbTables.operators,
            {OperatorCols.assignedMachines: jsonEncode(normalized)},
            where: '${OperatorCols.id} = ?',
            whereArgs: [id],
          );
        }
      }
    });
  }

  /// Seeds real production data from bundled asset on first launch when DB is empty.
  Future<bool> seedInitialRealDataIfEmpty(
    Future<void> Function(String json) restoreFn,
  ) async {
    final db = await database;
    final khataRows = await db.rawQuery('SELECT COUNT(*) as c FROM ${DbTables.khatas}');
    final prodRows = await db.rawQuery('SELECT COUNT(*) as c FROM ${DbTables.production}');
    final kCount = (khataRows.first['c'] as num?)?.toInt() ?? 0;
    final pCount = (prodRows.first['c'] as num?)?.toInt() ?? 0;
    if (kCount > 0 || pCount > 0) return false;

    try {
      final seedJson = await rootBundle.loadString('assets/data/real_production_seed.json');
      if (seedJson.trim().isNotEmpty) {
        await restoreFn(seedJson);
        return true;
      }
    } catch (_) {
      // Fallback if running in unit tests without Flutter asset bundle
      final file = File('assets/data/real_production_seed.json');
      if (await file.exists()) {
        await restoreFn(await file.readAsString());
        return true;
      }
    }
    return false;
  }

  // --- Khatas ---
  Future<List<KhataAccount>> getKhatas({List<String>? allowedKhatas}) async {
    final db = await database;
    if (allowedKhatas != null) {
      final norm = allowedKhatas.map((k) => k.trim().toLowerCase()).where((k) => k.isNotEmpty).toList();
      if (norm.isEmpty) return const [];
      final placeholders = List.filled(norm.length, '?').join(', ');
      final rows = await db.query(
        DbTables.khatas,
        where: 'LOWER(${KhataCols.name}) IN ($placeholders)',
        whereArgs: norm,
        orderBy: '${KhataCols.displayOrder} ASC, ${KhataCols.name} ASC',
      );
      return rows.map(KhataAccount.fromMap).toList();
    }
    final rows = await db.query(
      DbTables.khatas,
      orderBy: '${KhataCols.displayOrder} ASC, ${KhataCols.name} ASC',
    );
    return rows.map(KhataAccount.fromMap).toList();
  }

  Future<int> saveKhata(KhataAccount khata) async {
    _assertWritable();
    final db = await database;
    final cleanName = DbSchema.canonicalKhataName(khata.name.replaceAll(RegExp(r'\s+'), ' ').trim());
    final cleanKhata = khata.copyWith(name: cleanName);
    final map = cleanKhata.toMap();
    if (cleanKhata.id == null) {
      final ex = await db.query(
        DbTables.khatas,
        where: 'LOWER(${KhataCols.name}) = LOWER(?)',
        whereArgs: [cleanName],
        limit: 1,
      );
      if (ex.isNotEmpty) {
        final existingId = (ex.first[KhataCols.id] as num).toInt();
        await db.update(DbTables.khatas, map, where: '${KhataCols.id} = ?', whereArgs: [existingId]);
        return existingId;
      }
      return db.insert(DbTables.khatas, map);
    }
    final conflict = await db.query(
      DbTables.khatas,
      where: 'LOWER(${KhataCols.name}) = LOWER(?) AND ${KhataCols.id} != ?',
      whereArgs: [cleanName, cleanKhata.id],
      limit: 1,
    );
    if (conflict.isNotEmpty) {
      throw StateError('Khata "$cleanName" already exists.');
    }
    await db.transaction((txn) async {
      final oldRows = await txn.query(
        DbTables.khatas,
        where: '${KhataCols.id} = ?',
        whereArgs: [cleanKhata.id],
        limit: 1,
      );
      final opRows = await txn.query(DbTables.operators);
      await txn.update(DbTables.khatas, map, where: '${KhataCols.id} = ?', whereArgs: [cleanKhata.id]);
      if (oldRows.isNotEmpty) {
        final oldName = (oldRows.first[KhataCols.name] ?? '').toString().trim();
        final newName = cleanName;
        if (oldName.isNotEmpty && oldName != newName) {
          await txn.update(
            DbTables.machines,
            {MachineCols.khataName: newName},
            where: 'LOWER(${MachineCols.khataName}) = LOWER(?)',
            whereArgs: [oldName],
          );
          await txn.update(
            DbTables.production,
            {ProductionCols.khataName: newName},
            where: 'LOWER(${ProductionCols.khataName}) = LOWER(?)',
            whereArgs: [oldName],
          );
          final oldPrefix = '${oldName.toLowerCase()}::';
          for (final r in opRows) {
            final op = OperatorProfile.fromMap(r);
            if (op.assignedMachines.any((k) => k.trim().toLowerCase().startsWith(oldPrefix))) {
              final updated = op.assignedMachines.map((k) {
                final parts = k.split('::');
                if (parts.length == 2 && parts[0].trim().toLowerCase() == oldName.toLowerCase()) {
                  return OperatorProfile.machineKey(newName, parts[1]);
                }
                return k;
              }).toSet().toList()
                ..sort();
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
    });
    return khata.id!;
  }

  Future<({int machines, int entries})> deleteKhata(
    int id, {
    bool deleteMachines = false,
    bool deleteProductionEntries = false,
  }) async {
    _assertWritable();
    final db = await database;
    var removedMachines = 0;
    var removedEntries = 0;
    await db.transaction((txn) async {
      final rows = await txn.query(
        DbTables.khatas,
        where: '${KhataCols.id} = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final khata = KhataAccount.fromMap(rows.first);
      final khataName = khata.name.trim();

      if (deleteMachines && khataName.isNotEmpty) {
        final mRows = await txn.query(
          DbTables.machines,
          where: 'LOWER(TRIM(${MachineCols.khataName})) = LOWER(?)',
          whereArgs: [khataName],
        );
        for (final r in mRows) {
          final m = MachineUnit.fromMap(r);
          await moveMachineToTrashInTxn(txn, m, deleteProductionEntries: false);
          removedMachines++;
        }
      }

      if (deleteProductionEntries && khataName.isNotEmpty) {
        removedEntries = await moveProductionEntriesToTrashInTxn(txn, khataName: khataName);
      }

      final parts = <String>[
        if (removedMachines > 0) '$removedMachines machines',
        if (removedEntries > 0) '$removedEntries entries',
      ];
      final suffix = parts.isEmpty ? '' : ' (+${parts.join(', ')})';
      await txn.insert(DbTables.trash, {
        TrashCols.entryType: DbTables.khatas,
        TrashCols.title: 'Khata • $khataName$suffix',
        TrashCols.payload: jsonEncode(khata.toMap()..remove(KhataCols.id)),
        TrashCols.deletedAt: DateTime.now().toIso8601String(),
      });
      await txn.delete(DbTables.khatas, where: '${KhataCols.id} = ?', whereArgs: [id]);
    });
    return (machines: removedMachines, entries: removedEntries);
  }

  // --- Machines ---
  Future<List<MachineUnit>> getMachines({List<String>? allowedKhatas}) async {
    final db = await database;
    if (allowedKhatas != null) {
      final norm = allowedKhatas.map((k) => k.trim().toLowerCase()).where((k) => k.isNotEmpty).toList();
      if (norm.isEmpty) return const [];
      final placeholders = List.filled(norm.length, '?').join(', ');
      final rows = await db.query(
        DbTables.machines,
        where: 'LOWER(${MachineCols.khataName}) IN ($placeholders)',
        whereArgs: norm,
        orderBy: '${MachineCols.khataName} ASC, ${MachineCols.machineNo} ASC',
      );
      return rows.map(MachineUnit.fromMap).toList();
    }
    final rows = await db.query(
      DbTables.machines,
      orderBy: '${MachineCols.khataName} ASC, ${MachineCols.machineNo} ASC',
    );
    return rows.map(MachineUnit.fromMap).toList();
  }

  Future<int> saveMachine(MachineUnit machine) async {
    _assertWritable();
    final db = await database;
    final cleanKhata = DbSchema.canonicalKhataName(machine.khataName.replaceAll(RegExp(r'\s+'), ' ').trim());
    final cleanNo = machine.machineNo.replaceAll(RegExp(r'\s+'), ' ').trim().toUpperCase();
    final cleanMachine = machine.copyWith(khataName: cleanKhata, machineNo: cleanNo);
    final map = cleanMachine.toMap();
    if (cleanMachine.id == null) {
      final ex = await db.query(
        DbTables.machines,
        where: 'LOWER(${MachineCols.khataName}) = LOWER(?) AND UPPER(${MachineCols.machineNo}) = ?',
        whereArgs: [cleanKhata, cleanNo],
        limit: 1,
      );
      if (ex.isNotEmpty) {
        final existingId = (ex.first[MachineCols.id] as num).toInt();
        await db.update(DbTables.machines, map, where: '${MachineCols.id} = ?', whereArgs: [existingId]);
        return existingId;
      }
      return db.insert(DbTables.machines, map);
    }
    final conflict = await db.query(
      DbTables.machines,
      where: 'LOWER(${MachineCols.khataName}) = LOWER(?) AND UPPER(${MachineCols.machineNo}) = ? AND ${MachineCols.id} != ?',
      whereArgs: [cleanKhata, cleanNo, cleanMachine.id],
      limit: 1,
    );
    if (conflict.isNotEmpty) {
      throw StateError('Machine "$cleanNo" already exists in Khata "$cleanKhata".');
    }
    await db.transaction((txn) async {
      final oldRows = await txn.query(
        DbTables.machines,
        where: '${MachineCols.id} = ?',
        whereArgs: [cleanMachine.id],
        limit: 1,
      );
      final opRows = await txn.query(DbTables.operators);
      await txn.update(DbTables.machines, map, where: '${MachineCols.id} = ?', whereArgs: [cleanMachine.id]);
      if (oldRows.isNotEmpty) {
        final oldKhata = (oldRows.first[MachineCols.khataName] ?? '').toString().trim();
        final oldNoRaw = (oldRows.first[MachineCols.machineNo] ?? '').toString().trim();
        final newKhata = cleanKhata;
        final newNo = cleanNo;
        if (oldKhata.isNotEmpty && oldNoRaw.isNotEmpty && (oldKhata != newKhata || oldNoRaw != newNo)) {
          await txn.update(
            DbTables.production,
            {ProductionCols.khataName: newKhata, ProductionCols.machineNo: newNo},
            where: 'LOWER(${ProductionCols.khataName}) = LOWER(?) AND UPPER(${ProductionCols.machineNo}) = UPPER(?)',
            whereArgs: [oldKhata, oldNoRaw],
          );
          final oldKey = OperatorProfile.machineKey(oldKhata, oldNoRaw).toLowerCase();
          final newKey = OperatorProfile.machineKey(newKhata, newNo);
          for (final r in opRows) {
            final op = OperatorProfile.fromMap(r);
            if (op.assignedMachines.any((k) => k.trim().toLowerCase() == oldKey)) {
              final updated = op.assignedMachines
                  .map((k) => k.trim().toLowerCase() == oldKey ? newKey : k)
                  .toSet()
                  .toList()
                ..sort();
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
    });
    return machine.id!;
  }

  Future<int> deleteMachine(int id, {bool deleteProductionEntries = false}) async {
    _assertWritable();
    final db = await database;
    var removedEntries = 0;
    await db.transaction((txn) async {
      final rows = await txn.query(
        DbTables.machines,
        where: '${MachineCols.id} = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return;
      removedEntries = await moveMachineToTrashInTxn(
        txn,
        MachineUnit.fromMap(rows.first),
        deleteProductionEntries: deleteProductionEntries,
      );
    });
    return removedEntries;
  }

  // --- Operators ---
  Future<List<OperatorProfile>> getOperators() async {
    final db = await database;
    final rows = await db.query(DbTables.operators, orderBy: '${OperatorCols.name} ASC');
    return rows.map(OperatorProfile.fromMap).toList();
  }

  Future<int> saveOperator(OperatorProfile op) async {
    _assertWritable();
    final db = await database;
    final cleanOpName = op.name.replaceAll(RegExp(r'\s+'), ' ').trim().toUpperCase();
    final cleanOp = op.copyWith(name: cleanOpName);
    final map = cleanOp.toMap();
    if (cleanOp.id == null) {
      final ex = await db.query(
        DbTables.operators,
        where: 'UPPER(${OperatorCols.name}) = UPPER(?)',
        whereArgs: [cleanOpName],
        limit: 1,
      );
      if (ex.isNotEmpty) {
        final existingId = (ex.first[OperatorCols.id] as num).toInt();
        await db.update(DbTables.operators, map, where: '${OperatorCols.id} = ?', whereArgs: [existingId]);
        return existingId;
      }
      return db.insert(DbTables.operators, map);
    }
    final conflict = await db.query(
      DbTables.operators,
      where: 'UPPER(${OperatorCols.name}) = UPPER(?) AND ${OperatorCols.id} != ?',
      whereArgs: [cleanOpName, cleanOp.id],
      limit: 1,
    );
    if (conflict.isNotEmpty) {
      throw StateError('Operator "$cleanOpName" already exists.');
    }
    await db.transaction((txn) async {
      final oldRows = await txn.query(
        DbTables.operators,
        where: '${OperatorCols.id} = ?',
        whereArgs: [cleanOp.id],
        limit: 1,
      );
      await txn.update(DbTables.operators, map, where: '${OperatorCols.id} = ?', whereArgs: [op.id]);
      if (oldRows.isNotEmpty) {
        final oldName = (oldRows.first[OperatorCols.name] ?? '').toString().trim();
        final newName = op.name.trim().toUpperCase();
        if (oldName.isNotEmpty && newName.isNotEmpty && oldName != newName) {
          await txn.update(
            DbTables.production,
            {ProductionCols.operatorName: newName},
            where: 'UPPER(${ProductionCols.operatorName}) = UPPER(?)',
            whereArgs: [oldName],
          );
          await txn.update(
            DbTables.machines,
            {MachineCols.defaultOperator: newName},
            where: 'UPPER(${MachineCols.defaultOperator}) = UPPER(?)',
            whereArgs: [oldName],
          );
        }
      }
    });
    return op.id!;
  }

  Future<int> deleteOperator(int id, {bool deleteProductionEntries = false}) async {
    _assertWritable();
    final db = await database;
    var removedEntries = 0;
    await db.transaction((txn) async {
      final rows = await txn.query(
        DbTables.operators,
        where: '${OperatorCols.id} = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return;
      removedEntries = await moveOperatorToTrashInTxn(
        txn,
        OperatorProfile.fromMap(rows.first),
        deleteProductionEntries: deleteProductionEntries,
      );
    });
    return removedEntries;
  }

  // --- Production Entries ---
  Future<List<ProductionEntry>> getProductionEntries({List<String>? allowedKhatas}) async {
    final db = await database;
    if (allowedKhatas != null) {
      final norm = allowedKhatas.map((k) => k.trim().toLowerCase()).where((k) => k.isNotEmpty).toList();
      if (norm.isEmpty) return const [];
      final placeholders = List.filled(norm.length, '?').join(', ');
      final rows = await db.query(
        DbTables.production,
        where: 'LOWER(${ProductionCols.khataName}) IN ($placeholders)',
        whereArgs: norm,
        orderBy: '${ProductionCols.date} DESC, ${ProductionCols.khataName} ASC, ${ProductionCols.machineNo} ASC, ${ProductionCols.id} DESC',
      );
      return rows.map(ProductionEntry.fromMap).toList();
    }
    final rows = await db.query(
      DbTables.production,
      orderBy: '${ProductionCols.date} DESC, ${ProductionCols.khataName} ASC, ${ProductionCols.machineNo} ASC, ${ProductionCols.id} DESC',
    );
    return rows.map(ProductionEntry.fromMap).toList();
  }

  Future<int> saveProductionEntry(ProductionEntry entry) async {
    _assertWritable();
    final db = await database;
    final map = entry.toMap();
    if (entry.id == null) {
      return db.insert(DbTables.production, map);
    }
    await db.update(DbTables.production, map, where: '${ProductionCols.id} = ?', whereArgs: [entry.id]);
    return entry.id!;
  }

  /// Inserts or updates multiple production entries inside a single SQLite transaction batch.
  Future<void> saveProductionEntriesBatch(List<ProductionEntry> entries) async {
    _assertWritable();
    if (entries.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final entry in entries) {
        final map = entry.toMap();
        if (entry.id == null) {
          batch.insert(DbTables.production, map);
        } else {
          batch.update(
            DbTables.production,
            map,
            where: '${ProductionCols.id} = ?',
            whereArgs: [entry.id],
          );
        }
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> deleteProductionEntry(ProductionEntry entry) async {
    _assertWritable();
    if (entry.id == null) return;
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(DbTables.trash, {
        TrashCols.entryType: DbTables.production,
        TrashCols.title:
            '${DateParseUtils.formatDmy(entry.date)} • ${entry.khataName} • ${entry.machineNo} (${entry.shift})',
        TrashCols.payload: jsonEncode(entry.toMap()),
        TrashCols.deletedAt: DateTime.now().toIso8601String(),
      });
      await txn.delete(DbTables.production, where: '${ProductionCols.id} = ?', whereArgs: [entry.id]);
    });
  }

  Future<List<Map<String, dynamic>>> getTrashItems() async {
    final db = await database;
    return db.query(DbTables.trash, orderBy: '${TrashCols.id} DESC');
  }

  Future<void> restoreTrashItem(int trashId) async {
    _assertWritable();
    final db = await database;
    final rows = await db.query(DbTables.trash, where: '${TrashCols.id} = ?', whereArgs: [trashId], limit: 1);
    if (rows.isEmpty) return;
    final entryType = (rows.first[TrashCols.entryType] ?? DbTables.production).toString();
    final payload = tryDecodeTrashPayload(rows.first[TrashCols.payload]);
    if (payload == null) {
      throw StateError('This Recycle Bin item has corrupted data and cannot be restored.');
    }
    await db.transaction((txn) => restoreSingleTrashInTxn(txn, trashId, entryType, payload));
  }

  Future<int> restoreAllTrashItems() async {
    _assertWritable();
    final db = await database;
    return db.transaction(restoreAllTrashInTxn);
  }

  Future<void> deleteTrashItem(int trashId) async {
    _assertWritable();
    final db = await database;
    await db.delete(DbTables.trash, where: '${TrashCols.id} = ?', whereArgs: [trashId]);
  }

  Future<void> emptyTrash() async {
    _assertWritable();
    final db = await database;
    await db.delete(DbTables.trash);
  }

  /// Clears ONLY local SQLite app tables. Never modifies or deletes Google Drive backups.
  Future<void> clearLocalData() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(DbTables.production);
      await txn.delete(DbTables.machines);
      await txn.delete(DbTables.operators);
      await txn.delete(DbTables.khatas);
      await txn.delete(DbTables.trash);
    });
  }

  // --- Settings ---
  Future<AppPreferences> getPreferences() async {
    final db = await database;
    final rows = await db.query(DbTables.settings, where: '${SettingsCols.id} = 1', limit: 1);
    if (rows.isEmpty) {
      const defaults = AppPreferences();
      await db.insert(DbTables.settings, defaults.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      return defaults;
    }
    final targetRaw = await getAuthValue('daily_stitch_target_v1');
    final parsedTarget = int.tryParse((targetRaw ?? '').trim());
    final overridesRaw = await getAuthValue('target_overrides_v1');
    final overrides = <String, int>{};
    if (overridesRaw != null && overridesRaw.trim().isNotEmpty) {
      try {
        final dec = jsonDecode(overridesRaw);
        if (dec is Map) {
          dec.forEach((k, v) {
            final iv = (v as num?)?.toInt() ?? int.tryParse(v.toString()) ?? 0;
            if (iv > 0) overrides[k.toString().trim()] = iv;
          });
        }
      } catch (_) {}
    }
    final base = AppPreferences.fromMap(rows.first);
    return base.copyWith(
      dailyStitchTarget: (parsedTarget != null && parsedTarget > 0) ? parsedTarget : base.dailyStitchTarget,
      targetOverrides: overrides.isNotEmpty ? overrides : base.targetOverrides,
    );
  }

  Future<void> savePreferences(AppPreferences prefs) async {
    final db = await database;
    final batch = db.batch();
    batch.insert(DbTables.settings, prefs.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    batch.insert(
      DbTables.auth,
      {AuthCols.key: 'daily_stitch_target_v1', AuthCols.value: '${prefs.dailyStitchTarget}'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    batch.insert(
      DbTables.auth,
      {AuthCols.key: 'target_overrides_v1', AuthCols.value: jsonEncode(prefs.targetOverrides)},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await batch.commit(noResult: true);
  }

  // --- Auth Store ---
  Future<String?> getAuthValue(String key) async {
    final db = await database;
    final rows = await db.query(
      DbTables.auth,
      columns: [AuthCols.value],
      where: '${AuthCols.key} = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first[AuthCols.value] as String?;
  }

  Future<void> setAuthValue(String key, String value) async {
    final db = await database;
    await db.insert(
      DbTables.auth,
      {AuthCols.key: key, AuthCols.value: value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeAuthValue(String key) async {
    final db = await database;
    await db.delete(
      DbTables.auth,
      where: '${AuthCols.key} = ?',
      whereArgs: [key],
    );
  }
}

