import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../models/app_preferences.dart';
import '../models/auth_user.dart';
import '../models/machine_unit.dart';
import '../models/production_entry.dart';
import 'mobile_analytics.dart';
import 'mobile_compare_screen.dart';
import 'mobile_excel_sheet_screen.dart';
import 'mobile_export_service.dart';
import 'mobile_machine_detail_screen.dart';
import 'mobile_operators_screen.dart';
import 'mobile_pdf_preview_screen.dart';
import 'mobile_sample_off_screen.dart';

/// Mobile Tab 1: Executive Read-Only Overview with KPI grid, interactive charts,
/// Khata share bar, Top Designs, quick Excel/PDF/Operators/WhatsApp actions,
/// zero ellipsis, zero horizontal scroll, and pull-to-refresh.
class MobileOverviewTab extends StatefulWidget {
  final MobileSnapshot snapshot;
  final AppPreferences prefs;
  final Color accent;
  final Color border;
  final Widget filterHeader;
  final Future<void> Function() onRefresh;
  final Widget? topBanner;
  final Set<String> pinnedMachines;
  final List<ProductionEntry>? allEntries;
  final List<MachineUnit>? activeMachines;
  final AuthUser? user;
  final List<String>? khatas;

  const MobileOverviewTab({
    super.key,
    required this.snapshot,
    required this.prefs,
    required this.accent,
    required this.border,
    required this.filterHeader,
    required this.onRefresh,
    this.topBanner,
    this.pinnedMachines = const {},
    this.allEntries,
    this.activeMachines,
    this.user,
    this.khatas,
  });

  @override
  State<MobileOverviewTab> createState() => _MobileOverviewTabState();
}

class _MobileOverviewTabState extends State<MobileOverviewTab> {
  DateTime? _selectedTrendDay;

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final prefs = widget.prefs;
    final accent = widget.accent;
    final border = widget.border;
    final cardBg = AppTheme.cardBg(context, prefs);
    final textSec = AppTheme.textSecondary(context, prefs);
    final pct = (s.capacityRatio * 100).round();
    final deltaPositive = s.stitchDelta >= 0;
    final totalShiftStitch = (s.dayStitch + s.nightStitch).clamp(1, 1 << 30);
    final dayShare = s.dayStitch / totalShiftStitch;
    final dayPct = s.totalStitch <= 0 ? 0 : (dayShare * 100).round();
    final nightPct = s.totalStitch <= 0 ? 0 : (100 - dayPct);

    final totalMachines = s.machineRows.length;
    final idleMachines = s.machineRows.where((r) => r.isIdle).length;
    final runningMachines = (totalMachines - idleMachines).clamp(0, totalMachines);
    final activeShifts = s.entries.where((e) => !e.isBreakdown).length;
    final avgStitch = activeShifts == 0 ? 0 : (s.totalStitch / activeShifts).round();
    final targetTotal = s.expectedSlots * prefs.dailyStitchTarget;
    final targetPct = targetTotal <= 0 ? 0 : ((s.totalStitch / targetTotal) * 100).round();

    final trendEntries = s.dailyStitch.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final recentTrend = trendEntries.length > 7 ? trendEntries.sublist(trendEntries.length - 7) : trendEntries;
    final maxDaily = recentTrend.isEmpty
        ? 1
        : recentTrend.map((e) => e.value).reduce((a, b) => a > b ? a : b).clamp(1, 1 << 30);

    final selectedDay = _selectedTrendDay != null && recentTrend.any((e) => e.key == _selectedTrendDay)
        ? _selectedTrendDay
        : (recentTrend.isNotEmpty ? recentTrend.last.key : null);

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          if (widget.topBanner != null) ...[widget.topBanner!, const SizedBox(height: 10)],
          widget.filterHeader,
          const SizedBox(height: 12),
          // Hero Executive Production Card
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.4)),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [accent.withValues(alpha: 0.14), cardBg],
              ),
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
                      '${s.range.label} Production (${DateParseUtils.formatDmy(s.range.start)}'
                      '${s.range.dayCount > 1 ? ' to ${DateParseUtils.formatDmy(s.range.end)}' : ''})',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textSec),
                    ),
                    _badge(
                      '$pct% Capacity',
                      pct >= 85 ? AppTheme.successGreen : (pct >= 50 ? AppTheme.warningAmber : AppTheme.dangerRed),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Text(
                      '${prefs.currencySymbol}${AppFormatters.formatAmount(s.totalAmount)}',
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppTheme.successGreen),
                    ),
                    Text(
                      '${AppFormatters.formatInt(s.totalStitch)} Stitch',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: accent),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: s.capacityRatio,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(6),
                  backgroundColor: border.withValues(alpha: 0.4),
                  color: pct >= 85 ? AppTheme.successGreen : (pct >= 50 ? AppTheme.warningAmber : AppTheme.dangerRed),
                ),
                const SizedBox(height: 6),
                Text(
                  '${s.entries.length} of ${s.expectedSlots} shifts filled • Missing: ${s.missingSlots} • OFF: ${s.offCount} • Samples: ${s.sampleCount}',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
                if (targetTotal > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Target: ${AppFormatters.formatInt(targetTotal)} stitch ($targetPct% achieved)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: targetPct >= 85 ? AppTheme.successGreen : AppTheme.warningAmber,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: (deltaPositive ? AppTheme.successGreen : AppTheme.dangerRed).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'vs Previous Period: ${deltaPositive ? '+' : ''}${AppFormatters.formatInt(s.stitchDelta)} stitch '
                    '(${s.amountDelta >= 0 ? '+' : ''}${prefs.currencySymbol}${AppFormatters.formatAmount(s.amountDelta)})',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: deltaPositive ? AppTheme.successGreen : AppTheme.dangerRed,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => MobileExcelSheetScreen(snapshot: s, prefs: prefs)),
                      ),
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      icon: const Icon(Icons.table_chart_rounded, size: 16),
                      label: const Text('Excel Sheet'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => MobilePdfPreviewScreen(snapshot: s, prefs: prefs)),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: const Text('Preview PDF'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => MobileOperatorsScreen(snapshot: s, prefs: prefs)),
                      ),
                      icon: const Icon(Icons.groups_rounded, size: 16),
                      label: Text('Operators (${s.operatorStats.length})'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => MobileExportService.shareWhatsAppSummary(s, prefs),
                      icon: const Icon(Icons.chat_rounded, size: 16),
                      label: const Text('WhatsApp Summary'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MobileSampleOffScreen(
                            allEntries: widget.allEntries ?? s.entries,
                            range: s.range,
                            khataFilter: 'All',
                            prefs: prefs,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.fact_check_outlined, size: 16),
                      label: const Text('Sample & OFF'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MobileCompareScreen(
                            allEntries: widget.allEntries ?? s.entries,
                            activeMachines: widget.activeMachines ?? s.machineRows.map((r) => r.machine).toList(),
                            prefs: prefs,
                            user: widget.user,
                            khatas: widget.khatas ?? ['All', ...s.khataStats.map((k) => k.khataName)],
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.compare_arrows_rounded, size: 16),
                      label: const Text('Compare'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Starred / Pinned Watchlist
          if (widget.pinnedMachines.isNotEmpty) ...[
            () {
              final pinnedRows = s.machineRows
                  .where((r) => widget.pinnedMachines.contains(r.machine.compositeKey))
                  .toList();
              if (pinnedRows.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.warningAmber.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.star_rounded, size: 17, color: AppTheme.warningAmber),
                          SizedBox(width: 6),
                          Text('Pinned Watchlist', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final r in pinnedRows)
                        InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => MobileMachineDetailScreen(row: r, snapshot: s, prefs: prefs),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _badge(r.statusTag, r.statusTag == 'OK' ? AppTheme.successGreen : (r.isLow ? AppTheme.warningAmber : AppTheme.dangerRed)),
                                Text('${r.machine.khataName} • ${r.machine.machineNo}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                Text('${AppFormatters.formatInt(r.totalStitch)} stitch', style: const TextStyle(fontSize: 12)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }(),
          ],
          const SizedBox(height: 12),
          // 2x2 Informative KPI Grid
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 8.0;
              final tileW = (constraints.maxWidth - gap) / 2;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  _kpiCard(
                    width: tileW,
                    cardBg: cardBg,
                    border: border,
                    icon: Icons.precision_manufacturing_rounded,
                    color: AppTheme.infoBlue,
                    title: 'Active Machines',
                    value: '$runningMachines / $totalMachines',
                    subtitle: '$idleMachines machines idle',
                  ),
                  _kpiCard(
                    width: tileW,
                    cardBg: cardBg,
                    border: border,
                    icon: Icons.speed_rounded,
                    color: accent,
                    title: 'Avg Stitch / Shift',
                    value: AppFormatters.formatInt(avgStitch),
                    subtitle: '$activeShifts working shifts',
                  ),
                  _kpiCard(
                    width: tileW,
                    cardBg: cardBg,
                    border: border,
                    icon: Icons.wb_sunny_outlined,
                    color: AppTheme.warningAmber,
                    title: 'Shift Mix (D / N)',
                    value: '$dayPct% / $nightPct%',
                    subtitle: '${s.dayCount} Day • ${s.nightCount} Night',
                  ),
                  _kpiCard(
                    width: tileW,
                    cardBg: cardBg,
                    border: border,
                    icon: Icons.warning_amber_rounded,
                    color: s.attentionRows.isEmpty ? AppTheme.successGreen : AppTheme.dangerRed,
                    title: 'Attention / OFF',
                    value: '${s.attentionRows.length}',
                    subtitle: '${s.offCount} OFF • ${s.missingSlots} missing',
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          // Month-over-Month & Year-over-Year Comparison Card
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Month & Year Comparison', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Text(
                      'Prev Month Total: ${AppFormatters.formatInt(s.prevMonthStitch)} stitch (${prefs.currencySymbol}${AppFormatters.formatAmount(s.prevMonthAmount)})',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Last Year (Same Period): ${AppFormatters.formatInt(s.prevYearStitch)} stitch (${prefs.currencySymbol}${AppFormatters.formatAmount(s.prevYearAmount)})',
                      style: TextStyle(fontSize: 12, color: textSec, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Day vs Night Visual Comparison Card
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Day vs Night Output Split', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Row(
                    children: [
                      Expanded(
                        flex: (dayShare * 100).round().clamp(1, 99),
                        child: Container(height: 14, color: AppTheme.infoBlue),
                      ),
                      Expanded(
                        flex: ((1 - dayShare) * 100).round().clamp(1, 99),
                        child: Container(height: 14, color: AppTheme.warningAmber),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Text(
                      'Day (${s.dayCount} shifts • $dayPct%): ${AppFormatters.formatInt(s.dayStitch)} stitch',
                      style: const TextStyle(fontSize: 11.5, color: AppTheme.infoBlue, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Night (${s.nightCount} shifts • $nightPct%): ${AppFormatters.formatInt(s.nightStitch)} stitch',
                      style: const TextStyle(fontSize: 11.5, color: AppTheme.warningAmber, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Interactive Daily Production Trend Chart
          if (recentTrend.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Daily Production Chart (Tap bar for details)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 10),
                  if (recentTrend.length > 1) ...[
                    SizedBox(
                      height: 115,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final e in recentTrend)
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() => _selectedTrendDay = e.key),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 3),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Text(
                                        '${(e.value / 1000).round()}k',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: e.key == selectedDay ? FontWeight.bold : FontWeight.w600,
                                          color: e.key == selectedDay ? accent : textSec,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Expanded(
                                        child: Align(
                                          alignment: Alignment.bottomCenter,
                                          child: FractionallySizedBox(
                                            heightFactor: (e.value / maxDaily).clamp(0.08, 1.0),
                                            child: Container(
                                              width: double.infinity,
                                              decoration: BoxDecoration(
                                                color: e.key == selectedDay ? AppTheme.successGreen : accent,
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${e.key.day}/${e.key.month}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: e.key == selectedDay ? FontWeight.bold : FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (selectedDay != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${DateParseUtils.formatDmy(selectedDay)}: '
                          '${AppFormatters.formatInt(s.dailyStitch[selectedDay] ?? 0)} stitch • '
                          '${prefs.currencySymbol}${AppFormatters.formatAmount(s.dailyAmount[selectedDay] ?? 0)} • '
                          '${s.dailyActiveMachines[selectedDay] ?? 0} active machines',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                    const Divider(height: 18),
                  ],
                  for (final e in recentTrend)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${DateParseUtils.formatDmy(e.key)}: ${AppFormatters.formatInt(e.value)} stitch (${prefs.currencySymbol}${AppFormatters.formatAmount(s.dailyAmount[e.key] ?? 0)})',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          LinearProgressIndicator(
                            value: (e.value / maxDaily).clamp(0.0, 1.0),
                            minHeight: 7,
                            borderRadius: BorderRadius.circular(4),
                            color: accent,
                            backgroundColor: border.withValues(alpha: 0.35),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          // Khata-wise Progress + Proportional Share Bar
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Khata Progress (Tap for Excel)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 8),
                if (s.khataStats.isEmpty)
                  const Text('No Khata records in this period.', style: TextStyle(fontSize: 12))
                else ...[
                  if (s.totalStitch > 0 && s.khataStats.length > 1) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Row(
                        children: [
                          for (int i = 0; i < s.khataStats.length; i++)
                            Expanded(
                              flex: ((s.khataStats[i].totalStitch / s.totalStitch) * 100).round().clamp(1, 100),
                              child: Container(
                                height: 10,
                                color: [accent, AppTheme.successGreen, AppTheme.warningAmber, AppTheme.infoBlue, AppTheme.samplePurple][i % 5],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (final k in s.khataStats)
                    InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MobileExcelSheetScreen(snapshot: s, prefs: prefs, initialKhata: k.khataName),
                        ),
                      ),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 2,
                              children: [
                                Text('${k.khataName}: ${k.entries}/${k.expectedSlots} slots', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                                Text('${prefs.currencySymbol}${AppFormatters.formatAmount(k.totalAmount)}', style: const TextStyle(fontSize: 12, color: AppTheme.successGreen, fontWeight: FontWeight.w600)),
                                Text('${AppFormatters.formatInt(k.totalStitch)} stitch', style: TextStyle(fontSize: 11.5, color: accent)),
                                if (k.offCount > 0) Text('OFF: ${k.offCount}', style: const TextStyle(fontSize: 11.5, color: AppTheme.dangerRed, fontWeight: FontWeight.w600)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: k.capacityRatio,
                              minHeight: 7,
                              borderRadius: BorderRadius.circular(4),
                              color: k.capacityRatio >= 0.85 ? AppTheme.successGreen : (k.capacityRatio >= 0.5 ? AppTheme.warningAmber : AppTheme.dangerRed),
                              backgroundColor: border.withValues(alpha: 0.35),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          // Top Designs & Thread-Break Alert
          if (s.designStats.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Top Designs (${s.designStats.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 8),
                  for (final d in s.designStats.take(5))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(d.designNo, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: accent)),
                          Text('${AppFormatters.formatInt(d.totalStitch)} stitch', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          Text('${prefs.currencySymbol}${AppFormatters.formatAmount(d.totalAmount)}', style: const TextStyle(fontSize: 12, color: AppTheme.successGreen, fontWeight: FontWeight.w600)),
                          Text('${d.shifts} shifts • T.Brk: ${d.totalTBreak}', style: TextStyle(fontSize: 11, color: d.totalTBreak > 20 ? AppTheme.warningAmber : textSec)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          // Top 5 Best & Bottom 5 Weak Machines
          if (s.machineRows.length >= 2) ...[
            const SizedBox(height: 12),
            () {
              final running = s.machineRows.where((r) => r.totalStitch > 0).toList()
                ..sort((a, b) => b.totalStitch.compareTo(a.totalStitch));
              final top5 = running.take(5).toList();
              final bottom5 = running.length > 1 ? running.reversed.take(5).toList() : const <MobileMachineRow>[];
              if (top5.isEmpty) return const SizedBox.shrink();
              return Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Top 5 & Bottom 5 Machines', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                    const SizedBox(height: 8),
                    const Text('Top 5 Output', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.successGreen)),
                    const SizedBox(height: 4),
                    for (final r in top5)
                      InkWell(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => MobileMachineDetailScreen(row: r, snapshot: s, prefs: prefs)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2.5),
                          child: Text(
                            '${r.machine.khataName} • ${r.machine.machineNo}: ${AppFormatters.formatInt(r.totalStitch)} stitch (${prefs.currencySymbol}${AppFormatters.formatAmount(r.totalAmount)})',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    if (bottom5.isNotEmpty) ...[
                      const Divider(height: 14),
                      const Text('Bottom 5 Output', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.warningAmber)),
                      const SizedBox(height: 4),
                      for (final r in bottom5)
                        InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => MobileMachineDetailScreen(row: r, snapshot: s, prefs: prefs)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2.5),
                            child: Text(
                              '${r.machine.khataName} • ${r.machine.machineNo}: ${AppFormatters.formatInt(r.totalStitch)} stitch (${r.statusTag})',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              );
            }(),
          ],
          const SizedBox(height: 12),
          // Attention Needed List (Tap to open Full-Screen Machine Detail)
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Attention Needed (${s.attentionRows.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 6),
                if (s.attentionRows.isEmpty)
                  const Text('All machines running cleanly in this period.', style: TextStyle(fontSize: 12, color: AppTheme.successGreen))
                else
                  for (final r in s.attentionRows)
                    InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MobileMachineDetailScreen(row: r, snapshot: s, prefs: prefs),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _badge(r.statusTag, r.isLow ? AppTheme.warningAmber : AppTheme.dangerRed),
                            Text('${r.machine.khataName} • ${r.machine.machineNo}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                            Text('${AppFormatters.formatInt(r.totalStitch)} stitch', style: const TextStyle(fontSize: 11.5)),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: color)),
      );

  Widget _kpiCard({
    required double width,
    required Color cardBg,
    required Color border,
    required IconData icon,
    required Color color,
    required String title,
    required String value,
    required String subtitle,
  }) =>
      Container(
        width: width,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: color),
                const SizedBox(width: 5),
                Expanded(child: Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
              ],
            ),
            const SizedBox(height: 5),
            Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(height: 2),
            Text(subtitle, style: const TextStyle(fontSize: 10.5)),
          ],
        ),
      );
}
