import 'package:flutter/material.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/utils/calculation_engine.dart';
import '../../../core/utils/date_parse_utils.dart';
import '../../../models/production_entry.dart';
import '../../../providers/production_state.dart';

/// Mutable state holder for a single row in the Batch Matrix Data Entry grid.
class MatrixSlot {
  final String khata;
  final String machineNo;
  final String shift;
  int defaultHeads;
  double defaultRate;
  ProductionEntry? saved;

  final operatorCtrl = TextEditingController();
  final frameCtrl = TextEditingController();
  final tBreakCtrl = TextEditingController();
  final stitchCtrl = TextEditingController();
  final designCtrl = TextEditingController();
  final timeCtrl = TextEditingController();
  final itemCtrl = TextEditingController();
  final meterCtrl = TextEditingController();
  final headsCtrl = TextEditingController();
  final rateCtrl = TextEditingController();
  final notesCtrl = TextEditingController();

  final List<FocusNode> focusNodes = List.generate(11, (_) => FocusNode());
  final FocusNode saveFocusNode = FocusNode();
  final GlobalKey rowKey = GlobalKey();
  final ValueNotifier<double> liveAmount = ValueNotifier<double>(0.0);
  final ValueNotifier<int> tick = ValueNotifier<int>(0);

  bool isMeter = false;
  bool isBreakdown = false;
  bool isSample = false;
  bool isEditingSaved = false;
  bool isSaving = false;
  bool suppressListeners = false;
  String lastDesignText = '';

  MatrixSlot({
    required this.khata,
    required this.machineNo,
    required this.shift,
    required this.defaultHeads,
    this.defaultRate = 1.25,
  });

  String get keyId => '${khata.toLowerCase()}|${machineNo.toUpperCase()}|${shift.toLowerCase()}';
  bool get isLocked => saved != null && !isEditingSaved;

  bool isColEnabled(int colIdx) {
    if (isLocked) return false;
    switch (colIdx) {
      case 0: // Operator
      case 6: // Item
      case 8: // Heads
      case 9: // Rate
      case 10: // Notes
        return true;
      case 1: // Frame
      case 2: // T.Break
      case 4: // D.No
      case 5: // Time
        return !isBreakdown;
      case 3: // Stitch
        return !isBreakdown && !isMeter;
      case 7: // Meter
        return !isBreakdown && isMeter;
      default:
        return false;
    }
  }

  int firstEnabledCol() {
    for (int i = 0; i <= 10; i++) {
      if (isColEnabled(i)) return i;
    }
    return 0;
  }

  int lastEnabledCol() {
    for (int i = 10; i >= 0; i--) {
      if (isColEnabled(i)) return i;
    }
    return 0;
  }

  int effectiveHeads() {
    final parsed = headsCtrl.text.trim().isEmpty
        ? defaultHeads
        : (int.tryParse(headsCtrl.text.trim()) ?? defaultHeads);
    return parsed <= 0 ? (defaultHeads > 0 ? defaultHeads : 1) : parsed;
  }

  double effectiveRate() =>
      rateCtrl.text.trim().isEmpty ? defaultRate : (double.tryParse(rateCtrl.text.trim()) ?? 0.0);

  bool get hasPendingInput =>
      !isLocked &&
      (stitchCtrl.text.trim().isNotEmpty ||
          designCtrl.text.trim().isNotEmpty ||
          meterCtrl.text.trim().isNotEmpty ||
          frameCtrl.text.trim().isNotEmpty ||
          (tBreakCtrl.text.trim().isNotEmpty && tBreakCtrl.text.trim() != '0') ||
          isBreakdown ||
          isMeter ||
          isSample);

  void loadFromSaved(
    ProductionEntry? e,
    String autoOp,
    double defRate, {
    int? defHeads,
  }) {
    suppressListeners = true;
    if (defHeads != null && defHeads > 0) defaultHeads = defHeads;
    if (defRate > 0) defaultRate = defRate;
    try {
      saved = e;
      isEditingSaved = false;
      if (e != null) {
        operatorCtrl.text = e.operatorName.toUpperCase();
        frameCtrl.text = e.frame.toUpperCase();
        tBreakCtrl.text = e.threadBreakCount > 0 ? '${e.threadBreakCount}' : '';
        stitchCtrl.text = e.totalStitch > 0 ? '${e.totalStitch}' : '';
        designCtrl.text = e.designNo.toUpperCase();
        timeCtrl.text = e.embTime == '00:00' ? '' : e.embTime;
        itemCtrl.text = (e.itemType.isEmpty || e.itemType.toUpperCase() == 'NONE') ? '' : e.itemType.toUpperCase();
        meterCtrl.text = e.meter > 0 ? e.meter.toString() : '';
        headsCtrl.text = '${e.heads}';
        rateCtrl.text = CalculationEngine.formatRate(e.rate);
        notesCtrl.text = e.notes.toUpperCase();
        isMeter = e.isMeterMode;
        isBreakdown = e.isBreakdown;
        isSample = e.isSample;
        lastDesignText = designCtrl.text;
        liveAmount.value = e.finalAmount;
      } else {
        // Leave text fields blank and show defaults as hints for fast keyboard entry
        operatorCtrl.text = autoOp.toUpperCase();
        frameCtrl.clear();
        tBreakCtrl.clear();
        stitchCtrl.clear();
        designCtrl.clear();
        timeCtrl.clear();
        itemCtrl.clear();
        meterCtrl.clear();
        headsCtrl.clear();
        rateCtrl.clear();
        notesCtrl.clear();
        isMeter = false;
        isBreakdown = false;
        isSample = false;
        lastDesignText = '';
        liveAmount.value = 0.0;
      }
    } finally {
      suppressListeners = false;
    }
  }

  void recalc(ProductionState state) {
    if (isLocked) {
      liveAmount.value = saved?.finalAmount ?? 0.0;
      return;
    }
    if (isBreakdown) {
      liveAmount.value = 0.0;
      return;
    }
    final res = CalculationEngine.calculate(
      totalStitch: int.tryParse(stitchCtrl.text.trim()) ?? 0,
      rate: effectiveRate(),
      heads: effectiveHeads(),
      stitchDivider: state.prefs.stitchDivider,
      formulaMode: state.prefs.stitchFormulaMode,
      calculationMethod: isMeter ? ProductionEntry.methodMeter : ProductionEntry.methodStitch,
      meter: double.tryParse(meterCtrl.text.trim()) ?? 0.0,
    );
    liveAmount.value = res.finalAmount;
  }

  void dispose() {
    operatorCtrl.dispose();
    frameCtrl.dispose();
    tBreakCtrl.dispose();
    stitchCtrl.dispose();
    designCtrl.dispose();
    timeCtrl.dispose();
    itemCtrl.dispose();
    meterCtrl.dispose();
    headsCtrl.dispose();
    rateCtrl.dispose();
    notesCtrl.dispose();
    for (final f in focusNodes) {
      f.dispose();
    }
    saveFocusNode.dispose();
    liveAmount.dispose();
    tick.dispose();
  }
}

/// Swaps all editable inputs and flags between two unlocked [MatrixSlot] rows.
void swapMatrixSlots(MatrixSlot a, MatrixSlot b, ProductionState state) {
  void swapCtrl(TextEditingController x, TextEditingController y) {
    final t = x.text;
    x.text = y.text;
    y.text = t;
  }

  a.suppressListeners = true;
  b.suppressListeners = true;
  swapCtrl(a.operatorCtrl, b.operatorCtrl);
  swapCtrl(a.frameCtrl, b.frameCtrl);
  swapCtrl(a.tBreakCtrl, b.tBreakCtrl);
  swapCtrl(a.stitchCtrl, b.stitchCtrl);
  swapCtrl(a.designCtrl, b.designCtrl);
  swapCtrl(a.timeCtrl, b.timeCtrl);
  swapCtrl(a.itemCtrl, b.itemCtrl);
  swapCtrl(a.meterCtrl, b.meterCtrl);
  swapCtrl(a.headsCtrl, b.headsCtrl);
  swapCtrl(a.rateCtrl, b.rateCtrl);
  swapCtrl(a.notesCtrl, b.notesCtrl);
  final tm = a.isMeter; a.isMeter = b.isMeter; b.isMeter = tm;
  final tb = a.isBreakdown; a.isBreakdown = b.isBreakdown; b.isBreakdown = tb;
  final ts = a.isSample; a.isSample = b.isSample; b.isSample = ts;
  final ld = a.lastDesignText; a.lastDesignText = b.lastDesignText; b.lastDesignText = ld;
  a.suppressListeners = false;
  b.suppressListeners = false;
  a.recalc(state);
  b.recalc(state);
  a.tick.value++;
  b.tick.value++;
}

/// Validates an unlocked [MatrixSlot] against DB state and optional intra-batch drafts.
/// For soft/work/Op+Design duplicates, returns both `entry` and `conflictEntry` with
/// `allowPasswordOverride: true` so the caller can prompt for a password and save anyway.
({
  ProductionEntry? entry,
  String? errorMsg,
  ProductionEntry? conflictEntry,
  bool isWarningOnly,
  bool allowPasswordOverride,
}) prepareMatrixSlotEntry(
  MatrixSlot slot,
  ProductionState state, {
  required DateTime selectedDate,
  List<ProductionEntry>? pendingDrafts,
}) {
  final stitch = slot.isBreakdown || slot.isMeter ? 0 : (int.tryParse(slot.stitchCtrl.text.trim()) ?? 0);
  final meter = slot.isBreakdown || !slot.isMeter ? 0.0 : (double.tryParse(slot.meterCtrl.text.trim()) ?? 0.0);
  final heads = slot.effectiveHeads();
  final rate = slot.effectiveRate();
  if (slot.rateCtrl.text.trim().isNotEmpty && rate <= 0) {
    return (
      entry: null,
      errorMsg: AppStrings.errRequiredRate,
      conflictEntry: null,
      isWarningOnly: true,
      allowPasswordOverride: false,
    );
  }
  final tBreak = slot.tBreakCtrl.text.trim().isEmpty ? 0 : (int.tryParse(slot.tBreakCtrl.text.trim()) ?? 0);
  final dateIso = DateParseUtils.formatIso(selectedDate);
  final sKey = '$dateIso|${slot.khata.trim().toLowerCase()}|${slot.machineNo.trim().toUpperCase()}|${slot.shift.trim().toLowerCase()}|${slot.isSample ? 1 : 0}';

  final intraSlotDup = pendingDrafts?.where((d) => d.slotKey == sKey).firstOrNull;
  if (intraSlotDup != null) {
    return (
      entry: null,
      errorMsg: AppStrings.formatDuplicateMatch(AppStrings.errDuplicateSlot, intraSlotDup),
      conflictEntry: intraSlotDup,
      isWarningOnly: false,
      allowPasswordOverride: false,
    );
  }

  final dupSlot = state.findDuplicateSlot(
    excludeId: slot.saved?.id,
    date: selectedDate,
    khata: slot.khata,
    machineNo: slot.machineNo,
    shift: slot.shift,
    isSample: slot.isSample,
  );
  if (dupSlot != null) {
    return (
      entry: null,
      errorMsg: AppStrings.formatDuplicateMatch(AppStrings.errDuplicateSlot, dupSlot),
      conflictEntry: dupSlot,
      isWarningOnly: false,
      allowPasswordOverride: false,
    );
  }

  String? dupMsg;
  ProductionEntry? dupEntry;

  if (!slot.isBreakdown) {
    final opName = slot.operatorCtrl.text.trim();
    final designNo = slot.designCtrl.text.trim();
    if (opName.isNotEmpty && designNo.isNotEmpty) {
      final intraOpDup = pendingDrafts?.where((d) =>
          !d.isBreakdown &&
          d.isSample == slot.isSample &&
          d.shift.trim().toLowerCase() == slot.shift.trim().toLowerCase() &&
          d.operatorName.trim().toUpperCase() == opName.toUpperCase() &&
          d.designNo.trim().toUpperCase() == designNo.toUpperCase() &&
          DateParseUtils.formatIso(d.date) == dateIso).firstOrNull;
      if (intraOpDup != null) {
        dupMsg = AppStrings.formatDuplicateMatch(AppStrings.errDuplicateOpDesign, intraOpDup);
        dupEntry = intraOpDup;
      } else {
        final dupOp = state.findDuplicateOpDesign(
          excludeId: slot.saved?.id,
          date: selectedDate,
          shift: slot.shift,
          operatorName: opName,
          designNo: designNo,
          isSample: slot.isSample,
        );
        if (dupOp != null) {
          dupMsg = AppStrings.formatDuplicateMatch(AppStrings.errDuplicateOpDesign, dupOp);
          dupEntry = dupOp;
        }
      }
    }
    if (dupEntry == null && (stitch > 0 || meter > 0 || slot.frameCtrl.text.trim().isNotEmpty)) {
      if (pendingDrafts != null) {
        final f = slot.frameCtrl.text.trim().toLowerCase();
        final dno = designNo.toLowerCase();
        final mKey = (meter * 100).round();
        for (final e in pendingDrafts) {
          if (e.isBreakdown || e.isSample != slot.isSample) continue;
          final stitchHit = !slot.isMeter && stitch > 0 && !e.isMeterMode && e.totalStitch == stitch;
          final meterHit = slot.isMeter && meter > 0 && e.isMeterMode && (e.meter * 100).round() == mKey;
          final frameHit = f.isNotEmpty && e.frame.trim().toLowerCase() == f;
          final tbPosHit = tBreak > 0 && e.threadBreakCount == tBreak;
          final designHit = dno.isNotEmpty && e.designNo.trim().toLowerCase() == dno;
          if (((stitchHit || meterHit) && (frameHit || tbPosHit || designHit)) ||
              (frameHit && tbPosHit && designHit)) {
            final fields = <String>[
              if (stitchHit) 'Stitch',
              if (meterHit) 'Meter',
              if (frameHit) 'Frame',
              if (tbPosHit || (e.threadBreakCount == tBreak && frameHit && (stitchHit || meterHit))) 'T.Break',
              if (designHit) 'Design',
            ];
            dupMsg = AppStrings.formatDuplicateMatch(AppStrings.errDuplicateWork, e, matchedFields: fields);
            dupEntry = e;
            break;
          }
        }
      }
      if (dupEntry == null) {
        final dupWork = state.findDuplicateWork(
          excludeId: slot.saved?.id,
          threadBreak: tBreak,
          totalStitch: stitch,
          frame: slot.frameCtrl.text.trim(),
          designNo: designNo,
          meter: meter,
          isMeter: slot.isMeter,
          isSample: slot.isSample,
        );
        if (dupWork != null) {
          dupMsg = AppStrings.formatDuplicateMatch(
            AppStrings.errDuplicateWork,
            dupWork.entry,
            matchedFields: dupWork.matchedFields,
          );
          dupEntry = dupWork.entry;
        }
      }
    }
  }

  final entry = ProductionEntry(
    id: slot.saved?.id,
    date: selectedDate,
    createdAt: slot.saved?.createdAt ?? DateTime.now(),
    khataName: slot.khata,
    machineNo: slot.machineNo,
    shift: slot.shift,
    operatorName: slot.operatorCtrl.text.trim().isEmpty ? 'NONE' : slot.operatorCtrl.text.trim().toUpperCase(),
    frame: slot.isBreakdown ? '' : slot.frameCtrl.text.trim().toUpperCase(),
    threadBreakCount: slot.isBreakdown ? 0 : tBreak,
    totalStitch: stitch,
    designNo: slot.isBreakdown ? '' : slot.designCtrl.text.trim().toUpperCase(),
    embTime: slot.timeCtrl.text.trim().isEmpty ? '00:00' : slot.timeCtrl.text.trim(),
    calculationMethod: slot.isMeter ? ProductionEntry.methodMeter : ProductionEntry.methodStitch,
    meter: meter,
    itemType: slot.itemCtrl.text.trim().toLowerCase() == 'none' ? '' : slot.itemCtrl.text.trim().toUpperCase(),
    heads: heads,
    rate: rate,
    isBreakdown: slot.isBreakdown,
    isSample: slot.isSample,
    notes: slot.isBreakdown && slot.notesCtrl.text.trim().isEmpty ? 'MACHINE OFF' : slot.notesCtrl.text.trim().toUpperCase(),
  );
  return (
    entry: entry,
    errorMsg: dupMsg,
    conflictEntry: dupEntry,
    isWarningOnly: false,
    allowPasswordOverride: dupEntry != null,
  );
}
