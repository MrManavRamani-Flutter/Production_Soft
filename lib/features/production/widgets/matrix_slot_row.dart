import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/calculation_engine.dart';
import '../../../core/utils/hotkey_catalog.dart';
import '../../../core/widgets/cloud_sync_badge.dart';
import '../../../core/widgets/grid_autocomplete_cell.dart';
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
    final cols = [
      (AppStrings.colIndex, 3, ''),
      (AppStrings.colMachine, 5, ''),
      (AppStrings.colShift, 4, ''),
      (AppStrings.colOperator, 9, ''),
      (AppStrings.colFrame, 5, ''),
      (AppStrings.colTBreak, 5, ''),
      (AppStrings.colStitch, 7, ''),
      (AppStrings.colDesignNo, 6, ''),
      (AppStrings.colTime, 5, ''),
      (AppStrings.colMeterSwitch, 4, HotkeyCatalog.label(prefs, HotkeyCatalog.matrixMeter)),
      (AppStrings.colItem, 6, ''),
      (AppStrings.colMeter, 5, ''),
      (AppStrings.colHeads, 4, ''),
      (AppStrings.colRate, 5, ''),
      (AppStrings.colAmount, 7, ''),
      (AppStrings.colOff, 3, HotkeyCatalog.label(prefs, HotkeyCatalog.matrixOff)),
      (AppStrings.colSample, 3, HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSample)),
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
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: ShortcutBadge(c.$3, prefs: prefs),
                                ),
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
  final bool isHighlighted;
  final DateTime selectedDate;
  final void Function(int rowIdx, int colIdx, int dRow, int dCol) onMoveGrid;
  final Future<bool> Function(MatrixSlot slot) onSaveSlot;
  final void Function(MatrixSlot slot) onSwapSlot;
  final void Function(MatrixSlot slot)? onFieldToggled;

  const MatrixSlotRow({
    super.key,
    required this.state,
    required this.visible,
    required this.slot,
    required this.indexNo,
    required this.swapSource,
    required this.focusedSlot,
    required this.totalsTick,
    this.isHighlighted = false,
    required this.selectedDate,
    required this.onMoveGrid,
    required this.onSaveSlot,
    required this.onSwapSlot,
    this.onFieldToggled,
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

    final rowContent = ValueListenableBuilder<int>(
      valueListenable: slot.tick,
      builder: (_, __, ___) {
        final locked = slot.isLocked;
        return Row(
          children: [
                Expanded(flex: 3, child: Text('$indexNo', textAlign: TextAlign.center, style: TextStyle(fontSize: AppTheme.scaled(11, prefs), color: AppTheme.textSecondary(context, prefs)))),
                Expanded(flex: 5, child: Text(slot.machineNo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(12, prefs)))),
                Expanded(flex: 4, child: Text(slot.shift, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: AppTheme.scaled(12, prefs)))),
                Expanded(
                  flex: 9,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 3),
                    child: GridAutocompleteCell(
                      controller: slot.operatorCtrl,
                      focusNode: slot.focusNodes[0],
                      enabled: !locked,
                      prefs: prefs,
                      hintText: 'OP',
                      popupWidth: 195,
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
                  child: ExcludeFocus(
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
                                onFieldToggled?.call(slot);
                              },
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 3),
                    child: GridAutocompleteCell(
                      controller: slot.itemCtrl,
                      focusNode: slot.focusNodes[6],
                      enabled: !locked,
                      prefs: prefs,
                      hintText: 'NONE',
                      popupWidth: 150,
                      openOnFocus: false,
                      options: prefs.designItems.where((i) => i.trim().toLowerCase() != 'none').toList(),
                      onNextField: () => onMoveGrid(rowIdx, 6, 0, 1),
                      onPrevField: () => onMoveGrid(rowIdx, 6, 0, -1),
                      onNextRow: () => onMoveGrid(rowIdx, 6, 1, 0),
                      onPrevRow: () => onMoveGrid(rowIdx, 6, -1, 0),
                    ),
                  ),
                ),
                _gridField(context, rowIdx, 7, slot.meterCtrl, slot.focusNodes[7], 5, enabled: !locked && !slot.isBreakdown && slot.isMeter, decimalOnly: true, prefs: prefs, hint: 'MTR'),
                _gridField(context, rowIdx, 8, slot.headsCtrl, slot.focusNodes[8], 4, enabled: !locked, digitsOnly: true, prefs: prefs, hint: '${slot.defaultHeads}', hintAlpha: 0.72),
                _gridField(context, rowIdx, 9, slot.rateCtrl, slot.focusNodes[9], 5, enabled: !locked, decimalOnly: true, prefs: prefs, hint: CalculationEngine.formatRate(slot.defaultRate), hintAlpha: 0.72),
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
                  child: ExcludeFocus(
                    child: Transform.scale(
                      scale: 0.85,
                      child: Checkbox(
                        value: slot.isBreakdown,
                        onChanged: locked
                            ? null
                            : (v) {
                                slot.isBreakdown = v ?? false;
                                slot.recalc(state);
                                slot.tick.value++;
                                totalsTick.value++;
                                onFieldToggled?.call(slot);
                              },
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: ExcludeFocus(
                    child: Transform.scale(
                      scale: 0.85,
                      child: Checkbox(
                        value: slot.isSample,
                        onChanged: locked
                            ? null
                            : (v) {
                                slot.isSample = v ?? false;
                                slot.tick.value++;
                                totalsTick.value++;
                                onFieldToggled?.call(slot);
                              },
                      ),
                    ),
                  ),
                ),
                _gridField(context, rowIdx, 10, slot.notesCtrl, slot.focusNodes[10], 8, enabled: !locked, prefs: prefs, hint: 'NOTES', uppercase: true),
                _actionColumn(context, rowIdx, locked, prefs, accent),
              ],
            );
      },
    );

    return ValueListenableBuilder<MatrixSlot?>(
      valueListenable: focusedSlot,
      child: rowContent,
      builder: (_, focused, child) => ValueListenableBuilder<int>(
        valueListenable: slot.tick,
        child: child,
        builder: (_, __, rowChild) {
          final locked = slot.isLocked;
          final isRowFocused = focused == slot;
          return Container(
            key: slot.rowKey,
            height: AppTheme.rowHeight(prefs) + 4,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: isHighlighted
                  ? AppTheme.dangerRed.withValues(alpha: 0.16)
                  : swapSource == slot
                      ? AppTheme.warningAmber.withValues(alpha: 0.14)
                      : isRowFocused
                          ? accent.withValues(alpha: 0.06)
                          : locked
                              ? AppTheme.successGreen.withValues(alpha: 0.04)
                              : null,
              border: Border(
                left: isHighlighted
                    ? const BorderSide(color: AppTheme.dangerRed, width: 3.5)
                    : isRowFocused
                        ? BorderSide(color: accent, width: 3)
                        : locked
                            ? BorderSide(color: AppTheme.successGreen.withValues(alpha: 0.6), width: 2.5)
                            : BorderSide.none,
                bottom: BorderSide(color: AppTheme.border(context, prefs).withValues(alpha: 0.4)),
              ),
            ),
            child: rowChild,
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
                if (slot.saved != null)
                  CloudSyncBadge(
                    synced: isSyncedWithDrive(context, slot.saved!.createdAt),
                    size: 15,
                  ),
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
                    message: 'Save Row (${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSaveRow)})',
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
                            ShortcutBadge(
                              '↵',
                              prefs: prefs,
                              inverted: true,
                              color: slot.saved == null ? AppTheme.successGreenDark : AppTheme.warningAmber,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (!locked && slot.saved != null && slot.isEditingSaved)
                  IconButton(
                    tooltip: 'Cancel Edit (Revert)',
                    icon: const Icon(Icons.close_rounded, size: 15),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 22, minHeight: 24),
                    onPressed: () {
                      final remembered = state.rememberedDefaultsFor(
                        khata: slot.khata,
                        machineNo: slot.machineNo,
                        shift: slot.shift,
                        beforeOrOnDate: selectedDate,
                        isSample: slot.isSample,
                      );
                      slot.loadFromSaved(
                        slot.saved,
                        state.autoOperatorFor(slot.khata, slot.machineNo),
                        remembered.rate,
                        defHeads: remembered.heads,
                      );
                      slot.tick.value++;
                      totalsTick.value++;
                      slot.saveFocusNode.requestFocus();
                    },
                  ),
                if (!locked && slot.saved == null)
                  IconButton(
                    tooltip: '${AppStrings.btnSwap} (${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSwap)})',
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
    double hintAlpha = 0.55,
    bool digitsOnly = false,
    bool decimalOnly = false,
    bool uppercase = false,
    List<TextInputFormatter>? extraFormatters,
  }) {
    final formatters = <TextInputFormatter>[
      if (digitsOnly) FilteringTextInputFormatter.digitsOnly,
      if (decimalOnly) FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
      if (uppercase) const UpperCaseTextFormatter(),
      ...?extraFormatters,
    ];
    final border = AppTheme.border(context, prefs);
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final radius = BorderRadius.circular(prefs.borderRadius);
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
            style: TextStyle(
              fontSize: AppTheme.scaled(11.5, prefs),
              fontWeight: FontWeight.w500,
              color: AppTheme.textPrimary(context, prefs),
            ),
            decoration: InputDecoration(
              isDense: true,
              filled: !enabled,
              fillColor: !enabled
                  ? AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.45)
                  : null,
              hintText: hint,
              hintStyle: TextStyle(
                fontSize: AppTheme.scaled(10.5, prefs),
                color: AppTheme.textSecondary(context, prefs).withValues(alpha: enabled ? hintAlpha : 0.28),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: accent, width: 1.6),
              ),
              disabledBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: border.withValues(alpha: 0.30), width: 0.8),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
            ),
          ),
        ),
      ),
    );
  }
}
