import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/calculation_engine.dart';
import '../../../core/widgets/shortcut_badge.dart';
import '../../../core/widgets/time_colon_formatter.dart';
import '../../../core/widgets/upper_case_formatter.dart';
import '../../../models/app_preferences.dart';
import '../../../providers/production_state.dart';
import 'matrix_slot.dart';

/// Header row for the Batch Matrix grid with inline shortcut badges on Meter?, Off, and Smp.
class MatrixHeaderRow extends StatelessWidget {
  final AppPreferences prefs;

  const MatrixHeaderRow({super.key, required this.prefs});

  @override
  Widget build(BuildContext context) {
    const cols = [
      (AppStrings.colIndex, 3, ''),
      (AppStrings.colMachine, 5, ''),
      (AppStrings.colShift, 4, ''),
      (AppStrings.colOperator, 9, ''),
      (AppStrings.colFrame, 5, ''),
      (AppStrings.colTBreak, 5, ''),
      (AppStrings.colStitch, 7, ''),
      (AppStrings.colDesignNo, 6, ''),
      (AppStrings.colTime, 5, ''),
      (AppStrings.colMeterSwitch, 4, 'Alt+M'),
      (AppStrings.colItem, 6, ''),
      (AppStrings.colMeter, 5, ''),
      (AppStrings.colHeads, 4, ''),
      (AppStrings.colRate, 5, ''),
      (AppStrings.colAmount, 7, ''),
      (AppStrings.colOff, 3, 'Alt+O'),
      (AppStrings.colSample, 3, 'Alt+P'),
      (AppStrings.colNotes, 8, ''),
      (AppStrings.colAction, 8, ''),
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
                    child: c.$3.isEmpty
                        ? Text(
                            c.$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(11, prefs)),
                          )
                        : Tooltip(
                            message: '${c.$1} (${c.$3})',
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.$1,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(10.5, prefs)),
                                ),
                                ShortcutBadge(c.$3, prefs: prefs),
                              ],
                            ),
                          ),
                  ),
                ))
            .toList(),
      ),
    );
  }
}

/// Single interactive row in the Batch Matrix Data Entry grid.
class MatrixSlotRow extends StatelessWidget {
  final ProductionState state;
  final List<MatrixSlot> visible;
  final MatrixSlot slot;
  final int indexNo;
  final MatrixSlot? swapSource;
  final ValueNotifier<MatrixSlot?> focusedSlot;
  final ValueNotifier<int> totalsTick;
  final void Function(int rowIdx, int colIdx, int dRow, int dCol) onMoveGrid;
  final Future<bool> Function(MatrixSlot slot) onSaveSlot;
  final void Function(MatrixSlot slot) onSwapSlot;

  const MatrixSlotRow({
    super.key,
    required this.state,
    required this.visible,
    required this.slot,
    required this.indexNo,
    required this.swapSource,
    required this.focusedSlot,
    required this.totalsTick,
    required this.onMoveGrid,
    required this.onSaveSlot,
    required this.onSwapSlot,
  });

  KeyEventResult _handleCellKeyEvent(
    KeyEvent ev,
    int rowIdx,
    int colIdx,
    TextEditingController ctrl,
  ) {
    if (ev is! KeyDownEvent) return KeyEventResult.ignored;
    final ctrlOrMeta = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (ev.logicalKey == LogicalKeyboardKey.pageDown ||
        (ctrlOrMeta && ev.logicalKey == LogicalKeyboardKey.arrowDown) ||
        (!ctrlOrMeta && ev.logicalKey == LogicalKeyboardKey.arrowDown)) {
      onMoveGrid(rowIdx, colIdx, 1, 0);
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.pageUp ||
        (ctrlOrMeta && ev.logicalKey == LogicalKeyboardKey.arrowUp) ||
        (!ctrlOrMeta && ev.logicalKey == LogicalKeyboardKey.arrowUp)) {
      onMoveGrid(rowIdx, colIdx, -1, 0);
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.enter ||
        ev.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (!ctrlOrMeta) {
        onMoveGrid(rowIdx, colIdx, 0, shift ? -1 : 1);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (ev.logicalKey == LogicalKeyboardKey.arrowLeft) {
      final sel = ctrl.selection;
      if (ctrl.text.isEmpty || (sel.isCollapsed && sel.baseOffset <= 0)) {
        onMoveGrid(rowIdx, colIdx, 0, -1);
        return KeyEventResult.handled;
      }
    }
    if (ev.logicalKey == LogicalKeyboardKey.arrowRight) {
      final sel = ctrl.selection;
      if (ctrl.text.isEmpty ||
          (sel.isCollapsed && sel.baseOffset >= ctrl.text.length)) {
        onMoveGrid(rowIdx, colIdx, 0, 1);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final rowIdx = visible.indexOf(slot);

    return ValueListenableBuilder<MatrixSlot?>(
      valueListenable: focusedSlot,
      builder: (_, focused, __) => ValueListenableBuilder<int>(
        valueListenable: slot.tick,
        builder: (_, __, ___) {
          final locked = slot.isLocked;
          final isRowFocused = focused == slot;
          return Container(
            height: AppTheme.rowHeight(prefs) + 4,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: swapSource == slot
                  ? AppTheme.warningAmber.withValues(alpha: 0.14)
                  : isRowFocused
                      ? accent.withValues(alpha: 0.06)
                      : null,
              border: Border(
                left: isRowFocused ? BorderSide(color: accent, width: 3) : BorderSide.none,
                bottom: BorderSide(color: AppTheme.border(context, prefs).withValues(alpha: 0.4)),
              ),
            ),
            child: Row(
              children: [
                Expanded(flex: 3, child: Text('$indexNo', textAlign: TextAlign.center, style: TextStyle(fontSize: AppTheme.scaled(11, prefs), color: AppTheme.textSecondary(context, prefs)))),
                Expanded(flex: 5, child: Text(slot.machineNo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(12, prefs)))),
                Expanded(flex: 4, child: Text(slot.shift, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: AppTheme.scaled(12, prefs)))),
                Expanded(
                  flex: 9,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 3),
                    child: _OperatorAutocompleteCell(
                      controller: slot.operatorCtrl,
                      focusNode: slot.focusNodes[0],
                      enabled: !locked,
                      prefs: prefs,
                      options: state.operatorsForMachine(slot.khata, slot.machineNo).map((o) => o.name).toList(),
                      onNextField: () => onMoveGrid(rowIdx, 0, 0, 1),
                      onPrevField: () => onMoveGrid(rowIdx, 0, 0, -1),
                      onNextRow: () => onMoveGrid(rowIdx, 0, 1, 0),
                      onPrevRow: () => onMoveGrid(rowIdx, 0, -1, 0),
                    ),
                  ),
                ),
                _gridField(context, rowIdx, 1, slot.frameCtrl, slot.focusNodes[1], 5, enabled: !locked && !slot.isBreakdown, prefs: prefs, hint: 'FRM', uppercase: true),
                _gridField(context, rowIdx, 2, slot.tBreakCtrl, slot.focusNodes[2], 5, enabled: !locked && !slot.isBreakdown, digitsOnly: true, prefs: prefs, hint: '0'),
                _gridField(context, rowIdx, 3, slot.stitchCtrl, slot.focusNodes[3], 7, enabled: !locked && !slot.isBreakdown && !slot.isMeter, digitsOnly: true, prefs: prefs, hint: 'STITCH'),
                _gridField(context, rowIdx, 4, slot.designCtrl, slot.focusNodes[4], 6, enabled: !locked && !slot.isBreakdown, prefs: prefs, hint: 'D.NO', uppercase: true),
                _gridField(context, rowIdx, 5, slot.timeCtrl, slot.focusNodes[5], 5, enabled: !locked && !slot.isBreakdown, prefs: prefs, hint: '00:00', extraFormatters: const [TimeColonFormatter()]),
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
                              totalsTick.value++;
                            },
                    ),
                  ),
                ),
                _gridField(context, rowIdx, 6, slot.itemCtrl, slot.focusNodes[6], 6, enabled: !locked, prefs: prefs, hint: 'NONE', uppercase: true),
                _gridField(context, rowIdx, 7, slot.meterCtrl, slot.focusNodes[7], 5, enabled: !locked && !slot.isBreakdown && slot.isMeter, prefs: prefs, hint: 'MTR'),
                _gridField(context, rowIdx, 8, slot.headsCtrl, slot.focusNodes[8], 4, enabled: !locked, digitsOnly: true, prefs: prefs, hint: '${slot.defaultHeads}'),
                _gridField(context, rowIdx, 9, slot.rateCtrl, slot.focusNodes[9], 5, enabled: !locked, prefs: prefs, hint: CalculationEngine.formatRate(slot.defaultRate)),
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
                            totalsTick.value++;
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
                            totalsTick.value++;
                          },
                  ),
                ),
                _gridField(context, rowIdx, 10, slot.notesCtrl, slot.focusNodes[10], 8, enabled: !locked, prefs: prefs, hint: 'NOTES', uppercase: true),
                _actionColumn(context, rowIdx, locked, prefs, accent),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _actionColumn(BuildContext context, int rowIdx, bool locked, AppPreferences prefs, Color accent) {
    return Expanded(
      flex: 8,
      child: Focus(
        focusNode: slot.saveFocusNode,
        onKeyEvent: (_, ev) {
          if (ev is! KeyDownEvent) return KeyEventResult.ignored;
          if (ev.logicalKey == LogicalKeyboardKey.arrowDown ||
              ev.logicalKey == LogicalKeyboardKey.pageDown) {
            onMoveGrid(rowIdx, 11, 1, 0);
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowUp ||
              ev.logicalKey == LogicalKeyboardKey.pageUp) {
            onMoveGrid(rowIdx, 11, -1, 0);
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowLeft) {
            onMoveGrid(rowIdx, 11, 0, -1);
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowRight) {
            onMoveGrid(rowIdx, 11, 0, 1);
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.enter ||
              ev.logicalKey == LogicalKeyboardKey.numpadEnter) {
            if (HardwareKeyboard.instance.isShiftPressed) {
              onMoveGrid(rowIdx, 11, 0, -1);
              return KeyEventResult.handled;
            }
            if (locked) {
              slot.isEditingSaved = true;
              slot.tick.value++;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted) slot.focusNodes[slot.firstEnabledCol()].requestFocus();
              });
            } else if (!slot.isSaving) {
              onSaveSlot(slot);
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ExcludeFocus(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (locked)
                  TextButton(
                    onPressed: () {
                      slot.isEditingSaved = true;
                      slot.tick.value++;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (context.mounted) slot.focusNodes[slot.firstEnabledCol()].requestFocus();
                      });
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      side: slot.saveFocusNode.hasFocus ? BorderSide(color: accent, width: 1.5) : null,
                    ),
                    child: Text(AppStrings.btnEdit, style: TextStyle(fontSize: AppTheme.scaled(11, prefs))),
                  )
                else
                  Tooltip(
                    message: 'Save Row (${ShortcutLabels.combo('↵')})',
                    child: ElevatedButton(
                      onPressed: slot.isSaving ? null : () => onSaveSlot(slot),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.successGreenDark,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 30),
                        side: slot.saveFocusNode.hasFocus
                            ? const BorderSide(color: Colors.white, width: 1.8)
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(slot.saved == null ? AppStrings.btnSave : AppStrings.btnUpdate, style: TextStyle(fontSize: AppTheme.scaled(11, prefs))),
                          if (slot.saveFocusNode.hasFocus) ...[
                            const SizedBox(width: 4),
                            ShortcutBadge('↵', prefs: prefs, inverted: true),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (!locked)
                  IconButton(
                    tooltip: AppStrings.btnSwap,
                    icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 22, minHeight: 24),
                    onPressed: () => onSwapSlot(slot),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _gridField(
    BuildContext context,
    int rowIdx,
    int colIdx,
    TextEditingController ctrl,
    FocusNode node,
    int flex, {
    required bool enabled,
    required AppPreferences prefs,
    String? hint,
    bool digitsOnly = false,
    bool uppercase = false,
    List<TextInputFormatter>? extraFormatters,
  }) {
    final formatters = <TextInputFormatter>[
      if (digitsOnly) FilteringTextInputFormatter.digitsOnly,
      if (uppercase) const UpperCaseTextFormatter(),
      ...?extraFormatters,
    ];
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.only(right: 3),
        child: Focus(
          onFocusChange: (hasFocus) {
            if (hasFocus && ctrl.text.isNotEmpty) {
              ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
            }
          },
          onKeyEvent: (_, ev) => _handleCellKeyEvent(ev, rowIdx, colIdx, ctrl),
          child: TextField(
            controller: ctrl,
            focusNode: node,
            enabled: enabled,
            inputFormatters: formatters.isEmpty ? null : formatters,
            style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs)),
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              hintStyle: TextStyle(
                fontSize: AppTheme.scaled(10.5, prefs),
                color: AppTheme.textSecondary(context, prefs).withValues(alpha: 0.55),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stateful Operator autocomplete cell where Up/Down ALWAYS navigates inside the
/// suggestion popup (even without typing), Enter selects & advances, and Ctrl+Up/Down
/// or PgUp/PgDn switches rows cleanly.
class _OperatorAutocompleteCell extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final AppPreferences prefs;
  final List<String> options;
  final VoidCallback onNextField;
  final VoidCallback onPrevField;
  final VoidCallback onNextRow;
  final VoidCallback onPrevRow;

  const _OperatorAutocompleteCell({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.prefs,
    required this.options,
    required this.onNextField,
    required this.onPrevField,
    required this.onNextRow,
    required this.onPrevRow,
  });

  @override
  State<_OperatorAutocompleteCell> createState() => _OperatorAutocompleteCellState();
}

class _OperatorAutocompleteCellState extends State<_OperatorAutocompleteCell> {
  final OverlayPortalController _overlay = OverlayPortalController();
  final LayerLink _link = LayerLink();
  final ScrollController _scroll = ScrollController();

  int _highlighted = 0;
  bool _userNavigated = false;
  bool _dismissed = false;

  List<String> get _matches {
    final q = widget.controller.text.trim().toLowerCase();
    if (q.isEmpty) return widget.options;
    return widget.options.where((o) => o.toLowerCase().contains(q)).toList();
  }

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void didUpdateWidget(covariant _OperatorAutocompleteCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChange);
      widget.controller.addListener(_onTextChange);
    }
    if (!widget.enabled && _overlay.isShowing) {
      _overlay.hide();
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChange);
    widget.controller.removeListener(_onTextChange);
    _scroll.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!mounted) return;
    if (widget.focusNode.hasFocus && widget.enabled) {
      _dismissed = false;
      _userNavigated = false;
      _highlighted = 0;
      if (widget.controller.text.isNotEmpty) {
        widget.controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.controller.text.length,
        );
      }
      if (_matches.isNotEmpty) _overlay.show();
    } else {
      if (_overlay.isShowing) _overlay.hide();
    }
  }

  void _onTextChange() {
    if (!mounted || !widget.focusNode.hasFocus || !widget.enabled) return;
    _dismissed = false;
    final list = _matches;
    if (list.isEmpty) {
      if (_overlay.isShowing) _overlay.hide();
    } else {
      setState(() {
        _highlighted = _highlighted.clamp(0, list.length - 1);
      });
      if (!_overlay.isShowing) _overlay.show();
    }
  }

  void _selectOption(String val) {
    widget.controller.text = val;
    widget.controller.selection = TextSelection.collapsed(offset: val.length);
    _dismissed = true;
    _userNavigated = false;
    if (_overlay.isShowing) _overlay.hide();
    widget.onNextField();
  }

  void _scrollToHighlighted() {
    if (!_scroll.hasClients) return;
    const itemHeight = 30.0;
    final targetOffset = _highlighted * itemHeight;
    if (targetOffset < _scroll.offset) {
      _scroll.jumpTo(targetOffset);
    } else if (targetOffset + itemHeight > _scroll.offset + 180.0) {
      _scroll.jumpTo(targetOffset + itemHeight - 180.0);
    }
  }

  KeyEventResult _onKeyEvent(FocusNode _, KeyEvent ev) {
    if (ev is! KeyDownEvent) return KeyEventResult.ignored;
    final ctrlOrMeta = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (ev.logicalKey == LogicalKeyboardKey.pageDown ||
        (ctrlOrMeta && ev.logicalKey == LogicalKeyboardKey.arrowDown)) {
      if (_overlay.isShowing) _overlay.hide();
      widget.onNextRow();
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.pageUp ||
        (ctrlOrMeta && ev.logicalKey == LogicalKeyboardKey.arrowUp)) {
      if (_overlay.isShowing) _overlay.hide();
      widget.onPrevRow();
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.escape) {
      if (_overlay.isShowing) {
        _dismissed = true;
        _overlay.hide();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final list = _matches;
    if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (list.isNotEmpty) {
        if (!_overlay.isShowing) {
          _dismissed = false;
          _overlay.show();
          setState(() {
            _highlighted = 0;
            _userNavigated = true;
          });
        } else {
          setState(() {
            _highlighted = _userNavigated ? (_highlighted + 1) % list.length : 0;
            _userNavigated = true;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToHighlighted());
        }
        return KeyEventResult.handled;
      }
      widget.onNextRow();
      return KeyEventResult.handled;
    }

    if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (list.isNotEmpty && (_overlay.isShowing || !_dismissed)) {
        if (!_overlay.isShowing) _overlay.show();
        setState(() {
          _highlighted = _userNavigated ? (_highlighted - 1 + list.length) % list.length : list.length - 1;
          _userNavigated = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToHighlighted());
        return KeyEventResult.handled;
      }
      widget.onPrevRow();
      return KeyEventResult.handled;
    }

    if (ev.logicalKey == LogicalKeyboardKey.enter ||
        ev.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (ctrlOrMeta) return KeyEventResult.ignored;
      if (shift) {
        if (_overlay.isShowing) _overlay.hide();
        widget.onPrevField();
        return KeyEventResult.handled;
      }
      if (_overlay.isShowing && list.isNotEmpty) {
        final typed = widget.controller.text.trim();
        final isExact = list.any((o) => o.toUpperCase() == typed.toUpperCase());
        if (_userNavigated || (typed.isNotEmpty && !isExact)) {
          _selectOption(list[_highlighted.clamp(0, list.length - 1)]);
          return KeyEventResult.handled;
        }
      }
      if (_overlay.isShowing) _overlay.hide();
      widget.onNextField();
      return KeyEventResult.handled;
    }

    if (ev.logicalKey == LogicalKeyboardKey.arrowLeft) {
      final sel = widget.controller.selection;
      if (widget.controller.text.isEmpty || (sel.isCollapsed && sel.baseOffset <= 0)) {
        if (_overlay.isShowing) _overlay.hide();
        widget.onPrevField();
        return KeyEventResult.handled;
      }
    }
    if (ev.logicalKey == LogicalKeyboardKey.arrowRight) {
      final sel = widget.controller.selection;
      if (widget.controller.text.isEmpty ||
          (sel.isCollapsed && sel.baseOffset >= widget.controller.text.length)) {
        if (_overlay.isShowing) _overlay.hide();
        widget.onNextField();
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(widget.prefs.accentColorHex);
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _overlay,
        overlayChildBuilder: (ctx) {
          final list = _matches;
          if (list.isEmpty) return const SizedBox.shrink();
          final safeHi = _highlighted.clamp(0, list.length - 1);
          return Positioned(
            width: 195,
            child: CompositedTransformFollower(
              link: _link,
              showWhenUnlinked: false,
              offset: const Offset(0, 32),
              child: Material(
                elevation: 8,
                borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
                color: AppTheme.cardBg(ctx, widget.prefs),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
                    border: Border.all(color: accent.withValues(alpha: 0.4)),
                  ),
                  constraints: const BoxConstraints(maxHeight: 190),
                  child: ListView.builder(
                    controller: _scroll,
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    itemExtent: 30,
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final opt = list[i];
                      final isHi = i == safeHi;
                      return InkWell(
                        onTap: () => _selectOption(opt),
                        child: Container(
                          alignment: Alignment.centerLeft,
                          color: isHi ? accent.withValues(alpha: 0.22) : null,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            opt,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppTheme.scaled(11.5, widget.prefs),
                              fontWeight: isHi ? FontWeight.bold : FontWeight.normal,
                              color: isHi ? accent : null,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
        child: Focus(
          onKeyEvent: _onKeyEvent,
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            enabled: widget.enabled,
            inputFormatters: const [UpperCaseTextFormatter()],
            style: TextStyle(fontSize: AppTheme.scaled(11.5, widget.prefs)),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'OP',
              hintStyle: TextStyle(
                fontSize: AppTheme.scaled(10.5, widget.prefs),
                color: AppTheme.textSecondary(context, widget.prefs).withValues(alpha: 0.55),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
            ),
          ),
        ),
      ),
    );
  }
}
