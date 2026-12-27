import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../providers/production_state.dart';
import '../theme/app_theme.dart';
import '../utils/date_parse_utils.dart';
import 'confirm_dialog.dart';
import 'shortcut_badge.dart';

/// Smart Production Calendar Picker showing per-date entry completion:
/// - Green: All slots entered
/// - Amber: Partially entered (shows done / remaining)
/// - Red: No entries yet
class ProductionCalendarDialog extends StatefulWidget {
  final DateTime initialDate;
  final String shiftFilter; // 'All', 'Day', 'Night'

  const ProductionCalendarDialog({
    super.key,
    required this.initialDate,
    this.shiftFilter = 'All',
  });

  @override
  State<ProductionCalendarDialog> createState() => _ProductionCalendarDialogState();
}

class _ProductionCalendarDialogState extends State<ProductionCalendarDialog> {
  late DateTime _month;
  late DateTime _selected;
  String _cachedCountsSig = '';
  Map<String, Set<String>> _cachedCountsByDay = const {};

  @override
  void initState() {
    super.initState();
    _selected = DateParseUtils.dateOnly(widget.initialDate);
    _month = DateTime(_selected.year, _selected.month, 1);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);

    final activeMachines = state.activeMachines;
    final multiplier = widget.shiftFilter == 'All' ? 2 : 1;
    final expectedPerDay = activeMachines.length * multiplier;

    // Count unique machine+shift real entries per ISO date (cached per revision & shift)
    final countsSig = '${state.revision}|${widget.shiftFilter}';
    final Map<String, Set<String>> countsByDay;
    if (_cachedCountsSig == countsSig) {
      countsByDay = _cachedCountsByDay;
    } else {
      final map = <String, Set<String>>{};
      for (final e in state.entries) {
        if (e.isSample) continue;
        if (widget.shiftFilter != 'All' && e.shift.toLowerCase() != widget.shiftFilter.toLowerCase()) {
          continue;
        }
        final key = DateParseUtils.formatIso(e.date);
        final slotKey = '${e.khataName.toLowerCase()}|${e.machineNo.toUpperCase()}|${e.shift.toLowerCase()}';
        map.putIfAbsent(key, () => {}).add(slotKey);
      }
      _cachedCountsSig = countsSig;
      _cachedCountsByDay = map;
      countsByDay = map;
    }

    final daysInMonth = DateUtils.getDaysInMonth(_month.year, _month.month);
    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday % 7; // Sun=0..Sat=6

    int completeDays = 0;
    int partialDays = 0;
    int emptyDays = 0;
    final missingDates = <int>[];
    for (var d = 1; d <= daysInMonth; d++) {
      final dt = DateTime(_month.year, _month.month, d);
      final done = countsByDay[DateParseUtils.formatIso(dt)]?.length ?? 0;
      if (done == 0) {
        emptyDays++;
        missingDates.add(d);
      } else if (expectedPerDay > 0 && done >= expectedPerDay) {
        completeDays++;
      } else {
        partialDays++;
      }
    }

    final selectedDone = countsByDay[DateParseUtils.formatIso(_selected)]?.length ?? 0;
    final selectedLeft = (expectedPerDay - selectedDone).clamp(0, expectedPerDay);

    final isDark = AppTheme.presetFor(prefs).isDark;
    final amberText = isDark ? AppTheme.warningAmber : const Color(0xFFB45309);

    void moveSelected(int deltaDays) {
      setState(() {
        _selected = _selected.add(Duration(days: deltaDays));
        _month = DateTime(_selected.year, _selected.month, 1);
      });
    }

    void moveMonth(int deltaMonths) {
      setState(() {
        final nextMonth = DateTime(_month.year, _month.month + deltaMonths, 1);
        final maxDay = DateUtils.getDaysInMonth(nextMonth.year, nextMonth.month);
        _month = nextMonth;
        _selected = DateTime(nextMonth.year, nextMonth.month, _selected.day.clamp(1, maxDay));
      });
    }

    return Focus(
      autofocus: true,
      onKeyEvent: (_, ev) {
        if (ev is! KeyDownEvent) return KeyEventResult.ignored;
        if (ev.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).pop();
          return KeyEventResult.handled;
        }
        if (ev.logicalKey == LogicalKeyboardKey.arrowLeft) {
          moveSelected(-1);
          return KeyEventResult.handled;
        }
        if (ev.logicalKey == LogicalKeyboardKey.arrowRight) {
          moveSelected(1);
          return KeyEventResult.handled;
        }
        if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
          moveSelected(-7);
          return KeyEventResult.handled;
        }
        if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
          moveSelected(7);
          return KeyEventResult.handled;
        }
        if (ev.logicalKey == LogicalKeyboardKey.pageUp) {
          moveMonth(-1);
          return KeyEventResult.handled;
        }
        if (ev.logicalKey == LogicalKeyboardKey.pageDown) {
          moveMonth(1);
          return KeyEventResult.handled;
        }
        if (ev.logicalKey == LogicalKeyboardKey.enter ||
            ev.logicalKey == LogicalKeyboardKey.numpadEnter) {
          if (isButtonFocusActive()) {
            return KeyEventResult.ignored;
          }
          Navigator.of(context).pop(_selected);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AlertDialog(
      backgroundColor: AppTheme.cardBg(context, prefs),
      titlePadding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
      contentPadding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      title: Row(
        children: [
          Icon(Icons.calendar_month_rounded, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Production Entry Calendar (${widget.shiftFilter == 'All' ? 'Day + Night' : widget.shiftFilter})',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            tooltip: 'Previous Month (PgUp)',
            onPressed: () => moveMonth(-1),
          ),
          Text(DateFormat('MMMM yyyy').format(_month), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            tooltip: 'Next Month (PgDn)',
            onPressed: () => moveMonth(1),
          ),
        ],
      ),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Legend & Month Summary
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                _badge('Complete: $completeDays days', AppTheme.successGreen),
                _badge('Partial: $partialDays days', amberText),
                _badge('Not Entered: $emptyDays days', AppTheme.dangerRed),
                _badge('Selected (${DateParseUtils.formatDmy(_selected)}): $selectedDone/$expectedPerDay done • $selectedLeft left', accent),
              ],
            ),
            const SizedBox(height: 10),
            // Weekday headers
            Row(
              children: const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
                  .map((w) => Expanded(
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 4),
                            child: Text(w, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                          ),
                        ),
                      ))
                  .toList(),
            ),
            // Calendar Grid
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                childAspectRatio: 1.45,
              ),
              itemCount: firstWeekday + daysInMonth,
              itemBuilder: (_, idx) {
                if (idx < firstWeekday) return const SizedBox.shrink();
                final day = idx - firstWeekday + 1;
                final dt = DateTime(_month.year, _month.month, day);
                final done = countsByDay[DateParseUtils.formatIso(dt)]?.length ?? 0;
                final isSelected = DateParseUtils.isSameDay(dt, _selected);
                final Color statusColor;
                if (done == 0) {
                  statusColor = AppTheme.dangerRed;
                } else if (expectedPerDay > 0 && done >= expectedPerDay) {
                  statusColor = AppTheme.successGreen;
                } else {
                  statusColor = amberText;
                }

                return InkWell(
                  canRequestFocus: false,
                  onTap: () => setState(() => _selected = dt),
                  onDoubleTap: () => Navigator.of(context).pop(dt),
                  borderRadius: BorderRadius.circular(prefs.borderRadius),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: isSelected ? 0.28 : 0.12),
                      borderRadius: BorderRadius.circular(prefs.borderRadius),
                      border: Border.all(
                        color: isSelected ? accent : statusColor.withValues(alpha: 0.45),
                        width: isSelected ? 2.2 : 1.0,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('$day', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: isSelected ? accent : null)),
                        const SizedBox(height: 2),
                        Text(
                          '$done/$expectedPerDay',
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: statusColor),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            if (missingDates.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSubtle(context, prefs),
                  borderRadius: BorderRadius.circular(prefs.borderRadius),
                  border: Border.all(color: border),
                ),
                child: Text(
                  'Missing dates (${DateFormat('MMM').format(_month)}): ${missingDates.join(', ')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, prefs)),
                ),
              ),
          ],
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Cancel'),
              const SizedBox(width: 5),
              ShortcutBadge('Esc', prefs: prefs),
            ],
          ),
        ),
        ElevatedButton.icon(
          onPressed: () => Navigator.of(context).pop(_selected),
          icon: const Icon(Icons.check_rounded, size: 16),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Select ${DateParseUtils.formatDmy(_selected)}'),
              const SizedBox(width: 5),
              ShortcutBadge('↵', prefs: prefs, inverted: true),
            ],
          ),
          style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
        ),
      ],
    ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
    );
  }
}

