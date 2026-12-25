import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:production_pulse/core/database/app_database.dart';
import 'package:production_pulse/features/production/batch_matrix_screen.dart';
import 'package:production_pulse/providers/production_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('BatchMatrixScreen allows saving row even with empty Operator, D.No, and 0 Stitch/Meter', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    AppDatabase.instance.configureTestPath(inMemoryDatabasePath);
    await AppDatabase.instance.closeForTest();

    final state = ProductionState();
    await tester.runAsync(() => state.initialize());

    await tester.pumpWidget(
      ChangeNotifierProvider<ProductionState>.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(body: BatchMatrixScreen(initialDate: DateTime(2030, 1, 16))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final initialCount = state.entries.length;
    final saveBtn = find.widgetWithText(ElevatedButton, 'Save').first;
    await tester.ensureVisible(saveBtn);
    await tester.runAsync(() async {
      await tester.tap(saveBtn);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(state.entries.length, initialCount + 1);
    final saved = state.entries.first;
    expect(saved.operatorName, 'NONE');
    expect(saved.totalStitch, 0);

    await tester.runAsync(() => AppDatabase.instance.closeForTest());
  });
}
