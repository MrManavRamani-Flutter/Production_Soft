import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/calculation_engine.dart';
import '../../core/widgets/app_date_field.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/grid_autocomplete_cell.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../core/widgets/time_colon_formatter.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';
import 'widgets/matrix_alert_banner.dart';

/// Full-featured Add/Edit Production Entry dialog with live calculation preview and duplicate guards.
class ProductionEntryDialog extends StatefulWidget {
  final ProductionEntry? existing;
  final DateTime? initialDate;
  final String? initialKhata;
  final String? initialMachine;
  final String? initialShift;

  const ProductionEntryDialog({
    super.key,
    this.existing,
    this.initialDate,
    this.initialKhata,
    this.initialMachine,
    this.initialShift,
  });

  @override
  State<ProductionEntryDialog> createState() => _ProductionEntryDialogState();
}

class _ProductionEntryDialogState extends State<ProductionEntryDialog> {
  late DateTime _date;
  late String _khata;
  late String _machineNo;
  late String _shift;
  late String _operator;
  late String _itemType;
  late bool _isMeter;
  late bool _isBreakdown;
  late bool _isSample;

  String? _inlineError;
  ProductionEntry? _conflictMatch;
  EntryMatchResult? _matchAlert;
  Timer? _matchDebounce;
  bool _isSaving = false;
  late final TextEditingController _operatorCtrl;
  late final TextEditingController _frameCtrl;
  late final TextEditingController _tBreakCtrl;
  late final TextEditingController _stitchCtrl;
  late final TextEditingController _designCtrl;
  late final TextEditingController _timeCtrl;
  late final TextEditingController _meterCtrl;
  late final TextEditingController _headsCtrl;
  late final TextEditingController _rateCtrl;
  late final TextEditingController _notesCtrl;
  final FocusNode _operatorFocus = FocusNode();
  int _defaultHeadsHint = 12;
  double _defaultRateHint = 1.25;

  void _refreshRememberedDefaults(ProductionState state) {
    final remembered = state.rememberedDefaultsFor(
      khata: _khata,
      machineNo: _machineNo,
      shift: _shift,
      beforeOrOnDate: _date,
      isSample: _isSample,
    );
    _defaultHeadsHint = remembered.heads;
    _defaultRateHint = remembered.rate;
  }

  @override
  void initState() {
    super.initState();
    final state = context.read<ProductionState>();
    final e = widget.existing;
    _date = e?.date ?? widget.initialDate ?? DateTime.now();
    _khata = e?.khataName ?? widget.initialKhata ?? (state.activeKhatas.firstOrNull?.name ?? 'Beads');
    final machines = state.machinesForKhata(_khata);
    _machineNo = e?.machineNo ?? widget.initialMachine ?? (machines.firstOrNull?.machineNo ?? 'M-01');
    _shift = e?.shift ?? widget.initialShift ?? AppStrings.shiftDay;
    _operator = e?.operatorName ?? state.autoOperatorFor(_khata, _machineNo);
    final rawItem = (e?.itemType ?? '').trim();
    if (rawItem.isEmpty || rawItem.toLowerCase() == 'none') {
      _itemType = 'None';
    } else {
      _itemType = state.prefs.designItems.firstWhere(
        (x) => x.toUpperCase() == rawItem.toUpperCase(),
        orElse: () => rawItem,
      );
    }
    _isMeter = e?.isMeterMode ?? false;
    _isBreakdown = e?.isBreakdown ?? false;
    _isSample = e?.isSample ?? false;

    _refreshRememberedDefaults(state);
    _operatorCtrl = TextEditingController(text: _operator);
    _frameCtrl = TextEditingController(text: e?.frame ?? '');
    _tBreakCtrl = TextEditingController(text: e != null && e.threadBreakCount > 0 ? '${e.threadBreakCount}' : '');
    _stitchCtrl = TextEditingController(text: e != null && e.totalStitch > 0 ? '${e.totalStitch}' : '');
    _designCtrl = TextEditingController(text: e?.designNo ?? '');
    _timeCtrl = TextEditingController(text: e != null && e.embTime != '00:00' ? e.embTime : '');
    _meterCtrl = TextEditingController(text: e != null && e.meter > 0 ? e.meter.toString() : '');
    _headsCtrl = TextEditingController(text: e != null ? '${e.heads}' : '');
    _rateCtrl = TextEditingController(text: e != null ? CalculationEngine.formatRate(e.rate) : '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');

    void schedule() => _scheduleLiveMatch(state);
    _operatorCtrl.addListener(schedule);
    _frameCtrl.addListener(schedule);
    _tBreakCtrl.addListener(schedule);
    _stitchCtrl.addListener(schedule);
    _meterCtrl.addListener(schedule);
    _designCtrl.addListener(schedule);
  }

  void _scheduleLiveMatch(ProductionState state) {
    _matchDebounce?.cancel();
    _matchDebounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      final stitch = _isBreakdown || _isMeter ? 0 : (int.tryParse(_stitchCtrl.text.trim()) ?? 0);
      final meter = _isBreakdown || !_isMeter ? 0.0 : (double.tryParse(_meterCtrl.text.trim()) ?? 0.0);
      final tBreak = _isBreakdown ? 0 : (int.tryParse(_tBreakCtrl.text.trim()) ?? 0);
      final hit = state.findBestFieldMatch(
        excludeId: widget.existing?.id,
        date: _date,
        shift: _shift,
        operatorName: _operatorCtrl.text.trim(),
        khata: _khata,
        machineNo: _machineNo,
        frame: _frameCtrl.text.trim(),
        threadBreak: tBreak,
        totalStitch: stitch,
        designNo: _designCtrl.text.trim(),
        meter: meter,
        isMeter: _isMeter,
        isSample: _isSample,
        isBreakdown: _isBreakdown,
      );
      if (hit?.entry.id != _matchAlert?.entry.id ||
          hit?.sameKhata != _matchAlert?.sameKhata ||
          hit?.sameMachine != _matchAlert?.sameMachine ||
          hit?.isHardDuplicate != _matchAlert?.isHardDuplicate ||
          hit?.matchedFields.join(',') != _matchAlert?.matchedFields.join(',')) {
        setState(() => _matchAlert = hit);
      }
    });
  }

  @override
  void dispose() {
    _matchDebounce?.cancel();
    _operatorCtrl.dispose();
    _operatorFocus.dispose();
    _frameCtrl.dispose();
    _tBreakCtrl.dispose();
    _stitchCtrl.dispose();
    _designCtrl.dispose();
    _timeCtrl.dispose();
    _meterCtrl.dispose();
    _headsCtrl.dispose();
    _rateCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  int _effectiveHeads() =>
      _headsCtrl.text.trim().isEmpty ? _defaultHeadsHint : (int.tryParse(_headsCtrl.text.trim()) ?? 0);

  double _effectiveRate(ProductionState state) =>
      _rateCtrl.text.trim().isEmpty ? _defaultRateHint : (double.tryParse(_rateCtrl.text.trim()) ?? 0.0);

  CalculationResult _preview(ProductionState state) {
    return CalculationEngine.calculate(
      totalStitch: int.tryParse(_stitchCtrl.text.trim()) ?? 0,
      rate: _effectiveRate(state),
      heads: _effectiveHeads(),
      stitchDivider: state.prefs.stitchDivider,
      formulaMode: state.prefs.stitchFormulaMode,
      calculationMethod: _isMeter ? ProductionEntry.methodMeter : ProductionEntry.methodStitch,
      meter: double.tryParse(_meterCtrl.text.trim()) ?? 0.0,
      isBreakdown: _isBreakdown,
    );
  }

  Future<void> _submit(ProductionState state) async {
    if (_isSaving) return;
    _isSaving = true;
    try {
      await _submitInternal(state);
    } finally {
      _isSaving = false;
    }
  }

  Future<void> _submitInternal(ProductionState state) async {
    _operator = _operatorCtrl.text.trim().toUpperCase();
    final stitch = _isBreakdown || _isMeter ? 0 : (int.tryParse(_stitchCtrl.text.trim()) ?? 0);
    final meter = _isBreakdown || !_isMeter ? 0.0 : (double.tryParse(_meterCtrl.text.trim()) ?? 0.0);
    final heads = _effectiveHeads();
    final rate = _effectiveRate(state);
    final tBreak = _tBreakCtrl.text.trim().isEmpty ? 0 : (int.tryParse(_tBreakCtrl.text.trim()) ?? 0);

    String? warn;
    if (_machineNo.trim().isEmpty) {
      warn = 'Please select or create a Machine first.';
    } else if (heads <= 0) {
      warn = AppStrings.errRequiredHeads;
    } else if (rate <= 0) {
      warn = AppStrings.errRequiredRate;
    } else if (!_isBreakdown) {
      if (_operator.trim().isEmpty) {
        warn = AppStrings.errRequiredOperator;
      } else if (_designCtrl.text.trim().isEmpty) {
        warn = AppStrings.errRequiredDesign;
      } else if (_isMeter && meter <= 0) {
        warn = AppStrings.errRequiredMeter;
      } else if (!_isMeter && stitch <= 0) {
        warn = AppStrings.errRequiredStitch;
      }
    }
    if (warn != null) {
      setState(() {
        _inlineError = warn;
        _conflictMatch = null;
      });
      AppSnackBar.showWarning(context, message: warn);
      return;
    }

    final dupSlot = state.findDuplicateSlot(
      excludeId: widget.existing?.id,
      date: _date,
      khata: _khata,
      machineNo: _machineNo,
      shift: _shift,
      isSample: _isSample,
    );
    if (dupSlot != null) {
      final msg = AppStrings.formatDuplicateMatch(AppStrings.errDuplicateSlot, dupSlot);
      setState(() {
        _inlineError = msg;
        _conflictMatch = dupSlot;
      });
      AppSnackBar.showError(context, message: msg);
      return;
    }

    var dupPasswordVerified = false;
    if (!_isBreakdown) {
      String? dupMsg;
      ProductionEntry? dupMatch;
      final dupOp = state.findDuplicateOpDesign(
        excludeId: widget.existing?.id,
        date: _date,
        shift: _shift,
        operatorName: _operator,
        designNo: _designCtrl.text.trim(),
        isSample: _isSample,
      );
      if (dupOp != null) {
        dupMsg = AppStrings.formatDuplicateMatch(AppStrings.errDuplicateOpDesign, dupOp);
        dupMatch = dupOp;
      } else {
        final dupWork = state.findDuplicateWork(
          excludeId: widget.existing?.id,
          threadBreak: tBreak,
          totalStitch: stitch,
          frame: _frameCtrl.text.trim(),
          designNo: _designCtrl.text.trim(),
          meter: meter,
          isMeter: _isMeter,
          isSample: _isSample,
        );
        if (dupWork != null) {
          dupMsg = AppStrings.formatDuplicateMatch(
            AppStrings.errDuplicateWork,
            dupWork.entry,
            matchedFields: dupWork.matchedFields,
          );
          dupMatch = dupWork.entry;
        }
      }
      if (dupMsg != null) {
        setState(() {
          _inlineError = dupMsg;
          _conflictMatch = dupMatch;
        });
        final ok = await showPasswordConfirmDialog(
          context,
          title: 'Duplicate Entry — Password Required',
          message: '$dupMsg\n\nOld entry will NOT be replaced. Enter password to add this as a new entry.',
          confirmLabel: 'Add New Entry',
          confirmColor: AppTheme.dangerRed,
        );
        if (!ok || !mounted) return;
        dupPasswordVerified = true;
      }
    }

    if (_inlineError != null) {
      setState(() {
        _inlineError = null;
        _conflictMatch = null;
      });
    }

    final entry = ProductionEntry(
      id: widget.existing?.id,
      date: _date,
      createdAt: widget.existing?.createdAt ?? DateTime.now(),
      khataName: _khata,
      machineNo: _machineNo,
      shift: _shift,
      operatorName: _isBreakdown && _operator.isEmpty ? 'NONE' : _operator.toUpperCase(),
      frame: _isBreakdown ? '' : _frameCtrl.text.trim().toUpperCase(),
      threadBreakCount: _isBreakdown ? 0 : tBreak,
      totalStitch: stitch,
      designNo: _isBreakdown ? '' : _designCtrl.text.trim().toUpperCase(),
      embTime: _timeCtrl.text.trim().isEmpty ? '00:00' : _timeCtrl.text.trim(),
      calculationMethod: _isMeter ? ProductionEntry.methodMeter : ProductionEntry.methodStitch,
      meter: meter,
      itemType: _itemType == 'None' ? '' : _itemType.toUpperCase(),
      heads: heads,
      rate: rate,
      isBreakdown: _isBreakdown,
      isSample: _isSample,
      notes: _isBreakdown && _notesCtrl.text.trim().isEmpty ? 'MACHINE OFF' : _notesCtrl.text.trim().toUpperCase(),
    );

    if (widget.existing != null && !dupPasswordVerified) {
      final ok = await showPasswordConfirmDialog(
        context,
        title: 'Confirm Entry Update',
        message: 'Enter password to save changes for $_machineNo ($_shift).',
        confirmLabel: 'Update',
      );
      if (!ok || !mounted) return;
    }

    await state.saveEntry(entry);
    if (!mounted) return;
    Navigator.of(context).pop(true);
    AppSnackBar.showSuccess(
      context,
      message: widget.existing == null ? AppStrings.msgSaved : AppStrings.msgUpdated,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final khataList = state.activeKhatas.map((k) => k.name).toList();
    if (!khataList.contains(_khata)) khataList.add(_khata);
    final machineObjs = state.machinesForKhata(_khata);
    final machineNos = machineObjs.map((m) => m.machineNo).toList();
    if (!machineNos.contains(_machineNo)) machineNos.add(_machineNo);
    final opList = state.operatorsForMachine(_khata, _machineNo).map((o) => o.name).toList();
    if (_operator.isNotEmpty && !opList.contains(_operator)) opList.insert(0, _operator);
    final items = {...prefs.designItems, 'None'}.toList();
    if (_itemType.trim().isNotEmpty &&
        !items.any((i) => i.toUpperCase() == _itemType.trim().toUpperCase())) {
      items.add(_itemType.trim());
    }
    items.sort();
    final matchedItem = items.firstWhere(
      (i) => i.toUpperCase() == _itemType.trim().toUpperCase(),
      orElse: () => 'None',
    );
    if (matchedItem != _itemType) _itemType = matchedItem;
    final preview = _preview(state);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): () => _submit(state),
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () => _submit(state),
        const SingleActivator(LogicalKeyboardKey.numpadEnter, meta: true): () => _submit(state),
        const SingleActivator(LogicalKeyboardKey.numpadEnter, control: true): () => _submit(state),
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => _submit(state),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => _submit(state),
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context, false),
      },
      child: AlertDialog(
        title: Row(
          children: [
            Expanded(child: Text(widget.existing == null ? 'Add Production Entry' : 'Edit Production Entry')),
            ShortcutHintItem(keys: '↵', label: 'Next', prefs: prefs),
            const SizedBox(width: 10),
            ShortcutHintItem(keys: ShortcutLabels.combo('↵'), label: 'Save', prefs: prefs),
          ],
        ),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          AppStrings.colDate,
                          style: TextStyle(
                            fontSize: AppTheme.scaled(12, prefs),
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary(context, prefs),
                          ),
                        ),
                        const SizedBox(height: 5),
                        AppDateField(
                          value: _date,
                          prefs: prefs,
                          shiftFilter: _shift,
                          onChanged: (picked) {
                            if (picked != null && mounted) {
                              setState(() {
                                _date = picked;
                                _refreshRememberedDefaults(state);
                              });
                              _scheduleLiveMatch(state);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppDropdown<String>(
                      label: AppStrings.colKhata,
                      value: _khata,
                      prefs: prefs,
                      items: khataList.map((k) => DropdownMenuItem(value: k, child: Text(k))).toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        final ms = state.machinesForKhata(v);
                        setState(() {
                          _khata = v;
                          if (ms.isEmpty) {
                            _machineNo = '';
                            _defaultHeadsHint = state.prefs.defaultHeads;
                            _defaultRateHint = state.prefs.defaultRate;
                            _operator = '';
                            _operatorCtrl.clear();
                          } else {
                            if (!ms.any((m) => m.machineNo == _machineNo)) {
                              _machineNo = ms.first.machineNo;
                            }
                            _refreshRememberedDefaults(state);
                            _operator = state.autoOperatorFor(v, _machineNo);
                            _operatorCtrl.text = _operator;
                          }
                        });
                        _scheduleLiveMatch(state);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppDropdown<String>(
                      label: AppStrings.colMachine,
                      value: _machineNo,
                      prefs: prefs,
                      items: machineNos.map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          _machineNo = v;
                          _refreshRememberedDefaults(state);
                          _operator = state.autoOperatorFor(_khata, v);
                          _operatorCtrl.text = _operator;
                        });
                        _scheduleLiveMatch(state);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppDropdown<String>(
                      label: AppStrings.colShift,
                      value: _shift,
                      prefs: prefs,
                      items: const [
                        DropdownMenuItem(value: AppStrings.shiftDay, child: Text(AppStrings.shiftDay)),
                        DropdownMenuItem(value: AppStrings.shiftNight, child: Text(AppStrings.shiftNight)),
                      ],
                      onChanged: (v) {
                        setState(() {
                          _shift = v ?? _shift;
                          _refreshRememberedDefaults(state);
                        });
                        _scheduleLiveMatch(state);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppStrings.colOperator,
                          style: TextStyle(
                            fontSize: AppTheme.scaled(12, prefs),
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary(context, prefs),
                          ),
                        ),
                        const SizedBox(height: 5),
                        GridAutocompleteCell(
                          controller: _operatorCtrl,
                          focusNode: _operatorFocus,
                          enabled: true,
                          prefs: prefs,
                          options: opList,
                          popupWidth: 260,
                          openOnFocus: true,
                          onNextField: () => FocusScope.of(context).nextFocus(),
                          onPrevField: () => FocusScope.of(context).previousFocus(),
                          onNextRow: () {},
                          onPrevRow: () {},
                          decoration: InputDecoration(
                            hintText: 'Select / Type Operator',
                            filled: true,
                            fillColor: AppTheme.surfaceSubtle(context, prefs),
                            contentPadding: AppTheme.cellPadding(prefs),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(prefs.borderRadius)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppTextField(
                      label: AppStrings.colDesignNo,
                      controller: _designCtrl,
                      prefs: prefs,
                      enabled: !_isBreakdown,
                      uppercase: true,
                      onChanged: (val) {
                        final match = state.latestForDesign(val, khata: _khata, machineNo: _machineNo, shift: _shift);
                        if (match != null && widget.existing == null) {
                          if (match.rate > 0) _rateCtrl.text = CalculationEngine.formatRate(match.rate);
                          if (match.itemType.isNotEmpty) {
                            _itemType = items.firstWhere(
                              (x) => x.toUpperCase() == match.itemType.toUpperCase(),
                              orElse: () => _itemType,
                            );
                          }
                        }
                        setState(() {});
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: AppTextField(label: AppStrings.colFrame, controller: _frameCtrl, prefs: prefs, enabled: !_isBreakdown, uppercase: true)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppTextField(
                      label: AppStrings.colTBreak,
                      controller: _tBreakCtrl,
                      hintText: '0',
                      prefs: prefs,
                      enabled: !_isBreakdown,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      label: AppStrings.colStitch,
                      controller: _stitchCtrl,
                      prefs: prefs,
                      enabled: !_isBreakdown && !_isMeter,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppTextField(
                      label: AppStrings.colMeter,
                      controller: _meterCtrl,
                      prefs: prefs,
                      enabled: !_isBreakdown && _isMeter,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppTextField(
                      label: AppStrings.colHeads,
                      controller: _headsCtrl,
                      hintText: '$_defaultHeadsHint',
                      prefs: prefs,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppTextField(
                      label: AppStrings.colRate,
                      controller: _rateCtrl,
                      hintText: CalculationEngine.formatRate(_defaultRateHint),
                      prefs: prefs,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      label: AppStrings.colTime,
                      controller: _timeCtrl,
                      hintText: '00:00',
                      prefs: prefs,
                      enabled: !_isBreakdown,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [TimeColonFormatter()],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppDropdown<String>(
                      label: AppStrings.colItem,
                      value: _itemType,
                      prefs: prefs,
                      items: items.map((i) => DropdownMenuItem(value: i, child: Text(i))).toList(),
                      onChanged: _isBreakdown ? null : (v) => setState(() => _itemType = v ?? 'None'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: AppTextField(
                      label: AppStrings.colNotes,
                      controller: _notesCtrl,
                      prefs: prefs,
                      uppercase: true,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(state),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(prefs.borderRadius),
                    onTap: _isBreakdown
                        ? null
                        : () {
                            setState(() => _isMeter = !_isMeter);
                            _scheduleLiveMatch(state);
                          },
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Switch(
                        value: _isMeter,
                        onChanged: _isBreakdown
                            ? null
                            : (v) {
                                setState(() => _isMeter = v);
                                _scheduleLiveMatch(state);
                              },
                      ),
                      const Text('Meter Mode'),
                      const SizedBox(width: 6),
                    ]),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(prefs.borderRadius),
                    onTap: () {
                      setState(() => _isBreakdown = !_isBreakdown);
                      _scheduleLiveMatch(state);
                    },
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Checkbox(
                        value: _isBreakdown,
                        onChanged: (v) {
                          setState(() => _isBreakdown = v ?? false);
                          _scheduleLiveMatch(state);
                        },
                      ),
                      const Text('Machine Off (Breakdown)'),
                      const SizedBox(width: 6),
                    ]),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(prefs.borderRadius),
                    onTap: () {
                      setState(() {
                        _isSample = !_isSample;
                        _refreshRememberedDefaults(state);
                      });
                      _scheduleLiveMatch(state);
                    },
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Checkbox(
                        value: _isSample,
                        onChanged: (v) {
                          setState(() {
                            _isSample = v ?? false;
                            _refreshRememberedDefaults(state);
                          });
                          _scheduleLiveMatch(state);
                        },
                      ),
                      const Text('Sample (Exclude from Real Prod.)'),
                      const SizedBox(width: 6),
                    ]),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_inlineError != null) ...[
                MatrixAlertBanner(
                  prefs: prefs,
                  message: _inlineError!,
                  isError: true,
                  actionLabel: (_conflictMatch != null && widget.existing?.id != _conflictMatch!.id) ? 'Open Match' : null,
                  onAction: (_conflictMatch != null && widget.existing?.id != _conflictMatch!.id)
                      ? () {
                          final match = _conflictMatch!;
                          final navigator = Navigator.of(context);
                          navigator.pop(false);
                          showDialog<void>(
                            context: navigator.context,
                            builder: (_) => ProductionEntryDialog(existing: match),
                          );
                        }
                      : null,
                ),
                const SizedBox(height: 10),
              ] else if (_matchAlert != null && widget.existing?.id != _matchAlert!.entry.id) ...[
                MatrixAlertBanner(
                  prefs: prefs,
                  message: AppStrings.formatDuplicateMatch(
                    _matchAlert!.isHardDuplicate ? 'Duplicate Work Alert' : 'Match Alert',
                    _matchAlert!.entry,
                    matchedFields: _matchAlert!.matchedFields,
                  ),
                  isError: _matchAlert!.isHardDuplicate,
                  badgeLabel: _matchAlert!.scopeLabel,
                  actionLabel: 'Open Match',
                  onAction: () {
                    final match = _matchAlert!.entry;
                    final navigator = Navigator.of(context);
                    navigator.pop(false);
                    showDialog<void>(
                      context: navigator.context,
                      builder: (_) => ProductionEntryDialog(existing: match),
                    );
                  },
                  onDismiss: () => setState(() => _matchAlert = null),
                ),
                const SizedBox(height: 10),
              ],
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(prefs.borderRadius),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Text(
                  preview.formulaBreakdown,
                  style: TextStyle(fontWeight: FontWeight.bold, color: accent, fontSize: AppTheme.scaled(13, prefs)),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(AppStrings.btnCancel),
              const SizedBox(width: 6),
              ShortcutBadge('Esc', prefs: prefs),
            ],
          ),
        ),
        ElevatedButton.icon(
          onPressed: () => _submit(state),
          icon: const Icon(Icons.save_rounded, size: 16),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.existing == null ? AppStrings.btnSave : AppStrings.btnUpdate),
              const SizedBox(width: 6),
              ShortcutBadge(ShortcutLabels.combo('↵'), prefs: prefs, inverted: true),
            ],
          ),
          style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
        ),
      ],
    ),
    );
  }
}

