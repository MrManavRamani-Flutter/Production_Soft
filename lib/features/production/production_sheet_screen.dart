import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/calculation_engine.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/widgets/app_date_field.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_pagination_bar.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../models/app_preferences.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';
import 'batch_matrix_screen.dart';
import 'production_entry_dialog.dart';
import 'rankings_attendance_panel.dart';

/// Full-width Excel-format production sheet with zero horizontal scroll,
/// index column (#), live rankings & operator attendance, filter-aware PDF export,
/// and collapsible right-side filter drawer.
class ProductionSheetScreen extends StatefulWidget {
  const ProductionSheetScreen({super.key});

  @override
  State<ProductionSheetScreen> createState() => _ProductionSheetScreenState();
}

class _ProductionSheetScreenState extends State<ProductionSheetScreen> {
  String _khataFilter = AppStrings.allKhatas;
  String _machineFilter = AppStrings.allMachines;
  String _shiftFilter = AppStrings.shiftAll;
  String _operatorFilter = AppStrings.allOperators;
  String _sampleFilter = 'Real'; // 'Real', 'Sample', 'All'
  DateTime? _fromDate;
  DateTime? _toDate;
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showFilters = false;
  bool _showRankings = false;
  int _page = 1;
  int _rowsPerPage = 25;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<ProductionEntry> _filtered(ProductionState state) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return state.entries.where((e) {
      if (_khataFilter != AppStrings.allKhatas && e.khataName != _khataFilter) return false;
      if (_machineFilter != AppStrings.allMachines && e.machineNo != _machineFilter) return false;
      if (_shiftFilter != AppStrings.shiftAll && e.shift != _shiftFilter) return false;
      if (_operatorFilter != AppStrings.allOperators && e.operatorName != _operatorFilter) return false;
      if (_sampleFilter == 'Real' && e.isSample) return false;
      if (_sampleFilter == 'Sample' && !e.isSample) return false;
      final d = DateParseUtils.dateOnly(e.date);
      if (_fromDate != null && d.isBefore(DateParseUtils.dateOnly(_fromDate!))) return false;
      if (_toDate != null && d.isAfter(DateParseUtils.dateOnly(_toDate!))) return false;
      if (q.isNotEmpty) {
        return e.khataName.toLowerCase().contains(q) ||
            e.machineNo.toLowerCase().contains(q) ||
            e.operatorName.toLowerCase().contains(q) ||
            e.designNo.toLowerCase().contains(q) ||
            e.notes.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  String _activeFilterSummary() {
    final parts = <String>[
      'Khata: $_khataFilter',
      'Machine: $_machineFilter',
      'Shift: $_shiftFilter',
      'Operator: $_operatorFilter',
      'Type: $_sampleFilter',
    ];
    if (_fromDate != null || _toDate != null) {
      final f = _fromDate != null ? DateParseUtils.formatDmy(_fromDate!) : '...';
      final t = _toDate != null ? DateParseUtils.formatDmy(_toDate!) : '...';
      parts.add('Date: $f to $t');
    }
    if (_searchCtrl.text.trim().isNotEmpty) {
      parts.add('Search: "${_searchCtrl.text.trim()}"');
    }
    return parts.join('  |  ');
  }

  Future<void> _exportPdf(List<ProductionEntry> rows, ProductionState state) async {
    final prefs = state.prefs;
    final doc = pw.Document();
    final realRows = rows.where((r) => !r.isSample).toList();
    final totalStitches = realRows.fold<int>(0, (s, r) => s + r.totalStitch);
    final totalAmount = realRows.fold<double>(0.0, (s, r) => s + r.finalAmount);
    final numFmt = NumberFormat.decimalPattern('en_IN');

    final headers = [
      AppStrings.colIndex,
      AppStrings.colDate,
      AppStrings.colKhata,
      AppStrings.colMachine,
      AppStrings.colShift,
      AppStrings.colOperator,
      AppStrings.colFrame,
      AppStrings.colTBreak,
      AppStrings.colStitch,
      AppStrings.colDesignNo,
      AppStrings.colTime,
      AppStrings.colMeterSwitch,
      AppStrings.colItem,
      AppStrings.colMeter,
      AppStrings.colHeads,
      AppStrings.colRate,
      AppStrings.colAmount,
      AppStrings.colOff,
      AppStrings.colSample,
      AppStrings.colNotes,
    ];

    final dataRows = <List<String>>[
      for (var i = 0; i < rows.length; i++)
        [
          '${i + 1}',
          DateParseUtils.formatDmy(rows[i].date),
          rows[i].khataName,
          rows[i].machineNo,
          rows[i].shift,
          rows[i].operatorName,
          rows[i].frame.isEmpty ? '-' : rows[i].frame,
          '${rows[i].threadBreakCount}',
          rows[i].totalStitch > 0 ? numFmt.format(rows[i].totalStitch) : '-',
          rows[i].designNo.isEmpty ? '-' : rows[i].designNo,
          rows[i].embTime,
          rows[i].isMeterMode ? 'M' : 'S',
          rows[i].itemType.isEmpty ? 'None' : rows[i].itemType,
          rows[i].meter > 0 ? rows[i].meter.toStringAsFixed(1) : '-',
          '${rows[i].heads}',
          CalculationEngine.formatRate(rows[i].rate),
          rows[i].finalAmount.toStringAsFixed(2),
          rows[i].isBreakdown ? 'OFF' : '-',
          rows[i].isSample ? 'SMP' : '-',
          rows[i].notes.isEmpty ? '-' : rows[i].notes,
        ],
    ];

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(18),
        header: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(prefs.companyName, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                pw.Text('Generated: ${DateFormat('dd-MM-yyyy HH:mm').format(DateTime.now())}', style: const pw.TextStyle(fontSize: 8)),
              ],
            ),
            pw.SizedBox(height: 3),
            pw.Text('Filters: ${_activeFilterSummary()}', style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
            pw.SizedBox(height: 4),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: pw.BoxDecoration(color: PdfColors.grey200, borderRadius: pw.BorderRadius.circular(3)),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Entries: ${rows.length} (Real: ${realRows.length})', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Total Stitch: ${numFmt.format(totalStitches)}', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Total Amount: Rs. ${NumberFormat('#,##,##0.00').format(totalAmount)}', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                ],
              ),
            ),
            pw.SizedBox(height: 6),
          ],
        ),
        footer: (ctx) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
        ),
        build: (ctx) => [
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: dataRows,
            headerStyle: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
            cellStyle: const pw.TextStyle(fontSize: 6.2),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 2.5),
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
            oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
          ),
        ],
      ),
    );

    final bytes = await doc.save();
    final savedPath = await FilePicker.saveFile(
      dialogTitle: 'Export Filtered Production PDF',
      fileName: 'Production_Report_${DateFormat('dd-MM-yyyy').format(DateTime.now())}.pdf',
      bytes: bytes,
    );
    if (savedPath != null && mounted) {
      AppSnackBar.showSuccess(context, message: 'PDF exported: $savedPath');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final rows = _filtered(state);

    final totalPages = _rowsPerPage <= 0 ? 1 : (rows.isEmpty ? 1 : ((rows.length - 1) ~/ _rowsPerPage) + 1);
    final safePage = _page.clamp(1, totalPages);
    final startIndex = _rowsPerPage <= 0 ? 0 : (safePage - 1) * _rowsPerPage;
    final paged = _rowsPerPage <= 0 ? rows : rows.skip(startIndex).take(_rowsPerPage).toList();

    final realRows = rows.where((r) => !r.isSample).toList();
    final sampleRows = rows.where((r) => r.isSample).toList();
    final totalStitches = realRows.fold<int>(0, (s, r) => s + r.totalStitch);
    final totalAmount = realRows.fold<double>(0.0, (s, r) => s + r.finalAmount);
    final report = ProductionAnalytics.analyze(
      rows,
      knownOperators: state.activeOperators.map((o) => o.name).toList(),
    );

    return Stack(
      children: [
        Column(
          children: [
            // Top Toolbar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, prefs),
                border: Border(bottom: BorderSide(color: border)),
              ),
              child: Row(
                children: [
                  ElevatedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const BatchMatrixScreen()),
                    ),
                    icon: const Icon(Icons.grid_on_rounded, size: 16),
                    label: Text(AppStrings.btnAddProduction, style: TextStyle(fontSize: AppTheme.scaled(12, prefs))),
                    style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => showDialog(context: context, builder: (_) => const ProductionEntryDialog()),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: Text(AppStrings.btnQuickAdd, style: TextStyle(fontSize: AppTheme.scaled(12, prefs))),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 155,
                    child: AppDropdown<String>(
                      label: '',
                      value: _khataFilter,
                      prefs: prefs,
                      items: [
                        const DropdownMenuItem(value: AppStrings.allKhatas, child: Text(AppStrings.allKhatas)),
                        ...state.activeKhatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))),
                      ],
                      onChanged: (v) => setState(() {
                        _khataFilter = v ?? AppStrings.allKhatas;
                        _machineFilter = AppStrings.allMachines;
                        _page = 1;
                      }),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: TextField(
                        controller: _searchCtrl,
                        style: TextStyle(fontSize: AppTheme.scaled(12.5, prefs)),
                        onChanged: (_) => setState(() => _page = 1),
                        decoration: InputDecoration(
                          hintText: 'Search M.No, Operator, D.No...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 16),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 16),
                                  onPressed: () => setState(() {
                                    _searchCtrl.clear();
                                    _page = 1;
                                  }),
                                )
                              : null,
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _showRankings = !_showRankings),
                    icon: Icon(Icons.emoji_events_outlined, size: 16, color: _showRankings ? accent : null),
                    label: Text('Rankings & Attendance', style: TextStyle(fontSize: AppTheme.scaled(12, prefs))),
                    style: OutlinedButton.styleFrom(
                      side: _showRankings ? BorderSide(color: accent, width: 1.5) : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: rows.isEmpty ? null : () => _exportPdf(rows, state),
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 16, color: AppTheme.dangerRed),
                    label: Text(AppStrings.btnExportPdf, style: TextStyle(fontSize: AppTheme.scaled(12, prefs))),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => setState(() => _showFilters = !_showFilters),
                    icon: Icon(_showFilters ? Icons.chevron_right_rounded : Icons.tune_rounded, size: 16),
                    label: Text(_showFilters ? AppStrings.btnHideFilters : AppStrings.btnFilters, style: TextStyle(fontSize: AppTheme.scaled(12, prefs))),
                  ),
                ],
              ),
            ),
            // Summary & Quick Ranking Strip
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.surfaceSubtle(context, prefs),
                border: Border(bottom: BorderSide(color: border)),
              ),
              child: Wrap(
                spacing: 16,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Real Entries: ${realRows.length}', style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(12, prefs))),
                  Text('Total Stitch: ${NumberFormat.decimalPattern('en_IN').format(totalStitches)}', style: TextStyle(fontWeight: FontWeight.w600, fontSize: AppTheme.scaled(12, prefs))),
                  Text('Total Amount: ₹${NumberFormat('#,##,##0.00').format(totalAmount)}', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.successGreen, fontSize: AppTheme.scaled(12, prefs))),
                  Text('Avg Stitch: ${NumberFormat.decimalPattern('en_IN').format(report.overallAvgStitch.round())}', style: TextStyle(fontWeight: FontWeight.w600, color: accent, fontSize: AppTheme.scaled(12, prefs))),
                  if (report.khataRanks.isNotEmpty)
                    Text('#1 Khata: ${report.khataRanks.first.khataName}', style: TextStyle(fontWeight: FontWeight.w600, color: AppTheme.warningAmber, fontSize: AppTheme.scaled(11.5, prefs))),
                  if (report.operatorRanks.isNotEmpty)
                    Text('#1 Op: ${report.operatorRanks.first.operatorName}', style: TextStyle(fontWeight: FontWeight.w600, color: AppTheme.infoBlue, fontSize: AppTheme.scaled(11.5, prefs))),
                  if (sampleRows.isNotEmpty)
                    Text('Samples: ${sampleRows.length}', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.samplePurple, fontSize: AppTheme.scaled(12, prefs))),
                ],
              ),
            ),
            if (_showRankings)
              RankingsAttendancePanel(
                report: report,
                prefs: prefs,
                onClose: () => setState(() => _showRankings = false),
              ),
            // Full-width Excel-format Table (Zero Horizontal Scroll)
            Expanded(
              child: paged.isEmpty
                  ? Center(child: Text(AppStrings.msgNoData, style: TextStyle(fontSize: AppTheme.scaled(13, prefs), color: AppTheme.textSecondary(context, prefs))))
                  : Column(
                      children: [
                        _buildExcelHeader(context, prefs, border),
                        Expanded(
                          child: ListView.builder(
                            itemCount: paged.length,
                            itemBuilder: (ctx, i) => _buildExcelRow(
                              ctx,
                              state,
                              prefs,
                              accent,
                              border,
                              paged[i],
                              startIndex + i + 1,
                              i,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            AppPaginationBar(
              currentPage: safePage,
              totalPages: totalPages,
              totalItems: rows.length,
              rowsPerPage: _rowsPerPage,
              prefs: prefs,
              onPageChanged: (p) => setState(() => _page = p),
              onRowsPerPageChanged: (n) => setState(() {
                _rowsPerPage = n;
                _page = 1;
              }),
            ),
          ],
        ),
        if (_showFilters) _buildFilterDrawer(context, state, prefs, border),
      ],
    );
  }

  // Proportional flex weights so all 20 columns + # index fit without horizontal scroll
  static const _colSpecs = [
    (AppStrings.colIndex, 3, TextAlign.center),
    (AppStrings.colDate, 7, TextAlign.left),
    (AppStrings.colKhata, 6, TextAlign.left),
    (AppStrings.colMachine, 4, TextAlign.center),
    (AppStrings.colShift, 4, TextAlign.center),
    (AppStrings.colOperator, 7, TextAlign.left),
    (AppStrings.colFrame, 4, TextAlign.center),
    (AppStrings.colTBreak, 4, TextAlign.center),
    (AppStrings.colStitch, 6, TextAlign.right),
    (AppStrings.colDesignNo, 5, TextAlign.center),
    (AppStrings.colTime, 4, TextAlign.center),
    (AppStrings.colMeterSwitch, 3, TextAlign.center),
    (AppStrings.colItem, 4, TextAlign.center),
    (AppStrings.colMeter, 4, TextAlign.right),
    (AppStrings.colHeads, 3, TextAlign.center),
    (AppStrings.colRate, 4, TextAlign.right),
    (AppStrings.colAmount, 7, TextAlign.right),
    (AppStrings.colOff, 3, TextAlign.center),
    (AppStrings.colSample, 3, TextAlign.center),
    (AppStrings.colNotes, 6, TextAlign.left),
    (AppStrings.colAction, 5, TextAlign.center),
  ];

  Widget _buildExcelHeader(BuildContext context, AppPreferences prefs, Color border) {
    return Container(
      height: AppTheme.rowHeight(prefs),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle(context, prefs),
        border: Border(bottom: BorderSide(color: border, width: 1.2)),
      ),
      child: Row(
        children: _colSpecs
            .map((c) => Expanded(
                  flex: c.$2,
                  child: Container(
                    alignment: c.$3 == TextAlign.right
                        ? Alignment.centerRight
                        : (c.$3 == TextAlign.center ? Alignment.center : Alignment.centerLeft),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(border: Border(right: BorderSide(color: border.withValues(alpha: 0.45), width: 0.6))),
                    child: Text(
                      c.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(11, prefs)),
                    ),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _buildExcelRow(
    BuildContext context,
    ProductionState state,
    AppPreferences prefs,
    Color accent,
    Color border,
    ProductionEntry e,
    int srNo,
    int rowIdx,
  ) {
    final lowStitch = !e.isBreakdown && !e.isMeterMode && e.totalStitch > 0 && e.totalStitch < prefs.lowStitchThreshold;
    final bg = rowIdx.isEven ? Colors.transparent : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.35);
    final fs = AppTheme.scaled(11.5, prefs);

    Widget cell(String text, int flex, {TextAlign align = TextAlign.left, Color? color, FontWeight? weight, String? tooltip}) {
      Widget child = Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: TextStyle(fontSize: fs, color: color, fontWeight: weight),
      );
      if (tooltip != null && tooltip.isNotEmpty && tooltip != '-') {
        child = Tooltip(message: tooltip, child: child);
      }
      return Expanded(
        flex: flex,
        child: Container(
          height: double.infinity,
          alignment: align == TextAlign.right
              ? Alignment.centerRight
              : (align == TextAlign.center ? Alignment.center : Alignment.centerLeft),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            border: Border(
              right: BorderSide(color: border.withValues(alpha: 0.4), width: 0.6),
              bottom: BorderSide(color: border.withValues(alpha: 0.5), width: 0.6),
            ),
          ),
          child: child,
        ),
      );
    }

    return Container(
      height: AppTheme.rowHeight(prefs),
      color: bg,
      child: Row(
        children: [
          cell('$srNo', 3, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
          cell(DateParseUtils.formatDmy(e.date), 7),
          cell(e.khataName, 6, weight: FontWeight.w600),
          cell(e.machineNo, 4, align: TextAlign.center, color: accent, weight: FontWeight.bold),
          cell(e.shift, 4, align: TextAlign.center),
          cell(e.operatorName, 7, tooltip: e.operatorName),
          cell(e.frame.isEmpty ? '-' : e.frame, 4, align: TextAlign.center),
          cell('${e.threadBreakCount}', 4, align: TextAlign.center),
          cell(
            e.totalStitch > 0 ? NumberFormat.decimalPattern('en_IN').format(e.totalStitch) : '-',
            6,
            align: TextAlign.right,
            color: lowStitch ? AppTheme.dangerRed : null,
            weight: FontWeight.w600,
          ),
          cell(e.designNo.isEmpty ? '-' : e.designNo, 5, align: TextAlign.center),
          cell(e.embTime, 4, align: TextAlign.center),
          cell(e.isMeterMode ? 'M' : 'S', 3, align: TextAlign.center),
          cell(e.itemType.isEmpty ? 'None' : e.itemType, 4, align: TextAlign.center),
          cell(e.meter > 0 ? e.meter.toStringAsFixed(1) : '-', 4, align: TextAlign.right),
          cell('${e.heads}', 3, align: TextAlign.center),
          cell(CalculationEngine.formatRate(e.rate), 4, align: TextAlign.right),
          cell('₹${e.finalAmount.toStringAsFixed(2)}', 7, align: TextAlign.right, color: AppTheme.successGreen, weight: FontWeight.bold),
          cell(e.isBreakdown ? 'OFF' : '-', 3, align: TextAlign.center, color: e.isBreakdown ? AppTheme.dangerRed : null),
          cell(e.isSample ? 'SMP' : '-', 3, align: TextAlign.center, color: e.isSample ? AppTheme.samplePurple : null),
          cell(e.notes.isEmpty ? '-' : e.notes, 6, tooltip: e.notes),
          Expanded(
            flex: 5,
            child: Container(
              height: double.infinity,
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border.withValues(alpha: 0.5), width: 0.6))),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    tooltip: AppStrings.btnEdit,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                    onPressed: () => showDialog(context: context, builder: (_) => ProductionEntryDialog(existing: e)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 15, color: AppTheme.dangerRed),
                    tooltip: AppStrings.btnDelete,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                    onPressed: () async {
                      await state.deleteEntry(e);
                      if (context.mounted) AppSnackBar.showInfo(context, message: AppStrings.msgDeleted);
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterDrawer(BuildContext context, ProductionState state, AppPreferences prefs, Color border) {
    return Positioned(
      top: 52,
      right: 0,
      bottom: 0,
      width: 300,
      child: Material(
        elevation: 14,
        color: AppTheme.cardBg(context, prefs),
        child: Container(
          decoration: BoxDecoration(border: Border(left: BorderSide(color: border))),
          padding: const EdgeInsets.all(14),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Filters', style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(16, prefs))),
                    const Spacer(),
                    IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _showFilters = false)),
                  ],
                ),
                const SizedBox(height: 10),
                AppDropdown<String>(
                  label: AppStrings.colKhata,
                  value: _khataFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: AppStrings.allKhatas, child: Text(AppStrings.allKhatas)),
                    ...state.activeKhatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))),
                  ],
                  onChanged: (v) => setState(() {
                    _khataFilter = v ?? AppStrings.allKhatas;
                    _machineFilter = AppStrings.allMachines;
                    _page = 1;
                  }),
                ),
                const SizedBox(height: 10),
                AppDropdown<String>(
                  label: AppStrings.colMachine,
                  value: _machineFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: AppStrings.allMachines, child: Text(AppStrings.allMachines)),
                    ...state.machinesForKhata(_khataFilter).map((m) => DropdownMenuItem(value: m.machineNo, child: Text('${m.machineNo} (${m.khataName})'))),
                  ],
                  onChanged: (v) => setState(() {
                    _machineFilter = v ?? AppStrings.allMachines;
                    _page = 1;
                  }),
                ),
                const SizedBox(height: 10),
                AppDropdown<String>(
                  label: AppStrings.colShift,
                  value: _shiftFilter,
                  prefs: prefs,
                  items: const [
                    DropdownMenuItem(value: AppStrings.shiftAll, child: Text(AppStrings.shiftAll)),
                    DropdownMenuItem(value: AppStrings.shiftDay, child: Text(AppStrings.shiftDay)),
                    DropdownMenuItem(value: AppStrings.shiftNight, child: Text(AppStrings.shiftNight)),
                  ],
                  onChanged: (v) => setState(() {
                    _shiftFilter = v ?? AppStrings.shiftAll;
                    _page = 1;
                  }),
                ),
                const SizedBox(height: 10),
                AppDropdown<String>(
                  label: AppStrings.colOperator,
                  value: _operatorFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: AppStrings.allOperators, child: Text(AppStrings.allOperators)),
                    ...state.activeOperators.map((o) => DropdownMenuItem(value: o.name, child: Text(o.name))),
                  ],
                  onChanged: (v) => setState(() {
                    _operatorFilter = v ?? AppStrings.allOperators;
                    _page = 1;
                  }),
                ),
                const SizedBox(height: 10),
                AppDropdown<String>(
                  label: 'Sample / Real',
                  value: _sampleFilter,
                  prefs: prefs,
                  items: const [
                    DropdownMenuItem(value: 'Real', child: Text('Real Production Only')),
                    DropdownMenuItem(value: 'Sample', child: Text('Sample Entries Only')),
                    DropdownMenuItem(value: 'All', child: Text('All Entries')),
                  ],
                  onChanged: (v) => setState(() {
                    _sampleFilter = v ?? 'Real';
                    _page = 1;
                  }),
                ),
                const SizedBox(height: 12),
                Text('From Date (Type or Pick)', style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs), fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                AppDateField(
                  value: _fromDate,
                  prefs: prefs,
                  allowClear: true,
                  onChanged: (d) => setState(() {
                    _fromDate = d;
                    _page = 1;
                  }),
                ),
                const SizedBox(height: 10),
                Text('To Date (Type or Pick)', style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs), fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                AppDateField(
                  value: _toDate,
                  prefs: prefs,
                  allowClear: true,
                  onChanged: (d) => setState(() {
                    _toDate = d;
                    _page = 1;
                  }),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => setState(() {
                      _khataFilter = AppStrings.allKhatas;
                      _machineFilter = AppStrings.allMachines;
                      _shiftFilter = AppStrings.shiftAll;
                      _operatorFilter = AppStrings.allOperators;
                      _sampleFilter = 'Real';
                      _fromDate = null;
                      _toDate = null;
                      _searchCtrl.clear();
                      _page = 1;
                    }),
                    child: const Text(AppStrings.btnResetFilters),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
