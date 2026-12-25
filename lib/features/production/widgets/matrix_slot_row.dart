import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_theme.dart';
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
    if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
      onMoveGrid(rowIdx, colIdx, 1, 0);
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
      onMoveGrid(rowIdx, colIdx, -1, 0);
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.enter ||
        ev.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (!HardwareKeyboard.instance.isControlPressed &&
          !HardwareKeyboard.instance.isMetaPressed) {
        onMoveGrid(rowIdx, colIdx, 0, 1);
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
                _operatorGridField(context, rowIdx, enabled: !locked, prefs: prefs),
                _gridField(rowIdx, 1, slot.frameCtrl, slot.focusNodes[1], 5, enabled: !locked && !slot.isBreakdown, prefs: prefs, uppercase: true),
                _gridField(rowIdx, 2, slot.tBreakCtrl, slot.focusNodes[2], 5, enabled: !locked && !slot.isBreakdown, digitsOnly: true, prefs: prefs),
                _gridField(rowIdx, 3, slot.stitchCtrl, slot.focusNodes[3], 7, enabled: !locked && !slot.isBreakdown && !slot.isMeter, digitsOnly: true, prefs: prefs),
                _gridField(rowIdx, 4, slot.designCtrl, slot.focusNodes[4], 6, enabled: !locked && !slot.isBreakdown, prefs: prefs, uppercase: true),
                _gridField(rowIdx, 5, slot.timeCtrl, slot.focusNodes[5], 5, enabled: !locked && !slot.isBreakdown, prefs: prefs, extraFormatters: const [TimeColonFormatter()]),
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
                _gridField(rowIdx, 6, slot.itemCtrl, slot.focusNodes[6], 6, enabled: !locked, prefs: prefs, uppercase: true),
                _gridField(rowIdx, 7, slot.meterCtrl, slot.focusNodes[7], 5, enabled: !locked && !slot.isBreakdown && slot.isMeter, prefs: prefs),
                _gridField(rowIdx, 8, slot.headsCtrl, slot.focusNodes[8], 4, enabled: !locked, digitsOnly: true, prefs: prefs),
                _gridField(rowIdx, 9, slot.rateCtrl, slot.focusNodes[9], 5, enabled: !locked, prefs: prefs),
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
                _gridField(rowIdx, 10, slot.notesCtrl, slot.focusNodes[10], 8, enabled: !locked, prefs: prefs, uppercase: true),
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
          if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
            onMoveGrid(rowIdx, 11, 1, 0);
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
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

  Widget _operatorGridField(BuildContext context, int rowIdx, {required bool enabled, required AppPreferences prefs}) {
    final options = state.operatorsForMachine(slot.khata, slot.machineNo).map((o) => o.name).toList();
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    var dropdownOpen = false;
    var dismissed = false;

    return Expanded(
      flex: 9,
      child: Padding(
        padding: const EdgeInsets.only(right: 3),
        child: RawAutocomplete<String>(
          textEditingController: slot.operatorCtrl,
          focusNode: slot.focusNodes[0],
          optionsBuilder: (TextEditingValue textVal) {
            if (!enabled || dismissed) {
              dropdownOpen = false;
              return const Iterable<String>.empty();
            }
            final q = textVal.text.trim().toLowerCase();
            final matches = q.isEmpty
                ? options
                : options.where((o) => o.toLowerCase().contains(q)).toList();
            dropdownOpen = matches.isNotEmpty;
            return matches;
          },
          onSelected: (selection) {
            dropdownOpen = false;
            slot.operatorCtrl.text = selection;
            onMoveGrid(rowIdx, 0, 0, 1);
          },
          fieldViewBuilder: (ctx, ctrl, node, onFieldSubmitted) {
            return Focus(
              onFocusChange: (hasFocus) {
                if (!hasFocus) {
                  dropdownOpen = false;
                  dismissed = false;
                }
              },
              onKeyEvent: (_, ev) {
                if (ev is! KeyDownEvent) return KeyEventResult.ignored;
                if (ev.logicalKey == LogicalKeyboardKey.escape && dropdownOpen) {
                  dismissed = true;
                  dropdownOpen = false;
                  // Force optionsBuilder re-evaluation to close overlay
                  ctrl.value = ctrl.value;
                  return KeyEventResult.handled;
                }
                if (dropdownOpen &&
                    (ev.logicalKey == LogicalKeyboardKey.arrowDown ||
                        ev.logicalKey == LogicalKeyboardKey.arrowUp)) {
                  // Let RawAutocomplete navigate inside suggestion list
                  return KeyEventResult.ignored;
                }
                if (dropdownOpen &&
                    (ev.logicalKey == LogicalKeyboardKey.enter ||
                        ev.logicalKey == LogicalKeyboardKey.numpadEnter) &&
                    !HardwareKeyboard.instance.isControlPressed &&
                    !HardwareKeyboard.instance.isMetaPressed) {
                  onFieldSubmitted();
                  return KeyEventResult.handled;
                }
                return _handleCellKeyEvent(ev, rowIdx, 0, ctrl);
              },
              child: TextField(
                controller: ctrl,
                focusNode: node,
                enabled: enabled,
                inputFormatters: const [UpperCaseTextFormatter()],
                onChanged: (_) => dismissed = false,
                style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs)),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                ),
              ),
            );
          },
          optionsViewBuilder: (ctx, onSelected, opts) {
            final highlighted = AutocompleteHighlightedOption.of(ctx);
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(prefs.borderRadius),
                color: AppTheme.cardBg(ctx, prefs),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 190, maxWidth: 190),
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    itemCount: opts.length,
                    itemBuilder: (_, i) {
                      final opt = opts.elementAt(i);
                      final isHi = i == highlighted;
                      return InkWell(
                        onTap: () => onSelected(opt),
                        child: Container(
                          color: isHi ? accent.withValues(alpha: 0.22) : null,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          child: Text(
                            opt,
                            style: TextStyle(
                              fontSize: AppTheme.scaled(11.5, prefs),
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
            );
          },
        ),
      ),
    );
  }

  Widget _gridField(
    int rowIdx,
    int colIdx,
    TextEditingController ctrl,
    FocusNode node,
    int flex, {
    required bool enabled,
    required AppPreferences prefs,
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
          onKeyEvent: (_, ev) => _handleCellKeyEvent(ev, rowIdx, colIdx, ctrl),
          child: TextField(
            controller: ctrl,
            focusNode: node,
            enabled: enabled,
            inputFormatters: formatters.isEmpty ? null : formatters,
            style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs)),
            decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 5, vertical: 6)),
          ),
        ),
      ),
    );
  }
}

