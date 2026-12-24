import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:production_pulse/core/database/app_database.dart';
import 'package:production_pulse/core/database/backup_restore_service.dart';
import 'package:production_pulse/core/utils/calculation_engine.dart';
import 'package:production_pulse/models/production_entry.dart';
import 'package:production_pulse/providers/production_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tmpDir;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('production_pulse_test_');
    AppDatabase.instance.configureTestPath('${tmpDir.path}/test.db');
  });

  tearDown(() async {
    await AppDatabase.instance.closeForTest();
    AppDatabase.instance.configureTestPath(null);
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  });

  test('CalculationEngine handles Stitch, Meter, and Breakdown modes accurately', () {
    final stitchRes = CalculationEngine.calculate(
      totalStitch: 250000,
      rate: 1.5,
      heads: 23,
      stitchDivider: 1000.0,
      formulaMode: CalculationEngine.modeDividedHeadsFirst,
      calculationMethod: ProductionEntry.methodStitch,
      meter: 0,
    );
    expect(stitchRes.finalStitch, 250.0);
    expect(stitchRes.finalAmount, closeTo(8625.0, 0.01));

    final meterRes = CalculationEngine.calculate(
      totalStitch: 0,
      rate: 80,
      heads: 23,
      stitchDivider: 1000.0,
      formulaMode: CalculationEngine.modeDividedHeadsFirst,
      calculationMethod: ProductionEntry.methodMeter,
      meter: 100,
    );
    expect(meterRes.finalAmount, closeTo(8000.0, 0.01));

    final offRes = CalculationEngine.calculate(
      totalStitch: 250000,
      rate: 1.5,
      heads: 23,
      stitchDivider: 1000.0,
      formulaMode: CalculationEngine.modeDividedHeadsFirst,
      calculationMethod: ProductionEntry.methodStitch,
      meter: 0,
      isBreakdown: true,
    );
    expect(offRes.finalAmount, 0.0);
  });

  test('ProductionState seeds real factory data and enforces duplicate guards', () async {
    final state = ProductionState();
    await state.initialize();

    expect(state.khatas.length, 3);
    expect(state.machines.length, 24);
    expect(state.entries.isNotEmpty, isTrue);

    final firstReal = state.entries.firstWhere((e) => !e.isSample && !e.isBreakdown);
    final dupSlot = state.findDuplicateSlot(
      date: firstReal.date,
      khata: firstReal.khataName,
      machineNo: firstReal.machineNo,
      shift: firstReal.shift,
    );
    expect(dupSlot, isNotNull);

    final dupWork = state.findDuplicateWork(
      threadBreak: firstReal.threadBreakCount,
      totalStitch: firstReal.totalStitch,
      frame: firstReal.frame,
    );
    if (firstReal.frame.isNotEmpty && firstReal.totalStitch > 0) {
      expect(dupWork, isNotNull);
    }
  });

  test('BackupRestoreService exports JSON and imports legacy .db SQLite cleanly', () async {
    final state = ProductionState();
    await state.initialize();

    final exported = await state.backupService.exportBackupJson();
    final check = state.backupService.verifyIntegrity(exported);
    expect(check.isValid, isTrue);
    expect(check.khataCount, 3);
    expect(check.machineCount, 24);

    // Create legacy .db and verify conversion
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final legacyDbPath = '${tmpDir.path}/legacy.db';
    final db = await openDatabase(
      legacyDbPath,
      version: 1,
      onCreate: (d, _) async {
        await d.execute(
          'CREATE TABLE records (id INTEGER PRIMARY KEY, date TEXT, design_no TEXT, machine_no TEXT, total_stitch INTEGER, rate REAL, heads INTEGER, account_name TEXT, shift TEXT)',
        );
        await d.insert('records', {
          'id': 1,
          'date': '2026-12-01',
          'design_no': '101',
          'machine_no': 'M-01',
          'total_stitch': 300000,
          'rate': 1.25,
          'heads': 23,
          'account_name': 'Beads',
          'shift': 'Day',
        });
      },
    );
    await db.close();

    final svc = BackupRestoreService(AppDatabase.instance);
    final converted = await svc.convertSqliteFileToJson(legacyDbPath);
    final legacyPreview = svc.verifyIntegrity(converted);
    expect(legacyPreview.isValid, isTrue);
    expect(legacyPreview.productionCount, 1);
  });
}

