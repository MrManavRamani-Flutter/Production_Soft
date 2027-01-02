import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_formatters.dart';
import '../../core/utils/calculation_engine.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/utils/hotkey_catalog.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/utils/scroll_helper.dart';
import '../../core/widgets/app_date_field.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_pagination_bar.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/cloud_sync_badge.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../models/app_preferences.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';
import 'batch_matrix_screen.dart';
import 'production_entry_dialog.dart';

/// Full-width Excel-format production sheet with zero horizontal scroll,
/// index column (#), live rankings & operator attendance, filter-aware PDF export,
/// and collapsible right-side filter drawer.
class ProductionSheetScreen extends StatefulWidget {
  const ProductionSheetScreen({super.key});

  @override
  State<ProductionSheetScreen> createState() => _ProductionSheetScreenState();
}

class _ProductionSheetScreenState extends State<ProductionSheetScreen> {
  static final NumberFormat _intFmt = AppFormatters.intFmt;
  static final NumberFormat _amtFmt = AppFormatters.amtFmt;
  String _khataFilter = AppStrings.allKhatas;
  String _machineFilter = AppStrings.allMachines;
  String _shiftFilter = AppStrings.shiftAll;
  String _operatorFilter = AppStrings.allOperators;
  String _sampleFilter = 'Real'; // 'Real', 'Sample', 'All'
  PerformanceTier? _perfFilter;
  bool _singleDateMode = true;
  DateTime? _singleDate;
  DateTime? _fromDate;
  DateTime? _toDate;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _tableScroll = ScrollController();
  bool _showFilters = false;
  int _page = 1;
  int _rowsPerPage = 25;
  int? _selectedRowIndex;
  String _cachedFilterSig = '';
  List<ProductionEntry> _cachedFilteredRows = const [];
  String _cachedReportSig = '';
  ProductionAnalyticsReport? _cachedReport;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  Future<void> _deleteEntry(ProductionState state, ProductionEntry e) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete Entry?',
      message: 'Move ${e.machineNo} (${e.shift}) - ${DateParseUtils.formatDmy(e.date)} to Trash?',
      confirmLabel: 'Delete',
      confirmColor: AppTheme.dangerRed,
    );
    if (!ok) return;
    await state.deleteEntry(e);
    if (mounted) AppSnackBar.showInfo(context, message: AppStrings.msgDeleted);
  }

  ProductionAnalyticsReport _getReport(ProductionState state, List<ProductionEntry> rows) {
    final sig = '${state.revision}|${rows.length}|$_khataFilter|$_machineFilter|$_shiftFilter|$_operatorFilter|$_sampleFilter|$_perfFilter|$_singleDateMode|$_singleDate|$_fromDate|$_toDate|${_searchCtrl.text}';
    if (_cachedReport != null && _cachedReportSig == sig) return _cachedReport!;
    _cachedReportSig = sig;
    _cachedReport = ProductionAnalytics.analyze(
      rows,
      knownOperators: state.activeOperators.map((o) => o.name).toList(),
      sampleMode: _sampleFilter,
    );
    return _cachedReport!;
  }

  List<ProductionEntry> _filtered(ProductionState state) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final sig = '${state.revision}|$_khataFilter|$_machineFilter|$_shiftFilter|$_operatorFilter|$_sampleFilter|$_perfFilter|$_singleDateMode|$_singleDate|$_fromDate|$_toDate|$q';
    if (_cachedFilterSig == sig) return _cachedFilteredRows;
    final list = state.entries.where((e) {
      if (_khataFilter != AppStrings.allKhatas &&
          e.khataName.trim().toLowerCase() != _khataFilter.trim().toLowerCase()) {
        return false;
      }
      if (_machineFilter != AppStrings.allMachines) {
        final mKey = '${e.khataName.trim().toLowerCase()}::${e.machineNo.trim().toUpperCase()}';
        final fParts = _machineFilter.split('::');
        final fKey = fParts.length == 2
            ? '${fParts[0].trim().toLowerCase()}::${fParts[1].trim().toUpperCase()}'
            : _machineFilter.trim().toLowerCase();
        if (mKey != fKey) return false;
      }
      if (_shiftFilter != AppStrings.shiftAll &&
          e.shift.trim().toLowerCase() != _shiftFilter.trim().toLowerCase()) {
        return false;
      }
      if (_operatorFilter != AppStrings.allOperators &&
          e.operatorName.trim().toLowerCase() != _operatorFilter.trim().toLowerCase()) {
        return false;
      }
      if (_sampleFilter == 'Real' && e.isSample) return false;
      if (_sampleFilter == 'Sample' && !e.isSample) return false;
      if (_perfFilter != null) {
        if (e.isBreakdown || e.isSample || e.isMeterMode || e.totalStitch <= 0) return false;
        if (PerformanceClassifier.classify(e.totalStitch, state.prefs.lowStitchThreshold) != _perfFilter) {
          return false;
        }
      }
      final d = DateParseUtils.dateOnly(e.date);
      if (_singleDateMode) {
        if (_singleDate != null && !DateParseUtils.isSameDay(d, _singleDate!)) return false;
      } else {
        if (_fromDate != null && d.isBefore(DateParseUtils.dateOnly(_fromDate!))) return false;
        if (_toDate != null && d.isAfter(DateParseUtils.dateOnly(_toDate!))) return false;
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
    _cachedFilterSig = sig;
    _cachedFilteredRows = list;
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);

    if (_khataFilter != AppStrings.allKhatas &&
        !state.activeKhatas.any((k) => k.name == _khataFilter)) {
      _khataFilter = AppStrings.allKhatas;
      _machineFilter = AppStrings.allMachines;
    }
    if (_machineFilter != AppStrings.allMachines &&
        !state.machinesForKhata(_khataFilter).any((m) => '${m.khataName}::${m.machineNo}' == _machineFilter)) {
      _machineFilter = AppStrings.allMachines;
    }
    if (_operatorFilter != AppStrings.allOperators &&
        !state.activeOperators.any((o) => o.name == _operatorFilter)) {
      _operatorFilter = AppStrings.allOperators;
    }

    final rows = _filtered(state);

    final totalPages = _rowsPerPage <= 0 ? 1 : (rows.isEmpty ? 1 : ((rows.length - 1) ~/ _rowsPerPage) + 1);
    final safePage = _page.clamp(1, totalPages);
    final startIndex = _rowsPerPage <= 0 ? 0 : (safePage - 1) * _rowsPerPage;
    final paged = _rowsPerPage <= 0 ? rows : rows.skip(startIndex).take(_rowsPerPage).toList();

    int realCount = 0;
    int sampleCount = 0;
    int totalStitches = 0;
    double totalAmount = 0.0;
    for (final r in rows) {
      if (r.isSample) {
        sampleCount++;
        if (_sampleFilter == 'Sample') {
          totalStitches += r.totalStitch;
          totalAmount += r.finalAmount;
        }
      } else {
        realCount++;
        totalStitches += r.totalStitch;
        totalAmount += r.finalAmount;
      }
    }
    final report = _getReport(state, rows);

    final bindings = <ShortcutActivator, VoidCallback>{};
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.sheetDataEntry, () => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const BatchMatrixScreen()),
    ));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.sheetQuickAdd, () =>
        showDialog(context: context, builder: (_) => const ProductionEntryDialog()));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.sheetSearch, _searchFocus.requestFocus);
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.sheetFilters, () => setState(() => _showFilters = !_showFilters));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.sheetEditRow, () {
      if (!isEditableFocusActive() &&
          _selectedRowIndex != null &&
          _selectedRowIndex! < paged.length) {
        showDialog(context: context, builder: (_) => ProductionEntryDialog(existing: paged[_selectedRowIndex!]));
      }
    });

    return CallbackShortcuts(
      bindings: bindings,
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, ev) {
          if (ev is! KeyDownEvent) return KeyEventResult.ignored;
          if (ev.logicalKey == LogicalKeyboardKey.escape) {
            if (_showFilters) {
              setState(() => _showFilters = false);
              return KeyEventResult.handled;
            }
            if (_selectedRowIndex != null) {
              setState(() => _selectedRowIndex = null);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          }
          if (isEditableFocusActive()) {
            return KeyEventResult.ignored;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowDown && paged.isNotEmpty) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! + 1).clamp(0, paged.length - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowUp && paged.isNotEmpty) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! - 1).clamp(0, paged.length - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.delete &&
              _selectedRowIndex != null &&
              _selectedRowIndex! < paged.length) {
            _deleteEntry(state, paged[_selectedRowIndex!]);
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.pageUp && safePage > 1) {
            setState(() {
              _page = safePage - 1;
              _selectedRowIndex = null;
            });
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.pageDown && safePage < totalPages) {
            setState(() {
              _page = safePage + 1;
              _selectedRowIndex = null;
            });
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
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
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(AppStrings.btnAddProduction, style: TextStyle(fontSize: AppTheme.scaled(12, prefs))),
                        const SizedBox(width: 6),
                        ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.sheetDataEntry), prefs: prefs, inverted: true),
                      ],
                    ),
                    style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => showDialog(context: context, builder: (_) => const ProductionEntryDialog()),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(AppStrings.btnQuickAdd, style: TextStyle(fontSize: AppTheme.scaled(12, prefs))),
                        const SizedBox(width: 6),
                        ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.sheetQuickAdd), prefs: prefs),
                      ],
                    ),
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
                        _selectedRowIndex = null;
                      }),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: TextField(
                        controller: _searchCtrl,
                        focusNode: _searchFocus,
                        style: TextStyle(fontSize: AppTheme.scaled(12.5, prefs)),
                        onChanged: (_) => setState(() {
                          _page = 1;
                          _selectedRowIndex = null;
                        }),
                        decoration: InputDecoration(
                          hintText: 'Search M.No, Operator, D.No...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 16),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 16),
                                  onPressed: () => setState(() {
                                    _searchCtrl.clear();
                                    _page = 1;
                                    _selectedRowIndex = null;
                                  }),
                                )
                              : Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.sheetSearch), prefs: prefs)],
                                  ),
                                ),
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    onPressed: () => setState(() => _showFilters = !_showFilters),
                    icon: Icon(_showFilters ? Icons.chevron_right_rounded : Icons.tune_rounded, size: 16),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_showFilters ? AppStrings.btnHideFilters : AppStrings.btnFilters, style: TextStyle(fontSize: AppTheme.scaled(12, prefs))),
                        const SizedBox(width: 6),
                        ShortcutBadge(_showFilters ? 'Esc' : HotkeyCatalog.label(prefs, HotkeyCatalog.sheetFilters), prefs: prefs),
                      ],
                    ),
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
                  Text('Real Entries: $realCount', style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(12, prefs))),
                  Text('Total Stitch: ${_intFmt.format(totalStitches)}', style: TextStyle(fontWeight: FontWeight.w600, fontSize: AppTheme.scaled(12, prefs))),
                  Text('Total Amount: ₹${_amtFmt.format(totalAmount)}', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.successGreen, fontSize: AppTheme.scaled(12, prefs))),
                  Text('Avg Stitch: ${_intFmt.format(report.overallAvgStitch.round())}', style: TextStyle(fontWeight: FontWeight.w600, color: accent, fontSize: AppTheme.scaled(12, prefs))),
                  if (report.khataRanks.isNotEmpty)
                    Text('#1 Khata: ${report.khataRanks.first.khataName}', style: TextStyle(fontWeight: FontWeight.w600, color: AppTheme.warningAmber, fontSize: AppTheme.scaled(11.5, prefs))),
                  if (report.operatorRanks.isNotEmpty)
                    Text('#1 Op: ${report.operatorRanks.first.operatorName}', style: TextStyle(fontWeight: FontWeight.w600, color: AppTheme.infoBlue, fontSize: AppTheme.scaled(11.5, prefs))),
                  if (sampleCount > 0)
                    Text('Samples: $sampleCount', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.samplePurple, fontSize: AppTheme.scaled(12, prefs))),
                  ShortcutHintItem(keys: '↑/↓', label: 'Select', prefs: prefs),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.sheetEditRow), label: 'Edit', prefs: prefs),
                  ShortcutHintItem(keys: 'Del', label: 'Delete', prefs: prefs),
                ],
              ),
            ),
            // Full-width Excel-format Table (Zero Horizontal Scroll) + Drawer below Toolbar
            Expanded(
              child: Stack(
                children: [
                  Column(
                    children: [
                      Expanded(
                        child: paged.isEmpty
                            ? Center(child: Text(AppStrings.msgNoData, style: TextStyle(fontSize: AppTheme.scaled(13, prefs), color: AppTheme.textSecondary(context, prefs))))
                            : Column(
                                children: [
                                  _buildExcelHeader(context, prefs, border),
                                  Expanded(
                                    child: RepaintBoundary(
                                      child: ListView.builder(
                                        controller: _tableScroll,
                                        itemCount: paged.length,
                                        itemBuilder: (ctx, i) => RepaintBoundary(
                                          child: _buildExcelRow(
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
                        onPageChanged: (p) => setState(() {
                          _page = p;
                          _selectedRowIndex = null;
                        }),
                        onRowsPerPageChanged: (n) => setState(() {
                          _rowsPerPage = n;
                          _page = 1;
                          _selectedRowIndex = null;
                        }),
                      ),
                    ],
                  ),
                  if (_showFilters) _buildFilterDrawer(context, state, prefs, border),
                ],
              ),
            ),
          ],
        ),
      ),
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
    (AppStrings.colItem, 5, TextAlign.center),
    (AppStrings.colMeter, 4, TextAlign.right),
    (AppStrings.colHeads, 3, TextAlign.center),
    (AppStrings.colRate, 4, TextAlign.right),
    (AppStrings.colAmount, 7, TextAlign.right),
    (AppStrings.colOff, 3, TextAlign.center),
    (AppStrings.colSample, 3, TextAlign.center),
    (AppStrings.colNotes, 9, TextAlign.left),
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
    final isSelected = _selectedRowIndex == rowIdx;
    final bg = isSelected
        ? accent.withValues(alpha: 0.12)
        : (rowIdx.isEven ? Colors.transparent : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.35));
    final fs = AppTheme.scaled(11.5, prefs);

    Widget cell(String text, int flex, {TextAlign align = TextAlign.left, Color? color, FontWeight? weight, String? tooltip, bool wrapText = false}) {
      Widget child = Text(
        text,
        maxLines: wrapText ? null : 1,
        softWrap: wrapText,
        overflow: wrapText ? null : TextOverflow.ellipsis,
        textAlign: align,
        style: TextStyle(fontSize: fs, color: color, fontWeight: weight),
      );
      if (!wrapText && tooltip != null && tooltip.isNotEmpty && tooltip != '-') {
        child = Tooltip(message: tooltip, child: child);
      }
      return Expanded(
        flex: flex,
        child: Container(
          alignment: align == TextAlign.right
              ? Alignment.centerRight
              : (align == TextAlign.center ? Alignment.center : Alignment.centerLeft),
          padding: EdgeInsets.symmetric(horizontal: 4, vertical: wrapText ? 4 : 0),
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

    return InkWell(
      onTap: () => setState(() => _selectedRowIndex = rowIdx),
      child: Container(
        constraints: BoxConstraints(minHeight: AppTheme.rowHeight(prefs)),
        decoration: BoxDecoration(
          color: bg,
          border: isSelected ? Border(left: BorderSide(color: accent, width: 3)) : null,
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
            e.totalStitch > 0 ? _intFmt.format(e.totalStitch) : '-',
            6,
            align: TextAlign.right,
            color: (!e.isBreakdown && !e.isSample && !e.isMeterMode && e.totalStitch > 0)
                ? PerformanceClassifier.classify(e.totalStitch, prefs.lowStitchThreshold).color
                : null,
            weight: FontWeight.w600,
          ),
          cell(e.designNo.isEmpty ? '-' : e.designNo, 5, align: TextAlign.center),
          cell(e.embTime, 4, align: TextAlign.center),
          cell(e.itemType.isEmpty ? 'None' : e.itemType, 5, align: TextAlign.center),
          cell(e.meter > 0 ? e.meter.toStringAsFixed(1) : '-', 4, align: TextAlign.right),
          cell('${e.heads}', 3, align: TextAlign.center),
          cell(CalculationEngine.formatRate(e.rate), 4, align: TextAlign.right),
          cell('₹${e.finalAmount.toStringAsFixed(2)}', 7, align: TextAlign.right, color: AppTheme.successGreen, weight: FontWeight.bold),
          cell(e.isBreakdown ? 'OFF' : '-', 3, align: TextAlign.center, color: e.isBreakdown ? AppTheme.dangerRed : null),
          cell(e.isSample ? 'SMP' : '-', 3, align: TextAlign.center, color: e.isSample ? AppTheme.samplePurple : null),
          cell(e.notes.isEmpty ? '-' : e.notes, 9, wrapText: true),
          Expanded(
            flex: 5,
            child: Container(
              height: double.infinity,
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border.withValues(alpha: 0.5), width: 0.6))),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CloudSyncBadge(synced: isSyncedWithDrive(context, e.createdAt), size: 15),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      tooltip: AppStrings.btnEdit,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                      onPressed: () => showDialog(context: context, builder: (_) => ProductionEntryDialog(existing: e)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 15, color: AppTheme.dangerRed),
                      tooltip: '${AppStrings.btnDelete} (Del)',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                      onPressed: () => _deleteEntry(state, e),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    ),
    );
  }

  Widget _buildFilterDrawer(BuildContext context, ProductionState state, AppPreferences prefs, Color border) {
    return Positioned(
      top: 0,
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
                    _selectedRowIndex = null;
                  }),
                ),
                const SizedBox(height: 10),
                AppDropdown<String>(
                  label: AppStrings.colMachine,
                  value: _machineFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: AppStrings.allMachines, child: Text(AppStrings.allMachines)),
                    ...state.machinesForKhata(_khataFilter).map(
                          (m) => DropdownMenuItem(
                            value: '${m.khataName}::${m.machineNo}',
                            child: Text('${m.machineNo} (${m.khataName})'),
                          ),
                        ),
                  ],
                  onChanged: (v) => setState(() {
                    _machineFilter = v ?? AppStrings.allMachines;
                    _page = 1;
                    _selectedRowIndex = null;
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
                    _selectedRowIndex = null;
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
                    _selectedRowIndex = null;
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
                    _selectedRowIndex = null;
                  }),
                ),
                const SizedBox(height: 10),
                AppDropdown<PerformanceTier?>(
                  label: 'Performance (Green / Orange / Red)',
                  value: _perfFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All Performance Tiers')),
                    ...PerformanceTier.values.map((t) => DropdownMenuItem(value: t, child: Text(t.filterLabel))),
                  ],
                  onChanged: (v) => setState(() {
                    _perfFilter = v;
                    _page = 1;
                    _selectedRowIndex = null;
                  }),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    ChoiceChip(
                      label: Text('Single Date', style: TextStyle(fontSize: AppTheme.scaled(11, prefs))),
                      selected: _singleDateMode,
                      onSelected: (_) => setState(() {
                        _singleDateMode = true;
                        _page = 1;
                        _selectedRowIndex = null;
                      }),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text('Date Range', style: TextStyle(fontSize: AppTheme.scaled(11, prefs))),
                      selected: !_singleDateMode,
                      onSelected: (_) => setState(() {
                        _singleDateMode = false;
                        _page = 1;
                        _selectedRowIndex = null;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_singleDateMode) ...[
                  Text('Date (Type or Pick)', style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs), fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  AppDateField(
                    value: _singleDate,
                    prefs: prefs,
                    allowClear: true,
                    onChanged: (d) => setState(() {
                      _singleDate = d;
                      _page = 1;
                      _selectedRowIndex = null;
                    }),
                  ),
                ] else ...[
                  Text('From Date (Type or Pick)', style: TextStyle(fontSize: AppTheme.scaled(11.5, prefs), fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  AppDateField(
                    value: _fromDate,
                    prefs: prefs,
                    allowClear: true,
                    onChanged: (d) => setState(() {
                      _fromDate = d;
                      _page = 1;
                      _selectedRowIndex = null;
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
                      _selectedRowIndex = null;
                    }),
                  ),
                ],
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
                      _perfFilter = null;
                      _singleDate = null;
                      _fromDate = null;
                      _toDate = null;
                      _searchCtrl.clear();
                      _page = 1;
                      _selectedRowIndex = null;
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
