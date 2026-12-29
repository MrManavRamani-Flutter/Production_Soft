import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/calculation_engine.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/utils/hotkey_catalog.dart';
import '../../core/utils/scroll_helper.dart';
import '../../core/widgets/app_date_field.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';
import 'production_entry_dialog.dart';
import 'widgets/matrix_alert_banner.dart';
import 'widgets/matrix_slot.dart';
import 'widgets/matrix_slot_row.dart';

/// 48-Slot Khata-wise Production Batch Matrix Entry (Beads -> 400 Area -> 250 Area).
/// Supports Machine-wise (D+N) and Shift-wise (Day -> Night), Swap, Auto-Rate/Item,
/// and full Arrow / Tab / Enter / NumpadEnter / Cmd+S / Row-Shortcut keyboard navigation.
class BatchMatrixScreen extends StatefulWidget {
  final DateTime? initialDate;
  const BatchMatrixScreen({super.key, this.initialDate});

  @override
  State<BatchMatrixScreen> createState() => _BatchMatrixScreenState();
}

class _BatchMatrixScreenState extends State<BatchMatrixScreen> {
  late DateTime _selectedDate;
  String _selectedKhata = AppStrings.allKhatas;
  bool _shiftWise = false;
  String _shiftFilter = AppStrings.shiftDay;
  bool _hideSaved = false;
  MatrixSlot? _swapSource;
  final List<MatrixSlot> _slots = [];
  final ValueNotifier<int> _totalsTick = ValueNotifier<int>(0);
  final ValueNotifier<MatrixSlot?> _focusedSlot = ValueNotifier<MatrixSlot?>(null);
  bool _savingAll = false;
  String _mastersSignature = '';
  String _entriesSignature = '';
  String? _conflictMessage;
  ProductionEntry? _conflictEntry;
  EntryMatchResult? _matchAlert;
  Timer? _matchDebounce;
  String? _highlightedSlotKey;

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate ?? DateTime.now();
    _buildSlots();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final firstUnlocked = _visibleSlots.where((s) => !s.isLocked).firstOrNull;
      firstUnlocked?.focusNodes[firstUnlocked.firstEnabledCol()].requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.watch<ProductionState>();
    if (_selectedKhata != AppStrings.allKhatas &&
        !state.activeKhatas.any((k) => k.name == _selectedKhata)) {
      _selectedKhata = AppStrings.allKhatas;
    }
    final sig = '${state.activeKhatas.map((k) => k.name).join(",")}|${state.activeMachines.map((m) => "${m.khataName}:${m.machineNo}:${m.headCapacity}:${m.defaultOperator}").join(",")}';
    final entrySig = '${state.revision}|${state.prefs.defaultRate}|${state.prefs.stitchDivider}|${state.prefs.stitchFormulaMode}';
    if (_mastersSignature.isNotEmpty && sig != _mastersSignature) {
      _buildSlots();
    } else if (_entriesSignature.isNotEmpty && entrySig != _entriesSignature) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncFromProvider(preserveUnsaved: true);
      });
    }
    _mastersSignature = sig;
    _entriesSignature = entrySig;
  }

  @override
  void dispose() {
    _matchDebounce?.cancel();
    for (final s in _slots) {
      s.dispose();
    }
    _totalsTick.dispose();
    _focusedSlot.dispose();
    super.dispose();
  }

  void _buildSlots() {
    final oldSlots = List<MatrixSlot>.from(_slots);
    _slots.clear();
    _swapSource = null;
    if (oldSlots.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final s in oldSlots) {
          s.dispose();
        }
      });
    }
    final state = context.read<ProductionState>();
    final khatas = state.activeKhatas.toList()..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    for (final k in khatas) {
      final ms = state.machinesForKhata(k.name);
      for (final m in ms) {
        for (final sh in [AppStrings.shiftDay, AppStrings.shiftNight]) {
          final slot = MatrixSlot(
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

  void _attachListeners(MatrixSlot slot, ProductionState state) {
    void onFocus() {
      if (slot.focusNodes.any((f) => f.hasFocus) || slot.saveFocusNode.hasFocus) {
        _focusedSlot.value = slot;
        if (!slot.isLocked) _scheduleLiveMatch(slot, state);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          ScrollHelper.ensureContextVisible(slot.rowKey.currentContext);
        });
      }
    }

    for (final f in slot.focusNodes) {
      f.addListener(onFocus);
    }
    slot.saveFocusNode.addListener(() {
      onFocus();
      slot.tick.value++;
    });

    void touch() {
      if (slot.suppressListeners) return;
      slot.recalc(state);
      _totalsTick.value++;
      _scheduleLiveMatch(slot, state);
    }

    slot.operatorCtrl.addListener(() {
      if (!slot.suppressListeners) _scheduleLiveMatch(slot, state);
    });
    slot.stitchCtrl.addListener(touch);
    slot.frameCtrl.addListener(touch);
    slot.tBreakCtrl.addListener(touch);
    slot.meterCtrl.addListener(touch);
    slot.headsCtrl.addListener(touch);
    slot.rateCtrl.addListener(touch);
    slot.designCtrl.addListener(() {
      if (slot.suppressListeners) return;
      final currentText = slot.designCtrl.text;
      if (currentText == slot.lastDesignText) return;
      slot.lastDesignText = currentText;
      final dno = currentText.trim();
      if (dno.isNotEmpty && (slot.saved == null || dno.toLowerCase() != slot.saved!.designNo.toLowerCase())) {
        final match = state.latestForDesign(dno, khata: slot.khata, machineNo: slot.machineNo, shift: slot.shift);
        if (match != null) {
          slot.suppressListeners = true;
          if (match.rate > 0) slot.rateCtrl.text = CalculationEngine.formatRate(match.rate);
          slot.itemCtrl.text = match.itemType.trim().toUpperCase() == 'NONE'
              ? ''
              : match.itemType.toUpperCase();
          if (match.embTime.isNotEmpty && match.embTime != '00:00') slot.timeCtrl.text = match.embTime;
          slot.suppressListeners = false;
        }
      }
      touch();
    });
  }

  void _syncFromProvider({bool preserveUnsaved = false, MatrixSlot? onlySlot}) {
    final state = context.read<ProductionState>();
    final selectedIso = DateParseUtils.formatIso(_selectedDate);
    final bySlotKey = <String, ProductionEntry>{};
    for (final e in state.entries) {
      if (DateParseUtils.formatIso(e.date) != selectedIso) continue;
      if (!e.isSample) {
        bySlotKey[e.slotKey] = e;
      } else {
        bySlotKey.putIfAbsent(e.slotKey, () => e);
      }
    }
    final targets = onlySlot != null ? [onlySlot] : _slots;
    for (final s in targets) {
      final remembered = state.rememberedDefaultsFor(
        khata: s.khata,
        machineNo: s.machineNo,
        shift: s.shift,
        beforeOrOnDate: _selectedDate,
        isSample: s.isSample,
      );
      if (preserveUnsaved && s != onlySlot && !s.isLocked && (s.hasPendingInput || s.isEditingSaved)) {
        s.defaultHeads = remembered.heads;
        s.defaultRate = remembered.rate;
        s.recalc(state);
        s.tick.value++;
        continue;
      }
      final match = bySlotKey['$selectedIso|${s.keyId}'];
      s.loadFromSaved(
        match,
        state.autoOperatorFor(s.khata, s.machineNo),
        remembered.rate,
        defHeads: remembered.heads,
      );
      s.tick.value++;
    }
    _totalsTick.value++;
  }

  List<MatrixSlot> get _visibleSlots {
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

  Future<bool> _saveSlot(
    MatrixSlot slot,
    ProductionState state, {
    bool showFeedback = true,
    List<String>? batchErrors,
  }) async {
    if (slot.isLocked || slot.isSaving) return false;
    final res = prepareMatrixSlotEntry(slot, state, selectedDate: _selectedDate);
    final draft = res.entry;
    if (draft == null) {
      if (res.errorMsg != null) {
        if (res.isWarningOnly) {
          if (showFeedback) AppSnackBar.showWarning(context, message: res.errorMsg!);
        } else if (res.conflictEntry != null) {
          _reportConflict(res.errorMsg!, res.conflictEntry!, showFeedback: showFeedback);
        }
        batchErrors?.add(res.errorMsg!);
      }
      return false;
    }

    var passwordVerified = false;
    if (res.allowPasswordOverride && res.conflictEntry != null) {
      _reportConflict(res.errorMsg!, res.conflictEntry!, showFeedback: false);
      final ok = await showPasswordConfirmDialog(
        context,
        title: 'Duplicate Entry — Password Required',
        message: '${res.errorMsg!}\n\nOld entry will NOT be replaced. Enter password to add this as a new entry.',
        confirmLabel: 'Add New Entry',
        confirmColor: AppTheme.dangerRed,
      );
      if (!ok || !mounted) return false;
      passwordVerified = true;
    } else if (slot.saved != null && !passwordVerified) {
      final ok = await showPasswordConfirmDialog(
        context,
        title: 'Confirm Entry Update',
        message: 'Enter password to update ${slot.khata} • ${slot.machineNo} (${slot.shift}).',
        confirmLabel: 'Update',
      );
      if (!ok || !mounted) return false;
    }

    final prevVisible = _visibleSlots;
    final prevIdx = prevVisible.indexOf(slot);

    slot.isSaving = true;
    slot.tick.value++;
    try {
      await state.saveEntry(draft);
      if (!mounted) return true;
      if (_swapSource == slot) {
        setState(() => _swapSource = null);
      }
      if (showFeedback && (_conflictMessage != null || _matchAlert != null || _highlightedSlotKey != null)) {
        setState(() {
          _conflictMessage = null;
          _conflictEntry = null;
          _matchAlert = null;
          _highlightedSlotKey = null;
        });
      }
      _syncFromProvider(preserveUnsaved: true, onlySlot: slot);
      if (showFeedback) {
        AppSnackBar.showSuccess(context, message: AppStrings.msgSaved);
        _focusNextUnlockedSlot(prevVisible, prevIdx, savedSlot: slot);
      }
      return true;
    } finally {
      if (mounted) {
        slot.isSaving = false;
        slot.tick.value++;
      }
    }
  }

  void _focusNextUnlockedSlot(List<MatrixSlot> prevVisible, int prevIdx, {required MatrixSlot savedSlot}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentVisible = _visibleSlots;
      if (currentVisible.isEmpty) return;

      MatrixSlot? target;
      final idxInCurrent = currentVisible.indexOf(savedSlot);
      if (idxInCurrent >= 0) {
        for (int i = idxInCurrent + 1; i < currentVisible.length; i++) {
          if (!currentVisible[i].isLocked) {
            target = currentVisible[i];
            break;
          }
        }
      } else if (prevIdx >= 0) {
        for (int i = prevIdx; i < currentVisible.length; i++) {
          if (!currentVisible[i].isLocked) {
            target = currentVisible[i];
            break;
          }
        }
      }
      target ??= currentVisible.where((s) => !s.isLocked).firstOrNull;
      if (target != null) {
        target.focusNodes[target.firstEnabledCol()].requestFocus();
      }
    });
  }

  void _scheduleLiveMatch(MatrixSlot slot, ProductionState state) {
    _matchDebounce?.cancel();
    _matchDebounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      final hit = evaluateBatchSlotMatch(
        slot: slot,
        allSlots: _slots,
        selectedDate: _selectedDate,
        state: state,
      );
      if (hit?.entry.id != _matchAlert?.entry.id ||
          hit?.entry.slotKey != _matchAlert?.entry.slotKey ||
          hit?.sameKhata != _matchAlert?.sameKhata ||
          hit?.sameMachine != _matchAlert?.sameMachine ||
          hit?.isHardDuplicate != _matchAlert?.isHardDuplicate ||
          hit?.matchedFields.join(',') != _matchAlert?.matchedFields.join(',') ||
          hit?.isUnsaved != _matchAlert?.isUnsaved) {
        setState(() => _matchAlert = hit);
      }
    });
  }

  void _reportConflict(String msg, ProductionEntry match, {required bool showFeedback}) {
    if (mounted) {
      setState(() {
        _conflictMessage = msg;
        _conflictEntry = match;
        _highlightedSlotKey = null;
      });
    }
    if (showFeedback && mounted) {
      AppSnackBar.showError(
        context,
        message: msg,
        duration: const Duration(seconds: 7),
        actionLabel: match.isSample ? 'Inspect' : 'Locate',
        onAction: () => _jumpToEntry(match),
      );
    }
  }

  void _jumpToEntry(ProductionEntry match) {
    if (match.isSample) {
      showDialog<void>(
        context: context,
        builder: (_) => ProductionEntryDialog(existing: match),
      );
      return;
    }
    final targetDate = DateParseUtils.dateOnly(match.date);
    final sameDate = DateParseUtils.isSameDay(targetDate, _selectedDate);
    setState(() {
      _selectedDate = targetDate;
      if (_selectedKhata != AppStrings.allKhatas &&
          _selectedKhata.toLowerCase() != match.khataName.trim().toLowerCase()) {
        _selectedKhata = AppStrings.allKhatas;
      }
      if (_shiftFilter != 'All' &&
          _shiftFilter.toLowerCase() != match.shift.trim().toLowerCase()) {
        _shiftFilter = 'All';
      }
      _hideSaved = false;
      _highlightedSlotKey = match.slotKey;
    });
    if (!sameDate) {
      _syncFromProvider(preserveUnsaved: true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final dateIso = DateParseUtils.formatIso(targetDate);
      final target = _visibleSlots.where((s) => '$dateIso|${s.keyId}' == match.slotKey).firstOrNull;
      if (target != null) {
        if (target.isLocked) {
          target.saveFocusNode.requestFocus();
        } else {
          target.focusNodes[target.firstEnabledCol()].requestFocus();
        }
        ScrollHelper.ensureContextVisible(target.rowKey.currentContext);
      }
    });
  }

  Future<void> _saveAll() async {
    if (_savingAll) return;
    final state = context.read<ProductionState>();
    final pending = _visibleSlots.where((s) => s.hasPendingInput).toList();
    if (pending.isEmpty) {
      AppSnackBar.showWarning(context, message: 'No entered rows to save.');
      return;
    }
    setState(() {
      _savingAll = true;
      _conflictMessage = null;
      _conflictEntry = null;
    });
    int saved = 0;
    final errors = <String>[];
    String? firstConflictMsg;
    ProductionEntry? firstConflict;
    final drafts = <ProductionEntry>[], draftSlots = <MatrixSlot>[];
    final dupDrafts = <ProductionEntry>[], dupSlots = <MatrixSlot>[], dupErrors = <String>[];
    try {
      for (final s in pending) {
        if (s.isLocked || s.isSaving) continue;
        final res = prepareMatrixSlotEntry(s, state, selectedDate: _selectedDate, pendingDrafts: drafts);
        if (res.entry != null && !res.allowPasswordOverride) {
          drafts.add(res.entry!);
          draftSlots.add(s);
        } else if (res.entry != null && res.allowPasswordOverride) {
          dupDrafts.add(res.entry!);
          dupSlots.add(s);
          dupErrors.add(res.errorMsg!);
          if (firstConflict == null && res.conflictEntry != null) {
            firstConflict = res.conflictEntry;
            firstConflictMsg = res.errorMsg;
          }
        } else if (res.errorMsg != null) {
          errors.add(res.errorMsg!);
          if (firstConflict == null && res.conflictEntry != null) {
            firstConflict = res.conflictEntry;
            firstConflictMsg = res.errorMsg;
          }
        }
      }
      var passwordVerified = false;
      if (dupDrafts.isNotEmpty) {
        final ok = await showPasswordConfirmDialog(
          context,
          title: 'Duplicate Entry — Password Required',
          message: '${dupDrafts.length} duplicate row(s):\n${firstConflictMsg ?? ''}\n\nOld entries will NOT be replaced. Enter password to add as new entries.',
          confirmLabel: 'Add New Entry',
          confirmColor: AppTheme.dangerRed,
        );
        if (!mounted) return;
        if (ok) {
          drafts.addAll(dupDrafts);
          draftSlots.addAll(dupSlots);
          passwordVerified = true;
          if (errors.isEmpty) { firstConflict = null; firstConflictMsg = null; }
        } else {
          errors.addAll(dupErrors);
        }
      }
      if (drafts.isNotEmpty) {
        final updateCount = draftSlots.where((s) => s.saved != null).length;
        if (updateCount > 0 && !passwordVerified) {
          final ok = await showPasswordConfirmDialog(
            context,
            title: 'Confirm Batch Update',
            message: 'Enter password to update $updateCount existing saved row(s).',
            confirmLabel: 'Update',
          );
          if (!ok || !mounted) {
            if (mounted) AppSnackBar.showInfo(context, message: 'Batch save cancelled. No rows were updated or saved.');
            return;
          }
        }
        for (final s in draftSlots) { s.isSaving = true; s.tick.value++; }
        try {
          await state.saveEntriesBatch(drafts);
          saved = drafts.length;
        } finally {
          for (final s in draftSlots) { s.isSaving = false; }
        }
        if (!mounted) return;
        if (_swapSource != null && draftSlots.contains(_swapSource)) setState(() => _swapSource = null);
        _syncFromProvider(preserveUnsaved: true);
      }
      if (firstConflict != null && mounted) {
        setState(() { _conflictEntry = firstConflict; _conflictMessage = firstConflictMsg; });
      } else if (errors.isEmpty && mounted) {
        setState(() => _matchAlert = null);
      }
      if (mounted) {
        if (errors.isEmpty) {
          AppSnackBar.showSuccess(context, message: 'Saved $saved entries.');
        } else if (saved > 0) {
          AppSnackBar.showWarning(
            context,
            message: 'Saved $saved entries, ${errors.length} skipped: ${errors.first}',
            duration: const Duration(seconds: 6),
            actionLabel: _conflictEntry != null ? (_conflictEntry!.isSample ? 'Inspect' : 'Locate') : null,
            onAction: _conflictEntry != null ? () => _jumpToEntry(_conflictEntry!) : null,
          );
        } else {
          AppSnackBar.showError(
            context,
            message: errors.first,
            duration: const Duration(seconds: 6),
            actionLabel: _conflictEntry != null ? (_conflictEntry!.isSample ? 'Inspect' : 'Locate') : null,
            onAction: _conflictEntry != null ? () => _jumpToEntry(_conflictEntry!) : null,
          );
        }
      }
    } finally {
      if (mounted) setState(() => _savingAll = false);
    }
  }

  void _handleSwap(MatrixSlot slot, ProductionState state) {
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
    swapMatrixSlots(a, b, state);
    setState(() {
      _swapSource = null;
      _matchAlert = null;
    });
    _totalsTick.value++;
    _scheduleLiveMatch(b, state);
  }

  void _moveGrid(List<MatrixSlot> visible, int rowIdx, int colIdx, int dRow, int dCol) {
    if (rowIdx < 0 || rowIdx >= visible.length) return;
    final current = visible[rowIdx];

    if (dRow == 0 && dCol > 0) {
      if (colIdx < 11) {
        for (int c = colIdx + 1; c <= 10; c++) {
          if (current.isColEnabled(c)) {
            current.focusNodes[c].requestFocus();
            return;
          }
        }
        current.saveFocusNode.requestFocus();
        return;
      }
      for (int r = rowIdx + 1; r < visible.length; r++) {
        if (!visible[r].isLocked) {
          visible[r].focusNodes[visible[r].firstEnabledCol()].requestFocus();
          return;
        }
      }
      return;
    }

    if (dRow == 0 && dCol < 0) {
      final startCol = colIdx == 11 ? 10 : colIdx - 1;
      for (int c = startCol; c >= 0; c--) {
        if (current.isColEnabled(c)) {
          current.focusNodes[c].requestFocus();
          return;
        }
      }
      for (int r = rowIdx - 1; r >= 0; r--) {
        if (!visible[r].isLocked) {
          visible[r].saveFocusNode.requestFocus();
          return;
        }
      }
      return;
    }

    int r = rowIdx + dRow;
    while (r >= 0 && r < visible.length) {
      final target = visible[r];
      if (!target.isLocked) {
        if (colIdx == 11) {
          target.saveFocusNode.requestFocus();
          return;
        }
        if (target.isColEnabled(colIdx)) {
          target.focusNodes[colIdx].requestFocus();
          return;
        }
        for (int offset = 1; offset <= 10; offset++) {
          if (colIdx + offset <= 10 && target.isColEnabled(colIdx + offset)) {
            target.focusNodes[colIdx + offset].requestFocus();
            return;
          }
          if (colIdx - offset >= 0 && target.isColEnabled(colIdx - offset)) {
            target.focusNodes[colIdx - offset].requestFocus();
            return;
          }
        }
      }
      r += dRow == 0 ? 1 : dRow;
    }
  }

  void _shiftDate(int deltaDays) {
    setState(() {
      _selectedDate = _selectedDate.add(Duration(days: deltaDays));
      _swapSource = null;
      _conflictMessage = null;
      _conflictEntry = null;
      _matchAlert = null;
      _highlightedSlotKey = null;
    });
    _syncFromProvider();
  }

  void _saveFocusedSlot(ProductionState state) {
    if (_savingAll) return;
    final slot = _focusedSlot.value;
    if (slot == null) return;
    if (slot.isLocked) {
      final visible = _visibleSlots;
      final idx = visible.indexOf(slot);
      if (idx >= 0) _focusNextUnlockedSlot(visible, idx, savedSlot: slot);
      return;
    }
    _saveSlot(slot, state);
  }

  void _toggleFocusedMeter(ProductionState state) {
    final slot = _focusedSlot.value;
    if (slot == null || slot.isLocked || slot.isBreakdown) return;
    slot.isMeter = !slot.isMeter;
    slot.recalc(state);
    slot.tick.value++;
    _totalsTick.value++;
    _scheduleLiveMatch(slot, state);
  }

  void _toggleFocusedBreakdown(ProductionState state) {
    final slot = _focusedSlot.value;
    if (slot == null || slot.isLocked) return;
    slot.isBreakdown = !slot.isBreakdown;
    slot.recalc(state);
    slot.tick.value++;
    _totalsTick.value++;
    _scheduleLiveMatch(slot, state);
  }

  void _toggleFocusedSample() {
    final slot = _focusedSlot.value;
    if (slot == null || slot.isLocked) return;
    slot.isSample = !slot.isSample;
    slot.tick.value++;
    _totalsTick.value++;
    _scheduleLiveMatch(slot, context.read<ProductionState>());
  }

  void _editFocusedSlot() {
    final slot = _focusedSlot.value;
    if (slot == null) return;
    if (slot.isLocked) {
      slot.isEditingSaved = true;
      slot.tick.value++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) slot.focusNodes[slot.firstEnabledCol()].requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final visible = _visibleSlots;

    final khataGroups = <String, List<MatrixSlot>>{};
    for (final s in visible) {
      final canonicalKey = s.khata.trim();
      final existingKey = khataGroups.keys.where((k) => k.toLowerCase() == canonicalKey.toLowerCase()).firstOrNull;
      khataGroups.putIfAbsent(existingKey ?? canonicalKey, () => []).add(s);
    }

    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.numpadEnter, meta: true): () => _saveFocusedSlot(state),
      const SingleActivator(LogicalKeyboardKey.numpadEnter, control: true): () => _saveFocusedSlot(state),
      const SingleActivator(LogicalKeyboardKey.escape): () {
        final focused = _focusedSlot.value;
        if (focused != null && focused.saved != null && focused.isEditingSaved) {
          final def = state.rememberedDefaultsFor(
            khata: focused.khata,
            machineNo: focused.machineNo,
            shift: focused.shift,
            beforeOrOnDate: _selectedDate,
            isSample: focused.isSample,
          );
          focused.loadFromSaved(
            focused.saved,
            state.autoOperatorFor(focused.khata, focused.machineNo),
            def.rate,
            defHeads: def.heads,
          );
          focused.tick.value++;
          _totalsTick.value++;
          focused.saveFocusNode.requestFocus();
        }
      },
    };
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixSaveAll, _saveAll);
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixSaveRow, () => _saveFocusedSlot(state));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixMeter, () => _toggleFocusedMeter(state));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixOff, () => _toggleFocusedBreakdown(state));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixSample, _toggleFocusedSample);
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixSwap, () {
      final slot = _focusedSlot.value;
      if (slot != null && !slot.isLocked && slot.saved == null) _handleSwap(slot, state);
    });
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixEdit, _editFocusedSlot);
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixAllShifts, () => setState(() => _shiftFilter = 'All'));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixDayShift, () => setState(() => _shiftFilter = AppStrings.shiftDay));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixNightShift, () => setState(() => _shiftFilter = AppStrings.shiftNight));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixHideSaved, () => setState(() => _hideSaved = !_hideSaved));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixToggleMode, () => setState(() => _shiftWise = !_shiftWise));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixPrevDate, () => _shiftDate(-1));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.matrixNextDate, () => _shiftDate(1));

    return CallbackShortcuts(
      bindings: bindings,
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
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${AppStrings.btnSaveAll} ($pendingCount)'),
                        const SizedBox(width: 6),
                        ShortcutBadge(
                          HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSaveAll),
                          prefs: prefs,
                          inverted: true,
                          color: AppTheme.successGreenDark,
                          disabled: _savingAll || pendingCount == 0,
                        ),
                      ],
                    ),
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
                          setState(() {
                            _selectedDate = picked;
                            _swapSource = null;
                            _conflictMessage = null;
                            _conflictEntry = null;
                            _matchAlert = null;
                            _highlightedSlotKey = null;
                          });
                          _syncFromProvider();
                        }
                      },
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: AppDropdown<String>(
                      label: '',
                      value: _selectedKhata,
                      prefs: prefs,
                      items: [
                        const DropdownMenuItem(value: AppStrings.allKhatas, child: Text(AppStrings.allKhatas)),
                        ...state.activeKhatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))),
                      ],
                      onChanged: (v) => setState(() => _selectedKhata = v ?? AppStrings.allKhatas),
                    ),
                  ),
                  ChoiceChip(label: const Text('Machine-wise (D+N)'), selected: !_shiftWise, onSelected: (_) => setState(() => _shiftWise = false)),
                  ChoiceChip(label: const Text('Shift-wise (D→N)'), selected: _shiftWise, onSelected: (_) => setState(() => _shiftWise = true)),
                  for (final sh in ['All', AppStrings.shiftDay, AppStrings.shiftNight])
                    ChoiceChip(label: Text(sh), selected: _shiftFilter == sh, onSelected: (_) => setState(() => _shiftFilter = sh)),
                  FilterChip(label: const Text('Hide Saved'), selected: _hideSaved, onSelected: (v) => setState(() => _hideSaved = v)),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.08),
                border: Border(bottom: BorderSide(color: accent.withValues(alpha: 0.25))),
              ),
              child: Wrap(
                spacing: 14,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ShortcutHintItem(keys: '↵ / →', label: 'Next Field', prefs: prefs),
                  ShortcutHintItem(keys: 'Shift+↵ / ←', label: 'Prev Field', prefs: prefs),
                  ShortcutHintItem(keys: 'Ctrl+↑/↓ / PgUp/Dn', label: 'Prev/Next Row', prefs: prefs),
                  ShortcutHintItem(keys: '↑/↓ (Op)', label: 'Pick Operator', prefs: prefs),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSaveRow), label: 'Save Row & Next', prefs: prefs),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSaveAll), label: 'Save All', prefs: prefs),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.matrixMeter), label: 'Meter?', prefs: prefs),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.matrixOff), label: 'Off', prefs: prefs),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSample), label: 'Sample', prefs: prefs),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSwap), label: 'Swap', prefs: prefs),
                  ShortcutHintItem(keys: '${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixPrevDate)}/${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixNextDate)}', label: 'Prev/Next Date', prefs: prefs),
                ],
              ),
            ),
            if (_conflictMessage != null)
              MatrixAlertBanner(
                prefs: prefs,
                message: _conflictMessage!,
                isError: true,
                actionLabel: _conflictEntry != null
                    ? (_conflictEntry!.isSample ? 'Inspect Match' : 'Locate Row')
                    : null,
                onAction: _conflictEntry != null ? () => _jumpToEntry(_conflictEntry!) : null,
                onDismiss: () => setState(() {
                  _conflictMessage = null;
                  _conflictEntry = null;
                  _highlightedSlotKey = null;
                }),
              )
            else if (_matchAlert != null)
              MatrixAlertBanner(
                prefs: prefs,
                message: AppStrings.formatDuplicateMatch(
                  _matchAlert!.isHardDuplicate ? 'Duplicate Work Alert' : 'Match Alert',
                  _matchAlert!.entry,
                  matchedFields: _matchAlert!.matchedFields,
                ),
                isError: _matchAlert!.isHardDuplicate,
                badgeLabel: _matchAlert!.scopeLabel,
                actionLabel: _matchAlert!.entry.isSample ? 'Inspect Match' : 'Locate Row',
                onAction: () => _jumpToEntry(_matchAlert!.entry),
                onDismiss: () => setState(() => _matchAlert = null),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: khataGroups.entries.map((entry) {
                  final khataAllSlots = _slots.where((s) =>
                      s.khata.toLowerCase() == entry.key.toLowerCase() &&
                      (_shiftFilter == 'All' || s.shift == _shiftFilter));
                  final totalSavedForKhata = khataAllSlots.where((s) => s.saved != null).length;
                  final totalForKhata = khataAllSlots.length;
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
                            '${entry.key} ($totalSavedForKhata/$totalForKhata saved)',
                            style: TextStyle(fontWeight: FontWeight.bold, color: accent, fontSize: AppTheme.scaled(14, prefs)),
                          ),
                        ),
                        Column(
                          children: [
                            MatrixHeaderRow(prefs: prefs),
                            for (int i = 0; i < entry.value.length; i++)
                              RepaintBoundary(
                                child: MatrixSlotRow(
                                  state: state,
                                  visible: visible,
                                  slot: entry.value[i],
                                  indexNo: i + 1,
                                  swapSource: _swapSource,
                                  focusedSlot: _focusedSlot,
                                  totalsTick: _totalsTick,
                                  selectedDate: _selectedDate,
                                  isHighlighted: _highlightedSlotKey == '${DateParseUtils.formatIso(_selectedDate)}|${entry.value[i].keyId}',
                                  onMoveGrid: (r, c, dr, dc) => _moveGrid(visible, r, c, dr, dc),
                                  onSaveSlot: (s) => _saveSlot(s, state),
                                  onSwapSlot: (s) => _handleSwap(s, state),
                                  onFieldToggled: (s) => _scheduleLiveMatch(s, state),
                                ),
                              ),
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
}
