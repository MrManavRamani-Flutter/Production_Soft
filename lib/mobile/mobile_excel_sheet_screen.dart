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
                        child: _buildDesktopStyleExcelTable(context, rows, accent, border),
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

  Widget _buildDesktopStyleExcelTable(
    BuildContext context,
    List<ProductionEntry> rows,
    Color accent,
    Color border,
  ) {
    final borderSide = BorderSide(color: border.withValues(alpha: 0.65), width: 0.75);
    const headers = [
      ('#', false),
      ('Date', false),
      ('Khata', false),
      ('M.No', false),
      ('Shift', false),
      ('Operator', false),
      ('Frame', false),
      ('T.Brk', true),
      ('Stitch', true),
      ('D.No', false),
      ('Time', false),
      ('Item', false),
      ('Meter', true),
      ('Heads', true),
      ('Rate', true),
      ('Amount', true),
      ('Off', false),
      ('Smp', false),
      ('Notes', false),
    ];

    Widget cell(String text, {bool right = false, Color? color, FontWeight? weight, VoidCallback? onTap}) {
      return TableRowInkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Text(
            text,
            textAlign: right ? TextAlign.right : TextAlign.left,
            style: TextStyle(fontSize: 12, color: color, fontWeight: weight),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder(
          top: borderSide,
          bottom: borderSide,
          left: borderSide,
          right: borderSide,
          horizontalInside: borderSide,
          verticalInside: borderSide,
        ),
        children: [
          TableRow(
            decoration: BoxDecoration(color: accent.withValues(alpha: 0.16)),
            children: [
              for (final h in headers)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  child: Text(
                    h.$1,
                    textAlign: h.$2 ? TextAlign.right : TextAlign.left,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ),
            ],
          ),
          for (int i = 0; i < rows.length; i++)
            () {
              final e = rows[i];
              final isLow = !e.isBreakdown && !e.isMeterMode && e.totalStitch < widget.prefs.lowStitchThreshold;
              final stitchColor = e.isBreakdown
                  ? AppTheme.dangerRed
                  : (isLow ? AppTheme.dangerRed : null);
              void openMachine() {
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
              }

              return TableRow(
                decoration: BoxDecoration(
                  color: e.isBreakdown
                      ? AppTheme.dangerRed.withValues(alpha: 0.08)
                      : (i.isEven ? Colors.transparent : border.withValues(alpha: 0.12)),
                ),
                children: [
                  cell('${i + 1}', onTap: openMachine),
                  cell(DateParseUtils.formatDmy(e.date), onTap: openMachine),
                  cell(e.khataName, weight: FontWeight.w600, onTap: openMachine),
                  cell(e.machineNo, color: accent, weight: FontWeight.bold, onTap: openMachine),
                  cell(e.shift, onTap: openMachine),
                  cell(e.operatorName.isEmpty ? '-' : e.operatorName, onTap: openMachine),
                  cell(e.frame.isEmpty ? '-' : e.frame, onTap: openMachine),
                  cell('${e.threadBreakCount}', right: true, onTap: openMachine),
                  cell(
                    e.isBreakdown ? '0' : AppFormatters.formatInt(e.totalStitch),
                    right: true,
                    color: stitchColor,
                    weight: FontWeight.w600,
                    onTap: openMachine,
                  ),
                  cell(e.designNo.isEmpty ? '-' : e.designNo, onTap: openMachine),
                  cell(e.embTime, onTap: openMachine),
                  cell(e.itemType.isEmpty ? '-' : e.itemType, onTap: openMachine),
                  cell(e.isMeterMode ? e.meter.toStringAsFixed(2) : '-', right: true, onTap: openMachine),
                  cell('${e.heads}', right: true, onTap: openMachine),
                  cell(e.rate.toStringAsFixed(2), right: true, onTap: openMachine),
                  cell(
                    '${widget.prefs.currencySymbol}${AppFormatters.formatAmount(e.finalAmount)}',
                    right: true,
                    color: AppTheme.successGreen,
                    weight: FontWeight.bold,
                    onTap: openMachine,
                  ),
                  cell(
                    e.isBreakdown ? 'OFF' : '-',
                    color: e.isBreakdown ? AppTheme.dangerRed : null,
                    weight: e.isBreakdown ? FontWeight.bold : null,
                    onTap: openMachine,
                  ),
                  cell(
                    e.isSample ? 'SMP' : '-',
                    color: e.isSample ? AppTheme.samplePurple : null,
                    weight: e.isSample ? FontWeight.bold : null,
                    onTap: openMachine,
                  ),
                  cell(e.notes.isEmpty ? '-' : e.notes, onTap: openMachine),
                ],
              );
            }(),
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

