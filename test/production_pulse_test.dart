import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:production_pulse/core/constants/app_strings.dart';
import 'package:production_pulse/core/database/app_database.dart';
import 'package:production_pulse/core/database/backup_restore_service.dart';
import 'package:production_pulse/core/database/schema/db_schema.dart';
import 'package:production_pulse/core/database/trash_helper.dart';
import 'package:production_pulse/core/theme/app_theme.dart';
import 'package:production_pulse/core/utils/calculation_engine.dart';
import 'package:production_pulse/core/utils/hotkey_catalog.dart';
import 'package:production_pulse/core/utils/password_hasher.dart';
import 'package:production_pulse/core/utils/production_analytics.dart';
import 'package:production_pulse/core/utils/production_pdf_builder.dart';
import 'package:production_pulse/core/utils/rankings_pdf_builder.dart';
import 'package:production_pulse/core/widgets/app_dropdown.dart';
import 'package:production_pulse/core/widgets/app_pdf_viewer.dart';
import 'package:production_pulse/core/widgets/confirm_dialog.dart';
import 'package:production_pulse/core/widgets/grid_autocomplete_cell.dart';
import 'package:production_pulse/core/widgets/production_calendar_dialog.dart';
import 'package:production_pulse/core/widgets/time_colon_formatter.dart';
import 'package:production_pulse/core/widgets/upper_case_formatter.dart';
import 'package:production_pulse/features/masters/widgets/master_dialogs.dart';
import 'package:production_pulse/features/pdf_export/pdf_export_screen.dart';
import 'package:production_pulse/features/production/batch_matrix_screen.dart';
import 'package:production_pulse/features/production/production_entry_dialog.dart';
import 'package:production_pulse/features/production/production_sheet_screen.dart';
import 'package:production_pulse/features/rankings/rankings_screen.dart';
import 'package:production_pulse/features/settings/settings_screen.dart';
import 'package:production_pulse/main.dart';
import 'package:production_pulse/models/app_preferences.dart';
import 'package:production_pulse/models/khata_account.dart';
import 'package:production_pulse/models/machine_unit.dart';
import 'package:production_pulse/models/operator_profile.dart';
import 'package:production_pulse/models/production_entry.dart';
import 'package:production_pulse/core/cloud/drive_sync_manager.dart';
import 'package:production_pulse/providers/auth_provider.dart';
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

  test('ProductionAnalytics computes working-day average, day avg rank, and khata ranks', () {
    final entries = [
      ProductionEntry(
        date: DateTime(2026, 12, 1),
        createdAt: DateTime(2026, 12, 1),
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: 'Day',
        operatorName: 'RAJU',
        totalStitch: 400000,
        heads: 23,
        rate: 1.25,
        finalAmount: 11500,
      ),
      ProductionEntry(
        date: DateTime(2026, 12, 1),
        createdAt: DateTime(2026, 12, 1),
        khataName: 'Beads',
        machineNo: 'M-02',
        shift: 'Night',
        operatorName: 'RAJU',
        totalStitch: 200000,
        heads: 23,
        rate: 1.25,
        finalAmount: 5750,
      ),
      ProductionEntry(
        date: DateTime(2026, 12, 2),
        createdAt: DateTime(2026, 12, 2),
        khataName: '250 Area',
        machineNo: 'M-09',
        shift: 'Day',
        operatorName: 'SINTU',
        totalStitch: 500000,
        heads: 38,
        rate: 0.60,
        finalAmount: 11400,
      ),
    ];

    final report = ProductionAnalytics.analyze(entries, knownOperators: ['RAJU', 'SINTU']);
    expect(report.khataRanks.length, 2);
    expect(report.khataRanks.first.khataName, 'Beads');

    final raju = report.operatorRanks.firstWhere((o) => o.operatorName == 'RAJU');
    expect(raju.presentDays, 1); // Worked 2 shifts on 1 working day
    expect(raju.totalShifts, 2);
    expect(raju.avgStitchPerDay, closeTo(600000.0, 0.01));
    expect(raju.dayAvgStitch, closeTo(400000.0, 0.01));

    final sintu = report.operatorRanks.firstWhere((o) => o.operatorName == 'SINTU');
    expect(sintu.dayAvgRank, 1); // SINTU has higher Day Avg (500k vs 400k)
  });

  test('ProductionPdfBuilder generates valid Khata-wise PDF with low-stitch highlight', () async {
    final entries = [
      ProductionEntry(
        date: DateTime(2026, 12, 1),
        createdAt: DateTime(2026, 12, 1),
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: 'Day',
        operatorName: 'RAJU',
        totalStitch: 150000, // Low stitch (< 300000)
        heads: 23,
        rate: 1.25,
        finalAmount: 4312.5,
      ),
      ProductionEntry(
        date: DateTime(2026, 12, 1),
        createdAt: DateTime(2026, 12, 1),
        khataName: '250 Area',
        machineNo: 'M-09',
        shift: 'Day',
        operatorName: 'SINTU',
        totalStitch: 420000,
        heads: 38,
        rate: 0.60,
        finalAmount: 9576.0,
      ),
    ];

    final bytes = await ProductionPdfBuilder.build(
      rows: entries,
      prefs: const AppPreferences(),
      config: const PdfReportConfig(
        headerTitle: 'Test Factory',
        khataWiseSeparate: true,
        highlightLowStitch: true,
      ),
    );
    expect(bytes.length, greaterThan(500));
    expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
  });

  testWidgets('BatchMatrixScreen Enter skips disabled Meter from Item, reaches Save from Notes, and focuses next row after Save', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(
          home: BatchMatrixScreen(initialDate: DateTime(2030, 1, 15)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Row 0 TextFields inside the grid ListView: 0:Op, 1:Frame, 2:TBreak, 3:Stitch, 4:DNo, 5:Time, 6:Item, 7:Meter(disabled), 8:Heads, 9:Rate, 10:Notes
    final fields = find.descendant(of: find.byType(ListView), matching: find.byType(TextField));
    expect(fields, findsWidgets);

    // Fill required fields for Row 0: Operator (0), Stitch (3), D.No (4)
    await tester.enterText(fields.at(0), 'RAJU');
    await tester.enterText(fields.at(3), '350000');
    await tester.enterText(fields.at(4), 'D-901');
    await tester.pump();

    // Focus Item (index 6) and press Enter -> should skip disabled Meter (7) and focus Heads (8)
    await tester.tap(fields.at(6));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final headsWidget = tester.widget<TextField>(fields.at(8));
    expect(headsWidget.focusNode?.hasFocus, isTrue, reason: 'Enter on Item must skip disabled Meter and focus Heads');

    // Focus Notes (index 10) and press Enter -> should focus Save button
    await tester.tap(fields.at(10));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    final saveBtn = find.widgetWithText(ElevatedButton, 'Save').first;
    expect(find.descendant(of: saveBtn, matching: find.text('↵')), findsOneWidget, reason: 'Enter on Notes must focus the Save button');

    // Press Enter on Save button -> saves Row 0 and focuses Row 1 Operator (index 11)
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(state.entries.any((e) => e.designNo == 'D-901'), isTrue, reason: 'Row 0 should be saved after pressing Enter on Save');
    final row1Op = tester.widget<TextField>(fields.at(11));
    expect(row1Op.focusNode?.hasFocus, isTrue, reason: 'After saving Row 0, next unlocked row Operator must be focused');
  });

  test('PerformanceClassifier, RankingCalcMode sorting, and Khata-wise Ranking PDF', () async {
    expect(PerformanceClassifier.classify(250000, 300000), PerformanceTier.low);
    expect(PerformanceClassifier.classify(350000, 300000), PerformanceTier.average);
    expect(PerformanceClassifier.classify(500000, 300000), PerformanceTier.top);

    final entries = [
      ProductionEntry(
        date: DateTime(2026, 12, 1),
        createdAt: DateTime(2026, 12, 1),
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: 'Day',
        operatorName: 'RAJU',
        totalStitch: 500000,
        heads: 23,
        rate: 1.25,
        finalAmount: 14375,
      ),
      ProductionEntry(
        date: DateTime(2026, 12, 1),
        createdAt: DateTime(2026, 12, 1),
        khataName: '250 Area',
        machineNo: 'M-09',
        shift: 'Night',
        operatorName: 'SINTU',
        totalStitch: 220000,
        heads: 38,
        rate: 0.60,
        finalAmount: 5016,
      ),
    ];
    final report = ProductionAnalytics.analyze(entries, knownOperators: ['RAJU', 'SINTU']);
    final byAvg = RankingsPdfBuilder.sortOperators(report.operatorRanks, RankingCalcMode.workDayAvg);
    expect(byAvg.first.operatorName, 'RAJU');

    final pdfBytes = await ProductionPdfBuilder.buildOperatorRanking(
      report: report,
      prefs: const AppPreferences(),
      config: const PdfReportConfig(
        headerTitle: 'Test Ranking',
        khataWiseSeparate: true,
        rankingMode: RankingCalcMode.workDayAvg,
      ),
      rawEntries: entries,
    );
    expect(pdfBytes.length, greaterThan(500));
    expect(String.fromCharCodes(pdfBytes.sublist(0, 4)), '%PDF');
  });

  test('Khata merge normalizes 400 Area & 250 Area into 3 Khatas, plus TimeColon & UpperCase formatters', () async {
    final state = ProductionState();
    await state.initialize();

    final khataNames = state.khatas.map((k) => k.name).toList();
    expect(khataNames.length, 3);
    expect(khataNames, containsAll(['Beads', '400', '250']));

    const timeFmt = TimeColonFormatter();
    final t1 = timeFmt.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '1030'));
    expect(t1.text, '10:30');

    const upperFmt = UpperCaseTextFormatter();
    final u1 = upperFmt.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: 'd-901 note'));
    expect(u1.text, 'D-901 NOTE');
  });

  testWidgets('Operator ArrowDown navigates suggestions without leaving row, PageDown moves to next row, and hints replace dummy text', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(
          home: BatchMatrixScreen(initialDate: DateTime(2030, 2, 10)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fields = find.descendant(of: find.byType(ListView), matching: find.byType(TextField));
    final op0 = tester.widget<TextField>(fields.at(0));
    final tBreak0 = tester.widget<TextField>(fields.at(2));
    final time0 = tester.widget<TextField>(fields.at(5));
    final item0 = tester.widget<TextField>(fields.at(6));

    // Verify hints are used instead of pre-filled dummy values
    expect(tBreak0.controller?.text, isEmpty);
    expect(tBreak0.decoration?.hintText, '0');
    expect(time0.controller?.text, isEmpty);
    expect(time0.decoration?.hintText, '00:00');
    expect(item0.controller?.text, isEmpty);
    expect(item0.decoration?.hintText, 'NONE');

    // Focus Operator on Row 0 and press ArrowDown -> must stay on Row 0 Operator & highlight suggestion
    await tester.tap(fields.at(0));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();

    expect(op0.focusNode?.hasFocus, isTrue, reason: 'ArrowDown in Operator must navigate suggestions, not jump rows');
    final row1Op = tester.widget<TextField>(fields.at(11));
    expect(row1Op.focusNode?.hasFocus, isFalse);

    // Press Enter -> selects highlighted suggestion and moves to Frame (index 1)
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(op0.controller?.text, isNotEmpty);
    final frame0 = tester.widget<TextField>(fields.at(1));
    expect(frame0.focusNode?.hasFocus, isTrue);

    // Press PageDown -> jumps to Row 1 Frame (index 12)
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    final frame1 = tester.widget<TextField>(fields.at(12));
    expect(frame1.focusNode?.hasFocus, isTrue);
  });

  test('DB v4 persists rankingFields/pdfColumnsJson, cascades machine renames, and restores comma-formatted backups', () async {
    final state = ProductionState();
    await state.initialize();

    // 1. Persist rankingFields & pdfColumnsJson across reload
    await state.updatePreferences(state.prefs.copyWith(
      rankingFields: ['rank', 'perf', 'operator', 'total_stitch'],
      pdfColumnsJson: '{"default":{"frame":false}}',
    ));
    await state.reloadAll();
    expect(state.prefs.rankingFields, ['rank', 'perf', 'operator', 'total_stitch']);
    expect(state.prefs.pdfColumnsJson, '{"default":{"frame":false}}');

    // 2. Machine rename cascade updates production entries and operator assignedMachines
    final m1 = state.machines.firstWhere((m) => m.khataName == 'Beads' && m.machineNo == 'M-01');
    await state.saveMachine(m1.copyWith(machineNo: 'M-88'));
    expect(state.entries.any((e) => e.khataName == 'Beads' && e.machineNo == 'M-88'), isTrue);
    expect(state.entries.any((e) => e.khataName == 'Beads' && e.machineNo == 'M-01'), isFalse);

    // 3. Export -> Trash -> Full Overwrite restore round-trip & comma-formatted legacy numbers
    final firstEntry = state.entries.first;
    await state.deleteEntry(firstEntry);
    expect(state.trash.length, 1);

    final exported = await state.backupService.exportBackupJson();
    final preview = state.backupService.verifyIntegrity(exported);
    expect(preview.isValid, isTrue);
    expect(preview.trashCount, 1);

    await state.restoreBackupJson(exported, merge: false);
    expect(state.trash.length, 1);

    // Legacy comma-formatted production entry restore
    const legacyCommaJson = '''
    {
      "khata_accounts": [{"name": "400 Area"}],
      "machines": [{"machine_no": "M-05", "khata_name": "400 Area", "head_capacity": 23}],
      "production_records": [{
        "date": "2026-12-20",
        "khata_name": "400 Area",
        "machine_no": "M-05",
        "shift": "Day",
        "operator_name": "RAJU",
        "total_stitch": "4,25,000",
        "heads": "23",
        "rate": "1.25"
      }]
    }
    ''';
    await state.restoreBackupJson(legacyCommaJson, merge: false);
    expect(state.khatas.first.name, '400');
    expect(state.entries.first.totalStitch, 425000);
    expect(state.entries.first.khataName, '400');
  });

  test('HotkeyCatalog resolves custom hotkeys, detects conflicts, and persists through DB v5 & Backup', () async {
    final state = ProductionState();
    await state.initialize();

    final custom = HotkeyBinding(keyId: LogicalKeyboardKey.f9.keyId, ctrl: true);
    final encoded = HotkeyCatalog.encodeJsonMap({HotkeyCatalog.matrixSaveAll: custom});
    await state.updatePreferences(state.prefs.copyWith(hotkeysJson: encoded));
    await state.reloadAll();

    expect(HotkeyCatalog.resolve(state.prefs, HotkeyCatalog.matrixSaveAll).sameAs(custom), isTrue);
    expect(HotkeyCatalog.label(state.prefs, HotkeyCatalog.matrixSaveAll), 'Ctrl+F9');

    // Conflict check: assigning same key to another Data Entry action detects conflict
    final conflict = HotkeyCatalog.findConflict(state.prefs, HotkeyCatalog.matrixMeter, custom);
    expect(conflict?.id, HotkeyCatalog.matrixSaveAll);

    // Backup & Restore preserves hotkeysJson
    final exported = await state.backupService.exportBackupJson();
    await state.updatePreferences(state.prefs.copyWith(hotkeysJson: '{}'));
    expect(state.prefs.hotkeysMap, isEmpty);

    await state.restoreBackupJson(exported, merge: false);
    expect(HotkeyCatalog.resolve(state.prefs, HotkeyCatalog.matrixSaveAll).sameAs(custom), isTrue);
  });

  testWidgets('AppDropdown safely falls back when value is missing from items', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppDropdown<String>(
            label: 'Khata',
            value: 'DELETED_KHATA',
            prefs: const AppPreferences(),
            items: const [
              DropdownMenuItem(value: 'Beads', child: Text('Beads')),
              DropdownMenuItem(value: '400', child: Text('400')),
            ],
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Beads'), findsOneWidget);
  });

  testWidgets('BatchMatrixScreen auto-scrolls viewport when keyboard moves focus to off-screen rows', (tester) async {
    tester.view.physicalSize = const Size(1600, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(
          home: BatchMatrixScreen(initialDate: DateTime(2030, 3, 5)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final listScrollable = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
    final initialOffset = tester.state<ScrollableState>(listScrollable).position.pixels;
    expect(initialOffset, 0.0);

    // Move down 7 rows via PageDown -> must scroll the ListView so the focused row is visible
    for (int i = 0; i < 7; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
    }
    await tester.pumpAndSettle();

    final afterOffset = tester.state<ScrollableState>(listScrollable).position.pixels;
    expect(afterOffset, greaterThan(0.0), reason: 'Navigating to lower rows must auto-scroll the list');
  });

  test('BackupRestoreService parses string-typed numbers, deduplicates Sample merge, and saveKhata cascades to operators', () async {
    final state = ProductionState();
    await state.initialize();

    const backupJson = '''
{
  "app": "Production Pulse",
  "version": 5,
  "khata_accounts": [
    {"name": "Beads", "area": "Main", "display_order": "2", "is_active": 1}
  ],
  "machines": [
    {"machine_no": "M-01", "name": "Machine 01", "khata_name": "Beads", "head_capacity": "23", "is_active": 1}
  ],
  "operators": [
    {"name": "TEST OP", "assigned_machines": ["Beads::M-01"], "is_active": 1}
  ],
  "production_entries": [
    {
      "date": "25-12-2026",
      "khata_name": "Beads",
      "machine_no": "M-01",
      "shift": "Day",
      "operator_name": "TEST OP",
      "thread_break_count": "4",
      "total_stitch": "100000",
      "final_stitch": "99999",
      "design_no": "d-101",
      "item_type": "saree",
      "heads": "23",
      "rate": "1.25",
      "amount": "125.5",
      "final_amount": "125.5",
      "is_sample": 0,
      "is_breakdown": 0
    },
    {
      "date": "25-12-2026",
      "khata_name": "Beads",
      "machine_no": "M-01",
      "shift": "Day",
      "operator_name": "TEST OP",
      "thread_break_count": "1",
      "total_stitch": "50000",
      "final_stitch": "50000",
      "design_no": "smp-1",
      "item_type": "dupatta",
      "heads": "23",
      "rate": "1.25",
      "amount": "62.5",
      "final_amount": "62.5",
      "is_sample": 1,
      "is_breakdown": 0
    }
  ],
  "app_settings": {
    "is_dark_mode": "1",
    "stitch_divider": "1000",
    "default_rate": "1.25"
  }
}
''';

    await state.restoreBackupJson(backupJson, merge: false);

    final beads = state.khatas.firstWhere((k) => k.name == 'Beads');
    expect(beads.displayOrder, 2);

    final m01 = state.machines.firstWhere((m) => m.machineNo == 'M-01');
    expect(m01.headCapacity, 23);

    expect(state.entries.length, 2);
    final realEntry = state.entries.firstWhere((e) => !e.isSample);
    expect(realEntry.threadBreakCount, 4);
    expect(realEntry.finalStitch, 99999);
    expect(realEntry.amount, 125.5);
    expect(realEntry.finalAmount, 125.5);
    expect(realEntry.designNo, 'D-101');
    expect(realEntry.itemType, 'SAREE');

    final sampleEntry = state.entries.firstWhere((e) => e.isSample);
    expect(sampleEntry.designNo, 'SMP-1');
    expect(sampleEntry.itemType, 'DUPATTA');

    // Re-running Smart Merge must not duplicate either Real or Sample entries.
    await state.restoreBackupJson(backupJson, merge: true);
    expect(state.entries.length, 2);

    // Renaming Khata must cascade into operator assignedMachines.
    await state.saveKhata(beads.copyWith(name: 'Beads Plus'));
    final op = state.operators.firstWhere((o) => o.name == 'TEST OP');
    expect(op.assignedMachines, contains('Beads Plus::M-01'));
    expect(op.assignedMachines, isNot(contains('Beads::M-01')));
  });

  testWidgets('GridAutocompleteCell flips upward near bottom edge, selects on tap, and keeps disabled text crisp', (tester) async {
    tester.view.physicalSize = const Size(900, 500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const prefs = AppPreferences();
    final ctrl = TextEditingController();
    final node = FocusNode();
    addTearDown(ctrl.dispose);
    addTearDown(node.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(prefs),
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 40,
                bottom: 16,
                width: 180,
                child: GridAutocompleteCell(
                  controller: ctrl,
                  focusNode: node,
                  enabled: true,
                  prefs: prefs,
                  options: const ['SONU', 'SIRAZ', 'GOPAL', 'MUKESH', 'SAJID', 'NITIN'],
                  onNextField: () {},
                  onPrevField: () {},
                  onNextRow: () {},
                  onPrevRow: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    // All 6 options fit and open upward above the bottom-positioned TextField
    final fieldRect = tester.getRect(find.byType(TextField));
    final firstOptionRect = tester.getRect(find.text('SONU'));
    final lastOptionRect = tester.getRect(find.text('NITIN'));
    expect(lastOptionRect.bottom, lessThanOrEqualTo(fieldRect.top + 1.0));
    expect(firstOptionRect.top, greaterThanOrEqualTo(0.0));

    // Tapping an option in the upward popup selects it cleanly
    await tester.tap(find.text('GOPAL'));
    await tester.pumpAndSettle();
    expect(ctrl.text, 'GOPAL');

    // Now render disabled cell (saved state) -> text color must stay full textPrimary
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(prefs),
        home: Scaffold(
          body: GridAutocompleteCell(
            controller: ctrl,
            focusNode: node,
            enabled: false,
            prefs: prefs,
            options: const ['GOPAL'],
            onNextField: () {},
            onPrevField: () {},
            onNextRow: () {},
            onPrevRow: () {},
          ),
        ),
      ),
    );
    final tf = tester.widget<TextField>(find.byType(TextField));
    expect(tf.enabled, isFalse);
    expect(tf.style?.color, AppTheme.presetFor(prefs).textPrimary);
  });

  testWidgets('BatchMatrixScreen reports exact matching entry details on duplicate and supports Locate Row', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());
    final dayDate = DateTime(2030, 4, 10);

    // Seed an existing entry on 10-04-2030 (first Khata's first machine, Day)
    final sortedKhatas = state.activeKhatas.toList()..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    final firstKhata = sortedKhatas.first.name;
    final firstMachine = state.machinesForKhata(firstKhata).first.machineNo;
    await tester.runAsync(() => state.saveEntry(ProductionEntry(
          date: dayDate,
          createdAt: dayDate,
          khataName: firstKhata,
          machineNo: firstMachine,
          shift: AppStrings.shiftDay,
          operatorName: 'SIRAZ',
          frame: 'F1',
          threadBreakCount: 2,
          totalStitch: 150000,
          designNo: 'D-900',
          heads: 23,
          rate: 1.25,
        )));

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(home: BatchMatrixScreen(initialDate: dayDate)),
      ),
    );
    await tester.pumpAndSettle();

    // Row 0 is locked/saved -> verify its disabled TextFields retain crisp primary text color
    final row0Fields = find.descendant(
      of: find.byType(ListView).first,
      matching: find.byType(TextField),
    );
    final savedOpTf = tester.widget<TextField>(row0Fields.at(0));
    expect(savedOpTf.enabled, isFalse);
    expect(savedOpTf.style?.color, AppTheme.presetFor(state.prefs).textPrimary);

    // Row 1 TextFields start at index 11 inside the ListView; enter duplicate Op + D.No
    await tester.enterText(row0Fields.at(11), 'SIRAZ');
    await tester.enterText(row0Fields.at(11 + 3), '160000');
    await tester.enterText(row0Fields.at(11 + 4), 'D-900');
    await tester.pump();

    // Click Save button on Row 1
    await tester.tap(find.text(AppStrings.btnSave).first);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();

    // Inline conflict banner must explicitly name the matching entry (Khata, M.No, D.No, Stitch)
    expect(find.textContaining('$firstKhata • $firstMachine (Day)'), findsAtLeastNWidgets(1));
    expect(find.textContaining('D.No: D-900'), findsAtLeastNWidgets(1));
    expect(find.textContaining('Stitch: 150000'), findsAtLeastNWidgets(1));
    expect(find.text('Locate Row'), findsOneWidget);

    await tester.tap(find.text('Locate Row'));
    await tester.pumpAndSettle();
  });

  test('ProductionAnalytics sampleMode supports Sample & All, and Smart Merge preserves masters at 0 entries', () async {
    final state = ProductionState();
    await state.initialize();

    final sampleOnlyReport = ProductionAnalytics.analyze(state.entries, sampleMode: 'Sample');
    final expectedSamples = state.entries.where((e) => e.isSample).length;
    if (expectedSamples > 0) {
      expect(sampleOnlyReport.operatorRanks.isNotEmpty, isTrue);
    }

    // Clear all production entries while preserving Khatas/Machines, then run Smart Merge
    const clearProdJson = '''
{
  "app": "Production Pulse",
  "version": 5,
  "khata_accounts": [{"name": "Beads", "display_order": 1, "is_active": 1}],
  "machines": [{"machine_no": "M-01", "name": "Machine 01", "khata_name": "Beads", "head_capacity": 23, "is_active": 1}],
  "operators": [{"name": "EXISTING OP", "assigned_machines": ["Beads::M-01"], "is_active": 1}],
  "production_entries": []
}
''';
    await state.restoreBackupJson(clearProdJson, merge: false);
    expect(state.entries, isEmpty);
    expect(state.operators.any((o) => o.name == 'EXISTING OP'), isTrue);

    const mergeJson = '''
{
  "app": "Production Pulse",
  "version": 5,
  "khata_accounts": [{"name": "400", "display_order": 2, "is_active": 1}],
  "machines": [{"machine_no": "M-02", "name": "Machine 02", "khata_name": "400", "head_capacity": 28, "is_active": 1}],
  "operators": [],
  "production_entries": []
}
''';
    await state.restoreBackupJson(mergeJson, merge: true);
    expect(state.operators.any((o) => o.name == 'EXISTING OP'), isTrue, reason: 'Smart Merge at 0 entries must preserve existing operators');
    expect(state.khatas.any((k) => k.name == '400'), isTrue);
  });

  testWidgets('RankingsScreen renders cleanly without duplicate machine dropdown crash or overflow', (tester) async {
    tester.view.physicalSize = const Size(1400, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: RankingsScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Rankings & Attendance'), findsOneWidget);
    expect(find.text('All Machines'), findsOneWidget);
  });

  testWidgets('BatchMatrixScreen Save does not wipe other unsaved rows', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());
    final dayDate = DateTime(2030, 5, 12);

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(home: BatchMatrixScreen(initialDate: dayDate)),
      ),
    );
    await tester.pumpAndSettle();

    final listFields = find.descendant(
      of: find.byType(ListView).first,
      matching: find.byType(TextField),
    );

    // Type draft into Row 1 before saving Row 0
    await tester.enterText(listFields.at(11), 'GOPAL');
    await tester.enterText(listFields.at(11 + 4), 'D-555');

    // Fill Row 0 and Save
    await tester.enterText(listFields.at(0), 'RAJU');
    await tester.enterText(listFields.at(3), '340000');
    await tester.enterText(listFields.at(4), 'D-501');
    await tester.pump();
    await tester.tap(find.text(AppStrings.btnSave).first);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();

    // Row 1 unsaved draft must still be preserved!
    expect(tester.widget<TextField>(listFields.at(11 + 4)).controller?.text, 'D-555');
  });

  test('ProductionState remembers latest Heads & Rate separately by Khata, Machine, and Day/Night shift', () async {
    final state = ProductionState();
    await state.initialize();

    final prevDate = DateTime(2030, 7, 10);
    final nextDate = DateTime(2030, 7, 11);

    // Beads M-01 Day -> Heads 20, Rate 1.85
    await state.saveEntry(ProductionEntry(
      date: prevDate,
      createdAt: prevDate,
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'RAJU',
      totalStitch: 320000,
      designNo: 'D-701',
      heads: 20,
      rate: 1.85,
    ));

    // Beads M-01 Night -> Heads 22, Rate 1.45
    await state.saveEntry(ProductionEntry(
      date: prevDate,
      createdAt: prevDate,
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: AppStrings.shiftNight,
      operatorName: 'GOPAL',
      totalStitch: 310000,
      designNo: 'D-702',
      heads: 22,
      rate: 1.45,
    ));

    // Same M-01 in different Khata (400) -> Heads 28, Rate 2.10
    await state.saveEntry(ProductionEntry(
      date: prevDate,
      createdAt: prevDate,
      khataName: '400',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'CHANDAN',
      totalStitch: 300000,
      designNo: 'D-703',
      heads: 28,
      rate: 2.10,
    ));

    // Save a later Breakdown (Rate 0) on Beads M-01 Day -> must NOT erase remembered 1.85 rate
    await state.saveEntry(ProductionEntry(
      date: nextDate,
      createdAt: nextDate,
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'NONE',
      heads: 20,
      rate: 0.0,
      isBreakdown: true,
    ));

    final futureDate = DateTime(2030, 7, 12);
    final beadsM1Day = state.rememberedDefaultsFor(khata: 'Beads', machineNo: 'M-01', shift: AppStrings.shiftDay, beforeOrOnDate: futureDate);
    final beadsM1Night = state.rememberedDefaultsFor(khata: 'Beads', machineNo: 'M-01', shift: AppStrings.shiftNight, beforeOrOnDate: futureDate);
    final k400M1Day = state.rememberedDefaultsFor(khata: '400', machineNo: 'M-01', shift: AppStrings.shiftDay, beforeOrOnDate: futureDate);

    expect(beadsM1Day.heads, 20);
    expect(beadsM1Day.rate, closeTo(1.85, 0.001));
    expect(beadsM1Night.heads, 22);
    expect(beadsM1Night.rate, closeTo(1.45, 0.001));
    expect(k400M1Day.heads, 28);
    expect(k400M1Day.rate, closeTo(2.10, 0.001));
  });

  testWidgets('BatchMatrixScreen & ProductionEntryDialog display and apply remembered Heads & Rate by Khata/Machine/Shift', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());
    final day1 = DateTime(2030, 8, 1);
    final day2 = DateTime(2030, 8, 2);

    // Pick first Khata + M-01 cleanly
    final sortedKhatas = state.activeKhatas.toList()..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    final firstKhata = sortedKhatas.first.name;
    final firstMachine = state.machinesForKhata(firstKhata).first.machineNo;

    await tester.runAsync(() async {
      await state.saveEntry(ProductionEntry(
        date: day1,
        createdAt: day1,
        khataName: firstKhata,
        machineNo: firstMachine,
        shift: AppStrings.shiftDay,
        operatorName: 'RAJU',
        totalStitch: 320000,
        designNo: 'D-801',
        heads: 19,
        rate: 1.95,
      ));
      await state.saveEntry(ProductionEntry(
        date: day1,
        createdAt: day1,
        khataName: firstKhata,
        machineNo: firstMachine,
        shift: AppStrings.shiftNight,
        operatorName: 'GOPAL',
        totalStitch: 320000,
        designNo: 'D-802',
        heads: 21,
        rate: 1.55,
      ));
    });

    // 1. Open BatchMatrixScreen on day2 -> Day row must show hints Heads: 19, Rate: 1.95
    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(home: BatchMatrixScreen(initialDate: day2)),
      ),
    );
    await tester.pumpAndSettle();

    final fields = find.descendant(of: find.byType(ListView).first, matching: find.byType(TextField));
    expect(tester.widget<TextField>(fields.at(8)).decoration?.hintText, '19');
    expect(tester.widget<TextField>(fields.at(9)).decoration?.hintText, '1.95');

    // Switch to Night filter -> must show hints Heads: 21, Rate: 1.55
    await tester.tap(find.widgetWithText(ChoiceChip, AppStrings.shiftNight));
    await tester.pumpAndSettle();
    final nightFields = find.descendant(of: find.byType(ListView).first, matching: find.byType(TextField));
    expect(tester.widget<TextField>(nightFields.at(8)).decoration?.hintText, '21');
    expect(tester.widget<TextField>(nightFields.at(9)).decoration?.hintText, '1.55');

    // Save Night row leaving Heads & Rate blank -> saved DB entry must inherit Heads: 21, Rate: 1.55
    await tester.enterText(nightFields.at(0), 'GOPAL');
    await tester.enterText(nightFields.at(3), '300000');
    await tester.enterText(nightFields.at(4), 'D-803');
    await tester.pump();
    final saveBtn = find.widgetWithText(ElevatedButton, AppStrings.btnSave).first;
    await tester.ensureVisible(saveBtn);
    await tester.runAsync(() async {
      await tester.tap(saveBtn);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    final savedNight = state.entries.firstWhere((e) => e.designNo == 'D-803');
    expect(savedNight.heads, 21);
    expect(savedNight.rate, closeTo(1.55, 0.001));

    // 2. Verify ProductionEntryDialog also switches Heads & Rate hints on Day <-> Night
    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(
            body: ProductionEntryDialog(
              initialDate: day2,
              initialKhata: firstKhata,
              initialMachine: firstMachine,
              initialShift: AppStrings.shiftDay,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == '19'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == '1.95'), findsOneWidget);

    // Switch Shift from Day to Night in ProductionEntryDialog -> hints update to 21 and 1.55
    await tester.tap(find.text(AppStrings.shiftDay).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.shiftNight).last);
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == '21'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == '1.55'), findsOneWidget);
  });

  test('ProductionAnalytics computes machine-wise operator splits and combined M.No labels accurately', () {
    final d1 = DateTime(2026, 12, 1);
    final d2 = DateTime(2026, 12, 2);
    final entries = [
      // RAMU works M-01 on d1 and d2, plus M-02 on d1
      ProductionEntry(
        date: d1,
        createdAt: d1,
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: AppStrings.shiftDay,
        operatorName: 'RAMU',
        totalStitch: 400000,
        finalAmount: 500,
      ),
      ProductionEntry(
        date: d2,
        createdAt: d2,
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: AppStrings.shiftDay,
        operatorName: 'RAMU',
        totalStitch: 500000,
        finalAmount: 625,
      ),
      ProductionEntry(
        date: d1,
        createdAt: d1,
        khataName: 'Beads',
        machineNo: 'M-02',
        shift: AppStrings.shiftNight,
        operatorName: 'RAMU',
        totalStitch: 300000,
        finalAmount: 375,
      ),
      // SHYAM works 400 M-05 on d1
      ProductionEntry(
        date: d1,
        createdAt: d1,
        khataName: '400',
        machineNo: 'M-05',
        shift: AppStrings.shiftDay,
        operatorName: 'SHYAM',
        totalStitch: 450000,
        finalAmount: 560,
      ),
    ];

    final report = ProductionAnalytics.analyze(
      entries,
      knownOperators: const ['RAMU', 'SHYAM'],
      knownOperatorMachines: const {
        'RAMU': ['Beads::M-01', 'Beads::M-02'],
        'SHYAM': ['400::M-05'],
      },
    );

    // Combined operator ranks include Khata & M.No labels
    expect(report.operatorRanks.length, 2);
    final ramuCombined = report.operatorRanks.firstWhere((o) => o.operatorName == 'RAMU');
    expect(ramuCombined.khataName, 'Beads');
    expect(ramuCombined.machineNo, 'M-01, M-02');
    expect(ramuCombined.totalStitch, 1200000);
    expect(ramuCombined.presentDays, 2);
    expect(ramuCombined.avgStitchPerDay, closeTo(600000, 0.1));

    // Machine-wise operator ranks split RAMU into (Beads, M-01) and (Beads, M-02)
    expect(report.machineOperatorRanks.length, 3);
    final ramuM01 = report.machineOperatorRanks.firstWhere(
      (o) => o.operatorName == 'RAMU' && o.machineNo == 'M-01',
    );
    final ramuM02 = report.machineOperatorRanks.firstWhere(
      (o) => o.operatorName == 'RAMU' && o.machineNo == 'M-02',
    );
    expect(ramuM01.rank, 1);
    expect(ramuM01.presentDays, 2);
    expect(ramuM01.totalStitch, 900000);
    expect(ramuM01.avgStitchPerDay, closeTo(450000, 0.1));

    expect(ramuM02.presentDays, 1);
    expect(ramuM02.totalStitch, 300000);
    expect(ramuM02.avgStitchPerDay, closeTo(300000, 0.1));
    expect(ramuM02.rank, 3);
  });

  test('PDF builders generate valid PDF bytes for machine-wise and sectioned operator rankings', () async {
    final d1 = DateTime(2026, 12, 1);
    final entries = [
      ProductionEntry(
        date: d1,
        createdAt: d1,
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: AppStrings.shiftDay,
        operatorName: 'RAMU',
        totalStitch: 480000,
        finalAmount: 600,
      ),
      ProductionEntry(
        date: d1,
        createdAt: d1,
        khataName: '400',
        machineNo: 'M-05',
        shift: AppStrings.shiftNight,
        operatorName: 'SHYAM',
        totalStitch: 360000,
        finalAmount: 450,
      ),
    ];
    final report = ProductionAnalytics.analyze(
      entries,
      knownOperators: const ['RAMU', 'SHYAM'],
      knownOperatorMachines: const {
        'RAMU': ['Beads::M-01'],
        'SHYAM': ['400::M-05'],
      },
    );
    const prefs = AppPreferences();

    for (final groupBy in ['machine', 'khata']) {
      final bytes = await ProductionPdfBuilder.buildOperatorRanking(
        report: report,
        prefs: prefs,
        config: PdfReportConfig(
          headerTitle: 'PRODUCTION PULSE',
          machineWiseOperators: true,
          rankingGroupBy: groupBy,
        ),
        rawEntries: entries,
      );
      expect(bytes.length, greaterThan(100));
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    }

    final previewBytes = await RankingsPdfBuilder.build(
      title: 'Machine-wise Operator Ranking',
      periodLabel: '01-12-2026',
      filterSummary: 'All Khatas',
      calcMode: RankingCalcMode.totalStitch,
      prefs: prefs,
      headers: const ['Rank', 'Operator', 'M.No', 'Total Stitch'],
      rows: const [],
      rightAligns: const [false, false, false, true],
      sections: const [
        (
          title: 'Beads • M-01 (1 entries)',
          rows: [
            ['#1', 'RAMU', 'M-01', '4,80,000'],
          ],
        ),
      ],
    );
    expect(previewBytes.length, greaterThan(100));
    expect(String.fromCharCodes(previewBytes.take(4)), '%PDF');
  });

  testWidgets('RankingsScreen supports Op+M.No & Machine-wise grouping and PdfExportScreen switches to Operator Ranking', (tester) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: RankingsScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('M.No'), findsWidgets);
    expect(find.text('Khata'), findsWidgets);

    // Switch Operator mode to Op + M.No
    await tester.tap(find.text('Combined'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Op + M.No').last);
    await tester.pumpAndSettle();
    expect(find.text('M.No'), findsWidgets);
    expect(find.text('Khata'), findsWidgets);

    // Switch Table grouping to By Machine
    await tester.tap(find.text('Single List'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('By Machine').last);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('• M-'), findsWidgets);

    // Now test PdfExportScreen switching to Operator Ranking
    const printingChannel = MethodChannel('net.nfet.printing');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(printingChannel, (call) async {
      if (call.method == 'printingInfo') {
        return <String, dynamic>{
          'directPrint': false,
          'dynamicLayout': false,
          'canPrint': false,
          'canConvertHtml': false,
          'canShare': false,
          'canRaster': false,
        };
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(printingChannel, null);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: PdfExportScreen())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.text('Report & Rank'), findsOneWidget);
    expect(find.text('Rank Columns'), findsOneWidget);
    expect(find.text('Stitch & Amount'), findsOneWidget);
    expect(find.text('Filters & Date'), findsOneWidget);

    // Change left-side Rank Columns option to St.# Only
    await tester.tap(find.text('St.# + Amt.#'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('St.# Only').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('St.# Only'), findsOneWidget);

    await tester.tap(find.text('Production Sheet'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Operator Ranking').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.text('Operator Mode'), findsOneWidget);
  });

  test('ProductionPdfBuilder places St.# and Amt.# right after Index (#) and supports show/hide options', () {
    final d = DateTime(2026, 12, 27);
    final rows = [
      ProductionEntry(
        date: d,
        createdAt: d,
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: AppStrings.shiftDay,
        operatorName: 'RAMU',
        totalStitch: 400000,
        finalAmount: 500,
      ),
    ];

    final both = ProductionPdfBuilder.resolveProductionHeaders(
      rows,
      const PdfReportConfig(headerTitle: 'T'),
    );
    expect(both.take(4).toList(), [AppStrings.colIndex, 'St.#', 'Amt.#', AppStrings.colDate]);

    final stitchOnly = ProductionPdfBuilder.resolveProductionHeaders(
      rows,
      const PdfReportConfig(
        headerTitle: 'T',
        defaultColumns: PdfColumnConfig(showStitchRank: true, showAmountRank: false),
      ),
    );
    expect(stitchOnly.take(3).toList(), [AppStrings.colIndex, 'St.#', AppStrings.colDate]);

    final amtOnly = ProductionPdfBuilder.resolveProductionHeaders(
      rows,
      const PdfReportConfig(
        headerTitle: 'T',
        defaultColumns: PdfColumnConfig(showStitchRank: false, showAmountRank: true),
      ),
    );
    expect(amtOnly.take(3).toList(), [AppStrings.colIndex, 'Amt.#', AppStrings.colDate]);

    final hidden = ProductionPdfBuilder.resolveProductionHeaders(
      rows,
      const PdfReportConfig(
        headerTitle: 'T',
        defaultColumns: PdfColumnConfig(showStitchRank: false, showAmountRank: false),
      ),
    );
    expect(hidden.take(3).toList(), [AppStrings.colIndex, AppStrings.colDate, AppStrings.colMachine]);
  });

  test('ProductionPdfBuilder assigns 1..16 per-Khata Stitch & Amount ranks, sorts Machine Ascending, and filters separately', () async {
    final d = DateTime(2026, 12, 27);
    final entries = <ProductionEntry>[];
    // Add 16 entries (8 machines x Day & Night) in reverse machine order for Beads
    for (int m = 8; m >= 1; m--) {
      final mNo = 'M-${m.toString().padLeft(2, '0')}';
      // Day: M-08 gets highest stitch (480k), low rate (1.0 -> amt 480); M-01 gets 250k with high rate (3.0 -> amt 750)
      final dayStitch = m * 60000;
      final dayAmt = m == 1 ? 750.0 : (m * 50.0);
      entries.add(ProductionEntry(
        date: d,
        createdAt: d,
        khataName: 'Beads',
        machineNo: mNo,
        shift: AppStrings.shiftDay,
        operatorName: 'OP_D_$m',
        totalStitch: dayStitch,
        finalAmount: dayAmt,
      ));
      // Night: M-08 gets 475k; M-02 gets highest amount (900.0) with moderate stitch (310k)
      final nightStitch = m == 2 ? 310000 : (m * 55000);
      final nightAmt = m == 2 ? 900.0 : (m * 45.0);
      entries.add(ProductionEntry(
        date: d,
        createdAt: d,
        khataName: 'Beads',
        machineNo: mNo,
        shift: AppStrings.shiftNight,
        operatorName: 'OP_N_$m',
        totalStitch: nightStitch,
        finalAmount: nightAmt,
      ));
    }

    const prefs = AppPreferences();
    // 1. Default Machine Ascending order with all 16 ranks
    final ascGroups = ProductionPdfBuilder.prepareProductionGroups(
      entries,
      prefs,
      const PdfReportConfig(
        headerTitle: 'TEST',
        entrySortMode: PdfEntrySortMode.machineAsc,
        khataOrder: ['Beads'],
      ),
    );
    final beadsRows = ascGroups['Beads']!;
    expect(beadsRows.length, 16);
    expect(beadsRows.first.entry.machineNo, 'M-01');
    expect(beadsRows.first.entry.shift, AppStrings.shiftDay);
    expect(beadsRows.last.entry.machineNo, 'M-08');
    expect(beadsRows.last.entry.shift, AppStrings.shiftNight);

    // Every rank 1..16 exists once for both Stitch Rank and Amount Rank
    expect(beadsRows.map((r) => r.stitchRank).toSet(), {for (int i = 1; i <= 16; i++) i});
    expect(beadsRows.map((r) => r.amountRank).toSet(), {for (int i = 1; i <= 16; i++) i});

    // Highest stitch is M-08 Day (480k -> stitchRank 1), highest amount is M-02 Night (900 -> amountRank 1)
    final m08Day = beadsRows.firstWhere((r) => r.entry.machineNo == 'M-08' && r.entry.shift == AppStrings.shiftDay);
    final m02Night = beadsRows.firstWhere((r) => r.entry.machineNo == 'M-02' && r.entry.shift == AppStrings.shiftNight);
    expect(m08Day.stitchRank, 1);
    expect(m02Night.amountRank, 1);
    expect(m02Night.stitchRank, greaterThan(1));

    // 2. Separate Stitch Filter (Top 5 Stitch) vs Separate Amount Filter (Top 3 Amount)
    final top5StitchGroups = ProductionPdfBuilder.prepareProductionGroups(
      entries,
      prefs,
      const PdfReportConfig(
        headerTitle: 'TEST',
        stitchFilter: StitchFilterOption.top5,
        entrySortMode: PdfEntrySortMode.stitchDesc,
      ),
    );
    expect(top5StitchGroups['Beads']!.length, 5);
    expect(top5StitchGroups['Beads']!.map((r) => r.stitchRank).toList(), [1, 2, 3, 4, 5]);

    final top3AmtGroups = ProductionPdfBuilder.prepareProductionGroups(
      entries,
      prefs,
      const PdfReportConfig(
        headerTitle: 'TEST',
        amountFilter: AmountFilterOption.top3,
        entrySortMode: PdfEntrySortMode.amountDesc,
      ),
    );
    expect(top3AmtGroups['Beads']!.length, 3);
    expect(top3AmtGroups['Beads']!.map((r) => r.amountRank).toList(), [1, 2, 3]);

    final pdfBytes = await ProductionPdfBuilder.build(
      rows: entries,
      prefs: prefs,
      config: const PdfReportConfig(
        headerTitle: 'PRODUCTION PULSE',
        entrySortMode: PdfEntrySortMode.machineAsc,
      ),
    );
    expect(pdfBytes.length, greaterThan(200));
    expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
  });

  test('Security, Cascade, Backup Meter/OFF, & PDF Bottom5 fixes hold cleanly', () async {
    // 1. AuthProvider rejects defaultPassword once changed
    final auth = AuthProvider();
    await auth.initialize();
    expect(await auth.changeMasterPassword('OMMAVTAR36', 'SECURE99'), isTrue);
    expect(auth.verifyPassword('OMMAVTAR36'), isFalse);
    expect(auth.verifyPassword('SECURE99'), isTrue);

    // 2. deleteKhata(deleteMachines: true) cascades to machines and operators
    final state = ProductionState();
    await state.initialize();
    await state.saveKhata(const KhataAccount(name: 'TempKhata', displayOrder: 9));
    await state.saveMachine(const MachineUnit(machineNo: 'M-99', name: 'M-99', khataName: 'TempKhata'));
    await state.saveOperator(const OperatorProfile(name: 'TEMP OP', assignedMachines: ['TempKhata::M-99']));
    final tempKhata = state.khatas.firstWhere((k) => k.name == 'TempKhata');
    await state.deleteKhata(tempKhata.id!, deleteMachines: true);
    expect(state.machines.any((m) => m.khataName == 'TempKhata'), isFalse);
    final tempOp = state.operators.firstWhere((o) => o.name == 'TEMP OP');
    expect(tempOp.assignedMachines, isEmpty);

    // 3. Backup restore keeps Rate*Meter rows even with "CUT OFF" notes and preserves auth on merge: true
    final svc = state.backupService;
    expect(svc.verifyIntegrity('{"production_entries": ["bad_row"]}').isValid, isFalse);

    const meterBackupJson = '''
{
  "app": "Production Pulse",
  "version": "1.2.0",
  "khata_accounts": [{"name": "Beads", "display_order": 1, "is_active": 1}],
  "machines": [{"machine_no": "M-01", "name": "M-01", "khata_name": "Beads", "head_capacity": 23, "is_active": 1}],
  "operators": [],
  "production_entries": [
    {
      "date": "2026-12-27",
      "created_at": "2026-12-27T10:00:00",
      "khata_name": "Beads",
      "machine_no": "M-01",
      "shift": "Day",
      "operator_name": "RAMU",
      "total_stitch": 0,
      "calculation_method": "Rate * Meter",
      "meter": 12.5,
      "heads": 23,
      "rate": 40.0,
      "is_breakdown": 0,
      "is_sample": 0,
      "notes": "CUT OFF"
    }
  ],
  "auth_store": [{"auth_key": "auth_users_v1", "auth_value": "[]"}]
}
''';
    await state.restoreBackupJson(meterBackupJson, merge: true);
    final restoredMeter = state.entries.firstWhere(
      (e) => e.khataName == 'Beads' && e.machineNo == 'M-01' && e.notes == 'CUT OFF',
    );
    expect(restoredMeter.isBreakdown, isFalse);
    expect(restoredMeter.isMeterMode, isTrue);
    expect(restoredMeter.meter, 12.5);
    await auth.initialize();
    expect(PasswordHasher.isHashed(auth.masterPassword), isTrue);
    expect(auth.verifyPassword('SECURE99'), isTrue);

    // 4. ProductionPdfBuilder bottom5 excludes OFF breakdowns when active entries exist & Sample summary works
    final d = DateTime(2026, 12, 27);
    final mixed = <ProductionEntry>[
      for (int i = 1; i <= 6; i++)
        ProductionEntry(
          date: d,
          createdAt: d,
          khataName: 'Beads',
          machineNo: 'M-0$i',
          shift: AppStrings.shiftDay,
          operatorName: 'OP$i',
          totalStitch: i * 100000,
          finalAmount: i * 100.0,
          isSample: i == 1,
        ),
      for (int i = 7; i <= 11; i++)
        ProductionEntry(
          date: d,
          createdAt: d,
          khataName: 'Beads',
          machineNo: 'M-${i.toString().padLeft(2, '0')}',
          shift: AppStrings.shiftDay,
          operatorName: 'NONE',
          totalStitch: 0,
          finalAmount: 0,
          isBreakdown: true,
        ),
    ];
    final b5 = ProductionPdfBuilder.prepareProductionGroups(
      mixed,
      const AppPreferences(),
      const PdfReportConfig(headerTitle: 'T', stitchFilter: StitchFilterOption.bottom5),
    );
    expect(b5['Beads']!.every((r) => !r.entry.isBreakdown), isTrue);

    final smpPdf = await ProductionPdfBuilder.build(
      rows: mixed.where((e) => e.isSample).toList(),
      prefs: const AppPreferences(),
      config: const PdfReportConfig(headerTitle: 'SMP', sampleMode: 'Sample'),
    );
    expect(smpPdf.length, greaterThan(100));
  });

  testWidgets('ConfirmDialog Enter on Cancel returns false and GridAutocompleteCell ignores selection-only changes', (tester) async {
    bool? dialogRes;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                dialogRes = await showConfirmDialog(ctx, title: 'Confirm?', message: 'Test');
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Move focus to Cancel button and press Enter -> must NOT confirm
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(dialogRes, isFalse);

    // GridAutocompleteCell with openOnFocus: false and non-empty controller must stay closed on focus
    final ctrl = TextEditingController(text: 'CORD');
    final fn = FocusNode();
    addTearDown(() {
      ctrl.dispose();
      fn.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GridAutocompleteCell(
            controller: ctrl,
            focusNode: fn,
            enabled: true,
            prefs: const AppPreferences(),
            hintText: 'NONE',
            openOnFocus: false,
            options: const ['CORD', 'BEADS'],
            onNextField: () {},
            onPrevField: () {},
            onNextRow: () {},
            onPrevRow: () {},
          ),
        ),
      ),
    );
    fn.requestFocus();
    await tester.pumpAndSettle();
    expect(find.text('BEADS'), findsNothing);
  });

  test('DB Khata/Machine merge order, TimeColonFormatter backspace after colon, AuthProvider reset on overwrite, and PDF Top-3 / grouped summary fixes', () async {
    // 1. DB Khata & Machine merge succeeds when non-canonical row precedes canonical row in display_order
    final db = await AppDatabase.instance.database;
    await db.delete(DbTables.machines);
    await db.delete(DbTables.khatas);
    await db.insert(DbTables.khatas, {
      KhataCols.name: '400 Area',
      KhataCols.displayOrder: 0,
      KhataCols.isActive: 1,
    });
    await db.insert(DbTables.khatas, {
      KhataCols.name: '400',
      KhataCols.displayOrder: 2,
      KhataCols.isActive: 1,
    });
    await db.insert(DbTables.machines, {
      MachineCols.khataName: '400 Area',
      MachineCols.machineNo: 'M-01',
      MachineCols.name: 'M-01',
      MachineCols.headCapacity: 28,
      MachineCols.isActive: 1,
    });
    await db.insert(DbTables.machines, {
      MachineCols.khataName: '400',
      MachineCols.machineNo: 'M-01',
      MachineCols.name: 'M-01',
      MachineCols.headCapacity: 28,
      MachineCols.isActive: 1,
    });
    await AppDatabase.instance.closeForTest();
    AppDatabase.instance.configureTestPath('${tmpDir.path}/test.db');
    final db2 = await AppDatabase.instance.database;
    final khataRows = await db2.query(DbTables.khatas, where: '${KhataCols.name} = ?', whereArgs: ['400']);
    final machRows = await db2.query(DbTables.machines, where: '${MachineCols.machineNo} = ?', whereArgs: ['M-01']);
    expect(khataRows.length, 1);
    expect(machRows.length, 1);
    expect(machRows.first[MachineCols.khataName], '400');

    // 2. TimeColonFormatter deletes digit before ':' on Backspace right after colon
    const timeFmt = TimeColonFormatter();
    final bs = timeFmt.formatEditUpdate(
      const TextEditingValue(text: '10:30', selection: TextSelection.collapsed(offset: 3)),
      const TextEditingValue(text: '1030', selection: TextSelection.collapsed(offset: 2)),
    );
    expect(bs.text, '13:0');
    expect(bs.selection.baseOffset, 1);

    // 3. AuthProvider resets stale logged-in session when initialize() runs after overwrite
    final state = ProductionState();
    await state.initialize();
    final auth = AuthProvider();
    await auth.initialize();
    expect(await auth.login('admin', 'admin123'), isTrue);
    expect(auth.isAuthenticated, isTrue);
    const overwriteBackup = '{"app":"Production Pulse","version":"1.2.0","khata_accounts":[],"machines":[],"operators":[],"production_entries":[]}';
    await state.restoreBackupJson(overwriteBackup, merge: false);
    await auth.initialize();
    expect(auth.isAuthenticated, isFalse);

    // 4. RankingsPdfBuilder filterOperators Top-3 skips zero-shift operators & grouped summary PDF builds cleanly
    final d = DateTime(2026, 12, 27);
    final entries = <ProductionEntry>[
      for (int i = 1; i <= 4; i++)
        ProductionEntry(
          date: d,
          createdAt: d,
          khataName: i.isEven ? '400' : 'Beads',
          machineNo: 'M-0$i',
          shift: AppStrings.shiftDay,
          operatorName: 'OP$i',
          totalStitch: i * 100000,
          finalAmount: i * 100.0,
        ),
    ];
    final report = ProductionAnalytics.analyze(
      entries,
      knownOperators: const ['OP1', 'OP2', 'OP3', 'OP4', 'IDLE1', 'IDLE2'],
    );
    final top3 = RankingsPdfBuilder.filterOperators(
      report.operatorRanks,
      stitchFilter: StitchFilterOption.top3,
      amountFilter: AmountFilterOption.all,
      lowStitchThreshold: 300000,
    );
    expect(top3.length, 3);
    expect(top3.every((r) => r.totalShifts > 0), isTrue);

    final groupedPdf = await ProductionPdfBuilder.buildOperatorRanking(
      report: report,
      prefs: const AppPreferences(),
      config: const PdfReportConfig(
        headerTitle: 'OP GROUPED',
        khataWiseSeparate: true,
        rankingMode: RankingCalcMode.totalStitch,
        includeAmount: true,
      ),
      rawEntries: entries,
    );
    expect(groupedPdf.length, greaterThan(100));
  });

  testWidgets('SettingsScreen disposes cleanly with pending debounce, ProductionCalendarDialog confirms Enter after tap, and ProductionSheetScreen handles composite machine filter & revision cache', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = ProductionState();
    final auth = AuthProvider();
    await tester.runAsync(() async {
      await state.initialize();
      await state.saveKhata(const KhataAccount(name: 'Beads', displayOrder: 1));
      await state.saveKhata(const KhataAccount(name: '400', displayOrder: 2));
      await state.saveMachine(const MachineUnit(machineNo: 'M-01', name: 'M-01', khataName: 'Beads', headCapacity: 23));
      await state.saveMachine(const MachineUnit(machineNo: 'M-01', name: 'M-01', khataName: '400', headCapacity: 28));
      await state.saveEntry(
        ProductionEntry(
          date: DateTime(2026, 12, 27),
          createdAt: DateTime(2026, 12, 27),
          khataName: 'Beads',
          machineNo: 'M-01',
          shift: AppStrings.shiftDay,
          operatorName: 'OP1',
          totalStitch: 200000,
          finalAmount: 250.0,
        ),
      );
      await auth.initialize();
    });

    // 1. SettingsScreen dispose while calculation debounce timer is active
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ProductionState>.value(value: state),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<DriveSyncManager>(create: (_) => DriveSyncManager()),
        ],
        child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
      ),
    );
    await tester.pumpAndSettle();
    final thrField = find.widgetWithText(TextField, '${state.prefs.lowStitchThreshold}');
    expect(thrField, findsOneWidget);
    await tester.enterText(thrField, '325000');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox.shrink())));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(state.prefs.lowStitchThreshold, 325000);

    // 2. ProductionCalendarDialog tapping a day cell and pressing Enter confirms selected date
    DateTime? picked;
    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  picked = await showDialog<DateTime>(
                    context: ctx,
                    builder: (_) => ProductionCalendarDialog(initialDate: DateTime(2026, 12, 27)),
                  );
                },
                child: const Text('PickDate'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('PickDate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, DateTime(2026, 12, 15));

    // 3. ProductionSheetScreen renders cleanly with duplicate M-01 across two Khatas and invalidates KPI cache on edit
    final revBefore = state.revision;
    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: ProductionSheetScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('OP1'), findsOneWidget);
    final saved = state.entries.first;
    await tester.runAsync(() => state.saveEntry(saved.copyWith(totalStitch: 450000, finalAmount: 550.0)));
    expect(state.revision, greaterThan(revBefore));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('MainShell lazy-mounts tabs, preserves BatchMatrix drafts across tab switches, and resizes cleanly', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = ProductionState();
    final auth = AuthProvider();
    await tester.runAsync(() async {
      await state.initialize();
      await auth.initialize();
      await auth.login('admin', 'admin123');
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ProductionState>.value(value: state),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<DriveSyncManager>(create: (_) => DriveSyncManager()),
        ],
        child: const MaterialApp(home: MainShell()),
      ),
    );
    await tester.pumpAndSettle();

    // Only Tab 0 (ProductionSheetScreen) is mounted initially; heavy tabs stay unmounted
    expect(find.byType(ProductionSheetScreen), findsOneWidget);
    expect(find.byType(BatchMatrixScreen), findsNothing);
    expect(find.byType(PdfExportScreen), findsNothing);

    // Switch to Tab 1 (BatchMatrixScreen) and enter a draft design number
    await tester.tap(find.byIcon(Icons.grid_on_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(BatchMatrixScreen), findsOneWidget);
    final matrixFields = find.descendant(
      of: find.byType(BatchMatrixScreen),
      matching: find.byType(TextField),
    );
    await tester.enterText(matrixFields.at(5), 'D-FULL');
    await tester.pump();

    // Switch back to Tab 0 and simulate full-screen resize steps
    await tester.tap(find.byIcon(Icons.table_chart_outlined));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1600, 1000);
    await tester.pump();
    tester.view.physicalSize = const Size(1920, 1200);
    await tester.pumpAndSettle();

    // Switch back to BatchMatrixScreen -> draft preserved and no layout/render exception
    await tester.tap(find.byIcon(Icons.grid_on_outlined));
    await tester.pumpAndSettle();
    expect(find.text('D-FULL'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppPdfViewer builds once per versionKey, skips rebuild on resize, and avoids stuck spinner', (tester) async {
    int buildCalls = 0;
    Widget buildHost(int version) => MaterialApp(
          home: Scaffold(
            body: AppPdfViewer(
              versionKey: version,
              buildPdf: () async {
                buildCalls++;
                return Uint8List.fromList([0x25, 0x50, 0x44, 0x46]);
              },
            ),
          ),
        );

    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildHost(0));
    await tester.pumpAndSettle();
    expect(buildCalls, 1);
    expect(find.textContaining('PDF ready'), findsOneWidget);

    // Resizing window with identical versionKey must NOT rebuild PDF
    tester.view.physicalSize = const Size(1920, 1200);
    await tester.pumpWidget(buildHost(0));
    await tester.pumpAndSettle();
    expect(buildCalls, 1);

    // Bumping versionKey triggers a fresh build
    await tester.pumpWidget(buildHost(1));
    await tester.pumpAndSettle();
    expect(buildCalls, 2);
  });

  test('ProductionState findBestFieldMatch prioritizes Same Machine -> Same Khata -> Cross-Khata and findDuplicateWork catches Stitch/Frame/TBreak/Design combos', () async {
    final state = ProductionState();
    await state.initialize();
    final d = DateTime(2031, 1, 5);

    await state.saveKhata(const KhataAccount(name: 'Beads', displayOrder: 1));
    await state.saveKhata(const KhataAccount(name: '400', displayOrder: 2));
    await state.saveMachine(const MachineUnit(machineNo: 'M-01', name: 'M-01', khataName: 'Beads'));
    await state.saveMachine(const MachineUnit(machineNo: 'M-02', name: 'M-02', khataName: 'Beads'));
    await state.saveMachine(const MachineUnit(machineNo: 'M-01', name: 'M-01', khataName: '400'));

    await state.saveEntry(ProductionEntry(
      date: d,
      createdAt: d,
      khataName: '400',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'OP_CROSS',
      frame: 'F99',
      threadBreakCount: 7,
      totalStitch: 412345,
      designNo: 'D-777',
      heads: 28,
      rate: 1.5,
    ));
    await state.saveEntry(ProductionEntry(
      date: d,
      createdAt: d,
      khataName: 'Beads',
      machineNo: 'M-02',
      shift: AppStrings.shiftDay,
      operatorName: 'OP_KHATA',
      frame: 'F55',
      threadBreakCount: 5,
      totalStitch: 512345,
      designNo: 'D-777',
      heads: 23,
      rate: 1.25,
    ));
    await state.saveEntry(ProductionEntry(
      date: d,
      createdAt: d,
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'OP_MACH',
      frame: 'F11',
      threadBreakCount: 3,
      totalStitch: 612345,
      designNo: 'D-777',
      heads: 23,
      rate: 1.25,
    ));

    // When Design matches across all 3 entries, Same Machine (Beads M-01) wins
    final dMatch = state.findBestFieldMatch(
      khata: 'Beads',
      machineNo: 'M-01',
      frame: '',
      threadBreak: 0,
      totalStitch: 0,
      designNo: 'D-777',
    );
    expect(dMatch, isNotNull);
    expect(dMatch!.sameMachine, isTrue);
    expect(dMatch.entry.machineNo, 'M-01');
    expect(dMatch.matchedFields, contains('Design'));

    // Stitch + Design triggers hard duplicate block with matchedFields
    final dupStitchDesign = state.findDuplicateWork(
      threadBreak: 0,
      totalStitch: 612345,
      frame: '',
      designNo: 'D-777',
    );
    expect(dupStitchDesign, isNotNull);
    expect(dupStitchDesign!.matchedFields, containsAll(['Stitch', 'Design']));

    // Frame + T.Break (>0) + Design triggers hard duplicate block even without Stitch
    final dupNonStitch = state.findDuplicateWork(
      threadBreak: 7,
      totalStitch: 0,
      frame: 'F99',
      designNo: 'D-777',
    );
    expect(dupNonStitch, isNotNull);
    expect(dupNonStitch!.matchedFields, containsAll(['Frame', 'T.Break', 'Design']));
  });

  testWidgets('BatchMatrixScreen shows live Match Alert for Stitch/Frame/T.Break/Design & unsaved siblings', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());
    final day1 = DateTime(2031, 2, 10);
    final day2 = DateTime(2031, 2, 11);

    final sortedKhatas = state.activeKhatas.toList()..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    final firstKhata = sortedKhatas.first.name;
    final firstMachine = state.machinesForKhata(firstKhata).first.machineNo;

    await tester.runAsync(() => state.saveEntry(ProductionEntry(
          date: day1,
          createdAt: day1,
          khataName: firstKhata,
          machineNo: firstMachine,
          shift: AppStrings.shiftDay,
          operatorName: 'RAJU',
          frame: 'F42',
          threadBreakCount: 4,
          totalStitch: 389999,
          designNo: 'D-999',
          heads: 23,
          rate: 1.25,
        )));

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(home: BatchMatrixScreen(initialDate: day2)),
      ),
    );
    await tester.pumpAndSettle();

    final fields = find.descendant(of: find.byType(ListView).first, matching: find.byType(TextField));
    // Row 0: enter Stitch matching day1 Same Machine -> live alert must appear
    await tester.enterText(fields.at(3), '389999');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.textContaining('Same Machine ($firstKhata • $firstMachine)'), findsOneWidget);
    expect(find.textContaining('[Matched: Stitch]'), findsOneWidget);

    // Also match Design -> upgrades live alert to Duplicate Work Alert [Matched: Stitch, Design]
    await tester.enterText(fields.at(4), 'D-999');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.textContaining('Duplicate Work Alert'), findsOneWidget);
    expect(find.textContaining('Stitch, Design'), findsAtLeastNWidgets(1));
  });

  test('Multi-page PDF generation on all 113 real factory entries & 50+ ranking rows completes rapidly without Column spanning deadlock', () async {
    final state = ProductionState();
    await state.initialize();
    expect(state.entries.length, greaterThanOrEqualTo(100));

    final khataOrder = state.activeKhatas.map((k) => k.name).toList();
    final cfg = PdfReportConfig(
      headerTitle: state.prefs.companyName,
      khataWiseSeparate: true,
      khataOrder: khataOrder,
    );

    final sw = Stopwatch()..start();
    final prodBytes = await ProductionPdfBuilder.build(
      rows: state.entries,
      prefs: state.prefs,
      config: cfg,
    );
    final report = ProductionAnalytics.analyze(
      state.entries,
      knownOperators: state.activeOperators.map((o) => o.name).toList(),
    );
    final opBytes = await ProductionPdfBuilder.buildOperatorRanking(
      report: report,
      prefs: state.prefs,
      config: cfg,
      rawEntries: state.entries,
    );
    final rankBytes = await RankingsPdfBuilder.build(
      title: 'Full Multi-Page Ranking',
      periodLabel: report.periodLabel,
      filterSummary: 'All',
      calcMode: RankingCalcMode.totalStitch,
      prefs: state.prefs,
      headers: const ['#', 'Operator', 'Shifts', 'Total Stitch', 'Total Amount'],
      rows: [
        for (int i = 0; i < 60; i++)
          ['#${i + 1}', 'OP_${i + 1}', '4', '350000', 'Rs.5000.00'],
      ],
      rightAligns: const [false, false, false, true, true],
    );
    sw.stop();

    expect(prodBytes.length, greaterThan(1000));
    expect(opBytes.length, greaterThan(1000));
    expect(rankBytes.length, greaterThan(1000));
    expect(sw.elapsedMilliseconds, lessThan(5000));
  });

  test('Meter duplicate guard, Trash restore slot block, Sample Meter backup dedup, and Master alias rename guard', () async {
    final state = ProductionState();
    await state.initialize();
    final d = DateTime(2031, 4, 1);

    // 1. Meter mode duplicate detection (findBestFieldMatch & findDuplicateWork)
    await state.saveEntry(ProductionEntry(
      date: d,
      createdAt: d,
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'OPM',
      calculationMethod: ProductionEntry.methodMeter,
      meter: 120.5,
      designNo: 'DM-10',
      heads: 23,
      rate: 40.0,
    ));
    final mMatch = state.findBestFieldMatch(
      khata: 'Beads',
      machineNo: 'M-02',
      frame: '',
      threadBreak: 0,
      totalStitch: 0,
      designNo: 'DM-10',
      meter: 120.5,
      isMeter: true,
    );
    expect(mMatch, isNotNull);
    expect(mMatch!.isHardDuplicate, isTrue);
    expect(mMatch.matchedFields, containsAll(['Meter', 'Design']));
    expect(
      state.findDuplicateWork(
        threadBreak: 0,
        totalStitch: 0,
        frame: '',
        designNo: 'DM-10',
        meter: 120.5,
        isMeter: true,
      ),
      isNotNull,
    );

    // 2. Trash single-item restore rejects duplicate real slot
    final saved = state.entries.firstWhere((e) => e.khataName == 'Beads' && e.machineNo == 'M-01' && e.designNo == 'DM-10');
    await state.deleteEntry(saved);
    final trashId = (state.trash.first['id'] as num).toInt();
    await state.saveEntry(ProductionEntry(
      date: d,
      createdAt: d,
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'OPM2',
      totalStitch: 222222,
      designNo: 'DM-11',
      heads: 23,
      rate: 1.25,
    ));
    await expectLater(state.restoreFromTrash(trashId), throwsStateError);

    // 3. Smart Merge preserves distinct Sample Meter values and prevents re-merge duplicates
    const sampleMetersJson = '''
{
  "app": "Production Pulse",
  "version": "1.2.0",
  "khata_accounts": [{"name": "Beads", "display_order": 1, "is_active": 1}],
  "machines": [{"machine_no": "M-01", "name": "M-01", "khata_name": "Beads", "head_capacity": 23, "is_active": 1}],
  "operators": [],
  "production_entries": [
    {
      "date": "2031-04-02",
      "created_at": "2031-04-02T10:00:00",
      "khata_name": "Beads",
      "machine_no": "M-01",
      "shift": "Day",
      "operator_name": "RAMU",
      "total_stitch": 999,
      "calculation_method": "Rate * Meter",
      "meter": 12.5,
      "design_no": "DM-SMP",
      "heads": 23,
      "rate": 40.0,
      "is_sample": 1
    },
    {
      "date": "2031-04-02",
      "created_at": "2031-04-02T11:00:00",
      "khata_name": "Beads",
      "machine_no": "M-01",
      "shift": "Day",
      "operator_name": "RAMU",
      "total_stitch": 0,
      "calculation_method": "Rate * Meter",
      "meter": 25.0,
      "design_no": "DM-SMP",
      "heads": 23,
      "rate": 40.0,
      "is_sample": 1
    }
  ]
}
''';
    await state.restoreBackupJson(sampleMetersJson, merge: true);
    expect(state.entries.where((e) => e.isSample && e.designNo == 'DM-SMP').length, 2);
    await state.restoreBackupJson(sampleMetersJson, merge: true);
    expect(state.entries.where((e) => e.isSample && e.designNo == 'DM-SMP').length, 2);

    // 4. Master Khata alias rename conflict blocked at DB layer
    final beads = state.khatas.firstWhere((k) => k.name == 'Beads');
    await expectLater(state.saveKhata(beads.copyWith(name: '400 Area')), throwsStateError);
  });

  testWidgets('BatchMatrixScreen Save All retains conflict banner after later row saves & Locate Row jumps accurately', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());
    final testDate = DateTime(2031, 5, 1);

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(home: BatchMatrixScreen(initialDate: testDate)),
      ),
    );
    await tester.pumpAndSettle();

    final fields = find.descendant(of: find.byType(ListView).first, matching: find.byType(TextField));
    // Row 0 (valid)
    await tester.enterText(fields.at(0), 'OP_ALPHA');
    await tester.enterText(fields.at(3), '212121');
    await tester.enterText(fields.at(4), 'D-501');
    // Row 1 (duplicate Op+Design / Work of Row 0)
    await tester.enterText(fields.at(11), 'OP_ALPHA');
    await tester.enterText(fields.at(11 + 3), '212121');
    await tester.enterText(fields.at(11 + 4), 'D-501');
    // Row 2 (valid after conflict row)
    await tester.enterText(fields.at(22), 'OP_BETA');
    await tester.enterText(fields.at(22 + 3), '313131');
    await tester.enterText(fields.at(22 + 4), 'D-502');
    await tester.pump();

    await tester.runAsync(() async {
      await tester.tap(find.text('${AppStrings.btnSaveAll} (3)'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();

    // Red conflict banner must still be visible and Locate Row must focus cleanly without error
    expect(find.text('Locate Row'), findsOneWidget);
    expect(find.textContaining('D.No: D-501'), findsAtLeastNWidgets(1));
    await tester.tap(find.text('Locate Row'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('ProductionState.saveEntriesBatch persists batch in one reload and verifyIntegrityAsync validates isolate backup', () async {
    final state = ProductionState();
    await state.initialize();
    final baseRev = state.revision;
    final d = DateTime(2031, 6, 15);
    final drafts = [
      ProductionEntry(
        date: d,
        createdAt: d,
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: AppStrings.shiftDay,
        operatorName: 'BATCH_OP_1',
        frame: '11',
        threadBreakCount: 1,
        totalStitch: 250000,
        designNo: 'DB-01',
        heads: 23,
        rate: 1.25,
      ),
      ProductionEntry(
        date: d,
        createdAt: d,
        khataName: 'Beads',
        machineNo: 'M-02',
        shift: AppStrings.shiftDay,
        operatorName: 'BATCH_OP_2',
        frame: '12',
        threadBreakCount: 2,
        totalStitch: 275000,
        designNo: 'DB-02',
        heads: 23,
        rate: 1.25,
      ),
      ProductionEntry(
        date: d,
        createdAt: d,
        khataName: '400',
        machineNo: 'M-01',
        shift: AppStrings.shiftDay,
        operatorName: 'BATCH_OP_3',
        frame: '13',
        threadBreakCount: 3,
        totalStitch: 300000,
        designNo: 'DB-03',
        heads: 28,
        rate: 1.25,
      ),
    ];

    await state.saveEntriesBatch(drafts);
    expect(state.revision, baseRev + 1);
    expect(state.entries.where((e) => e.operatorName.startsWith('BATCH_OP_')).length, 3);

    final jsonStr = await state.backupService.exportBackupJson();
    final preview = await state.backupService.verifyIntegrityAsync(jsonStr);
    expect(preview.isValid, isTrue);
    expect(preview.productionCount, state.entries.length);

    await state.restoreBackupJson(jsonStr, merge: true);
    expect(state.entries.where((e) => e.operatorName.startsWith('BATCH_OP_')).length, 3);
  });

  test('Machine delete preserves production by default, supports optional trash cascade, restores cleanly with operator assignments & backup', () async {
    final state = ProductionState();
    await state.initialize();
    final d = DateTime(2031, 9, 10);

    final targetMachine = state.machines.firstWhere(
      (m) => m.khataName == 'Beads' && m.machineNo == 'M-01',
    );
    await state.saveOperator(const OperatorProfile(
      name: 'DEL_TEST_OP',
      assignedMachines: ['Beads::M-01'],
    ));
    await state.saveEntry(ProductionEntry(
      date: d,
      createdAt: d,
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'DEL_TEST_OP',
      frame: '21',
      threadBreakCount: 1,
      totalStitch: 310000,
      designNo: 'DM-SAFE-1',
      heads: 23,
      rate: 1.25,
    ));
    // Same machineNo M-01 in a different Khata (400) must never be affected
    await state.saveEntry(ProductionEntry(
      date: d,
      createdAt: d,
      khataName: '400',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'OTHER_KHATA_OP',
      frame: '22',
      threadBreakCount: 2,
      totalStitch: 320000,
      designNo: 'DM-400-1',
      heads: 28,
      rate: 1.25,
    ));

    // 1. Delete machine ONLY (default) -> production entry stays intact, machine goes to Trash
    final removed0 = await state.deleteMachine(targetMachine.id!);
    expect(removed0, 0);
    expect(state.machines.any((m) => m.khataName == 'Beads' && m.machineNo == 'M-01'), isFalse);
    expect(state.entries.any((e) => e.designNo == 'DM-SAFE-1'), isTrue);
    expect(
      state.operators.firstWhere((o) => o.name == 'DEL_TEST_OP').assignedMachines,
      isEmpty,
    );
    final machineTrashId = (state.trash.firstWhere((t) => t[TrashCols.entryType] == DbTables.machines)['id'] as num).toInt();

    // Restore machine from Trash -> machine + operator assignment restored cleanly
    await state.restoreFromTrash(machineTrashId);
    final restoredMachine = state.machines.firstWhere(
      (m) => m.khataName == 'Beads' && m.machineNo == 'M-01',
    );
    expect(
      state.operators.firstWhere((o) => o.name == 'DEL_TEST_OP').assignedMachines,
      contains('Beads::M-01'),
    );

    // 2. Delete machine WITH production records -> both go to Trash, Khata 400 untouched
    final removed1 = await state.deleteMachine(restoredMachine.id!, deleteProductionEntries: true);
    expect(removed1, greaterThanOrEqualTo(1));
    expect(state.machines.any((m) => m.khataName == 'Beads' && m.machineNo == 'M-01'), isFalse);
    expect(state.entries.any((e) => e.designNo == 'DM-SAFE-1'), isFalse);
    expect(state.entries.any((e) => e.designNo == 'DM-400-1'), isTrue);
    expect(state.trash.any((t) => t[TrashCols.entryType] == DbTables.machines), isTrue);
    expect(state.trash.any((t) => t[TrashCols.entryType] == DbTables.production), isTrue);

    // Backup export + Full Overwrite restore preserves Trash machine & entries
    final backupJson = await state.backupService.exportBackupJson();
    await state.restoreBackupJson(backupJson, merge: false);
    expect(state.trash.any((t) => t[TrashCols.entryType] == DbTables.machines), isTrue);
    expect(state.trash.any((t) => t[TrashCols.entryType] == DbTables.production), isTrue);

    // Restore All from Trash -> restores machine FIRST, then entries, with operator assignment intact
    final totalRestored = await state.restoreAllFromTrash();
    expect(totalRestored, greaterThanOrEqualTo(2));
    expect(state.trash, isEmpty);
    expect(state.machines.any((m) => m.khataName == 'Beads' && m.machineNo == 'M-01'), isTrue);
    expect(state.entries.any((e) => e.designNo == 'DM-SAFE-1'), isTrue);
    expect(
      state.operators.firstWhere((o) => o.name == 'DEL_TEST_OP').assignedMachines,
      contains('Beads::M-01'),
    );
  });

  testWidgets('showDeleteMachineDialog defaults to machine-only and toggles optional record delete', (tester) async {
    ({bool deleteEntries})? result;
    const machine = MachineUnit(machineNo: 'M-09', name: 'M-09', khataName: '250', headCapacity: 38);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showDeleteMachineDialog(ctx, machine: machine, entryCount: 2);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    // Unchecked default -> deleteEntries: false
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Machine Only'), findsOneWidget);
    await tester.tap(find.text('Delete Machine Only'));
    await tester.pumpAndSettle();
    expect(result?.deleteEntries, isFalse);

    // Check checkbox -> deleteEntries: true
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(find.text('Delete Machine & 2 Records'), findsOneWidget);
    await tester.tap(find.text('Delete Machine & 2 Records'));
    await tester.pumpAndSettle();
    expect(result?.deleteEntries, isTrue);
  });

  test('Khata delete preserves machines & records by default, supports optional trash cascade, and restores in order across backup', () async {
    final state = ProductionState();
    await state.initialize();
    final d = DateTime(2031, 10, 5);
    await state.saveKhata(const KhataAccount(name: 'TEMP_KHATA', displayOrder: 9));
    await state.saveMachine(const MachineUnit(
      machineNo: 'M-77',
      name: 'M-77',
      khataName: 'TEMP_KHATA',
      headCapacity: 24,
    ));
    await state.saveOperator(const OperatorProfile(
      name: 'KHATA_DEL_OP',
      assignedMachines: ['TEMP_KHATA::M-77'],
    ));
    await state.saveEntry(ProductionEntry(
      date: d,
      createdAt: d,
      khataName: 'TEMP_KHATA',
      machineNo: 'M-77',
      shift: AppStrings.shiftDay,
      operatorName: 'KHATA_DEL_OP',
      frame: '31',
      threadBreakCount: 1,
      totalStitch: 290000,
      designNo: 'DK-SAFE-1',
      heads: 24,
      rate: 1.25,
    ));

    final khata = state.khatas.firstWhere((k) => k.name == 'TEMP_KHATA');

    // 1. Delete Khata ONLY (default) -> machines, operator assignments, and entries stay intact
    final r0 = await state.deleteKhata(khata.id!);
    expect(r0.machines, 0);
    expect(r0.entries, 0);
    expect(state.khatas.any((k) => k.name == 'TEMP_KHATA'), isFalse);
    expect(state.machines.any((m) => m.khataName == 'TEMP_KHATA' && m.machineNo == 'M-77'), isTrue);
    expect(state.entries.any((e) => e.designNo == 'DK-SAFE-1'), isTrue);
    expect(
      state.operators.firstWhere((o) => o.name == 'KHATA_DEL_OP').assignedMachines,
      contains('TEMP_KHATA::M-77'),
    );

    final kTrashId = (state.trash.firstWhere((t) => t[TrashCols.entryType] == DbTables.khatas)['id'] as num).toInt();
    await state.restoreFromTrash(kTrashId);
    final restoredKhata = state.khatas.firstWhere((k) => k.name == 'TEMP_KHATA');

    // 2. Delete Khata WITH machines AND production records -> all 3 go to Trash
    final r1 = await state.deleteKhata(
      restoredKhata.id!,
      deleteMachines: true,
      deleteProductionEntries: true,
    );
    expect(r1.machines, 1);
    expect(r1.entries, 1);
    expect(state.khatas.any((k) => k.name == 'TEMP_KHATA'), isFalse);
    expect(state.machines.any((m) => m.khataName == 'TEMP_KHATA'), isFalse);
    expect(state.entries.any((e) => e.designNo == 'DK-SAFE-1'), isFalse);
    expect(state.trash.any((t) => t[TrashCols.entryType] == DbTables.khatas), isTrue);
    expect(state.trash.any((t) => t[TrashCols.entryType] == DbTables.machines), isTrue);
    expect(state.trash.any((t) => t[TrashCols.entryType] == DbTables.production), isTrue);

    // Backup export + Full Overwrite restore -> Trash persists -> Restore All restores Khata -> Machine -> Entry
    final backupJson = await state.backupService.exportBackupJson();
    await state.restoreBackupJson(backupJson, merge: false);
    final restoredTotal = await state.restoreAllFromTrash();
    expect(restoredTotal, 3);
    expect(state.trash, isEmpty);
    expect(state.khatas.any((k) => k.name == 'TEMP_KHATA'), isTrue);
    expect(state.machines.any((m) => m.khataName == 'TEMP_KHATA' && m.machineNo == 'M-77'), isTrue);
    expect(state.entries.any((e) => e.designNo == 'DK-SAFE-1'), isTrue);
    expect(
      state.operators.firstWhere((o) => o.name == 'KHATA_DEL_OP').assignedMachines,
      contains('TEMP_KHATA::M-77'),
    );
  });

  testWidgets('showDeleteKhataDialog defaults unchecked and allows independent machine/record selection', (tester) async {
    ({bool deleteMachines, bool deleteEntries})? result;
    const khata = KhataAccount(name: 'Beads', displayOrder: 1);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showDeleteKhataDialog(ctx, khata: khata, machineCount: 3, entryCount: 5);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Khata Only'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('Delete Khata & 3 Machines'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    expect(find.text('Delete Khata & 3 Machines & 5 Records'), findsOneWidget);
    await tester.tap(find.text('Delete Khata & 3 Machines & 5 Records'));
    await tester.pumpAndSettle();
    expect(result?.deleteMachines, isTrue);
    expect(result?.deleteEntries, isTrue);
  });

  test('Operator delete preserves records by default, supports optional trash cascade, restores defaultOperator across backup', () async {
    final state = ProductionState();
    await state.initialize();
    final d = DateTime(2031, 11, 2);

    await state.saveOperator(const OperatorProfile(name: 'OP_TRASH_TEST', assignedMachines: ['Beads::M-02']));
    await state.saveMachine(
      state.machines
          .firstWhere((m) => m.khataName == 'Beads' && m.machineNo == 'M-02')
          .copyWith(defaultOperator: 'OP_TRASH_TEST'),
    );
    await state.saveEntry(ProductionEntry(
      date: d,
      createdAt: d,
      khataName: 'Beads',
      machineNo: 'M-02',
      shift: AppStrings.shiftDay,
      operatorName: 'OP_TRASH_TEST',
      frame: '41',
      threadBreakCount: 1,
      totalStitch: 280000,
      designNo: 'DO-SAFE-1',
      heads: 23,
      rate: 1.25,
    ));

    final op = state.operators.firstWhere((o) => o.name == 'OP_TRASH_TEST');

    // 1. Delete Operator ONLY (default) -> entry stays safe, defaultOperator cleared, operator in Trash
    final r0 = await state.deleteOperator(op.id!);
    expect(r0, 0);
    expect(state.operators.any((o) => o.name == 'OP_TRASH_TEST'), isFalse);
    expect(state.entries.any((e) => e.designNo == 'DO-SAFE-1'), isTrue);
    expect(
      state.machines.firstWhere((m) => m.khataName == 'Beads' && m.machineNo == 'M-02').defaultOperator,
      isEmpty,
    );

    final opTrashId = (state.trash.firstWhere((t) => t[TrashCols.entryType] == DbTables.operators)['id'] as num).toInt();
    await state.restoreFromTrash(opTrashId);
    expect(state.operators.any((o) => o.name == 'OP_TRASH_TEST'), isTrue);
    expect(
      state.machines.firstWhere((m) => m.khataName == 'Beads' && m.machineNo == 'M-02').defaultOperator,
      'OP_TRASH_TEST',
    );

    // 2. Delete Operator WITH entries -> both in Trash -> Backup & Full Overwrite -> Restore All
    final opAgain = state.operators.firstWhere((o) => o.name == 'OP_TRASH_TEST');
    final r1 = await state.deleteOperator(opAgain.id!, deleteProductionEntries: true);
    expect(r1, 1);
    expect(state.entries.any((e) => e.designNo == 'DO-SAFE-1'), isFalse);
    expect(state.trash.any((t) => t[TrashCols.entryType] == DbTables.operators), isTrue);
    expect(state.trash.any((t) => t[TrashCols.entryType] == DbTables.production), isTrue);

    final backupJson = await state.backupService.exportBackupJson();
    await state.restoreBackupJson(backupJson, merge: false);
    final restored = await state.restoreAllFromTrash();
    expect(restored, 2);
    expect(state.trash, isEmpty);
    expect(state.operators.any((o) => o.name == 'OP_TRASH_TEST'), isTrue);
    expect(state.entries.any((e) => e.designNo == 'DO-SAFE-1'), isTrue);
    expect(
      state.machines.firstWhere((m) => m.khataName == 'Beads' && m.machineNo == 'M-02').defaultOperator,
      'OP_TRASH_TEST',
    );
  });

  testWidgets('showDeleteOperatorDialog defaults unchecked and toggles optional record delete', (tester) async {
    ({bool deleteEntries})? result;
    const op = OperatorProfile(name: 'RAMU');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showDeleteOperatorDialog(ctx, operator: op, entryCount: 4);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Operator Only'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(find.text('Delete Operator & 4 Records'), findsOneWidget);
    await tester.tap(find.text('Delete Operator & 4 Records'));
    await tester.pumpAndSettle();
    expect(result?.deleteEntries, isTrue);
  });

  testWidgets('showPasswordConfirmDialog blocks empty/wrong password and approves valid password', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await showPasswordConfirmDialog(
                  ctx,
                  title: 'Confirm Update',
                  message: 'Enter password to update.',
                  verify: (p) => p == 'SECRET123',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    // 1. Wrong password shows error & keeps dialog open
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'WRONG');
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.text('Incorrect password. Update cancelled.'), findsOneWidget);
    expect(result, isNull);

    // 2. Correct password closes dialog with true
    await tester.enterText(find.byType(TextField), 'SECRET123');
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(result, isTrue);

    // 3. Cancel returns false
    result = null;
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  test('Smart Merge merges Trash items without duplicates', () async {
    final state = ProductionState();
    await state.initialize();
    final d = DateTime(2031, 12, 1);
    final entry = ProductionEntry(
      date: d,
      createdAt: d,
      khataName: 'Beads',
      machineNo: 'M-03',
      shift: AppStrings.shiftDay,
      operatorName: 'MERGE_TRASH_OP',
      frame: '51',
      threadBreakCount: 1,
      totalStitch: 210000,
      designNo: 'DMT-01',
      heads: 23,
      rate: 1.25,
    );
    await state.saveEntry(entry);
    final saved = state.entries.firstWhere((e) => e.designNo == 'DMT-01');
    await state.deleteEntry(saved);
    final beforeCount = state.trash.length;
    expect(beforeCount, greaterThanOrEqualTo(1));

    final backupJson = await state.backupService.exportBackupJson();
    await state.emptyTrash();
    expect(state.trash, isEmpty);

    // Smart Merge brings back Trash item once, and repeating Smart Merge does not duplicate it
    await state.restoreBackupJson(backupJson, merge: true);
    expect(state.trash.length, beforeCount);
    await state.restoreBackupJson(backupJson, merge: true);
    expect(state.trash.length, beforeCount);
  });

  test('PasswordHasher hashes/migrates legacy plaintext and Trash skips corrupt payloads safely', () async {
    final h1 = PasswordHasher.hash('MYPASS99');
    final h2 = PasswordHasher.hash('MYPASS99');
    expect(PasswordHasher.isHashed(h1), isTrue);
    expect(h1, isNot(h2));
    expect(PasswordHasher.verify('MYPASS99', h1), isTrue);
    expect(PasswordHasher.verify('WRONG', h1), isFalse);
    expect(PasswordHasher.verify('LEGACY', 'LEGACY'), isTrue);

    expect(tryDecodeTrashPayload('not valid json'), isNull);
    expect(tryDecodeTrashPayload('[1,2,3]'), isNull);
    expect(tryDecodeTrashPayload('{"name":"ok"}'), {'name': 'ok'});

    // Corrupt trash row in DB must not crash restoreAllFromTrash
    final state = ProductionState();
    await state.initialize();
    final db = await AppDatabase.instance.database;
    final corruptId = await db.insert(DbTables.trash, {
      TrashCols.entryType: DbTables.production,
      TrashCols.title: 'Corrupt Entry',
      TrashCols.payload: '{bad json',
      TrashCols.deletedAt: '',
    });
    final validEntry = ProductionEntry(
      date: DateTime(2031, 12, 10),
      createdAt: DateTime(2031, 12, 10),
      khataName: 'Beads',
      machineNo: 'M-04',
      shift: AppStrings.shiftDay,
      operatorName: 'SAFE_TRASH_OP',
      frame: '61',
      threadBreakCount: 1,
      totalStitch: 245000,
      designNo: 'DST-01',
      heads: 23,
      rate: 1.25,
    );
    await state.saveEntry(validEntry);
    final savedValid = state.entries.firstWhere((e) => e.designNo == 'DST-01');
    await state.deleteEntry(savedValid);

    await expectLater(state.restoreFromTrash(corruptId), throwsStateError);
    final restored = await state.restoreAllFromTrash();
    expect(restored, greaterThanOrEqualTo(1));
    expect(state.entries.any((e) => e.designNo == 'DST-01'), isTrue);

    // Smart Merge dedup when deleted_at is empty
    const legacyTrashJson = '''
{
  "app": "Production Pulse",
  "version": "1.2.0",
  "deleted_entries": [
    {
      "entry_type": "production_entries",
      "title": "Legacy Empty Date Trash",
      "payload": "{\\"khata_name\\":\\"Beads\\",\\"machine_no\\":\\"M-01\\",\\"shift\\":\\"Day\\",\\"operator_name\\":\\"LEG\\"}",
      "deleted_at": ""
    }
  ]
}
''';
    await state.restoreBackupJson(legacyTrashJson, merge: true);
    final c1 = state.trash.where((t) => t[TrashCols.title] == 'Legacy Empty Date Trash').length;
    await state.restoreBackupJson(legacyTrashJson, merge: true);
    final c2 = state.trash.where((t) => t[TrashCols.title] == 'Legacy Empty Date Trash').length;
    expect(c1, 1);
    expect(c2, 1);
  });

  testWidgets('BatchMatrixScreen duplicate work save requires password and saves when valid', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = ProductionState();
    final auth = AuthProvider();
    await tester.runAsync(() async {
      await state.initialize();
      await auth.initialize();
    });

    final d1 = DateTime(2032, 1, 10);
    final d2 = DateTime(2032, 1, 11);
    await tester.runAsync(() => state.saveEntry(ProductionEntry(
      date: d1,
      createdAt: d1,
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: AppStrings.shiftDay,
      operatorName: 'DUP_BASE_OP',
      frame: '05',
      threadBreakCount: 109,
      totalStitch: 211232,
      designNo: '1081',
      heads: 23,
      rate: 1.25,
    )));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ProductionState>.value(value: state),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<DriveSyncManager>(create: (_) => DriveSyncManager()),
        ],
        child: MaterialApp(home: BatchMatrixScreen(initialDate: d2)),
      ),
    );
    await tester.pumpAndSettle();

    final fields = find.descendant(of: find.byType(ListView).first, matching: find.byType(TextField));
    await tester.enterText(fields.at(0), 'NEW_DUP_OP');
    await tester.enterText(fields.at(1), '05');
    await tester.enterText(fields.at(2), '109');
    await tester.enterText(fields.at(3), '224474');
    await tester.enterText(fields.at(4), '1081');
    await tester.pump();

    final saveBtn = find.widgetWithText(ElevatedButton, AppStrings.btnSave).first;
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    // Password prompt opens with duplicate warning details
    expect(find.text('Duplicate Entry — Password Required'), findsOneWidget);
    expect(find.textContaining('Matched: Frame, T.Break, Design'), findsAtLeastNWidgets(1));

    // Enter wrong password -> stays blocked
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'WRONG');
    await tester.tap(find.text('Add New Entry'));
    await tester.pumpAndSettle();
    expect(find.text('Incorrect password. Update cancelled.'), findsOneWidget);
    expect(state.entries.any((e) => e.operatorName == 'NEW_DUP_OP'), isFalse);

    // Enter valid master password -> adds as NEW entry without replacing original!
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'OMMAVTAR36');
    await tester.tap(find.text('Add New Entry'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pumpAndSettle();
    await tester.runAsync(() => state.reloadAll());
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    final savedDup = state.entries.where((e) => e.designNo == '1081').map((e) => '${e.khataName}|${e.machineNo}|${e.operatorName}').toList();
    expect(savedDup, containsAll(['Beads|M-01|DUP_BASE_OP', 'Beads|M-01|NEW_DUP_OP']));
  });
}

