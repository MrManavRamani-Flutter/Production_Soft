import 'package:flutter/material.dart';
import '../../../core/utils/calculation_engine.dart';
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
