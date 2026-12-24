import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/calculation_engine.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_pagination_bar.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';
import 'batch_matrix_screen.dart';
import 'production_entry_dialog.dart';

/// Excel-format scrollable production sheet with collapsible right-side filter drawer,
/// 25/50/100/All pagination, real-vs-sample summary strip, and Excel export.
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
  DateTimeRange? _dateRange;
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showFilters = false;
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
      if (_dateRange != null) {
        final d = DateParseUtils.dateOnly(e.date);
        if (d.isBefore(DateParseUtils.dateOnly(_dateRange!.start)) ||
            d.isAfter(DateParseUtils.dateOnly(_dateRange!.end))) {
          return false;
        }
      }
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

  Future<void> _exportExcel(List<ProductionEntry> rows) async {
    final book = xl.Excel.createExcel();
    final sheet = book['Production'];
    sheet.appendRow([
      xl.TextCellValue(AppStrings.colDate),
      xl.TextCellValue(AppStrings.colKhata),
      xl.TextCellValue(AppStrings.colMachine),
      xl.TextCellValue(AppStrings.colShift),
      xl.TextCellValue(AppStrings.colOperator),
      xl.TextCellValue(AppStrings.colFrame),
      xl.TextCellValue(AppStrings.colTBreak),
      xl.TextCellValue(AppStrings.colStitch),
      xl.TextCellValue(AppStrings.colDesignNo),
      xl.TextCellValue(AppStrings.colTime),
      xl.TextCellValue(AppStrings.colMeter),
      xl.TextCellValue(AppStrings.colHeads),
      xl.TextCellValue(AppStrings.colRate),
      xl.TextCellValue(AppStrings.colAmount),
      xl.TextCellValue(AppStrings.colOff),
      xl.TextCellValue(AppStrings.colSample),
      xl.TextCellValue(AppStrings.colNotes),
    ]);
    for (final e in rows) {
      sheet.appendRow([
        xl.TextCellValue(DateParseUtils.formatDmy(e.date)),
        xl.TextCellValue(e.khataName),
        xl.TextCellValue(e.machineNo),
        xl.TextCellValue(e.shift),
        xl.TextCellValue(e.operatorName),
        xl.TextCellValue(e.frame),
        xl.IntCellValue(e.threadBreakCount),
        xl.IntCellValue(e.totalStitch),
        xl.TextCellValue(e.designNo),
        xl.TextCellValue(e.embTime),
        xl.DoubleCellValue(e.meter),
        xl.IntCellValue(e.heads),
        xl.DoubleCellValue(e.rate),
        xl.DoubleCellValue(e.finalAmount),
        xl.TextCellValue(e.isBreakdown ? 'YES' : 'NO'),
        xl.TextCellValue(e.isSample ? 'YES' : 'NO'),
        xl.TextCellValue(e.notes),
      ]);
    }
    final bytes = book.encode();
    if (bytes == null) return;
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Export Production Excel',
      fileName: 'Production_Report_${DateFormat('dd-MM-yyyy').format(DateTime.now())}.xlsx',
      bytes: Uint8List.fromList(bytes),
    );
    if (uri != null && mounted) {
      AppSnackBar.showSuccess(context, message: 'Excel exported: ${uri.toFilePath()}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final rows = _filtered(state);

    final totalPages = _rowsPerPage <= 0 ? 1 : (rows.isEmpty ? 1 : ((rows.length - 1) ~/ _rowsPerPage) + 1);
    final safePage = _page.clamp(1, totalPages);
    final paged = _rowsPerPage <= 0
        ? rows
        : rows.skip((safePage - 1) * _rowsPerPage).take(_rowsPerPage).toList();

    final realRows = rows.where((r) => !r.isSample).toList();
    final sampleRows = rows.where((r) => r.isSample).toList();
    final totalStitches = realRows.fold<int>(0, (s, r) => s + r.totalStitch);
    final totalAmount = realRows.fold<double>(0.0, (s, r) => s + r.finalAmount);

    return Stack(
      children: [
        Column(
          children: [
            // Top Toolbar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, prefs),
                border: Border(bottom: BorderSide(color: AppTheme.border(context, prefs))),
              ),
              child: Row(
                children: [
                  ElevatedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const BatchMatrixScreen()),
                    ),
                    icon: const Icon(Icons.grid_on_rounded, size: 16),
                    label: const Text(AppStrings.btnAddProduction),
                    style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => showDialog(context: context, builder: (_) => const ProductionEntryDialog()),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text(AppStrings.btnQuickAdd),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 160,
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
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _searchCtrl,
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
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: rows.isEmpty ? null : () => _exportExcel(rows),
                    icon: const Icon(Icons.table_view_rounded, size: 16),
                    label: const Text(AppStrings.btnExportExcel),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => setState(() => _showFilters = !_showFilters),
                    icon: Icon(_showFilters ? Icons.chevron_right_rounded : Icons.tune_rounded, size: 16),
                    label: Text(_showFilters ? AppStrings.btnHideFilters : AppStrings.btnFilters),
                  ),
                ],
              ),
            ),
            // Summary Strip
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              color: AppTheme.surfaceSubtle(context, prefs),
              child: Wrap(
                spacing: 18,
                runSpacing: 4,
                children: [
                  Text('Real Entries: ${realRows.length}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('Total Stitch: ${NumberFormat.decimalPattern('en_IN').format(totalStitches)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('Total Amount: ₹${NumberFormat('#,##,##0.00').format(totalAmount)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.successGreen)),
                  if (sampleRows.isNotEmpty)
                    Text('Samples (Separate): ${sampleRows.length}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.samplePurple)),
                ],
              ),
            ),
            // Excel Scrollable Table
            Expanded(
              child: paged.isEmpty
                  ? Center(child: Text(AppStrings.msgNoData, style: TextStyle(color: AppTheme.textSecondary(context, prefs))))
                  : Scrollbar(
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.vertical,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            headingRowHeight: AppTheme.rowHeight(prefs),
                            dataRowMinHeight: AppTheme.rowHeight(prefs),
                            dataRowMaxHeight: AppTheme.rowHeight(prefs) + 6,
                            columnSpacing: 14,
                            columns: const [
                              DataColumn(label: Text(AppStrings.colDate)),
                              DataColumn(label: Text(AppStrings.colKhata)),
                              DataColumn(label: Text(AppStrings.colMachine)),
                              DataColumn(label: Text(AppStrings.colShift)),
                              DataColumn(label: Text(AppStrings.colOperator)),
                              DataColumn(label: Text(AppStrings.colFrame)),
                              DataColumn(label: Text(AppStrings.colTBreak)),
                              DataColumn(label: Text(AppStrings.colStitch)),
                              DataColumn(label: Text(AppStrings.colDesignNo)),
                              DataColumn(label: Text(AppStrings.colTime)),
                              DataColumn(label: Text(AppStrings.colMeterSwitch)),
                              DataColumn(label: Text(AppStrings.colItem)),
                              DataColumn(label: Text(AppStrings.colMeter)),
                              DataColumn(label: Text(AppStrings.colHeads)),
                              DataColumn(label: Text(AppStrings.colRate)),
                              DataColumn(label: Text(AppStrings.colAmount)),
                              DataColumn(label: Text(AppStrings.colOff)),
                              DataColumn(label: Text(AppStrings.colSample)),
                              DataColumn(label: Text(AppStrings.colNotes)),
                              DataColumn(label: Text(AppStrings.colAction)),
                            ],
                            rows: paged.map((e) {
                              final lowStitch = !e.isBreakdown && !e.isMeterMode && e.totalStitch > 0 && e.totalStitch < prefs.lowStitchThreshold;
                              return DataRow(
                                cells: [
                                  DataCell(Text(DateParseUtils.formatDmy(e.date))),
                                  DataCell(Text(e.khataName, style: const TextStyle(fontWeight: FontWeight.w600))),
                                  DataCell(Text(e.machineNo, style: TextStyle(fontWeight: FontWeight.bold, color: accent))),
                                  DataCell(Text(e.shift)),
                                  DataCell(Text(e.operatorName)),
                                  DataCell(Text(e.frame.isEmpty ? '-' : e.frame)),
                                  DataCell(Text('${e.threadBreakCount}')),
                                  DataCell(Text(
                                    e.totalStitch > 0 ? NumberFormat.decimalPattern('en_IN').format(e.totalStitch) : '-',
                                    style: TextStyle(color: lowStitch ? AppTheme.dangerRed : null, fontWeight: FontWeight.w600),
                                  )),
                                  DataCell(Text(e.designNo.isEmpty ? '-' : e.designNo)),
                                  DataCell(Text(e.embTime)),
                                  DataCell(Text(e.isMeterMode ? 'M' : 'S')),
                                  DataCell(Text(e.itemType.isEmpty ? 'None' : e.itemType)),
                                  DataCell(Text(e.meter > 0 ? e.meter.toStringAsFixed(1) : '-')),
                                  DataCell(Text('${e.heads}')),
                                  DataCell(Text(CalculationEngine.formatRate(e.rate))),
                                  DataCell(Text('₹${e.finalAmount.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.successGreen))),
                                  DataCell(Text(e.isBreakdown ? 'OFF' : '-')),
                                  DataCell(Text(e.isSample ? 'SMP' : '-', style: TextStyle(color: e.isSample ? AppTheme.samplePurple : null))),
                                  DataCell(SizedBox(width: 110, child: Text(e.notes.isEmpty ? '-' : e.notes, overflow: TextOverflow.ellipsis))),
                                  DataCell(Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined, size: 17),
                                        onPressed: () => showDialog(context: context, builder: (_) => ProductionEntryDialog(existing: e)),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline, size: 17, color: AppTheme.dangerRed),
                                        onPressed: () async {
                                          await state.deleteEntry(e);
                                          if (context.mounted) AppSnackBar.showInfo(context, message: AppStrings.msgDeleted);
                                        },
                                      ),
                                    ],
                                  )),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                      ),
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
        if (_showFilters)
          Positioned(
            top: 56,
            right: 0,
            bottom: 0,
            width: 280,
            child: Material(
              elevation: 14,
              color: AppTheme.cardBg(context, prefs),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('Filters', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        const Spacer(),
                        IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _showFilters = false)),
                      ],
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
                      onChanged: (v) => setState(() => _machineFilter = v ?? AppStrings.allMachines),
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
                      onChanged: (v) => setState(() => _shiftFilter = v ?? AppStrings.shiftAll),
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
                      onChanged: (v) => setState(() => _sampleFilter = v ?? 'Real'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2015),
                          lastDate: DateTime(2050),
                          initialDateRange: _dateRange,
                        );
                        if (picked != null && mounted) setState(() => _dateRange = picked);
                      },
                      icon: const Icon(Icons.date_range_rounded, size: 16),
                      label: Text(_dateRange == null
                          ? 'All Dates'
                          : '${DateParseUtils.formatDmy(_dateRange!.start)} → ${DateParseUtils.formatDmy(_dateRange!.end)}'),
                    ),
                    const Spacer(),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => setState(() {
                          _khataFilter = AppStrings.allKhatas;
                          _machineFilter = AppStrings.allMachines;
                          _shiftFilter = AppStrings.shiftAll;
                          _operatorFilter = AppStrings.allOperators;
                          _sampleFilter = 'Real';
                          _dateRange = null;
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
      ],
    );
  }
}
