import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../models/app_preferences.dart';
import 'mobile_analytics.dart';
import 'mobile_excel_sheet_screen.dart';

/// Full-screen read-only Machine Performance & Shift Breakdown page (replaces bottom sheet).
class MobileMachineDetailScreen extends StatelessWidget {
  final MobileMachineRow row;
  final MobileSnapshot snapshot;
  final AppPreferences prefs;

  const MobileMachineDetailScreen({
    super.key,
    required this.row,
    required this.snapshot,
    required this.prefs,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final textSec = AppTheme.textSecondary(context, prefs);
    final statusColor = row.statusTag == 'OK'
        ? AppTheme.successGreen
        : (row.isLow ? AppTheme.warningAmber : AppTheme.dangerRed);

    var dayStitch = 0;
    var nightStitch = 0;
    for (final e in row.entries) {
      if (e.shift.toLowerCase() == 'night') {
        nightStitch += e.totalStitch;
      } else {
        dayStitch += e.totalStitch;
      }
    }
    final activeShifts = row.entries.where((e) => !e.isBreakdown).length;
    final avgStitch = activeShifts == 0 ? 0 : (row.totalStitch / activeShifts).round();
    final totalShiftStitch = (dayStitch + nightStitch).clamp(1, 1 << 30);
    final dayRatio = dayStitch / totalShiftStitch;

    return Scaffold(
      appBar: AppBar(
        title: Text('${row.machine.khataName} • ${row.machine.machineNo}'),
        actions: [
          if (row.entries.isNotEmpty)
            IconButton(
              tooltip: 'Open Excel View',
              icon: const Icon(Icons.table_chart_rounded),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => MobileExcelSheetScreen(
                    snapshot: snapshot,
                    prefs: prefs,
                    initialKhata: row.machine.khataName,
                    initialMachine: row.machine.machineNo,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Hero Machine Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: statusColor.withValues(alpha: 0.45)),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [statusColor.withValues(alpha: 0.12), AppTheme.cardBg(context, prefs)],
              ),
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
                      'Machine ${row.machine.machineNo}',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: accent),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        row.statusTag,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: statusColor),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Khata: ${row.machine.khataName} • Heads: ${row.machine.headCapacity}'
                  '${row.machine.defaultOperator.isNotEmpty ? ' • Default Op: ${row.machine.defaultOperator}' : ''}',
                  style: TextStyle(fontSize: 12.5, color: textSec),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    _kpiBox('Total Stitch', AppFormatters.formatInt(row.totalStitch), accent, border),
                    _kpiBox('Total Amount', '${prefs.currencySymbol}${AppFormatters.formatAmount(row.totalAmount)}', AppTheme.successGreen, border),
                    _kpiBox('Avg / Active Shift', AppFormatters.formatInt(avgStitch), AppTheme.infoBlue, border),
                    _kpiBox('OFF / Breakdown', '${row.offCount}', row.offCount > 0 ? AppTheme.dangerRed : textSec, border),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Day vs Night Machine Run Chart
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Shift-wise Machine Run (Day vs Night)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Row(
                    children: [
                      Expanded(
                        flex: (dayRatio * 100).round().clamp(1, 99),
                        child: Container(height: 12, color: AppTheme.infoBlue),
                      ),
                      Expanded(
                        flex: ((1 - dayRatio) * 100).round().clamp(1, 99),
                        child: Container(height: 12, color: AppTheme.warningAmber),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    Text(
                      'Day (${row.dayCount} shifts): ${AppFormatters.formatInt(dayStitch)} stitch',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.infoBlue),
                    ),
                    Text(
                      'Night (${row.nightCount} shifts): ${AppFormatters.formatInt(nightStitch)} stitch',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.warningAmber),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text('Shift Entries (${row.entries.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const Spacer(),
              if (row.entries.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => MobileExcelSheetScreen(
                        snapshot: snapshot,
                        prefs: prefs,
                        initialKhata: row.machine.khataName,
                        initialMachine: row.machine.machineNo,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.table_chart_rounded, size: 16),
                  label: const Text('Excel Table'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (row.entries.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, prefs),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: border),
              ),
              child: const Text('No production entries recorded for this machine in the selected date range.'),
            )
          else
            for (final e in row.entries)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.cardBg(context, prefs),
                  border: Border.all(color: e.isBreakdown ? AppTheme.dangerRed.withValues(alpha: 0.45) : border),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${DateParseUtils.formatDmy(e.date)} • ${e.shift} Shift',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                        ),
                        if (e.operatorName.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(e.operatorName, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: accent)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text('Stitch: ${AppFormatters.formatInt(e.totalStitch)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        Text('Amt: ${prefs.currencySymbol}${AppFormatters.formatAmount(e.finalAmount)}', style: const TextStyle(fontSize: 12.5, color: AppTheme.successGreen, fontWeight: FontWeight.bold)),
                        Text('Time: ${e.embTime}', style: TextStyle(fontSize: 12, color: textSec)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Design: ${e.designNo.isEmpty ? '-' : e.designNo} • Frame: ${e.frame.isEmpty ? '-' : e.frame} • T.Break: ${e.threadBreakCount}',
                      style: TextStyle(fontSize: 12, color: textSec),
                    ),
                    if (e.notes.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text('Notes: ${e.notes}', style: const TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _kpiBox(String label, String value, Color color, Color border) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontSize: 11)),
            const SizedBox(height: 2),
            Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      );
}

