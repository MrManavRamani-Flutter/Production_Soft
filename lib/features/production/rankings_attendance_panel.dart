import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/production_analytics.dart';
import '../../models/app_preferences.dart';

/// Excel-format Rankings & Automatic Operator Attendance panel
/// reflecting the currently filtered Production Sheet data (date-wise, month-wise, or range).
class RankingsAttendancePanel extends StatefulWidget {
  final ProductionAnalyticsReport report;
  final AppPreferences prefs;
  final VoidCallback onClose;

  const RankingsAttendancePanel({
    super.key,
    required this.report,
    required this.prefs,
    required this.onClose,
  });

  @override
  State<RankingsAttendancePanel> createState() => _RankingsAttendancePanelState();
}

class _RankingsAttendancePanelState extends State<RankingsAttendancePanel> {
  int _tab = 0; // 0: Operator Attendance & Rank, 1: Day/Night, 2: Khata, 3: Machine Avg

  @override
  Widget build(BuildContext context) {
    final prefs = widget.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final report = widget.report;

    return Container(
      height: 310,
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, prefs),
        border: Border(bottom: BorderSide(color: accent, width: 1.5)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: accent.withValues(alpha: 0.1),
            child: Row(
              children: [
                Icon(Icons.emoji_events_rounded, size: 17, color: accent),
                const SizedBox(width: 6),
                Text(
                  'Rankings & Operator Attendance (${report.periodLabel})',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(12.5, prefs), color: accent),
                ),
                const SizedBox(width: 14),
                _tabBtn(0, 'Operators & Attendance (${report.operatorRanks.length})', accent, prefs),
                const SizedBox(width: 6),
                _tabBtn(1, 'Day vs Night', accent, prefs),
                const SizedBox(width: 6),
                _tabBtn(2, 'Khata-wise (${report.khataRanks.length})', accent, prefs),
                const SizedBox(width: 6),
                _tabBtn(3, 'Machine Avg (${report.machineRanks.length})', accent, prefs),
                const Spacer(),
                Text(
                  'Overall Avg Stitch: ${NumberFormat.decimalPattern('en_IN').format(report.overallAvgStitch.round())}',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: AppTheme.scaled(11.5, prefs)),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  tooltip: 'Close Rankings',
                  onPressed: widget.onClose,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                border: Border.all(color: border),
              ),
              child: switch (_tab) {
                0 => _buildOperatorTable(context, report.operatorRanks, prefs, border, accent),
                1 => _buildShiftTable(context, report.shiftRanks, prefs, border, accent),
                2 => _buildKhataTable(context, report.khataRanks, prefs, border, accent),
                _ => _buildMachineTable(context, report.machineRanks, prefs, border, accent),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabBtn(int idx, String label, Color accent, AppPreferences prefs) {
    final selected = _tab == idx;
    return InkWell(
      onTap: () => setState(() => _tab = idx),
      borderRadius: BorderRadius.circular(prefs.borderRadius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(prefs.borderRadius),
          border: Border.all(color: selected ? accent : AppTheme.border(context, prefs)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.scaled(11, prefs),
            fontWeight: FontWeight.w600,
            color: selected ? AppTheme.contrastText(accent) : AppTheme.textPrimary(context, prefs),
          ),
        ),
      ),
    );
  }

  Widget _excelHeader(List<(String, int, TextAlign)> cols, AppPreferences prefs, Color border) {
    return Container(
      color: AppTheme.surfaceSubtle(context, prefs),
      child: Row(
        children: cols
            .map((c) => Expanded(
                  flex: c.$2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    decoration: BoxDecoration(border: Border(right: BorderSide(color: border, width: 0.6), bottom: BorderSide(color: border))),
                    child: Text(
                      c.$1,
                      textAlign: c.$3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(11, prefs)),
                    ),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _excelRow(List<(String, int, TextAlign, Color?)> cells, int idx, AppPreferences prefs, Color border) {
    final bg = idx.isEven ? Colors.transparent : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.45);
    return Container(
      color: bg,
      child: Row(
        children: cells
            .map((c) => Expanded(
                  flex: c.$2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    decoration: BoxDecoration(border: Border(right: BorderSide(color: border, width: 0.5), bottom: BorderSide(color: border, width: 0.5))),
                    child: Text(
                      c.$1,
                      textAlign: c.$3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs), color: c.$4, fontWeight: c.$4 != null ? FontWeight.w600 : null),
                    ),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _buildOperatorTable(BuildContext context, List<OperatorAttendanceRank> rows, AppPreferences prefs, Color border, Color accent) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    return Column(
      children: [
        _excelHeader(const [
          ('Rank', 1, TextAlign.center),
          ('Avg Rank', 1, TextAlign.center),
          ('Operator', 3, TextAlign.left),
          ('Present Days', 2, TextAlign.center),
          ('Day Shifts', 2, TextAlign.center),
          ('Night Shifts', 2, TextAlign.center),
          ('Total Shifts', 2, TextAlign.center),
          ('Off', 1, TextAlign.center),
          ('Total Stitch', 3, TextAlign.right),
          ('Avg Stitch/Shift', 3, TextAlign.right),
          ('Total Amount', 3, TextAlign.right),
        ], prefs, border),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No operator data'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    return _excelRow([
                      ('#${r.rank}', 1, TextAlign.center, r.rank <= 3 ? AppTheme.warningAmber : null),
                      ('#${r.avgRank}', 1, TextAlign.center, accent),
                      (r.operatorName, 3, TextAlign.left, null),
                      ('${r.presentDays}', 2, TextAlign.center, AppTheme.infoBlue),
                      ('${r.dayShifts}', 2, TextAlign.center, null),
                      ('${r.nightShifts}', 2, TextAlign.center, null),
                      ('${r.totalShifts}', 2, TextAlign.center, null),
                      ('${r.offCount}', 1, TextAlign.center, r.offCount > 0 ? AppTheme.dangerRed : null),
                      (fmt.format(r.totalStitch), 3, TextAlign.right, null),
                      (fmt.format(r.avgStitch.round()), 3, TextAlign.right, null),
                      ('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 3, TextAlign.right, AppTheme.successGreen),
                    ], i, prefs, border);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildShiftTable(BuildContext context, List<ShiftSummary> rows, AppPreferences prefs, Color border, Color accent) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    return Column(
      children: [
        _excelHeader(const [
          ('Rank', 1, TextAlign.center),
          ('Shift', 2, TextAlign.left),
          ('Entries', 2, TextAlign.center),
          ('Off', 1, TextAlign.center),
          ('Top Operator', 3, TextAlign.left),
          ('Total Stitch', 3, TextAlign.right),
          ('Avg Stitch', 3, TextAlign.right),
          ('Total Amount', 3, TextAlign.right),
        ], prefs, border),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return _excelRow([
                ('#${r.rank}', 1, TextAlign.center, r.rank == 1 ? AppTheme.warningAmber : null),
                (r.shift, 2, TextAlign.left, accent),
                ('${r.entries}', 2, TextAlign.center, null),
                ('${r.offCount}', 1, TextAlign.center, r.offCount > 0 ? AppTheme.dangerRed : null),
                (r.topOperator, 3, TextAlign.left, null),
                (fmt.format(r.totalStitch), 3, TextAlign.right, null),
                (fmt.format(r.avgStitch.round()), 3, TextAlign.right, null),
                ('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 3, TextAlign.right, AppTheme.successGreen),
              ], i, prefs, border);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildKhataTable(BuildContext context, List<KhataRank> rows, AppPreferences prefs, Color border, Color accent) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    return Column(
      children: [
        _excelHeader(const [
          ('Rank', 1, TextAlign.center),
          ('Avg Rank', 1, TextAlign.center),
          ('Khata', 3, TextAlign.left),
          ('Entries', 2, TextAlign.center),
          ('Off', 1, TextAlign.center),
          ('Total Stitch', 3, TextAlign.right),
          ('Avg Stitch', 3, TextAlign.right),
          ('Total Amount', 3, TextAlign.right),
        ], prefs, border),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return _excelRow([
                ('#${r.rank}', 1, TextAlign.center, r.rank == 1 ? AppTheme.warningAmber : null),
                ('#${r.avgRank}', 1, TextAlign.center, accent),
                (r.khataName, 3, TextAlign.left, null),
                ('${r.entries}', 2, TextAlign.center, null),
                ('${r.offCount}', 1, TextAlign.center, r.offCount > 0 ? AppTheme.dangerRed : null),
                (fmt.format(r.totalStitch), 3, TextAlign.right, null),
                (fmt.format(r.avgStitch.round()), 3, TextAlign.right, null),
                ('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 3, TextAlign.right, AppTheme.successGreen),
              ], i, prefs, border);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMachineTable(BuildContext context, List<MachineRank> rows, AppPreferences prefs, Color border, Color accent) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    return Column(
      children: [
        _excelHeader(const [
          ('Rank', 1, TextAlign.center),
          ('Avg Rank', 1, TextAlign.center),
          ('Khata', 2, TextAlign.left),
          ('M.No', 2, TextAlign.center),
          ('Entries', 2, TextAlign.center),
          ('Total Stitch', 3, TextAlign.right),
          ('Avg Stitch', 3, TextAlign.right),
          ('Total Amount', 3, TextAlign.right),
        ], prefs, border),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return _excelRow([
                ('#${r.rank}', 1, TextAlign.center, r.rank <= 3 ? AppTheme.warningAmber : null),
                ('#${r.avgRank}', 1, TextAlign.center, accent),
                (r.khataName, 2, TextAlign.left, null),
                (r.machineNo, 2, TextAlign.center, accent),
                ('${r.entries}', 2, TextAlign.center, null),
                (fmt.format(r.totalStitch), 3, TextAlign.right, null),
                (fmt.format(r.avgStitch.round()), 3, TextAlign.right, null),
                ('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 3, TextAlign.right, AppTheme.successGreen),
              ], i, prefs, border);
            },
          ),
        ),
      ],
    );
  }
}

