import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/calculation_engine.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/widgets/app_date_field.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';

/// 48-Slot Khata-wise Production Batch Matrix Entry (Beads -> 400 Area -> 250 Area).
/// Supports Machine-wise (D+N) and Shift-wise (Day -> Night), Swap, Auto-Rate/Item,
/// and full Arrow / Tab / Enter / Cmd+S keyboard navigation.
class BatchMatrixScreen extends StatefulWidget {
  final DateTime? initialDate;
  const BatchMatrixScreen({super.key, this.initialDate});

  @override
  State<BatchMatrixScreen> createState() => _BatchMatrixScreenState();
}

class _MatrixSlot {
  final String khata;
  final String machineNo;
  final String shift;
  final int defaultHeads;
  ProductionEntry? saved;

  final operatorCtrl = TextEditingController();
  final frameCtrl = TextEditingController();
  final tBreakCtrl = TextEditingController(text: '0');
  final stitchCtrl = TextEditingController();
  final designCtrl = TextEditingController();
  final timeCtrl = TextEditingController(text: '00:00');
  final itemCtrl = TextEditingController(text: 'None');
  final meterCtrl = TextEditingController();
  final headsCtrl = TextEditingController();
  final rateCtrl = TextEditingController();
  final notesCtrl = TextEditingController();

  final List<FocusNode> focusNodes = List.generate(11, (_) => FocusNode());
  final ValueNotifier<double> liveAmount = ValueNotifier<double>(0.0);
  final ValueNotifier<int> tick = ValueNotifier<int>(0);

  bool isMeter = false;
  bool isBreakdown = false;
  bool isSample = false;
  bool isEditingSaved = false;
  bool isSaving = false;
  bool suppressListeners = false;

  _MatrixSlot({
    required this.khata,
    required this.machineNo,
    required this.shift,
    required this.defaultHeads,
  });

  String get keyId => '${khata.toLowerCase()}|${machineNo.toUpperCase()}|${shift.toLowerCase()}';
  bool get isLocked => saved != null && !isEditingSaved;
  bool get hasPendingInput =>
      !isLocked &&
      (stitchCtrl.text.trim().isNotEmpty ||
          designCtrl.text.trim().isNotEmpty ||
          meterCtrl.text.trim().isNotEmpty ||
          isBreakdown);

  void loadFromSaved(ProductionEntry? e, String autoOp, double defRate) {
    suppressListeners = true;
    try {
      saved = e;
      isEditingSaved = false;
      if (e != null) {
        operatorCtrl.text = e.operatorName;
        frameCtrl.text = e.frame;
        tBreakCtrl.text = '${e.threadBreakCount}';
        stitchCtrl.text = e.totalStitch > 0 ? '${e.totalStitch}' : '';
        designCtrl.text = e.designNo;
        timeCtrl.text = e.embTime;
        itemCtrl.text = e.itemType.isEmpty ? 'None' : e.itemType;
        meterCtrl.text = e.meter > 0 ? e.meter.toString() : '';
        headsCtrl.text = '${e.heads}';
        rateCtrl.text = CalculationEngine.formatRate(e.rate);
        notesCtrl.text = e.notes;
        isMeter = e.isMeterMode;
        isBreakdown = e.isBreakdown;
        isSample = e.isSample;
        liveAmount.value = e.finalAmount;
      } else {
        operatorCtrl.text = autoOp;
        frameCtrl.clear();
        tBreakCtrl.text = '0';
        stitchCtrl.clear();
        designCtrl.clear();
        timeCtrl.text = '00:00';
        itemCtrl.text = 'None';
        meterCtrl.clear();
        headsCtrl.text = '$defaultHeads';
        rateCtrl.text = CalculationEngine.formatRate(defRate);
        notesCtrl.clear();
        isMeter = false;
        isBreakdown = false;
        isSample = false;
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
      rate: double.tryParse(rateCtrl.text.trim()) ?? 0.0,
      heads: int.tryParse(headsCtrl.text.trim()) ?? 0,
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
    liveAmount.dispose();
    tick.dispose();
  }
}

class _BatchMatrixScreenState extends State<BatchMatrixScreen> {
  late DateTime _selectedDate;
  String _selectedKhata = AppStrings.allKhatas;
  bool _shiftWise = false;
  String _shiftFilter = AppStrings.shiftDay;
  bool _hideSaved = false;
  _MatrixSlot? _swapSource;
  final List<_MatrixSlot> _slots = [];
  final ValueNotifier<int> _totalsTick = ValueNotifier<int>(0);
  bool _savingAll = false;
  String _mastersSignature = '';

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate ?? DateTime.now();
    _buildSlots();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.watch<ProductionState>();
    final sig = '${state.activeKhatas.map((k) => k.name).join(",")}|${state.activeMachines.map((m) => "${m.khataName}:${m.machineNo}").join(",")}';
    if (_mastersSignature.isNotEmpty && sig != _mastersSignature) {
      _buildSlots();
    }
    _mastersSignature = sig;
  }

  @override
  void dispose() {
    for (final s in _slots) {
      s.dispose();
    }
    _totalsTick.dispose();
    super.dispose();
  }

  void _buildSlots() {
    for (final s in _slots) {
      s.dispose();
    }
    _slots.clear();
    final state = context.read<ProductionState>();
    final khatas = state.activeKhatas.toList()..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    for (final k in khatas) {
      final ms = state.machinesForKhata(k.name);
      for (final m in ms) {
        for (final sh in [AppStrings.shiftDay, AppStrings.shiftNight]) {
          final slot = _MatrixSlot(
            khata: k.name,
            machineNo: m.machineNo,
            shift: sh,
            defaultHeads: m.headCapacity,
          );
          _attachListeners(slot, state);
          _slots.add(slot);
        }
      }
    }
    _syncFromProvider();
  }

  void _attachListeners(_MatrixSlot slot, ProductionState state) {
    void touch() {
      if (slot.suppressListeners) return;
      slot.recalc(state);
      _totalsTick.value++;
    }

    slot.stitchCtrl.addListener(touch);
    slot.meterCtrl.addListener(touch);
    slot.headsCtrl.addListener(touch);
    slot.rateCtrl.addListener(touch);
    slot.designCtrl.addListener(() {
      if (slot.suppressListeners) return;
      final dno = slot.designCtrl.text.trim();
      if (dno.isNotEmpty && (slot.saved == null || dno.toLowerCase() != slot.saved!.designNo.toLowerCase())) {
        final match = state.latestForDesign(dno, khata: slot.khata, machineNo: slot.machineNo);
        if (match != null) {
          slot.suppressListeners = true;
          slot.rateCtrl.text = CalculationEngine.formatRate(match.rate);
          if (match.itemType.isNotEmpty) slot.itemCtrl.text = match.itemType;
          if (match.embTime.isNotEmpty && match.embTime != '00:00') slot.timeCtrl.text = match.embTime;
          slot.suppressListeners = false;
        }
      }
      touch();
    });
  }

  void _syncFromProvider() {
    final state = context.read<ProductionState>();
    for (final s in _slots) {
      final match = state.entries.where((e) =>
          !e.isSample &&
          DateParseUtils.isSameDay(e.date, _selectedDate) &&
          e.khataName.toLowerCase() == s.khata.toLowerCase() &&
          e.machineNo.toUpperCase() == s.machineNo.toUpperCase() &&
          e.shift.toLowerCase() == s.shift.toLowerCase()).firstOrNull;
      s.loadFromSaved(
        match,
        state.autoOperatorFor(s.khata, s.machineNo),
        state.prefs.defaultRate,
      );
      s.tick.value++;
    }
    _totalsTick.value++;
  }

  List<_MatrixSlot> get _visibleSlots {
    var list = _slots.where((s) {
      if (_selectedKhata != AppStrings.allKhatas && s.khata != _selectedKhata) return false;
      if (_shiftFilter != 'All' && s.shift != _shiftFilter) return false;
      if (_hideSaved && s.isLocked) return false;
      return true;
    }).toList();
    if (_shiftWise) {
      list.sort((a, b) {
        final kCmp = a.khata.compareTo(b.khata);
        if (kCmp != 0) return kCmp;
        if (a.shift != b.shift) return a.shift == AppStrings.shiftDay ? -1 : 1;
        return a.machineNo.compareTo(b.machineNo);
      });
    }
    return list;
  }

  Future<bool> _saveSlot(_MatrixSlot slot, ProductionState state, {bool showFeedback = true}) async {
    if (slot.isLocked || slot.isSaving) return false;
    final stitch = slot.isBreakdown || slot.isMeter ? 0 : (int.tryParse(slot.stitchCtrl.text.trim()) ?? 0);
    final meter = slot.isBreakdown || !slot.isMeter ? 0.0 : (double.tryParse(slot.meterCtrl.text.trim()) ?? 0.0);
    final heads = int.tryParse(slot.headsCtrl.text.trim()) ?? 0;
    final rate = double.tryParse(slot.rateCtrl.text.trim()) ?? 0.0;
    final tBreak = int.tryParse(slot.tBreakCtrl.text.trim()) ?? 0;

    if (!slot.isBreakdown) {
      if (slot.operatorCtrl.text.trim().isEmpty ||
          slot.designCtrl.text.trim().isEmpty ||
          (!slot.isMeter && stitch <= 0) ||
          (slot.isMeter && meter <= 0) ||
          heads <= 0 ||
          rate <= 0) {
        if (showFeedback) {
          AppSnackBar.showWarning(context, message: 'Complete Operator, D.No, Stitch/Meter, Heads & Rate for ${slot.machineNo} (${slot.shift}).');
        }
        return false;
      }
      final dupOp = state.findDuplicateOpDesign(
        excludeId: slot.saved?.id,
        date: _selectedDate,
        shift: slot.shift,
        operatorName: slot.operatorCtrl.text.trim(),
        designNo: slot.designCtrl.text.trim(),
      );
      if (dupOp != null) {
        if (showFeedback) AppSnackBar.showError(context, message: AppStrings.errDuplicateOpDesign);
        return false;
      }
      final dupWork = state.findDuplicateWork(
        excludeId: slot.saved?.id,
        threadBreak: tBreak,
        totalStitch: stitch,
        frame: slot.frameCtrl.text.trim(),
      );
      if (dupWork != null) {
        if (showFeedback) AppSnackBar.showError(context, message: AppStrings.errDuplicateWork);
        return false;
      }
    }

    slot.isSaving = true;
    slot.tick.value++;
    try {
      await state.saveEntry(ProductionEntry(
        id: slot.saved?.id,
        date: _selectedDate,
        createdAt: slot.saved?.createdAt ?? DateTime.now(),
        khataName: slot.khata,
        machineNo: slot.machineNo,
        shift: slot.shift,
        operatorName: slot.operatorCtrl.text.trim().isEmpty ? 'NONE' : slot.operatorCtrl.text.trim().toUpperCase(),
        frame: slot.isBreakdown ? '' : slot.frameCtrl.text.trim(),
        threadBreakCount: slot.isBreakdown ? 0 : tBreak,
        totalStitch: stitch,
        designNo: slot.isBreakdown ? '' : slot.designCtrl.text.trim(),
        embTime: slot.timeCtrl.text.trim().isEmpty ? '00:00' : slot.timeCtrl.text.trim(),
        calculationMethod: slot.isMeter ? ProductionEntry.methodMeter : ProductionEntry.methodStitch,
        meter: meter,
        itemType: slot.itemCtrl.text.trim().toLowerCase() == 'none' ? '' : slot.itemCtrl.text.trim(),
        heads: heads,
        rate: rate,
        isBreakdown: slot.isBreakdown,
        isSample: slot.isSample,
        notes: slot.isBreakdown && slot.notesCtrl.text.trim().isEmpty ? 'MACHINE OFF' : slot.notesCtrl.text.trim(),
      ));
      if (!mounted) return true;
      _syncFromProvider();
      if (showFeedback) AppSnackBar.showSuccess(context, message: AppStrings.msgSaved);
      return true;
    } finally {
      if (mounted) {
        slot.isSaving = false;
        slot.tick.value++;
      }
    }
  }

  Future<void> _saveAll() async {
    final state = context.read<ProductionState>();
    final pending = _visibleSlots.where((s) => s.hasPendingInput).toList();
    if (pending.isEmpty) {
      AppSnackBar.showWarning(context, message: 'No entered rows to save.');
      return;
    }
    setState(() => _savingAll = true);
    int saved = 0;
    try {
      for (final s in pending) {
        if (await _saveSlot(s, state, showFeedback: false)) saved++;
        if (!mounted) return;
      }
      if (mounted) AppSnackBar.showSuccess(context, message: 'Saved $saved entries.');
    } finally {
      if (mounted) setState(() => _savingAll = false);
    }
  }

  void _handleSwap(_MatrixSlot slot, ProductionState state) {
    if (slot.isLocked) return;
    if (_swapSource == null) {
      setState(() => _swapSource = slot);
      AppSnackBar.showInfo(context, message: 'Selected ${slot.khata} ${slot.machineNo} (${slot.shift}) for swap. Click another row Swap.');
      return;
    }
    if (_swapSource == slot) {
      setState(() => _swapSource = null);
      return;
    }
    final a = _swapSource!;
    final b = slot;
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
    a.suppressListeners = false;
    b.suppressListeners = false;
    a.recalc(state);
    b.recalc(state);
    a.tick.value++;
    b.tick.value++;
    setState(() => _swapSource = null);
    _totalsTick.value++;
  }

  void _moveGrid(List<_MatrixSlot> visible, int rowIdx, int colIdx, int dRow, int dCol) {
    final nextCol = (colIdx + dCol).clamp(0, 10);
    int r = rowIdx + dRow;
    while (r >= 0 && r < visible.length) {
      if (!visible[r].isLocked) {
        visible[r].focusNodes[nextCol].requestFocus();
        return;
      }
      r += dRow == 0 ? 1 : dRow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final visible = _visibleSlots;

    // Group visible slots by Khata in displayOrder (Beads -> 400 Area -> 250 Area)
    final khataGroups = <String, List<_MatrixSlot>>{};
    for (final s in visible) {
      khataGroups.putIfAbsent(s.khata, () => []).add(s);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _saveAll,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _saveAll,
      },
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBg(context, prefs),
        appBar: AppBar(
          backgroundColor: AppTheme.cardBg(context, prefs),
          title: Row(
            children: [
              Icon(Icons.grid_on_rounded, color: accent),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${AppStrings.navMatrix} (${DateParseUtils.formatDmy(_selectedDate)})',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            ValueListenableBuilder<int>(
              valueListenable: _totalsTick,
              builder: (_, __, ___) {
                final pendingCount = visible.where((s) => s.hasPendingInput).length;
                return Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ElevatedButton.icon(
                    onPressed: _savingAll || pendingCount == 0 ? null : _saveAll,
                    icon: const Icon(Icons.save_rounded, size: 16),
                    label: Text('${AppStrings.btnSaveAll} ($pendingCount)'),
                    style: ElevatedButton.styleFrom(backgroundColor: AppTheme.successGreenDark, foregroundColor: Colors.white),
                  ),
                );
              },
            ),
          ],
        ),
        body: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, prefs),
                border: Border(bottom: BorderSide(color: AppTheme.border(context, prefs))),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 175,
                    child: AppDateField(
                      value: _selectedDate,
                      prefs: prefs,
                      useProductionCalendar: true,
                      shiftFilter: _shiftFilter,
                      onChanged: (picked) {
                        if (picked != null && mounted) {
                          setState(() => _selectedDate = picked);
                          _syncFromProvider();
                        }
                      },
                    ),
                  ),
                  DropdownButton<String>(
                    value: _selectedKhata,
                    underline: const SizedBox.shrink(),
                    items: [
                      const DropdownMenuItem(value: AppStrings.allKhatas, child: Text(AppStrings.allKhatas)),
                      ...state.activeKhatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))),
                    ],
                    onChanged: (v) => setState(() => _selectedKhata = v ?? AppStrings.allKhatas),
                  ),
                  ChoiceChip(label: const Text('Machine-wise (D+N)'), selected: !_shiftWise, onSelected: (_) => setState(() => _shiftWise = false)),
                  ChoiceChip(label: const Text('Shift-wise (D→N)'), selected: _shiftWise, onSelected: (_) => setState(() => _shiftWise = true)),
                  for (final sh in ['All', AppStrings.shiftDay, AppStrings.shiftNight])
                    ChoiceChip(label: Text(sh), selected: _shiftFilter == sh, onSelected: (_) => setState(() => _shiftFilter = sh)),
                  FilterChip(label: const Text('Hide Saved'), selected: _hideSaved, onSelected: (v) => setState(() => _hideSaved = v)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: khataGroups.entries.map((entry) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context, prefs),
                      borderRadius: BorderRadius.circular(prefs.borderRadius),
                      border: Border.all(color: AppTheme.border(context, prefs)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.vertical(top: Radius.circular(prefs.borderRadius)),
                          ),
                          child: Text(
                            '${entry.key} (${entry.value.where((s) => s.saved != null).length}/${entry.value.length} saved)',
                            style: TextStyle(fontWeight: FontWeight.bold, color: accent, fontSize: AppTheme.scaled(14, prefs)),
                          ),
                        ),
                        Column(
                          children: [
                            _headerRow(prefs),
                            for (int i = 0; i < entry.value.length; i++)
                              _buildSlotRow(context, state, visible, entry.value[i], i + 1),
                          ],
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerRow(dynamic prefs) {
    const cols = [
      (AppStrings.colIndex, 3),
      (AppStrings.colMachine, 5),
      (AppStrings.colShift, 4),
      (AppStrings.colOperator, 9),
      (AppStrings.colFrame, 5),
      (AppStrings.colTBreak, 5),
      (AppStrings.colStitch, 7),
      (AppStrings.colDesignNo, 6),
      (AppStrings.colTime, 5),
      (AppStrings.colMeterSwitch, 4),
      (AppStrings.colItem, 6),
      (AppStrings.colMeter, 5),
      (AppStrings.colHeads, 4),
      (AppStrings.colRate, 5),
      (AppStrings.colAmount, 7),
      (AppStrings.colOff, 3),
      (AppStrings.colSample, 3),
      (AppStrings.colNotes, 8),
      (AppStrings.colAction, 8),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border(context, prefs)))),
      child: Row(
        children: cols
            .map((c) => Expanded(
                  flex: c.$2,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text(
                      c.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(11, prefs)),
                    ),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _buildSlotRow(BuildContext context, ProductionState state, List<_MatrixSlot> visible, _MatrixSlot slot, int indexNo) {
    final prefs = state.prefs;
    final rowIdx = visible.indexOf(slot);
    return ValueListenableBuilder<int>(
      valueListenable: slot.tick,
      builder: (_, __, ___) {
        final locked = slot.isLocked;
        return Container(
          height: AppTheme.rowHeight(prefs) + 4,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: _swapSource == slot ? AppTheme.warningAmber.withValues(alpha: 0.14) : null,
            border: Border(bottom: BorderSide(color: AppTheme.border(context, prefs).withValues(alpha: 0.4))),
          ),
          child: Row(
            children: [
              Expanded(flex: 3, child: Text('$indexNo', textAlign: TextAlign.center, style: TextStyle(fontSize: AppTheme.scaled(11, prefs), color: AppTheme.textSecondary(context, prefs)))),
              Expanded(flex: 5, child: Text(slot.machineNo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(12, prefs)))),
              Expanded(flex: 4, child: Text(slot.shift, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: AppTheme.scaled(12, prefs)))),
              _operatorGridField(visible, rowIdx, slot, state, enabled: !locked, prefs: prefs),
              _gridField(visible, rowIdx, 1, slot.frameCtrl, slot.focusNodes[1], 5, enabled: !locked && !slot.isBreakdown, prefs: prefs),
              _gridField(visible, rowIdx, 2, slot.tBreakCtrl, slot.focusNodes[2], 5, enabled: !locked && !slot.isBreakdown, digitsOnly: true, prefs: prefs),
              _gridField(visible, rowIdx, 3, slot.stitchCtrl, slot.focusNodes[3], 7, enabled: !locked && !slot.isBreakdown && !slot.isMeter, digitsOnly: true, prefs: prefs),
              _gridField(visible, rowIdx, 4, slot.designCtrl, slot.focusNodes[4], 6, enabled: !locked && !slot.isBreakdown, prefs: prefs),
              _gridField(visible, rowIdx, 5, slot.timeCtrl, slot.focusNodes[5], 5, enabled: !locked && !slot.isBreakdown, prefs: prefs),
              Expanded(
                flex: 4,
                child: Transform.scale(
                  scale: 0.72,
                  child: Switch(
                    value: slot.isMeter,
                    onChanged: locked || slot.isBreakdown
                        ? null
                        : (v) {
                            slot.isMeter = v;
                            slot.recalc(state);
                            slot.tick.value++;
                            _totalsTick.value++;
                          },
                  ),
                ),
              ),
              _gridField(visible, rowIdx, 6, slot.itemCtrl, slot.focusNodes[6], 6, enabled: !locked, prefs: prefs),
              _gridField(visible, rowIdx, 7, slot.meterCtrl, slot.focusNodes[7], 5, enabled: !locked && !slot.isBreakdown && slot.isMeter, prefs: prefs),
              _gridField(visible, rowIdx, 8, slot.headsCtrl, slot.focusNodes[8], 4, enabled: !locked, digitsOnly: true, prefs: prefs),
              _gridField(visible, rowIdx, 9, slot.rateCtrl, slot.focusNodes[9], 5, enabled: !locked, prefs: prefs),
              Expanded(
                flex: 7,
                child: ValueListenableBuilder<double>(
                  valueListenable: slot.liveAmount,
                  builder: (_, val, __) => Text(
                    '₹${val.toStringAsFixed(2)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.successGreen, fontSize: AppTheme.scaled(11.5, prefs)),
                  ),
                ),
              ),
              Expanded(
                flex: 3,
                child: Checkbox(
                  value: slot.isBreakdown,
                  onChanged: locked
                      ? null
                      : (v) {
                          slot.isBreakdown = v ?? false;
                          slot.recalc(state);
                          slot.tick.value++;
                          _totalsTick.value++;
                        },
                ),
              ),
              Expanded(
                flex: 3,
                child: Checkbox(
                  value: slot.isSample,
                  onChanged: locked
                      ? null
                      : (v) {
                          slot.isSample = v ?? false;
                          slot.tick.value++;
                          _totalsTick.value++;
                        },
                ),
              ),
              _gridField(visible, rowIdx, 10, slot.notesCtrl, slot.focusNodes[10], 8, enabled: !locked, prefs: prefs),
              Expanded(
                flex: 8,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (locked)
                      TextButton(
                        onPressed: () {
                          slot.isEditingSaved = true;
                          slot.tick.value++;
                        },
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                        child: Text(AppStrings.btnEdit, style: TextStyle(fontSize: AppTheme.scaled(11, prefs))),
                      )
                    else
                      ElevatedButton(
                        onPressed: slot.isSaving ? null : () => _saveSlot(slot, state),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.successGreenDark,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 30),
                        ),
                        child: Text(slot.saved == null ? AppStrings.btnSave : AppStrings.btnUpdate, style: TextStyle(fontSize: AppTheme.scaled(11, prefs))),
                      ),
                    if (!locked)
                      IconButton(
                        tooltip: AppStrings.btnSwap,
                        icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                        onPressed: () => _handleSwap(slot, state),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _operatorGridField(
    List<_MatrixSlot> visible,
    int rowIdx,
    _MatrixSlot slot,
    ProductionState state, {
    required bool enabled,
    required dynamic prefs,
  }) {
    final assigned = state.operatorsForMachine(slot.khata, slot.machineNo).map((o) => o.name).toList();
    final all = state.activeOperators.map((o) => o.name).toList();
    final options = {...assigned, ...all}.toList();

    return Expanded(
      flex: 9,
      child: Padding(
        padding: const EdgeInsets.only(right: 3),
        child: RawAutocomplete<String>(
          textEditingController: slot.operatorCtrl,
          focusNode: slot.focusNodes[0],
          optionsBuilder: (TextEditingValue textVal) {
            if (!enabled) return const Iterable<String>.empty();
            final q = textVal.text.trim().toLowerCase();
            if (q.isEmpty) return options;
            return options.where((o) => o.toLowerCase().contains(q));
          },
          onSelected: (selection) {
            slot.operatorCtrl.text = selection;
            _moveGrid(visible, rowIdx, 0, 0, 1);
          },
          fieldViewBuilder: (ctx, ctrl, node, onFieldSubmitted) {
            return Focus(
              onKeyEvent: (_, ev) {
                if (ev is! KeyDownEvent) return KeyEventResult.ignored;
                if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
                  _moveGrid(visible, rowIdx, 0, 1, 0);
                  return KeyEventResult.handled;
                }
                if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
                  _moveGrid(visible, rowIdx, 0, -1, 0);
                  return KeyEventResult.handled;
                }
                if (ev.logicalKey == LogicalKeyboardKey.enter) {
                  _moveGrid(visible, rowIdx, 0, 0, 1);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                controller: ctrl,
                focusNode: node,
                enabled: enabled,
                style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs)),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                ),
              ),
            );
          },
          optionsViewBuilder: (ctx, onSelected, opts) {
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(prefs.borderRadius),
                color: AppTheme.cardBg(ctx, prefs),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180, maxWidth: 180),
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    itemCount: opts.length,
                    itemBuilder: (_, i) {
                      final opt = opts.elementAt(i);
                      return InkWell(
                        onTap: () => onSelected(opt),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          child: Text(opt, style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs))),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _gridField(
    List<_MatrixSlot> visible,
    int rowIdx,
    int colIdx,
    TextEditingController ctrl,
    FocusNode node,
    int flex, {
    required bool enabled,
    required dynamic prefs,
    bool digitsOnly = false,
  }) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.only(right: 3),
        child: Focus(
          onKeyEvent: (_, ev) {
            if (ev is! KeyDownEvent) return KeyEventResult.ignored;
            if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
              _moveGrid(visible, rowIdx, colIdx, 1, 0);
              return KeyEventResult.handled;
            }
            if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
              _moveGrid(visible, rowIdx, colIdx, -1, 0);
              return KeyEventResult.handled;
            }
            if (ev.logicalKey == LogicalKeyboardKey.enter) {
              _moveGrid(visible, rowIdx, colIdx, 0, 1);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: TextField(
            controller: ctrl,
            focusNode: node,
            enabled: enabled,
            inputFormatters: digitsOnly ? [FilteringTextInputFormatter.digitsOnly] : null,
            style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs)),
            decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 5, vertical: 6)),
          ),
        ),
      ),
    );
  }
}

