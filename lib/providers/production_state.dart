import 'dart:async';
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

/// Result of a live field-match or duplicate check during production entry.
class EntryMatchResult {
  final ProductionEntry entry;
  final List<String> matchedFields;
  final bool sameKhata;
  final bool sameMachine;
  final bool isHardDuplicate;
  final bool isUnsaved;

  const EntryMatchResult({
    required this.entry,
    required this.matchedFields,
    required this.sameKhata,
    required this.sameMachine,
    required this.isHardDuplicate,
    this.isUnsaved = false,
  });

  String get scopeLabel {
    if (isUnsaved) {
      return sameMachine
          ? 'Unsaved • Same Machine (${entry.khataName} • ${entry.machineNo})'
          : sameKhata
              ? 'Unsaved • Same Khata (${entry.khataName} • ${entry.machineNo})'
              : 'Unsaved Row (${entry.khataName} • ${entry.machineNo})';
    }
    return sameMachine
        ? 'Same Machine (${entry.khataName} • ${entry.machineNo})'
        : sameKhata
            ? 'Same Khata (${entry.khataName})'
            : 'Cross-Khata (${entry.khataName} • ${entry.machineNo})';
  }
}

/// Central reactive state provider for Production Pulse.
class ProductionState extends ChangeNotifier {
  final AppDatabase _db;
  late final BackupRestoreService _backupService = BackupRestoreService(_db);

  ProductionState({AppDatabase? db}) : _db = db ?? AppDatabase.instance;

  bool _isReady = false;
  List<KhataAccount> _khatas = [];
  List<KhataAccount> _activeKhatasCache = const [];
  List<MachineUnit> _machines = [];
  List<MachineUnit> _activeMachinesCache = const [];
  List<OperatorProfile> _operators = [];
  List<OperatorProfile> _activeOperatorsCache = const [];
  final Map<String, DateTime> _masterModifiedAt = {};

  DateTime? masterModifiedAt(String key) => _masterModifiedAt[key];
  List<ProductionEntry> _entries = [];
  List<Map<String, dynamic>> _trash = [];
  AppPreferences _prefs = const AppPreferences();
  int _revision = 0;

  final Map<String, List<MachineUnit>> _machinesByKhataCache = {};
  final Map<String, List<OperatorProfile>> _opsByMachineCache = {};
  final Map<String, List<ProductionEntry>> _slotIndex = {};
  final Map<String, List<ProductionEntry>> _opDesignIndex = {};
  final Map<String, List<ProductionEntry>> _entriesByKhataMachine = {};
  final Map<String, List<ProductionEntry>> _entriesByKhata = {};
  final Map<int, List<ProductionEntry>> _entriesByStitch = {};
  final Map<int, List<ProductionEntry>> _entriesByMeter = {};
  final Map<String, List<ProductionEntry>> _entriesByDesign = {};
  final Map<String, List<ProductionEntry>> _entriesByFrame = {};
  final Map<int, List<ProductionEntry>> _entriesByTBreak = {};
  Completer<void>? _writeLock;

  Future<T> _serializedWrite<T>(Future<T> Function() action) async {
    while (_writeLock != null) {
      await _writeLock!.future;
    }
    final lock = Completer<void>();
    _writeLock = lock;
    try {
      return await action();
    } finally {
      _writeLock = null;
      lock.complete();
    }
  }

  static int _meterKey(double meter) => (meter * 100).round();

  bool get isReady => _isReady;
  int get revision => _revision;
  List<KhataAccount> get khatas => _khatas;
  List<KhataAccount> get activeKhatas => _activeKhatasCache;
  List<MachineUnit> get machines => _machines;
  List<MachineUnit> get activeMachines => _activeMachinesCache;
  List<OperatorProfile> get operators => _operators;
  List<OperatorProfile> get activeOperators => _activeOperatorsCache;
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

  List<String>? _allowedKhataScope;

  /// Restricts SQLite fetches to only the specified Khatas (null = all Khatas).
  /// Used on Mobile so a Khata-scoped user never loads unauthorized rows from DB.
  Future<void> setAllowedKhataScope(List<String>? allowedKhatas) async {
    final next = allowedKhatas?.map((k) => k.trim()).where((k) => k.isNotEmpty).toList();
    if (_allowedKhataScope == null && next == null) return;
    if (_allowedKhataScope != null &&
        next != null &&
        _allowedKhataScope!.length == next.length &&
        _allowedKhataScope!.toSet().containsAll(next)) {
      return;
    }
    _allowedKhataScope = next;
    await reloadAll();
  }

  Future<void> reloadAll() async {
    _khatas = await _db.getKhatas(allowedKhatas: _allowedKhataScope);
    _machines = await _db.getMachines(allowedKhatas: _allowedKhataScope);
    _operators = await _db.getOperators();
    _entries = await _db.getProductionEntries(allowedKhatas: _allowedKhataScope);
    _trash = await _db.getTrashItems();
    _prefs = await _db.getPreferences();
    _rebuildIndexes();
    _revision++;
    notifyListeners();
  }

  void _rebuildIndexes() {
    _activeKhatasCache = List<KhataAccount>.unmodifiable(_khatas.where((k) => k.isActive));
    _activeMachinesCache = List<MachineUnit>.unmodifiable(_machines.where((m) => m.isActive));
    _activeOperatorsCache = List<OperatorProfile>.unmodifiable(_operators.where((o) => o.isActive));
    _machinesByKhataCache.clear();
    _opsByMachineCache.clear();
    _slotIndex.clear();
    _opDesignIndex.clear();
    _entriesByKhataMachine.clear();
    _entriesByKhata.clear();
    _entriesByStitch.clear();
    _entriesByMeter.clear();
    _entriesByDesign.clear();
    _entriesByFrame.clear();
    _entriesByTBreak.clear();

    for (final e in _entries) {
      final kLow = e.khataName.trim().toLowerCase();
      final mUp = e.machineNo.trim().toUpperCase();
      _entriesByKhata.putIfAbsent(kLow, () => []).add(e);
      _entriesByKhataMachine.putIfAbsent('$kLow|$mUp', () => []).add(e);

      if (!e.isSample) {
        _slotIndex.putIfAbsent(e.slotKey, () => []).add(e);
      }

      final op = e.operatorName.trim().toLowerCase();
      final dno = e.designNo.trim().toLowerCase();
      if (op.isNotEmpty && op != 'none' && dno.isNotEmpty) {
        final opKey = '${DateParseUtils.formatIso(e.date)}|${e.shift.trim().toLowerCase()}|$op|$dno|${e.isSample}';
        _opDesignIndex.putIfAbsent(opKey, () => []).add(e);
      }

      if (!e.isBreakdown) {
        if (!e.isMeterMode && e.totalStitch > 0) {
          _entriesByStitch.putIfAbsent(e.totalStitch, () => []).add(e);
        }
        if (e.isMeterMode && e.meter > 0) {
          _entriesByMeter.putIfAbsent(_meterKey(e.meter), () => []).add(e);
        }
        if (dno.isNotEmpty) {
          _entriesByDesign.putIfAbsent(dno, () => []).add(e);
        }
        final frm = e.frame.trim().toLowerCase();
        if (frm.isNotEmpty) {
          _entriesByFrame.putIfAbsent(frm, () => []).add(e);
        }
        if (e.threadBreakCount > 0) {
          _entriesByTBreak.putIfAbsent(e.threadBreakCount, () => []).add(e);
        }
      }
    }
  }

  List<MachineUnit> machinesForKhata(String khata) {
    if (khata == 'All Khatas') return _activeMachinesCache;
    final target = khata.trim().toLowerCase();
    return _machinesByKhataCache.putIfAbsent(
      target,
      () => List<MachineUnit>.unmodifiable(
        _activeMachinesCache.where((m) => m.khataName.trim().toLowerCase() == target),
      ),
    );
  }

  List<OperatorProfile> operatorsForMachine(String khata, String machineNo) {
    final key = '${khata.trim().toLowerCase()}|${machineNo.trim().toUpperCase()}';
    return _opsByMachineCache.putIfAbsent(key, () {
      final assigned = _activeOperatorsCache.where((o) => o.isAssignedTo(khata, machineNo)).toList();
      if (assigned.isNotEmpty) return List<OperatorProfile>.unmodifiable(assigned);

      final khataPrefix = '${khata.trim().toLowerCase()}::';
      final khataOps = _activeOperatorsCache
          .where((o) =>
              o.assignedMachines.isEmpty ||
              o.assignedMachines.any((m) => m.trim().toLowerCase().startsWith(khataPrefix)))
          .toList();
      return List<OperatorProfile>.unmodifiable(khataOps.isNotEmpty ? khataOps : _activeOperatorsCache);
    });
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
      List<ProductionEntry> pool,
      bool Function(ProductionEntry e) scope,
      T? Function(ProductionEntry e) selector, {
      required bool strictDate,
    }) {
      for (final nonBreakdownOnly in [true, false]) {
        for (final matchSampleOnly in [true, false]) {
          for (final e in pool) {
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

    final kmPool = _entriesByKhataMachine['$kTarget|$mTarget'] ?? const [];
    final kPool = _entriesByKhata[kTarget] ?? const [];

    bool sameKhataMachineShift(ProductionEntry e) => e.shift.trim().toLowerCase() == sTarget;
    bool sameKhataMachine(ProductionEntry e) => true;
    bool sameKhataShift(ProductionEntry e) => e.shift.trim().toLowerCase() == sTarget;
    bool sameKhata(ProductionEntry e) => true;

    T? searchWithCutoff<T>(
      List<(List<ProductionEntry>, bool Function(ProductionEntry e))> scopes,
      T? Function(ProductionEntry e) selector,
    ) {
      for (final strict in [if (cutoff != null) true, false]) {
        for (final s in scopes) {
          final found = findMetric(s.$1, s.$2, selector, strictDate: strict);
          if (found != null) return found;
        }
      }
      return null;
    }

    final resolvedHeads = searchWithCutoff([(kmPool, sameKhataMachineShift), (kmPool, sameKhataMachine)], headsOf) ??
        machineObj?.headCapacity ??
        _prefs.defaultHeads;

    final resolvedRate = searchWithCutoff(
          [(kmPool, sameKhataMachineShift), (kmPool, sameKhataMachine), (kPool, sameKhataShift), (kPool, sameKhata)],
          rateOf,
        ) ??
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

    final kPool = _entriesByKhata[kTarget] ?? const [];
    final kmPool = _entriesByKhataMachine['$kTarget|$mTarget'] ?? const [];

    if (sTarget != null && sTarget.isNotEmpty) {
      for (final e in kmPool) {
        if (e.designNo.trim().toLowerCase() == d && e.shift.trim().toLowerCase() == sTarget) {
          return e;
        }
      }
    }
    for (final e in kmPool) {
      if (e.designNo.trim().toLowerCase() == d) return e;
    }
    for (final e in kPool) {
      if (e.designNo.trim().toLowerCase() == d) return e;
    }
    for (final e in (_entriesByDesign[d] ?? const [])) {
      return e;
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
    for (final hit in (_slotIndex[key] ?? const [])) {
      if (hit.id != excludeId) return hit;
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
    final key = '${DateParseUtils.formatIso(date)}|${shift.trim().toLowerCase()}|$op|$dno|$isSample';
    for (final e in (_opDesignIndex[key] ?? const [])) {
      if (e.id != excludeId) return e;
    }
    return null;
  }

  /// Checks whether the candidate matches existing work strongly enough to block save
  /// (Stitch/Meter + Frame/T.Break(>0)/Design, or Frame + T.Break(>0) + Design) and returns matched fields.
  ({ProductionEntry entry, List<String> matchedFields})? findDuplicateWork({
    int? excludeId,
    required int threadBreak,
    required int totalStitch,
    required String frame,
    String designNo = '',
    double meter = 0.0,
    bool isMeter = false,
    bool isSample = false,
  }) {
    final f = frame.trim().toLowerCase();
    final dno = designNo.trim().toLowerCase();
    final mKey = _meterKey(meter);
    final candidates = <ProductionEntry>{};
    if (!isMeter && totalStitch > 0) {
      candidates.addAll(_entriesByStitch[totalStitch] ?? const []);
    }
    if (isMeter && meter > 0) {
      candidates.addAll(_entriesByMeter[mKey] ?? const []);
    }
    if (f.isNotEmpty && threadBreak > 0 && dno.isNotEmpty) {
      candidates.addAll(_entriesByDesign[dno] ?? const []);
    }
    for (final e in candidates) {
      if (e.id == excludeId || e.isBreakdown || e.isSample != isSample) continue;
      final stitchHit = !isMeter && totalStitch > 0 && !e.isMeterMode && e.totalStitch == totalStitch;
      final meterHit = isMeter && meter > 0 && e.isMeterMode && _meterKey(e.meter) == mKey;
      final frameHit = f.isNotEmpty && e.frame.trim().toLowerCase() == f;
      final tbPosHit = threadBreak > 0 && e.threadBreakCount == threadBreak;
      final designHit = dno.isNotEmpty && e.designNo.trim().toLowerCase() == dno;
      final hardWorkCombo = (stitchHit || meterHit) && (frameHit || tbPosHit || designHit);
      final hardNonStitchCombo = frameHit && tbPosHit && designHit;
      if (hardWorkCombo || hardNonStitchCombo) {
        final fields = <String>[
          if (stitchHit) 'Stitch',
          if (meterHit) 'Meter',
          if (frameHit) 'Frame',
          if (tbPosHit || (e.threadBreakCount == threadBreak && frameHit && (stitchHit || meterHit))) 'T.Break',
          if (designHit) 'Design',
        ];
        return (entry: e, matchedFields: fields);
      }
    }
    return null;
  }

  /// Finds the strongest live field match across `{Op+Design, Stitch, Meter, Frame, T.Break, Design}`,
  /// prioritizing Same Machine -> Same Khata -> Cross-Khata via O(1) hash indexes.
  EntryMatchResult? findBestFieldMatch({
    int? excludeId,
    DateTime? date,
    String shift = '',
    String operatorName = '',
    required String khata,
    required String machineNo,
    required String frame,
    required int threadBreak,
    required int totalStitch,
    required String designNo,
    double meter = 0.0,
    bool isMeter = false,
    bool isSample = false,
    bool isBreakdown = false,
  }) {
    if (isBreakdown) return null;
    final kLow = khata.trim().toLowerCase();
    final mUp = machineNo.trim().toUpperCase();
    final fLow = frame.trim().toLowerCase();
    final dLow = designNo.trim().toLowerCase();
    final mKey = _meterKey(meter);

    if (date != null && shift.trim().isNotEmpty && operatorName.trim().isNotEmpty && dLow.isNotEmpty) {
      final opDup = findDuplicateOpDesign(
        excludeId: excludeId,
        date: date,
        shift: shift,
        operatorName: operatorName,
        designNo: designNo,
        isSample: isSample,
      );
      if (opDup != null) {
        final sameK = opDup.khataName.trim().toLowerCase() == kLow;
        return EntryMatchResult(
          entry: opDup,
          matchedFields: const ['Operator', 'Design', 'Shift'],
          sameKhata: sameK,
          sameMachine: sameK && opDup.machineNo.trim().toUpperCase() == mUp,
          isHardDuplicate: true,
        );
      }
    }

    final pool = <ProductionEntry>{};
    if (!isMeter && totalStitch > 0) pool.addAll(_entriesByStitch[totalStitch] ?? const []);
    if (isMeter && meter > 0) pool.addAll(_entriesByMeter[mKey] ?? const []);
    if (fLow.isNotEmpty) pool.addAll(_entriesByFrame[fLow] ?? const []);
    if (dLow.isNotEmpty) pool.addAll(_entriesByDesign[dLow] ?? const []);
    if (threadBreak > 0) pool.addAll(_entriesByTBreak[threadBreak] ?? const []);
    if (pool.isEmpty) return null;

    EntryMatchResult? best;
    int bestScore = -1;

    for (final e in pool) {
      if (e.id == excludeId || e.isBreakdown || e.isSample != isSample) continue;
      final stitchHit = !isMeter && totalStitch > 0 && !e.isMeterMode && e.totalStitch == totalStitch;
      final meterHit = isMeter && meter > 0 && e.isMeterMode && _meterKey(e.meter) == mKey;
      final frameHit = fLow.isNotEmpty && e.frame.trim().toLowerCase() == fLow;
      final tbPosHit = threadBreak > 0 && e.threadBreakCount == threadBreak;
      final designHit = dLow.isNotEmpty && e.designNo.trim().toLowerCase() == dLow;
      if (!stitchHit && !meterHit && !frameHit && !tbPosHit && !designHit) continue;

      final sameKhata = e.khataName.trim().toLowerCase() == kLow;
      final sameMachine = sameKhata && e.machineNo.trim().toUpperCase() == mUp;
      final fields = <String>[
        if (stitchHit) 'Stitch',
        if (meterHit) 'Meter',
        if (frameHit) 'Frame',
        if (tbPosHit || (e.threadBreakCount == threadBreak && (stitchHit || meterHit || frameHit || designHit))) 'T.Break',
        if (designHit) 'Design',
      ];
      final isHard = ((stitchHit || meterHit) && (frameHit || tbPosHit || designHit)) ||
          (frameHit && tbPosHit && designHit);
      final score = (sameMachine ? 40 : (sameKhata ? 20 : 0)) +
          (stitchHit || meterHit ? 35 : 0) +
          (frameHit ? 15 : 0) +
          (designHit ? 15 : 0) +
          (tbPosHit ? 12 : 0) +
          fields.length * 5;
      if (score > bestScore) {
        bestScore = score;
        best = EntryMatchResult(
          entry: e,
          matchedFields: fields,
          sameKhata: sameKhata,
          sameMachine: sameMachine,
          isHardDuplicate: isHard,
        );
      }
    }
    return best;
  }

  Future<void> saveEntry(ProductionEntry draft) => _serializedWrite(() async {
        _assertWritable();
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
          createdAt: draft.id != null ? DateTime.now() : draft.createdAt,
          finalStitch: calc.finalStitch,
          amount: calc.baseAmount,
          finalAmount: calc.finalAmount,
        );
        await _db.saveProductionEntry(computed);
        await reloadAll();
      });

  /// Saves multiple entries in one database transaction and triggers a single [reloadAll].
  Future<void> saveEntriesBatch(List<ProductionEntry> drafts) => _serializedWrite(() async {
        _assertWritable();
        if (drafts.isEmpty) return;
        final computedList = <ProductionEntry>[
          for (final draft in drafts)
            () {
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
              return draft.copyWith(
                createdAt: draft.id != null ? DateTime.now() : draft.createdAt,
                finalStitch: calc.finalStitch,
                amount: calc.baseAmount,
                finalAmount: calc.finalAmount,
              );
            }(),
        ];
        await _db.saveProductionEntriesBatch(computedList);
        await reloadAll();
      });

  Future<void> deleteEntry(ProductionEntry entry) => _serializedWrite(() async {
        _assertWritable();
        await _db.deleteProductionEntry(entry);
        await reloadAll();
      });

  Future<void> restoreFromTrash(int trashId) => _serializedWrite(() async {
        _assertWritable();
        await _db.restoreTrashItem(trashId);
        await reloadAll();
      });

  Future<void> deleteTrashItem(int trashId) => _serializedWrite(() async {
        _assertWritable();
        await _db.deleteTrashItem(trashId);
        await reloadAll();
      });

  Future<int> restoreAllFromTrash() async {
    _assertWritable();
    final count = await _db.restoreAllTrashItems();
    await reloadAll();
    return count;
  }

  Future<void> emptyTrash() async {
    _assertWritable();
    await _db.emptyTrash();
    await reloadAll();
  }

  bool get isReadOnlyMode => _db.isReadOnlyMode;

  void setReadOnlyMode(bool readOnly) {
    _db.isReadOnlyMode = readOnly;
    notifyListeners();
  }

  void _assertWritable() {
    if (_db.isReadOnlyMode) {
      throw StateError('Mobile Viewer is Read-Only. Edit data on Desktop Master.');
    }
  }

  Future<void> saveKhata(KhataAccount k) async {
    _assertWritable();
    _masterModifiedAt['khata:${k.name.trim().toLowerCase()}'] = DateTime.now();
    await _db.saveKhata(k);
    await reloadAll();
  }

  Future<({int machines, int entries})> deleteKhata(
    int id, {
    bool deleteMachines = false,
    bool deleteProductionEntries = false,
  }) =>
      _serializedWrite(() async {
        _assertWritable();
        final removed = await _db.deleteKhata(
          id,
          deleteMachines: deleteMachines,
          deleteProductionEntries: deleteProductionEntries,
        );
        await reloadAll();
        return removed;
      });

  Future<void> saveMachine(MachineUnit m) async {
    _assertWritable();
    _masterModifiedAt['machine:${m.compositeKey}'] = DateTime.now();
    await _db.saveMachine(m);
    await reloadAll();
  }

  Future<int> deleteMachine(int id, {bool deleteProductionEntries = false}) => _serializedWrite(() async {
        _assertWritable();
        final removed = await _db.deleteMachine(id, deleteProductionEntries: deleteProductionEntries);
        await reloadAll();
        return removed;
      });

  Future<void> saveOperator(OperatorProfile o) async {
    _assertWritable();
    _masterModifiedAt['op:${o.name.trim().toLowerCase()}'] = DateTime.now();
    await _db.saveOperator(o);
    await reloadAll();
  }

  Future<int> deleteOperator(int id, {bool deleteProductionEntries = false}) => _serializedWrite(() async {
        _assertWritable();
        final removed = await _db.deleteOperator(id, deleteProductionEntries: deleteProductionEntries);
        await reloadAll();
        return removed;
      });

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

  Future<void> restoreBackupJson(
    String json, {
    required bool merge,
    bool allowWhenReadOnly = false,
  }) async {
    final prev = _db.isReadOnlyMode;
    if (allowWhenReadOnly && prev) {
      _db.isReadOnlyMode = false;
    }
    try {
      _assertWritable();
      await _backupService.restoreFromJson(json, merge: merge);
      _masterModifiedAt.clear();
      await reloadAll();
    } finally {
      _db.isReadOnlyMode = prev;
    }
  }

  /// Clears ONLY local SQLite data on this device. Google Drive backups are NEVER touched.
  Future<void> clearLocalData() => _serializedWrite(() async {
        await _db.clearLocalData();
        _masterModifiedAt.clear();
        await reloadAll();
      });
}

