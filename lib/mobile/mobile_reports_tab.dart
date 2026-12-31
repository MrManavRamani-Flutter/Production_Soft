import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../models/app_preferences.dart';
import 'mobile_analytics.dart';
import 'mobile_export_service.dart';

/// Mobile Tab 3: Interactive Report View Switcher (`Period Summary`, `Khata Breakdown`, `Idle & Shortfall`)
/// plus PDF (With/Without Amount) and Excel (`.xlsx`) sharing.
class MobileReportsTab extends StatefulWidget {
  final MobileSnapshot snapshot;
  final AppPreferences prefs;
  final Color accent;
  final Color border;
  final Widget filterHeader;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String detail)? onExportLogged;

  const MobileReportsTab({
    super.key,
    required this.snapshot,
    required this.prefs,
    required this.accent,
    required this.border,
    required this.filterHeader,
    required this.onRefresh,
    this.onExportLogged,
  });

  @override
  State<MobileReportsTab> createState() => _MobileReportsTabState();
}

class _MobileReportsTabState extends State<MobileReportsTab> {
  String _view = 'Period Summary';
  bool _exporting = false;

  Future<void> _export(Future<void> Function() action, String label) async {
    setState(() => _exporting = true);
    try {
      await action();
      await widget.onExportLogged?.call(label);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          widget.filterHeader,
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: const ['Period Summary', 'Khata Breakdown', 'Idle & Shortfall']
                .map((v) => ChoiceChip(
                      label: Text(v, style: const TextStyle(fontSize: 12)),
                      selected: _view == v,
                      onSelected: (_) => setState(() => _view = v),
                    ))
                .toList(),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, widget.prefs),
              border: Border.all(color: widget.border),
              borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
            ),
            child: _buildActiveView(s),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, widget.prefs),
              border: Border.all(color: widget.border),
              borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Export & Share Report', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _exporting
                          ? null
                          : () => _export(
                                () => MobileExportService.sharePdfReport(snapshot: s, prefs: widget.prefs, includeAmount: true),
                                'PDF With Amount',
                              ),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: const Text('PDF (With Amt)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _exporting
                          ? null
                          : () => _export(
                                () => MobileExportService.sharePdfReport(snapshot: s, prefs: widget.prefs, includeAmount: false),
                                'PDF Without Amount',
                              ),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                      label: const Text('PDF (No Amt)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _exporting
                          ? null
                          : () => _export(
                                () => MobileExportService.shareExcelReport(snapshot: s, includeAmount: true),
                                'Excel (.xlsx)',
                              ),
                      icon: const Icon(Icons.table_chart_rounded, size: 16),
                      label: const Text('Excel (.xlsx)'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveView(MobileSnapshot s) {
    if (_view == 'Khata Breakdown') {
      if (s.khataStats.isEmpty) return const Text('No Khata data in this period.');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Khata Breakdown', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const Divider(height: 16),
          for (final k in s.khataStats)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${k.khataName} (${k.entries}/${k.expectedSlots} slots)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  Text('Stitch: ${AppFormatters.formatInt(k.totalStitch)} • Amount: ${widget.prefs.currencySymbol}${AppFormatters.formatAmount(k.totalAmount)} • OFF: ${k.offCount}', style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
        ],
      );
    }

    if (_view == 'Idle & Shortfall') {
      if (s.attentionRows.isEmpty) {
        return const Text('No idle or low-output machines in this period.', style: TextStyle(color: AppTheme.successGreen));
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Idle & Shortfall (${s.attentionRows.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const Divider(height: 16),
          for (final r in s.attentionRows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${r.statusTag}: ${r.machine.khataName} • ${r.machine.machineNo} — Stitch: ${AppFormatters.formatInt(r.totalStitch)}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Period Summary (${s.range.label})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        const Divider(height: 16),
        Text('Entries: ${s.entries.length} / ${s.expectedSlots} expected slots', style: const TextStyle(fontSize: 13)),
        Text('Total Stitch: ${AppFormatters.formatInt(s.totalStitch)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        Text('Total Amount: ${widget.prefs.currencySymbol}${AppFormatters.formatAmount(s.totalAmount)}', style: const TextStyle(fontSize: 13, color: AppTheme.successGreen, fontWeight: FontWeight.bold)),
        Text('Day Shift: ${s.dayCount} entries (${AppFormatters.formatInt(s.dayStitch)} stitch)', style: const TextStyle(fontSize: 12.5)),
        Text('Night Shift: ${s.nightCount} entries (${AppFormatters.formatInt(s.nightStitch)} stitch)', style: const TextStyle(fontSize: 12.5)),
        Text('OFF Breakdowns: ${s.offCount} • Samples: ${s.sampleCount}', style: const TextStyle(fontSize: 12.5)),
        Text('Missing Slots: ${s.missingSlots}', style: const TextStyle(fontSize: 12.5, color: AppTheme.dangerRed, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

