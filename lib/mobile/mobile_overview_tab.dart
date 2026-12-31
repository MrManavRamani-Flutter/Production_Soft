import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../models/app_preferences.dart';
import 'mobile_analytics.dart';

/// Mobile Tab 1: High-density Read-Only Overview with zero ellipsis, zero horizontal scroll,
/// and full pull-to-refresh support.
class MobileOverviewTab extends StatelessWidget {
  final MobileSnapshot snapshot;
  final AppPreferences prefs;
  final Color accent;
  final Color border;
  final Widget filterHeader;
  final Future<void> Function() onRefresh;
  final Widget? topBanner;

  const MobileOverviewTab({
    super.key,
    required this.snapshot,
    required this.prefs,
    required this.accent,
    required this.border,
    required this.filterHeader,
    required this.onRefresh,
    this.topBanner,
  });

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final pct = (s.capacityRatio * 100).round();
    final deltaPositive = s.stitchDelta >= 0;
    final totalShiftStitch = (s.dayStitch + s.nightStitch).clamp(1, 1 << 30);
    final dayShare = s.dayStitch / totalShiftStitch;
    final trendEntries = s.dailyStitch.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final recentTrend = trendEntries.length > 7 ? trendEntries.sublist(trendEntries.length - 7) : trendEntries;
    final maxDaily = recentTrend.isEmpty
        ? 1
        : recentTrend.map((e) => e.value).reduce((a, b) => a > b ? a : b).clamp(1, 1 << 30);

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          if (topBanner != null) ...[topBanner!, const SizedBox(height: 10)],
          filterHeader,
          const SizedBox(height: 12),
          // Hero Production Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              borderRadius: BorderRadius.circular(prefs.borderRadius),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${s.range.label} Production (${DateParseUtils.formatDmy(s.range.start)}'
                  '${s.range.dayCount > 1 ? ' to ${DateParseUtils.formatDmy(s.range.end)}' : ''})',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textSecondary(context, prefs)),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Text(
                      '${prefs.currencySymbol}${AppFormatters.formatAmount(s.totalAmount)}',
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppTheme.successGreen),
                    ),
                    Text(
                      '${AppFormatters.formatInt(s.totalStitch)} Stitch',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: accent),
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
                  'Capacity: ${s.entries.length}/${s.expectedSlots} slots ($pct%) • Missing: ${s.missingSlots} • OFF: ${s.offCount} • Samples: ${s.sampleCount}',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: (deltaPositive ? AppTheme.successGreen : AppTheme.dangerRed).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'vs Previous: ${deltaPositive ? '+' : ''}${AppFormatters.formatInt(s.stitchDelta)} stitch '
                    '(${s.amountDelta >= 0 ? '+' : ''}${prefs.currencySymbol}${AppFormatters.formatAmount(s.amountDelta)})',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: deltaPositive ? AppTheme.successGreen : AppTheme.dangerRed,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Day vs Night Proportional Bar
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              borderRadius: BorderRadius.circular(prefs.borderRadius),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Day vs Night Split', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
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
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text('Day (${s.dayCount}): ${AppFormatters.formatInt(s.dayStitch)}', style: const TextStyle(fontSize: 11.5, color: AppTheme.infoBlue, fontWeight: FontWeight.w600)),
                    Text('Night (${s.nightCount}): ${AppFormatters.formatInt(s.nightStitch)}', style: const TextStyle(fontSize: 11.5, color: AppTheme.warningAmber, fontWeight: FontWeight.w600)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Daily Production Trend
          if (recentTrend.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, prefs),
                borderRadius: BorderRadius.circular(prefs.borderRadius),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Daily Production Trend', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 8),
                  for (final e in recentTrend)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${DateParseUtils.formatDmy(e.key)}: ${AppFormatters.formatInt(e.value)} stitch',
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
          // Khata Progress Bars
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              borderRadius: BorderRadius.circular(prefs.borderRadius),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Khata Progress', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 8),
                if (s.khataStats.isEmpty)
                  const Text('No Khata records in this period.', style: TextStyle(fontSize: 12))
                else
                  for (final k in s.khataStats)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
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
                            ],
                          ),
                          const SizedBox(height: 3),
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
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Attention List: Missing / Idle / Low
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              borderRadius: BorderRadius.circular(prefs.borderRadius),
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
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: (r.isLow ? AppTheme.warningAmber : AppTheme.dangerRed).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              r.statusTag,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: r.isLow ? AppTheme.warningAmber : AppTheme.dangerRed,
                              ),
                            ),
                          ),
                          Text('${r.machine.khataName} • ${r.machine.machineNo}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                          Text('${AppFormatters.formatInt(r.totalStitch)} stitch', style: const TextStyle(fontSize: 11.5)),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

