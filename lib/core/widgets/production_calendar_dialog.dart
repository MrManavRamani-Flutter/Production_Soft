import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../providers/production_state.dart';
import '../theme/app_theme.dart';
import '../utils/app_formatters.dart';
import '../utils/date_parse_utils.dart';
import 'confirm_dialog.dart';
import 'shortcut_badge.dart';

class _DayCalendarInfo {
  final Set<String> realSlots = {};
  final Map<String, Set<String>> khataSlots = {};
  int dayCount = 0;
  int nightCount = 0;
  int sampleCount = 0;
  int offCount = 0;
  int totalStitch = 0;
  double totalAmount = 0;

  int get done => realSlots.length;
  bool get isEmpty => done == 0 && sampleCount == 0 && offCount == 0;
}

/// Smart Production Calendar Picker showing per-date entry completion and short summaries:
/// - Green: All slots entered
/// - Amber: Partially entered
/// - Red: No real entries yet
/// Shows Day/Night, Sample, OFF, Khata-wise counts, Stitch & Amount for the selected date.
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
  String _cachedSig = '';
  Map<String, _DayCalendarInfo> _cachedByDay = const {};

  @override
  void initState() {
    super.initState();
    _selected = DateParseUtils.dateOnly(widget.initialDate);
    _month = DateTime(_selected.year, _selected.month, 1);
  }

  Map<String, _DayCalendarInfo> _computeByDay(ProductionState state) {
    final sig = '${state.revision}|${widget.shiftFilter}';
    if (_cachedSig == sig) return _cachedByDay;

    final filterLower = widget.shiftFilter.toLowerCase();
    final map = <String, _DayCalendarInfo>{};
    for (final e in state.entries) {
      if (filterLower != 'all' && e.shift.toLowerCase() != filterLower) continue;
      final iso = DateParseUtils.formatIso(e.date);
      final info = map.putIfAbsent(iso, _DayCalendarInfo.new);
      if (e.isSample) {
        info.sampleCount++;
        continue;
      }
      final slotKey = '${e.khataName.toLowerCase()}|${e.machineNo.toUpperCase()}|${e.shift.toLowerCase()}';
      info.realSlots.add(slotKey);
      info.khataSlots.putIfAbsent(e.khataName.trim().toLowerCase(), () => {}).add(slotKey);
      if (e.shift.toLowerCase() == 'night') {
        info.nightCount++;
      } else {
        info.dayCount++;
      }
      if (e.isBreakdown) info.offCount++;
      info.totalStitch += e.totalStitch;
      info.totalAmount += e.finalAmount;
    }
    _cachedSig = sig;
    _cachedByDay = map;
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);

    final activeMachines = state.activeMachines;
    final multiplier = widget.shiftFilter == 'All' ? 2 : 1;
    final expectedByKhata = <String, int>{};
    final khataDisplayOrder = <String>[];
    final sortedKhatas = state.activeKhatas.toList()
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    var expectedPerDay = 0;
    for (final k in sortedKhatas) {
      final key = k.name.trim().toLowerCase();
      final count = activeMachines.where((m) => m.khataName.trim().toLowerCase() == key).length * multiplier;
      if (count > 0) {
        khataDisplayOrder.add(k.name);
        expectedByKhata[key] = count;
        expectedPerDay += count;
      }
    }

    final infoByDay = _computeByDay(state);
    final daysInMonth = DateUtils.getDaysInMonth(_month.year, _month.month);
    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday % 7;

    int completeDays = 0;
    int partialDays = 0;
    int emptyDays = 0;
    final missingDates = <int>[];
    for (var d = 1; d <= daysInMonth; d++) {
      final dt = DateTime(_month.year, _month.month, d);
      final done = infoByDay[DateParseUtils.formatIso(dt)]?.done ?? 0;
      if (done == 0) {
        emptyDays++;
        missingDates.add(d);
      } else if (expectedPerDay > 0 && done >= expectedPerDay) {
        completeDays++;
      } else {
        partialDays++;
      }
    }

    final selectedInfo = infoByDay[DateParseUtils.formatIso(_selected)] ?? _DayCalendarInfo();
    final selectedLeft = (expectedPerDay - selectedInfo.done).clamp(0, expectedPerDay);
    final isDark = AppTheme.presetFor(prefs).isDark;
    final amberText = isDark ? AppTheme.warningAmber : const Color(0xFFB45309);
    final sampleColor = AppTheme.samplePurple;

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

    void jumpToday() {
      final today = DateParseUtils.dateOnly(DateTime.now());
      setState(() {
        _selected = today;
        _month = DateTime(today.year, today.month, 1);
      });
    }

    String buildCellTooltip(DateTime dt, _DayCalendarInfo info) {
      final parts = <String>[
        '${DateParseUtils.formatDmy(dt)} — ${info.done}/$expectedPerDay done',
        if (info.dayCount > 0 || info.nightCount > 0) 'Day: ${info.dayCount}  •  Night: ${info.nightCount}',
        if (info.sampleCount > 0) 'Samples: ${info.sampleCount}',
        if (info.offCount > 0) 'OFF: ${info.offCount}',
        if (info.totalStitch > 0) 'Stitch: ${AppFormatters.formatInt(info.totalStitch)}',
        if (info.totalAmount > 0) 'Amount: ${prefs.currencySymbol}${AppFormatters.formatAmount(info.totalAmount)}',
      ];
      return parts.join('\n');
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
          if (isButtonFocusActive()) return KeyEventResult.ignored;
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
                'Production Calendar (${widget.shiftFilter == 'All' ? 'Day + Night' : widget.shiftFilter})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            TextButton.icon(
              onPressed: jumpToday,
              icon: const Icon(Icons.today_rounded, size: 15),
              label: const Text('Today', style: TextStyle(fontSize: 12)),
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
          width: 720,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Legend & Month Summary
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _badge('Complete: $completeDays days', AppTheme.successGreen),
                    _badge('Partial: $partialDays days', amberText),
                    _badge('Empty: $emptyDays days', AppTheme.dangerRed),
                    _badge('Selected: ${selectedInfo.done}/$expectedPerDay • $selectedLeft left', accent),
                  ],
                ),
                const SizedBox(height: 10),
                // Weekday headers
                Row(
                  children: const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
                      .map((w) => Expanded(
                            child: Center(
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: 3),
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
                    childAspectRatio: 1.28,
                  ),
                  itemCount: firstWeekday + daysInMonth,
                  itemBuilder: (_, idx) {
                    if (idx < firstWeekday) return const SizedBox.shrink();
                    final day = idx - firstWeekday + 1;
                    final dt = DateTime(_month.year, _month.month, day);
                    final info = infoByDay[DateParseUtils.formatIso(dt)] ?? _DayCalendarInfo();
                    final isSelected = DateParseUtils.isSameDay(dt, _selected);
                    final isToday = DateParseUtils.isSameDay(dt, DateTime.now());
                    final Color statusColor;
                    if (info.done == 0) {
                      statusColor = AppTheme.dangerRed;
                    } else if (expectedPerDay > 0 && info.done >= expectedPerDay) {
                      statusColor = AppTheme.successGreen;
                    } else {
                      statusColor = amberText;
                    }

                    final filterLower = widget.shiftFilter.toLowerCase();
                    final shortTag = info.done == 0
                        ? (info.sampleCount > 0 ? 'S:${info.sampleCount}' : 'Empty')
                        : (filterLower == 'day'
                            ? 'D:${info.dayCount}'
                            : (filterLower == 'night'
                                ? 'N:${info.nightCount}'
                                : 'D:${info.dayCount} N:${info.nightCount}'));

                    return Tooltip(
                      message: buildCellTooltip(dt, info),
                      waitDuration: const Duration(milliseconds: 250),
                      child: InkWell(
                        canRequestFocus: false,
                        onTap: () => setState(() => _selected = dt),
                        onDoubleTap: () => Navigator.of(context).pop(dt),
                        borderRadius: BorderRadius.circular(prefs.borderRadius),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: isSelected ? 0.26 : 0.11),
                            borderRadius: BorderRadius.circular(prefs.borderRadius),
                            border: Border.all(
                              color: isSelected
                                  ? accent
                                  : (isToday ? accent.withValues(alpha: 0.7) : statusColor.withValues(alpha: 0.45)),
                              width: isSelected ? 2.2 : (isToday ? 1.5 : 1.0),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '$day',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                  color: isSelected ? accent : null,
                                ),
                              ),
                              Text(
                                '${info.done}/$expectedPerDay',
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: statusColor),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      shortTag,
                                      style: TextStyle(
                                        fontSize: 8.5,
                                        color: AppTheme.textSecondary(context, prefs),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (info.done > 0 && info.sampleCount > 0) ...[
                                      const SizedBox(width: 3),
                                      Text(
                                        'S:${info.sampleCount}',
                                        style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: sampleColor),
                                      ),
                                    ],
                                    if (info.offCount > 0) ...[
                                      const SizedBox(width: 3),
                                      Text(
                                        'O:${info.offCount}',
                                        style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: AppTheme.dangerRed),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                // Selected Date Short Summary Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceSubtle(context, prefs),
                    borderRadius: BorderRadius.circular(prefs.borderRadius),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            DateParseUtils.formatDmy(_selected),
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: accent),
                          ),
                          if (widget.shiftFilter.toLowerCase() != 'night')
                            _badge('Day: ${selectedInfo.dayCount}', AppTheme.infoBlue),
                          if (widget.shiftFilter.toLowerCase() != 'day')
                            _badge('Night: ${selectedInfo.nightCount}', AppTheme.warningAmber),
                          if (selectedInfo.sampleCount > 0)
                            _badge('Samples: ${selectedInfo.sampleCount}', sampleColor),
                          if (selectedInfo.offCount > 0)
                            _badge('OFF: ${selectedInfo.offCount}', AppTheme.dangerRed),
                          if (selectedInfo.totalStitch > 0)
                            _badge('Stitch: ${AppFormatters.formatInt(selectedInfo.totalStitch)}', AppTheme.textPrimary(context, prefs)),
                          if (selectedInfo.totalAmount > 0)
                            _badge('${prefs.currencySymbol}${AppFormatters.formatAmount(selectedInfo.totalAmount)}', AppTheme.successGreen),
                        ],
                      ),
                      if (khataDisplayOrder.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: khataDisplayOrder.map((kName) {
                            final key = kName.trim().toLowerCase();
                            final done = selectedInfo.khataSlots[key]?.length ?? 0;
                            final exp = expectedByKhata[key] ?? 0;
                            final kc = done == 0
                                ? AppTheme.dangerRed
                                : (done >= exp ? AppTheme.successGreen : amberText);
                            return Text(
                              '$kName: $done/$exp',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: kc),
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ),
                ),
                if (missingDates.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Missing dates (${DateFormat('MMM').format(_month)}): ${missingDates.join(', ')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: AppTheme.textSecondary(context, prefs)),
                  ),
                ],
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
      child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
    );
  }
}
