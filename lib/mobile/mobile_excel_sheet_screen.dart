import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../models/app_preferences.dart';
import '../models/production_entry.dart';
import 'mobile_analytics.dart';
import 'mobile_export_service.dart';
import 'mobile_machine_detail_screen.dart';

/// Full-screen Excel-format read-only production sheet for Mobile Viewer.
class MobileExcelSheetScreen extends StatefulWidget {
  final MobileSnapshot snapshot;
  final AppPreferences prefs;
  final String? initialKhata;
  final String? initialMachine;
  final Future<void> Function(String detail)? onExportLogged;

  const MobileExcelSheetScreen({
    super.key,
    required this.snapshot,
    required this.prefs,
    this.initialKhata,
    this.initialMachine,
    this.onExportLogged,
  });

  @override
  State<MobileExcelSheetScreen> createState() => _MobileExcelSheetScreenState();
}

class _MobileExcelSheetScreenState extends State<MobileExcelSheetScreen> {
  final _searchCtrl = TextEditingController();
  final _txCtrl = TransformationController();
  double _scale = 1.0;
  String _shiftFilter = 'All';
  String _sort = 'Default';
  bool _sharing = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _txCtrl.dispose();
    super.dispose();
  }

  void _setScale(double next) {
    final clamped = next.clamp(0.65, 3.0);
    _txCtrl.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
    setState(() => _scale = clamped);
  }

  List<ProductionEntry> _filtered() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final khataLock = widget.initialKhata?.trim().toLowerCase();
    final machineLock = widget.initialMachine?.trim().toUpperCase();
    final list = widget.snapshot.entries.where((e) {
      if (khataLock != null && e.khataName.trim().toLowerCase() != khataLock) return false;
      if (machineLock != null && e.machineNo.trim().toUpperCase() != machineLock) return false;
      if (_shiftFilter == 'Day' && e.shift.toLowerCase() != 'day') return false;
      if (_shiftFilter == 'Night' && e.shift.toLowerCase() != 'night') return false;
      if (_shiftFilter == 'OFF' && !e.isBreakdown) return false;
      if (_shiftFilter == 'Low' && (e.isBreakdown || e.totalStitch >= widget.prefs.lowStitchThreshold)) {
        return false;
      }
      if (q.isNotEmpty) {
        final hit = e.machineNo.toLowerCase().contains(q) ||
            e.khataName.toLowerCase().contains(q) ||
            e.operatorName.toLowerCase().contains(q) ||
            e.designNo.toLowerCase().contains(q) ||
            e.frame.toLowerCase().contains(q);
        if (!hit) return false;
      }
      return true;
    }).toList();
    if (_sort == 'Stitch ↓') {
      list.sort((a, b) => b.totalStitch.compareTo(a.totalStitch));
    } else if (_sort == 'Amt ↓') {
      list.sort((a, b) => b.finalAmount.compareTo(a.finalAmount));
    } else if (_sort == 'T.Brk ↓') {
      list.sort((a, b) => b.threadBreakCount.compareTo(a.threadBreakCount));
    } else if (_sort == 'M.No ↑') {
      list.sort((a, b) => a.machineNo.compareTo(b.machineNo));
    }
    return list;
  }

  Future<void> _shareExcel() async {
    setState(() => _sharing = true);
    try {
      await MobileExportService.shareExcelReport(snapshot: widget.snapshot, includeAmount: true);
      await widget.onExportLogged?.call('Excel (.xlsx)');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Excel export failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(widget.prefs.accentColorHex);
    final border = AppTheme.border(context, widget.prefs);
    final rows = _filtered();
    final totalStitch = rows.fold<int>(0, (sum, e) => sum + e.totalStitch);
    final totalAmount = rows.fold<double>(0, (sum, e) => sum + e.finalAmount);
    final totalTBreak = rows.fold<int>(0, (sum, e) => sum + e.threadBreakCount);
    final offCount = rows.where((e) => e.isBreakdown).length;
    final title = widget.initialMachine != null
        ? '${widget.initialKhata ?? ""} • ${widget.initialMachine} Excel'
        : (widget.initialKhata != null ? '${widget.initialKhata} Excel Sheet' : 'Production Excel Sheet');

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: _sharing ? null : _shareExcel,
              style: FilledButton.styleFrom(backgroundColor: accent),
              icon: const Icon(Icons.table_chart_rounded, size: 16),
              label: const Text('Share .xlsx'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, widget.prefs),
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Filter by M.No, Operator, Design, Frame...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(widget.prefs.borderRadius)),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: const ['All', 'Day', 'Night', 'OFF', 'Low']
                      .map((f) => ChoiceChip(
                            label: Text(f, style: const TextStyle(fontSize: 11.5)),
                            selected: _shiftFilter == f,
                            onSelected: (_) => setState(() => _shiftFilter = f),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Sort:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                    for (final s in const ['Default', 'Stitch ↓', 'Amt ↓', 'T.Brk ↓', 'M.No ↑'])
                      ChoiceChip(
                        label: Text(s, style: const TextStyle(fontSize: 11)),
                        selected: _sort == s,
                        onSelected: (_) => setState(() => _sort = s),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    _summaryChip('Rows: ${rows.length}', accent),
                    _summaryChip('Stitch: ${AppFormatters.formatInt(totalStitch)}', AppTheme.infoBlue),
                    _summaryChip(
                      'Amt: ${widget.prefs.currencySymbol}${AppFormatters.formatAmount(totalAmount)}',
                      AppTheme.successGreen,
                    ),
                    if (offCount > 0) _summaryChip('OFF: $offCount', AppTheme.dangerRed),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: Icon(Icons.zoom_out_rounded, size: 18, color: accent),
                          onPressed: () => _setScale(_scale - 0.2),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text('${(_scale * 100).round()}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: Icon(Icons.zoom_in_rounded, size: 18, color: accent),
                          onPressed: () => _setScale(_scale + 0.2),
                        ),
                        if ((_scale - 1.0).abs() > 0.05)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            icon: Icon(Icons.fit_screen_rounded, size: 18, color: accent),
                            onPressed: () => _setScale(1.0),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('No entries match your filter.'))
                : GestureDetector(
                    onDoubleTap: () => _setScale(_scale > 1.2 ? 1.0 : 2.0),
                    child: ClipRect(
                      child: InteractiveViewer(
                        transformationController: _txCtrl,
                        minScale: 0.5,
                        maxScale: 4.0,
                        constrained: false,
                        boundaryMargin: const EdgeInsets.all(60),
                        onInteractionEnd: (_) {
                          final s = _txCtrl.value.getMaxScaleOnAxis();
                          if ((s - _scale).abs() > 0.02 && mounted) {
                            setState(() => _scale = s.clamp(0.5, 4.0));
                          }
                        },
                        child: DataTable(
                          headingRowHeight: 40,
                          dataRowMinHeight: 38,
                          dataRowMaxHeight: 52,
                          columnSpacing: 14,
                          horizontalMargin: 12,
                          headingRowColor: WidgetStatePropertyAll(accent.withValues(alpha: 0.14)),
                          border: TableBorder.all(color: border.withValues(alpha: 0.55), width: 0.7),
                          columns: const [
                            DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Khata', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('M.No', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Shift', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Operator', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Design', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Frame', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('T.Brk', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                            DataColumn(label: Text('Stitch', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                            DataColumn(label: Text('Amount', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                            DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
                            DataColumn(label: Text('Notes', style: TextStyle(fontWeight: FontWeight.bold))),
                          ],
                          rows: [
                            for (int i = 0; i < rows.length; i++)
                              () {
                                final e = rows[i];
                                final isLow = !e.isBreakdown && e.totalStitch < widget.prefs.lowStitchThreshold;
                                final status = e.isBreakdown ? 'OFF' : (isLow ? 'LOW' : 'OK');
                                final statusColor = e.isBreakdown
                                    ? AppTheme.dangerRed
                                    : (isLow ? AppTheme.warningAmber : AppTheme.successGreen);
                                return DataRow(
                                  onSelectChanged: (_) {
                                    final mRow = widget.snapshot.machineRows
                                        .where((r) =>
                                            r.machine.khataName.toLowerCase() == e.khataName.toLowerCase() &&
                                            r.machine.machineNo.toUpperCase() == e.machineNo.toUpperCase())
                                        .firstOrNull;
                                    if (mRow != null) {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => MobileMachineDetailScreen(
                                            row: mRow,
                                            snapshot: widget.snapshot,
                                            prefs: widget.prefs,
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                  color: WidgetStatePropertyAll(
                                    i.isEven ? Colors.transparent : border.withValues(alpha: 0.12),
                                  ),
                                  cells: [
                                    DataCell(Text('${i + 1}')),
                                    DataCell(Text(DateParseUtils.formatDmy(e.date))),
                                    DataCell(Text(e.khataName, style: const TextStyle(fontWeight: FontWeight.w600))),
                                    DataCell(Text(e.machineNo, style: TextStyle(fontWeight: FontWeight.bold, color: accent))),
                                    DataCell(Text(e.shift)),
                                    DataCell(Text(e.operatorName.isEmpty ? '-' : e.operatorName)),
                                    DataCell(Text(e.designNo.isEmpty ? '-' : e.designNo)),
                                    DataCell(Text(e.frame.isEmpty ? '-' : e.frame)),
                                    DataCell(Text('${e.threadBreakCount}')),
                                    DataCell(Text(AppFormatters.formatInt(e.totalStitch), style: const TextStyle(fontWeight: FontWeight.w600))),
                                    DataCell(Text(
                                      '${widget.prefs.currencySymbol}${AppFormatters.formatAmount(e.finalAmount)}',
                                      style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.successGreen),
                                    )),
                                    DataCell(
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: statusColor.withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          status,
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: statusColor),
                                        ),
                                      ),
                                    ),
                                    DataCell(Text(e.notes.isEmpty ? '-' : e.notes)),
                                  ],
                                );
                              }(),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          if (rows.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, widget.prefs),
                border: Border(top: BorderSide(color: border)),
              ),
              child: Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  Text('Total (${rows.length} rows)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  Text('Stitch: ${AppFormatters.formatInt(totalStitch)}', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: accent)),
                  Text('Amt: ${widget.prefs.currencySymbol}${AppFormatters.formatAmount(totalAmount)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.successGreen)),
                  Text('T.Break: $totalTBreak', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _summaryChip(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: color)),
      );
}

