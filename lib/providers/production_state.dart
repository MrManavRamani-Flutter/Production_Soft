import 'package:flutter/material.dart';
import '../core/database/app_database.dart';
import '../core/database/backup_restore_service.dart';
import '../core/utils/calculation_engine.dart';
import '../core/utils/date_parse_utils.dart';
import '../models/app_preferences.dart';
import '../models/khata_account.dart';
import '../models/machine_unit.dart';
import '../models/operator_profile.dart';
import '../models/production_entry.dart';

/// Central reactive state provider for Production Pulse.
class ProductionState extends ChangeNotifier {
  final AppDatabase _db;
  late final BackupRestoreService _backupService = BackupRestoreService(_db);

  ProductionState({AppDatabase? db}) : _db = db ?? AppDatabase.instance;

  bool _isReady = false;
  List<KhataAccount> _khatas = [];
  List<MachineUnit> _machines = [];
  List<OperatorProfile> _operators = [];
  List<ProductionEntry> _entries = [];
  List<Map<String, dynamic>> _trash = [];
  AppPreferences _prefs = const AppPreferences();
  int _revision = 0;

  bool get isReady => _isReady;
  int get revision => _revision;
  List<KhataAccount> get khatas => _khatas;
  List<KhataAccount> get activeKhatas => _khatas.where((k) => k.isActive).toList();
  List<MachineUnit> get machines => _machines;
  List<MachineUnit> get activeMachines => _machines.where((m) => m.isActive).toList();
  List<OperatorProfile> get operators => _operators;
  List<OperatorProfile> get activeOperators => _operators.where((o) => o.isActive).toList();
  List<ProductionEntry> get entries => _entries;
  List<Map<String, dynamic>> get trash => _trash;
  AppPreferences get prefs => _prefs;
  BackupRestoreService get backupService => _backupService;

  Future<void> initialize() async {
    await _db.seedInitialRealDataIfEmpty((json) => _backupService.restoreFromJson(json));
    await reloadAll();
    _isReady = true;
    notifyListeners();
  }

  Future<void> reloadAll() async {
    _khatas = await _db.getKhatas();
    _machines = await _db.getMachines();
    _operators = await _db.getOperators();
    _entries = await _db.getProductionEntries();
    _trash = await _db.getTrashItems();
    _prefs = await _db.getPreferences();
    _revision++;
    notifyListeners();
  }

  List<MachineUnit> machinesForKhata(String khata) {
    final target = khata.trim().toLowerCase();
    return activeMachines
        .where((m) => khata == 'All Khatas' || m.khataName.trim().toLowerCase() == target)
        .toList();
  }

  List<OperatorProfile> operatorsForMachine(String khata, String machineNo) {
    final assigned = activeOperators.where((o) => o.isAssignedTo(khata, machineNo)).toList();
    if (assigned.isNotEmpty) return assigned;

    final khataPrefix = '${khata.trim().toLowerCase()}::';
    final khataOps = activeOperators
        .where((o) =>
            o.assignedMachines.isEmpty ||
            o.assignedMachines.any((m) => m.trim().toLowerCase().startsWith(khataPrefix)))
        .toList();
    return khataOps.isNotEmpty ? khataOps : activeOperators;
  }

  String autoOperatorFor(String khata, String machineNo) {
    final assigned = activeOperators.where((o) => o.isAssignedTo(khata, machineNo)).toList();
    if (assigned.length == 1) return assigned.first.name;
    final m = activeMachines
        .where((x) =>
            x.khataName.trim().toLowerCase() == khata.trim().toLowerCase() &&
            x.machineNo.trim().toUpperCase() == machineNo.trim().toUpperCase())
        .firstOrNull;
    final defOp = m?.defaultOperator.trim() ?? '';
    if (defOp.isEmpty) return '';
    final isOpActive = activeOperators.any((o) => o.name.trim().toUpperCase() == defOp.toUpperCase());
    return isOpActive ? defOp : '';
  }

  /// Resolves remembered Heads & Rate for a given [khata], [machineNo], and [shift]
  /// on or before [beforeOrOnDate], preferring exact `(khata, machineNo, shift)` matches
  /// with non-breakdown positive values, then falling back cleanly through machine & shift history.
  ({int heads, double rate}) rememberedDefaultsFor({
    required String khata,
    required String machineNo,
    required String shift,
    DateTime? beforeOrOnDate,
    bool isSample = false,
  }) {
    final kTarget = khata.trim().toLowerCase();
    final mTarget = machineNo.trim().toUpperCase();
    final sTarget = shift.trim().toLowerCase();
    final cutoff = beforeOrOnDate != null ? DateParseUtils.dateOnly(beforeOrOnDate) : null;

    final machineObj = activeMachines
            .where((x) => x.khataName.trim().toLowerCase() == kTarget && x.machineNo.trim().toUpperCase() == mTarget)
            .firstOrNull ??
        machines
            .where((x) => x.khataName.trim().toLowerCase() == kTarget && x.machineNo.trim().toUpperCase() == mTarget)
            .firstOrNull;

    T? findMetric<T>(
      bool Function(ProductionEntry e) scope,
      T? Function(ProductionEntry e) selector, {
      required bool strictDate,
    }) {
      for (final nonBreakdownOnly in [true, false]) {
        for (final matchSampleOnly in [true, false]) {
          for (final e in _entries) {
            if (nonBreakdownOnly && e.isBreakdown) continue;
            if (matchSampleOnly && e.isSample != isSample) continue;
            if (strictDate && cutoff != null && DateParseUtils.dateOnly(e.date).isAfter(cutoff)) continue;
            if (!scope(e)) continue;
            final val = selector(e);
            if (val != null) return val;
          }
        }
      }
      return null;
    }

    int? headsOf(ProductionEntry e) => e.heads > 0 ? e.heads : null;
    double? rateOf(ProductionEntry e) => e.rate > 0 ? e.rate : null;

    bool sameKhataMachineShift(ProductionEntry e) =>
        e.khataName.trim().toLowerCase() == kTarget &&
        e.machineNo.trim().toUpperCase() == mTarget &&
        e.shift.trim().toLowerCase() == sTarget;

    bool sameKhataMachine(ProductionEntry e) =>
        e.khataName.trim().toLowerCase() == kTarget &&
        e.machineNo.trim().toUpperCase() == mTarget;

    bool sameKhataShift(ProductionEntry e) =>
        e.khataName.trim().toLowerCase() == kTarget &&
        e.shift.trim().toLowerCase() == sTarget;

    bool sameKhata(ProductionEntry e) => e.khataName.trim().toLowerCase() == kTarget;

    T? searchWithCutoff<T>(List<bool Function(ProductionEntry e)> scopes, T? Function(ProductionEntry e) selector) {
      for (final strict in [if (cutoff != null) true, false]) {
        for (final s in scopes) {
          final found = findMetric(s, selector, strictDate: strict);
          if (found != null) return found;
        }
      }
      return null;
    }

    final resolvedHeads = searchWithCutoff([sameKhataMachineShift, sameKhataMachine], headsOf) ??
        machineObj?.headCapacity ??
        _prefs.defaultHeads;

    final resolvedRate = searchWithCutoff([sameKhataMachineShift, sameKhataMachine, sameKhataShift, sameKhata], rateOf) ??
        _prefs.defaultRate;

    return (heads: resolvedHeads, rate: resolvedRate);
  }

  /// Auto-suggests latest rate, item, and time for a given [designNo] in [khata]/[machineNo]/[shift].
  ProductionEntry? latestForDesign(
    String designNo, {
    required String khata,
    required String machineNo,
    String? shift,
  }) {
    final d = designNo.trim().toLowerCase();
    if (d.isEmpty) return null;
    final kTarget = khata.trim().toLowerCase();
    final mTarget = machineNo.trim().toUpperCase();
    final sTarget = shift?.trim().toLowerCase();

    if (sTarget != null && sTarget.isNotEmpty) {
      for (final e in _entries) {
        if (e.designNo.trim().toLowerCase() == d &&
            e.khataName.trim().toLowerCase() == kTarget &&
            e.machineNo.trim().toUpperCase() == mTarget &&
            e.shift.trim().toLowerCase() == sTarget) {
          return e;
        }
      }
    }
    for (final e in _entries) {
      if (e.designNo.trim().toLowerCase() == d &&
          e.khataName.trim().toLowerCase() == kTarget &&
          e.machineNo.trim().toUpperCase() == mTarget) {
        return e;
      }
    }
    for (final e in _entries) {
      if (e.designNo.trim().toLowerCase() == d &&
          e.khataName.trim().toLowerCase() == kTarget) {
        return e;
      }
    }
    for (final e in _entries) {
      if (e.designNo.trim().toLowerCase() == d) return e;
    }
    return null;
  }

  ProductionEntry? findDuplicateSlot({
    int? excludeId,
    required DateTime date,
    required String khata,
    required String machineNo,
    required String shift,
    bool isSample = false,
  }) {
    if (isSample) return null;
    final key =
        '${DateParseUtils.formatIso(date)}|${khata.trim().toLowerCase()}|${machineNo.trim().toUpperCase()}|${shift.trim().toLowerCase()}';
    for (final e in _entries) {
      if (e.id == excludeId || e.isSample) continue;
      if (e.slotKey == key) return e;
    }
    return null;
  }

  ProductionEntry? findDuplicateOpDesign({
    int? excludeId,
    required DateTime date,
    required String shift,
    required String operatorName,
    required String designNo,
    bool isSample = false,
  }) {
    final op = operatorName.trim().toLowerCase();
    final dno = designNo.trim().toLowerCase();
    if (op.isEmpty || op == 'none' || dno.isEmpty) return null;
    for (final e in _entries) {
      if (e.id == excludeId || e.isSample != isSample) continue;
      if (DateParseUtils.isSameDay(e.date, date) &&
          e.shift.trim().toLowerCase() == shift.trim().toLowerCase() &&
          e.operatorName.trim().toLowerCase() == op &&
          e.designNo.trim().toLowerCase() == dno) {
        return e;
      }
    }
    return null;
  }

  ProductionEntry? findDuplicateWork({
    int? excludeId,
    required int threadBreak,
    required int totalStitch,
    required String frame,
    bool isSample = false,
  }) {
    final f = frame.trim().toLowerCase();
    if (totalStitch <= 0 || f.isEmpty) return null;
    for (final e in _entries) {
      if (e.id == excludeId || e.isBreakdown || e.isSample != isSample) continue;
      if (e.threadBreakCount == threadBreak &&
          e.totalStitch == totalStitch &&
          e.frame.trim().toLowerCase() == f) {
        return e;
      }
    }
    return null;
  }

  Future<void> saveEntry(ProductionEntry draft) async {
    final calc = CalculationEngine.calculate(
      totalStitch: draft.totalStitch,
      rate: draft.rate,
      heads: draft.heads,
      stitchDivider: _prefs.stitchDivider,
      formulaMode: _prefs.stitchFormulaMode,
      calculationMethod: draft.calculationMethod,
      meter: draft.meter,
      isBreakdown: draft.isBreakdown,
    );
    final computed = draft.copyWith(
      finalStitch: calc.finalStitch,
      amount: calc.baseAmount,
      finalAmount: calc.finalAmount,
    );
    await _db.saveProductionEntry(computed);
    await reloadAll();
  }

  Future<void> deleteEntry(ProductionEntry entry) async {
    await _db.deleteProductionEntry(entry);
    await reloadAll();
  }

  Future<void> restoreFromTrash(int trashId) async {
    await _db.restoreTrashItem(trashId);
    await reloadAll();
  }

  Future<void> deleteTrashItem(int trashId) async {
    await _db.deleteTrashItem(trashId);
    await reloadAll();
  }

  Future<int> restoreAllFromTrash() async {
    final count = await _db.restoreAllTrashItems();
    await reloadAll();
    return count;
  }

  Future<void> emptyTrash() async {
    await _db.emptyTrash();
    await reloadAll();
  }

  Future<void> saveKhata(KhataAccount k) async {
    await _db.saveKhata(k);
    await reloadAll();
  }

  Future<void> deleteKhata(int id) async {
    await _db.deleteKhata(id);
    await reloadAll();
  }

  Future<void> saveMachine(MachineUnit m) async {
    await _db.saveMachine(m);
    await reloadAll();
  }

  Future<void> deleteMachine(int id) async {
    await _db.deleteMachine(id);
    await reloadAll();
  }

  Future<void> saveOperator(OperatorProfile o) async {
    await _db.saveOperator(o);
    await reloadAll();
  }

  Future<void> deleteOperator(int id) async {
    await _db.deleteOperator(id);
    await reloadAll();
  }

  Future<void> updatePreferences(AppPreferences next, {bool notify = true}) async {
    _prefs = next;
    _revision++;
    if (notify) {
      notifyListeners();
    } else {
      Future.microtask(notifyListeners);
    }
    await _db.savePreferences(next);
  }

  Future<void> restoreBackupJson(String json, {required bool merge}) async {
    await _backupService.restoreFromJson(json, merge: merge);
    await reloadAll();
  }
}

