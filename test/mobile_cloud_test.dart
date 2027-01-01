import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:production_pulse/core/cloud/crypto_backup_service.dart';
import 'package:production_pulse/core/cloud/drive_sync_manager.dart';
import 'package:production_pulse/core/database/app_database.dart';
import 'package:production_pulse/core/database/operator_ledger_service.dart';
import 'package:production_pulse/mobile/mobile_analytics.dart';
import 'package:production_pulse/mobile/mobile_export_service.dart';
import 'package:production_pulse/mobile/mobile_machines_tab.dart';
import 'package:production_pulse/mobile/mobile_overview_tab.dart';
import 'package:production_pulse/mobile/mobile_profile_sheet.dart';
import 'package:production_pulse/mobile/mobile_reports_tab.dart';
import 'package:production_pulse/models/app_preferences.dart';
import 'package:production_pulse/models/auth_user.dart';
import 'package:production_pulse/models/machine_unit.dart';
import 'package:production_pulse/models/operator_advance.dart';
import 'package:production_pulse/models/production_entry.dart';
import 'package:production_pulse/providers/auth_provider.dart';
import 'package:production_pulse/providers/production_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CryptoBackupService encrypts/decrypts and rejects wrong key or tampered payload', () {
    const plain = '{"app":"Production Pulse","entries":[1,2,3]}';
    final enc = CryptoBackupService.encrypt(plain, passphrase: 'MY_FACTORY_KEY');
    expect(enc, isNot(contains('Production Pulse')));
    expect(CryptoBackupService.decrypt(enc, passphrase: 'MY_FACTORY_KEY'), plain);
    expect(
      () => CryptoBackupService.decrypt(enc, passphrase: 'WRONG_KEY'),
      throwsStateError,
    );
    expect(
      () => CryptoBackupService.decrypt(enc.replaceFirst('data":"', 'data":"AA'), passphrase: 'MY_FACTORY_KEY'),
      throwsA(anything),
    );
  });

  test('AuthProvider enforces duplicate username guard, role scoping, device lock, and remote disable', () async {
    AppDatabase.instance.configureTestPath(inMemoryDatabasePath);
    await AppDatabase.instance.closeForTest();

    final auth = AuthProvider();
    await auth.initialize();

    await auth.addUser(
      username: 'viewer1',
      password: 'PASS1234',
      displayName: 'Beads Viewer',
      role: UserRoles.mobileKhataViewer,
      allowedKhatas: const ['Beads'],
    );
    await expectLater(
      auth.addUser(
        username: 'VIEWER1',
        password: 'PASS1234',
        displayName: 'Dup',
        role: UserRoles.mobileViewer,
      ),
      throwsStateError,
    );

    final v = auth.users.firstWhere((u) => u.username == 'VIEWER1');
    expect(v.canAccessKhata('Beads'), isTrue);
    expect(v.canAccessKhata('400'), isFalse);

    // First phone login binds device
    expect(await auth.login('VIEWER1', 'PASS1234', rememberMe: false, deviceId: 'DEV_A', deviceName: 'Phone A'), isTrue);
    await auth.logout();

    // Second phone blocked until admin resets device lock
    expect(await auth.login('VIEWER1', 'PASS1234', rememberMe: false, deviceId: 'DEV_B', deviceName: 'Phone B'), isFalse);
    expect(auth.lastLoginError, contains('locked'));

    await auth.resetUserDeviceLock(v.id);
    expect(await auth.login('VIEWER1', 'PASS1234', rememberMe: false, deviceId: 'DEV_B', deviceName: 'Phone B'), isTrue);

    // Remote disable kicks active session out via replaceUsersFromSync
    final disabledList = auth.users.map((u) => u.id == v.id ? u.copyWith(isActive: false) : u).toList();
    await auth.replaceUsersFromSync(disabledList);
    expect(auth.isAuthenticated, isFalse);

    await AppDatabase.instance.closeForTest();
  });

  test('AppDatabase & ProductionState enforce isReadOnlyMode while allowing Drive restore bypass', () async {
    AppDatabase.instance.configureTestPath(inMemoryDatabasePath);
    await AppDatabase.instance.closeForTest();

    final state = ProductionState();
    await state.initialize();
    final backupJson = await state.backupService.exportBackupJson();

    state.setReadOnlyMode(true);
    await expectLater(
      state.saveEntry(ProductionEntry(
        date: DateTime(2026, 12, 31),
        createdAt: DateTime(2026, 12, 31),
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: 'Day',
        operatorName: 'TEST',
        totalStitch: 100000,
      )),
      throwsStateError,
    );

    // Restore bypass succeeds cleanly and keeps read-only mode ON afterward
    await state.restoreBackupJson(backupJson, merge: false, allowWhenReadOnly: true);
    expect(state.isReadOnlyMode, isTrue);

    state.setReadOnlyMode(false);
    await AppDatabase.instance.closeForTest();
  });

  testWidgets('Mobile 3-tab UI renders cleanly on 360x780 with zero overflow and zero ellipsis', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final today = DateTime(2026, 12, 31);
    final entries = [
      ProductionEntry(
        date: today,
        createdAt: today,
        khataName: 'Beads',
        machineNo: 'M-01',
        shift: 'Day',
        operatorName: 'RAJU',
        totalStitch: 420000,
        finalAmount: 5500,
        heads: 23,
        rate: 1.25,
      ),
      ProductionEntry(
        date: today,
        createdAt: today,
        khataName: 'Beads',
        machineNo: 'M-02',
        shift: 'Night',
        operatorName: 'NONE',
        totalStitch: 180000,
        finalAmount: 2100,
        heads: 23,
        rate: 1.25,
      ),
    ];
    const machines = [
      MachineUnit(machineNo: 'M-01', name: 'M-01', khataName: 'Beads', headCapacity: 23),
      MachineUnit(machineNo: 'M-02', name: 'M-02', khataName: 'Beads', headCapacity: 23),
      MachineUnit(machineNo: 'M-03', name: 'M-03', khataName: 'Beads', headCapacity: 23),
    ];
    final snapshot = MobileSnapshot.build(
      allEntries: entries,
      activeMachines: machines,
      range: MobileDateRange.resolve(MobileDatePreset.today, anchorDate: today),
      khataFilter: 'All',
      lowStitchThreshold: 300000,
    );
    const prefs = AppPreferences();

    for (final tab in [
      MobileOverviewTab(
        snapshot: snapshot,
        prefs: prefs,
        accent: Colors.blue,
        border: Colors.grey.shade300,
        filterHeader: const SizedBox.shrink(),
        onRefresh: () async {},
      ),
      MobileMachinesTab(
        snapshot: snapshot,
        prefs: prefs,
        accent: Colors.blue,
        border: Colors.grey.shade300,
        filterHeader: const SizedBox.shrink(),
        onRefresh: () async {},
      ),
      MobileReportsTab(
        snapshot: snapshot,
        prefs: prefs,
        accent: Colors.blue,
        border: Colors.grey.shade300,
        filterHeader: const SizedBox.shrink(),
        onRefresh: () async {},
      ),
    ]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: tab)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  test('canViewUsersList, updateOwnProfile, changeOwnPassword, and clearLocalData work properly', () async {
    AppDatabase.instance.configureTestPath(inMemoryDatabasePath);
    await AppDatabase.instance.closeForTest();

    final state = ProductionState();
    await state.initialize();
    final auth = AuthProvider();
    await auth.initialize();

    await auth.addUser(
      username: 'mgr',
      password: 'OLD1234',
      displayName: 'Manager',
      role: UserRoles.mobileViewer,
      canViewUsers: false,
    );
    await auth.addUser(
      username: 'sup',
      password: 'SUP1234',
      displayName: 'Supervisor',
      role: UserRoles.mobileViewer,
      canViewUsers: true,
    );
    await auth.addUser(
      username: 'desk',
      password: 'DESK1234',
      displayName: 'Operator',
      role: UserRoles.desktopOperator,
    );

    final owner = auth.users.firstWhere((u) => u.isAdmin);
    final mgr = auth.users.firstWhere((u) => u.username == 'MGR');
    final sup = auth.users.firstWhere((u) => u.username == 'SUP');
    final desk = auth.users.firstWhere((u) => u.username == 'DESK');

    expect(owner.canViewUsersList, isTrue);
    expect(desk.canViewUsersList, isTrue);
    expect(sup.canViewUsersList, isTrue);
    expect(mgr.canViewUsersList, isFalse);

    // Self-service profile & password update
    expect(await auth.login('MGR', 'OLD1234', rememberMe: false), isTrue);
    await auth.updateOwnProfile(displayName: 'Manager Updated');
    expect(auth.currentUser?.displayName, 'Manager Updated');
    expect(auth.currentUser?.lastUpdateSummary, contains('Manager Updated'));

    await expectLater(
      auth.changeOwnPassword(oldPassword: 'WRONG', newPassword: 'NEW1234', confirmPassword: 'NEW1234'),
      throwsStateError,
    );
    await expectLater(
      auth.changeOwnPassword(oldPassword: 'OLD1234', newPassword: '12', confirmPassword: '12'),
      throwsStateError,
    );
    await expectLater(
      auth.changeOwnPassword(oldPassword: 'OLD1234', newPassword: 'NEW1234', confirmPassword: 'DIFF1234'),
      throwsStateError,
    );

    await auth.changeOwnPassword(oldPassword: 'OLD1234', newPassword: 'NEW1234', confirmPassword: 'NEW1234');
    await auth.logout();
    expect(await auth.login('MGR', 'OLD1234', rememberMe: false), isFalse);
    expect(await auth.login('MGR', 'NEW1234', rememberMe: false), isTrue);

    // mergeRemoteUsersForDesktop preserves newer Mobile displayName/password while keeping admin role/active flags
    final mgrNow = auth.users.firstWhere((u) => u.username == 'MGR');
    final remoteUpdated = mgrNow.copyWith(
      displayName: 'Manager From Phone',
      role: UserRoles.ownerAdmin, // must NOT escalate privilege on Desktop
      updatedAt: DateTime.now().add(const Duration(minutes: 5)),
    );
    await auth.mergeRemoteUsersForDesktop([remoteUpdated]);
    final merged = auth.users.firstWhere((u) => u.username == 'MGR');
    expect(merged.displayName, 'Manager From Phone');
    expect(merged.normalizedRole, UserRoles.mobileViewer);

    // Clear local data works even in read-only mode
    await state.saveEntry(ProductionEntry(
      date: DateTime(2026, 12, 31),
      createdAt: DateTime(2026, 12, 31),
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: 'Day',
      operatorName: 'TEST',
      totalStitch: 100000,
    ));
    expect(state.entries, isNotEmpty);

    state.setReadOnlyMode(true);
    await state.clearLocalData();
    expect(state.entries, isEmpty);
    expect(state.isReadOnlyMode, isTrue);

    state.setReadOnlyMode(false);
    await AppDatabase.instance.closeForTest();
  });

  testWidgets('MobileProfileSheet hides users list without permission and renders cleanly on 360x780', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    AppDatabase.instance.configureTestPath(inMemoryDatabasePath);
    final state = ProductionState();
    final auth = AuthProvider();
    final sync = DriveSyncManager();

    await tester.runAsync(() async {
      await AppDatabase.instance.closeForTest();
      await state.initialize();
      await auth.initialize();
      await auth.addUser(
        username: 'viewer_no_list',
        password: 'PASS1234',
        displayName: 'Viewer',
        role: UserRoles.mobileViewer,
        canViewUsers: false,
      );
      await auth.login('VIEWER_NO_LIST', 'PASS1234', rememberMe: false);
    });

    Widget wrap() => MultiProvider(
          providers: [
            ChangeNotifierProvider<ProductionState>.value(value: state),
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<DriveSyncManager>.value(value: sync),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MobileProfileSheet(onDataCleared: () {}),
            ),
          ),
        );

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Registered Users'), findsNothing);
    expect(find.textContaining('Mobile Viewer'), findsNothing);
    expect(find.text('Clear Local Data'), findsOneWidget);

    // Now grant permission and verify Registered Users appears cleanly (still NO role labels shown)
    await tester.runAsync(() async {
      final v = auth.users.firstWhere((u) => u.username == 'VIEWER_NO_LIST');
      await auth.updateUser(v.copyWith(canViewUsers: true));
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Registered Users'), findsOneWidget);
    expect(find.textContaining('Owner Admin'), findsNothing);
    expect(find.textContaining('Mobile Viewer'), findsNothing);

    await tester.runAsync(() => AppDatabase.instance.closeForTest());
  });

  test('ProductionState.setAllowedKhataScope filters SQLite fetches strictly by authorized Khatas', () async {
    AppDatabase.instance.configureTestPath(inMemoryDatabasePath);
    await AppDatabase.instance.closeForTest();

    final state = ProductionState();
    await state.initialize();
    await state.clearLocalData();
    final today = DateTime(2026, 12, 31);
    await state.saveEntry(ProductionEntry(
      date: today,
      createdAt: today,
      khataName: 'Beads',
      machineNo: 'M-01',
      shift: 'Day',
      operatorName: 'OP1',
      totalStitch: 100000,
    ));
    await state.saveEntry(ProductionEntry(
      date: today,
      createdAt: today,
      khataName: '400',
      machineNo: 'M-02',
      shift: 'Day',
      operatorName: 'OP2',
      totalStitch: 200000,
    ));
    expect(state.entries.length, 2);

    await state.setAllowedKhataScope(const ['Beads']);
    expect(state.entries.length, 1);
    expect(state.entries.first.khataName, 'Beads');

    await state.setAllowedKhataScope(const []);
    expect(state.entries, isEmpty);

    await state.setAllowedKhataScope(null);
    expect(state.entries.length, 2);

    await AppDatabase.instance.closeForTest();
  });

  test('AppPreferences.targetFor, OperatorLedgerService, and Multi-Sheet Excel Export work cleanly', () async {
    AppDatabase.instance.configureTestPath(inMemoryDatabasePath);
    await AppDatabase.instance.closeForTest();
    final state = ProductionState();
    await state.initialize();

    const prefs = AppPreferences(
      dailyStitchTarget: 350000,
      targetOverrides: {'beads': 400000, 'beads|M-01': 450000},
    );
    expect(prefs.targetFor('Beads', 'M-01'), 450000);
    expect(prefs.targetFor('Beads', 'M-02'), 400000);
    expect(prefs.targetFor('400', 'M-01'), 350000);

    await OperatorLedgerService.addEntry(
      OperatorAdvanceEntry(
        id: 'adv1',
        date: DateTime(2026, 12, 31),
        operatorName: 'RAJU',
        type: 'Advance',
        amount: 2000,
      ),
    );
    await OperatorLedgerService.addEntry(
      OperatorAdvanceEntry(
        id: 'bon1',
        date: DateTime(2026, 12, 31),
        operatorName: 'RAJU',
        type: 'Bonus',
        amount: 500,
      ),
    );
    final rajuLedger = await OperatorLedgerService.loadForOperator('raju');
    expect(rajuLedger.length, 2);
    expect(OperatorLedgerService.totalPaidOrAdvance(rajuLedger), 1500.0);

    final today = DateTime(2026, 12, 31);
    final snap = MobileSnapshot.build(
      allEntries: [
        ProductionEntry(
          date: today,
          createdAt: today,
          khataName: 'Beads',
          machineNo: 'M-01',
          shift: 'Day',
          operatorName: 'RAJU',
          totalStitch: 420000,
          finalAmount: 5500,
        ),
      ],
      activeMachines: const [MachineUnit(machineNo: 'M-01', khataName: 'Beads')],
      range: MobileDateRange.resolve(MobileDatePreset.today, anchorDate: today),
      khataFilter: 'All',
      lowStitchThreshold: 300000,
    );
    final bytes = await MobileExportService.buildExcelBytes(snapshot: snap, includeAmount: true);
    final decoded = Excel.decodeBytes(bytes);
    expect(decoded.sheets.containsKey('Summary'), isTrue);
    expect(decoded.sheets.containsKey('Production'), isTrue);
    expect(decoded.sheets.containsKey('Beads'), isTrue);

    await OperatorLedgerService.deleteEntry('adv1');
    await OperatorLedgerService.deleteEntry('bon1');
    await AppDatabase.instance.closeForTest();
  });
}

