import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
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
import 'widgets/mobile_excel_table.dart';

/// Mobile Tab 3: Interactive Report View Switcher (`Period Summary`, `Khata Breakdown`, `Idle & Shortfall`)
/// plus live PDF Preview (With/Without Amount), Excel Sheet viewer, and Share actions.
class MobileReportsTab extends StatefulWidget {
  final MobileSnapshot snapshot;
  final AppPreferences prefs;
  final Color accent;
  final Color border;
  final Widget filterHeader;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String detail)? onExportLogged;
  final List<ProductionEntry>? allEntries;
  final List<MachineUnit>? activeMachines;
  final AuthUser? user;
  final List<String>? khatas;

  const MobileReportsTab({
    super.key,
    required this.snapshot,
    required this.prefs,
    required this.accent,
    required this.border,
    required this.filterHeader,
    required this.onRefresh,
    this.onExportLogged,
    this.allEntries,
    this.activeMachines,
    this.user,
    this.khatas,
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

  void _openPdfPreview(bool includeAmount) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MobilePdfPreviewScreen(
          snapshot: widget.snapshot,
          prefs: widget.prefs,
          initialIncludeAmount: includeAmount,
          onExportLogged: widget.onExportLogged,
        ),
      ),
    );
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
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, widget.prefs),
              border: Border.all(color: widget.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: _buildActiveView(context, s),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, widget.prefs),
              border: Border.all(color: widget.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('PDF Preview & Excel Sheet', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _openPdfPreview(true),
                      style: FilledButton.styleFrom(backgroundColor: widget.accent),
                      icon: const Icon(Icons.visibility_rounded, size: 16),
                      label: const Text('Preview PDF (With Amt)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openPdfPreview(false),
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: const Text('Preview PDF (No Amt)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MobileExcelSheetScreen(
                            snapshot: s,
                            prefs: widget.prefs,
                            onExportLogged: widget.onExportLogged,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.table_view_rounded, size: 16),
                      label: const Text('Open Excel Table'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MobileOperatorsScreen(snapshot: s, prefs: widget.prefs),
                        ),
                      ),
                      icon: const Icon(Icons.groups_rounded, size: 16),
                      label: const Text('Operators Report'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MobileSampleOffScreen(
                            allEntries: widget.allEntries ?? s.entries,
                            range: s.range,
                            khataFilter: 'All',
                            prefs: widget.prefs,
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
                            prefs: widget.prefs,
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
                const Divider(height: 20),
                const Text('Quick Share Files', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _exporting
                          ? null
                          : () => _export(
                                () => MobileExportService.shareWhatsAppSummary(s, widget.prefs),
                                'WhatsApp Summary',
                              ),
                      icon: const Icon(Icons.chat_rounded, size: 16),
                      label: const Text('WhatsApp Summary'),
                    ),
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

  Widget _buildActiveView(BuildContext context, MobileSnapshot s) {
    final cardBg = AppTheme.cardBg(context, widget.prefs);
    if (_view == 'Khata Breakdown') {
      if (s.khataStats.isEmpty) return const Text('No Khata data in this period.');
      return MobileZoomableExcelTable(
        title: 'Khata Breakdown Excel (${s.khataStats.length})',
        accent: widget.accent,
        border: widget.border,
        cardBg: cardBg,
        headers: const ['Khata', 'Slots', 'OFF', 'Stitch', 'Amount'],
        rightAligns: const [false, false, true, true, true],
        onRowTap: (i) => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MobileExcelSheetScreen(snapshot: s, prefs: widget.prefs, initialKhata: s.khataStats[i].khataName),
          ),
        ),
        rows: [
          for (final k in s.khataStats)
            [
              MobileZoomableExcelTable.cell(k.khataName, color: widget.accent, weight: FontWeight.bold),
              MobileZoomableExcelTable.cell('${k.entries}/${k.expectedSlots}'),
              MobileZoomableExcelTable.cell('${k.offCount}', color: k.offCount > 0 ? AppTheme.dangerRed : null),
              MobileZoomableExcelTable.cell(AppFormatters.formatInt(k.totalStitch), weight: FontWeight.w600),
              MobileZoomableExcelTable.cell('${widget.prefs.currencySymbol}${AppFormatters.formatAmount(k.totalAmount)}', color: AppTheme.successGreen, weight: FontWeight.bold),
            ],
        ],
        footerRow: [
          'Total',
          '${s.entries.length}/${s.expectedSlots}',
          '${s.offCount}',
          AppFormatters.formatInt(s.totalStitch),
          '${widget.prefs.currencySymbol}${AppFormatters.formatAmount(s.totalAmount)}',
        ],
      );
    }

    if (_view == 'Idle & Shortfall') {
      if (s.attentionRows.isEmpty) {
        return const Text('No idle or low-output machines in this period.', style: TextStyle(color: AppTheme.successGreen));
      }
      return MobileZoomableExcelTable(
        title: 'Idle & Shortfall Excel (${s.attentionRows.length})',
        accent: widget.accent,
        border: widget.border,
        cardBg: cardBg,
        headers: const ['Status', 'Machine', 'D/N', 'Stitch'],
        rightAligns: const [false, false, false, true],
        onRowTap: (i) => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MobileMachineDetailScreen(row: s.attentionRows[i], snapshot: s, prefs: widget.prefs),
          ),
        ),
        rows: [
          for (final r in s.attentionRows)
            [
              MobileZoomableExcelTable.cell(r.statusTag, color: r.isLow ? AppTheme.warningAmber : AppTheme.dangerRed, weight: FontWeight.bold),
              MobileZoomableExcelTable.cell('${r.machine.khataName} ${r.machine.machineNo}', color: widget.accent, weight: FontWeight.w600),
              MobileZoomableExcelTable.cell('${r.dayCount}/${r.nightCount}'),
              MobileZoomableExcelTable.cell(AppFormatters.formatInt(r.totalStitch)),
            ],
        ],
      );
    }

    return MobileZoomableExcelTable(
      title: 'Period Summary (${s.range.label})',
      accent: widget.accent,
      border: widget.border,
      cardBg: cardBg,
      headers: const ['Metric', 'Value'],
      rightAligns: const [false, true],
      rows: [
        [MobileZoomableExcelTable.cell('Entries / Expected Slots'), MobileZoomableExcelTable.cell('${s.entries.length} / ${s.expectedSlots}', weight: FontWeight.bold)],
        [MobileZoomableExcelTable.cell('Total Stitch'), MobileZoomableExcelTable.cell(AppFormatters.formatInt(s.totalStitch), color: widget.accent, weight: FontWeight.bold)],
        [MobileZoomableExcelTable.cell('Total Amount'), MobileZoomableExcelTable.cell('${widget.prefs.currencySymbol}${AppFormatters.formatAmount(s.totalAmount)}', color: AppTheme.successGreen, weight: FontWeight.bold)],
        [MobileZoomableExcelTable.cell('Day Shift (${s.dayCount})'), MobileZoomableExcelTable.cell('${AppFormatters.formatInt(s.dayStitch)} stitch', color: AppTheme.infoBlue)],
        [MobileZoomableExcelTable.cell('Night Shift (${s.nightCount})'), MobileZoomableExcelTable.cell('${AppFormatters.formatInt(s.nightStitch)} stitch', color: AppTheme.warningAmber)],
        [MobileZoomableExcelTable.cell('OFF / Samples'), MobileZoomableExcelTable.cell('${s.offCount} OFF • ${s.sampleCount} Samples')],
        [MobileZoomableExcelTable.cell('Missing Slots'), MobileZoomableExcelTable.cell('${s.missingSlots}', color: AppTheme.dangerRed, weight: FontWeight.bold)],
      ],
    );
  }
}
