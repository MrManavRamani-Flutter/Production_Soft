import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/utils/hotkey_catalog.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/utils/rankings_pdf_builder.dart';
import '../../core/utils/scroll_helper.dart';
import '../../core/widgets/app_excel_table.dart';
import '../../models/app_preferences.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';
import '../masters/operator_detail_screen.dart';
import 'widgets/rankings_filter_bar.dart';

/// Dedicated Rankings & Operator Attendance screen with single clean Rank column,
/// user-selectable ranking calculation modes, customizable columns, and live PDF preview.
class RankingsScreen extends StatefulWidget {
  const RankingsScreen({super.key});

  @override
  State<RankingsScreen> createState() => _RankingsScreenState();
}

class _RankingsScreenState extends State<RankingsScreen> {
  String _khataFilter = AppStrings.allKhatas;
  String _machineFilter = AppStrings.allMachines;
  String _shiftFilter = AppStrings.shiftAll;
  String _operatorFilter = AppStrings.allOperators;
  String _sampleFilter = 'Real';
  bool _singleDateMode = true;
  DateTime? _singleDate;
  DateTime? _fromDate;
  DateTime? _toDate;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _tableScroll = ScrollController();
  int _tab = 0; // 0: Operator, 1: Day vs Night, 2: Khata, 3: Machine
  int? _selectedRowIndex;
  RankingCalcMode _calcMode = RankingCalcMode.totalStitch;
  PerformanceTier? _perfFilter;
  bool _khataWiseSeparate = false;

  static const List<RankingColumnSpec> _operatorCols = [
    RankingColumnSpec(id: 'rank', label: 'Rank', flex: 2, centerAlign: true, locked: true),
    RankingColumnSpec(id: 'perf', label: 'Perf', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'operator', label: 'Operator', flex: 5, locked: true),
    RankingColumnSpec(id: 'working_days', label: 'Working Days', flex: 3, centerAlign: true),
    RankingColumnSpec(id: 'day', label: 'Day', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'night', label: 'Night', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'shifts', label: 'Shifts', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'off', label: 'Off', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'total_stitch', label: 'Total Stitch', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'stitch_day', label: 'Stitch / Day', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'day_avg', label: 'Day Avg', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'night_avg', label: 'Night Avg', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'total_amount', label: 'Total Amount', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'day_rank', label: 'Day Rank', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'workday_rank', label: 'WorkDay Rank', flex: 3, centerAlign: true),
  ];

  late final Set<String> _enabledOpCols;

  @override
  void initState() {
    super.initState();
    final saved = context.read<ProductionState>().prefs.rankingFields;
    _enabledOpCols = Set<String>.from(
      saved.isNotEmpty ? saved : AppPreferences.defaultRankingFields,
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  List<String> _scopedKnownOperators(ProductionState state) {
    if (_operatorFilter != AppStrings.allOperators) return [_operatorFilter];
    return state.activeOperators.where((o) {
      if (_machineFilter != AppStrings.allMachines) {
        final parts = _machineFilter.split('::');
        if (parts.length == 2) return o.isAssignedTo(parts[0], parts[1]);
        return o.isAssignedTo(_khataFilter, _machineFilter);
      }
      if (_khataFilter != AppStrings.allKhatas) {
        final prefix = '${_khataFilter.trim().toLowerCase()}::';
        return o.assignedMachines.any((m) => m.trim().toLowerCase().startsWith(prefix));
      }
      return true;
    }).map((o) => o.name).toList();
  }

  List<ProductionEntry> _filtered(ProductionState state) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return state.entries.where((e) {
      if (_khataFilter != AppStrings.allKhatas && e.khataName != _khataFilter) return false;
      if (_machineFilter != AppStrings.allMachines) {
        final parts = _machineFilter.split('::');
        if (parts.length == 2) {
          if (e.khataName.trim().toLowerCase() != parts[0].trim().toLowerCase() ||
              e.machineNo.trim().toUpperCase() != parts[1].trim().toUpperCase()) {
            return false;
          }
        } else if (e.machineNo != _machineFilter) {
          return false;
        }
      }
      if (_shiftFilter != AppStrings.shiftAll && e.shift != _shiftFilter) return false;
      if (_operatorFilter != AppStrings.allOperators && e.operatorName != _operatorFilter) return false;
      if (_sampleFilter == 'Real' && e.isSample) return false;
      if (_sampleFilter == 'Sample' && !e.isSample) return false;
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
            e.designNo.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  void _resetFilters() {
    setState(() {
      _khataFilter = AppStrings.allKhatas;
      _machineFilter = AppStrings.allMachines;
      _shiftFilter = AppStrings.shiftAll;
      _operatorFilter = AppStrings.allOperators;
      _sampleFilter = 'Real';
      _perfFilter = null;
      _khataWiseSeparate = false;
      _singleDate = null;
      _fromDate = null;
      _toDate = null;
      _searchCtrl.clear();
      _selectedRowIndex = null;
    });
  }

  String _filterSummary() {
    final parts = <String>[
      if (_khataFilter != AppStrings.allKhatas) 'Khata: $_khataFilter',
      if (_machineFilter != AppStrings.allMachines) 'Machine: $_machineFilter',
      if (_shiftFilter != AppStrings.shiftAll) 'Shift: $_shiftFilter',
      if (_operatorFilter != AppStrings.allOperators) 'Operator: $_operatorFilter',
      'Type: $_sampleFilter',
      if (_perfFilter != null) 'Perf: ${_perfFilter!.filterLabel}',
      if (_khataWiseSeparate && _tab == 0) 'Khata-wise',
      if (_singleDateMode && _singleDate != null) 'Date: ${DateParseUtils.formatDmy(_singleDate!)}',
      if (!_singleDateMode && (_fromDate != null || _toDate != null))
        'Date: ${_fromDate != null ? DateParseUtils.formatDmy(_fromDate!) : '...'}–${_toDate != null ? DateParseUtils.formatDmy(_toDate!) : '...'}',
      if (_searchCtrl.text.trim().isNotEmpty) 'Search: "${_searchCtrl.text.trim()}"',
    ];
    return parts.join(' • ');
  }

  Future<void> _openFieldsDialog(ProductionState state, AppPreferences prefs) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(ctx),
          },
          child: AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.view_column_rounded),
                SizedBox(width: 8),
                Text('Customize Operator Ranking Fields'),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: _operatorCols.map((col) {
                  final checked = _enabledOpCols.contains(col.id);
                  return SizedBox(
                    width: 195,
                    child: CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(col.label, style: TextStyle(fontSize: AppTheme.scaled(12.5, prefs))),
                      value: checked,
                      onChanged: col.locked
                          ? null
                          : (v) {
                              setDlg(() {
                                if (v == true) {
                                  _enabledOpCols.add(col.id);
                                } else {
                                  _enabledOpCols.remove(col.id);
                                }
                              });
                              setState(() {});
                              state.updatePreferences(state.prefs.copyWith(rankingFields: _enabledOpCols.toList()));
                            },
                    ),
                  );
                }).toList(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  setDlg(() {
                    _enabledOpCols
                      ..clear()
                      ..addAll(AppPreferences.defaultRankingFields);
                  });
                  setState(() {});
                  state.updatePreferences(state.prefs.copyWith(rankingFields: _enabledOpCols.toList()));
                },
                child: const Text('Reset Defaults'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done (Esc)'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPdfPreview(ProductionAnalyticsReport report, List<ProductionEntry> filteredEntries, AppPreferences prefs) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    final amtFmt = NumberFormat('#,##,##0.00');
    final activeCols = _operatorCols.where((c) => _enabledOpCols.contains(c.id)).toList();

    late final String title;
    late final List<String> headers;
    late final List<bool> rightAligns;
    late final List<List<String>> pdfRows;

    switch (_tab) {
      case 0:
        if (_khataWiseSeparate) {
          title = 'Operator Rankings (Khata-wise)';
          headers = ['Khata', ...activeCols.map((c) => c.label)];
          rightAligns = [false, ...activeCols.map((c) => c.rightAlign)];
          final byKhata = <String, List<ProductionEntry>>{};
          for (final e in filteredEntries) {
            byKhata.putIfAbsent(e.khataName, () => []).add(e);
          }
          pdfRows = [];
          for (final entry in byKhata.entries) {
            final kReport = ProductionAnalytics.analyze(entry.value, sampleMode: _sampleFilter);
            final kOps = _applyOpFilters(kReport.operatorRanks, prefs.lowStitchThreshold);
            for (int i = 0; i < kOps.length; i++) {
              pdfRows.add([
                entry.key,
                ...activeCols.map((c) => _opCellValue(kOps[i], i + 1, c.id, fmt, amtFmt, prefs.lowStitchThreshold, forPdf: true)),
              ]);
            }
          }
        } else {
          title = 'Operator Rankings & Attendance';
          final sorted = _applyOpFilters(report.operatorRanks, prefs.lowStitchThreshold);
          headers = activeCols.map((c) => c.label).toList();
          rightAligns = activeCols.map((c) => c.rightAlign).toList();
          pdfRows = [
            for (int i = 0; i < sorted.length; i++)
              activeCols.map((c) => _opCellValue(sorted[i], i + 1, c.id, fmt, amtFmt, prefs.lowStitchThreshold, forPdf: true)).toList(),
          ];
        }
        break;
      case 1:
        title = 'Day vs Night Shift Summary';
        headers = ['Rank', 'Shift', 'Entries', 'Off', 'Top Operator', 'Total Stitch', 'Avg Stitch', 'Total Amount'];
        rightAligns = [false, false, false, false, false, true, true, true];
        pdfRows = report.shiftRanks
            .map((r) => ['#${r.rank}', r.shift, '${r.entries}', '${r.offCount}', r.topOperator, fmt.format(r.totalStitch), fmt.format(r.avgStitch.round()), 'Rs.${amtFmt.format(r.totalAmount)}'])
            .toList();
        break;
      case 2:
        title = 'Khata-wise Rankings';
        headers = ['Rank', 'Khata', 'Entries', 'Off', 'Total Stitch', 'Avg Stitch', 'Total Amount'];
        rightAligns = [false, false, false, false, true, true, true];
        pdfRows = report.khataRanks
            .map((r) => ['#${r.rank}', r.khataName, '${r.entries}', '${r.offCount}', fmt.format(r.totalStitch), fmt.format(r.avgStitch.round()), 'Rs.${amtFmt.format(r.totalAmount)}'])
            .toList();
        break;
      default:
        title = 'Machine-wise Rankings';
        headers = ['Rank', 'Khata', 'M.No', 'Entries', 'Total Stitch', 'Avg Stitch', 'Total Amount'];
        rightAligns = [false, false, false, false, true, true, true];
        pdfRows = report.machineRanks
            .map((r) => ['#${r.rank}', r.khataName, r.machineNo, '${r.entries}', fmt.format(r.totalStitch), fmt.format(r.avgStitch.round()), 'Rs.${amtFmt.format(r.totalAmount)}'])
            .toList();
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 980,
          height: 680,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    const Icon(Icons.picture_as_pdf_rounded),
                    const SizedBox(width: 8),
                    Expanded(child: Text('$title — Live PDF Preview', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
                    TextButton.icon(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('Close (Esc)'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: PdfPreview(
                  canChangeOrientation: false,
                  canChangePageFormat: false,
                  pdfFileName: 'ProductionPulse_${title.replaceAll(' ', '_')}.pdf',
                  build: (_) => RankingsPdfBuilder.build(
                    title: title,
                    periodLabel: report.periodLabel,
                    filterSummary: _filterSummary(),
                    calcMode: _calcMode,
                    prefs: prefs,
                    headers: headers,
                    rows: pdfRows,
                    rightAligns: rightAligns,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<OperatorAttendanceRank> _applyOpFilters(List<OperatorAttendanceRank> input, int lowThreshold) {
    var list = RankingsPdfBuilder.sortOperators(input, _calcMode);
    if (_perfFilter != null) {
      list = list
          .where((r) => PerformanceClassifier.classify(r.avgStitchPerDay, lowThreshold) == _perfFilter)
          .toList();
    }
    return list;
  }

  String _opCellValue(
    OperatorAttendanceRank r,
    int displayRank,
    String colId,
    NumberFormat fmt,
    NumberFormat amtFmt,
    int lowThreshold, {
    bool forPdf = false,
  }) {
    return switch (colId) {
      'rank' => '#$displayRank',
      'perf' => PerformanceClassifier.classify(r.avgStitchPerDay, lowThreshold).shortLabel,
      'operator' => r.operatorName,
      'working_days' => '${r.presentDays}',
      'day' => '${r.dayShifts}',
      'night' => '${r.nightShifts}',
      'shifts' => '${r.totalShifts}',
      'off' => '${r.offCount}',
      'total_stitch' => fmt.format(r.totalStitch),
      'stitch_day' => fmt.format(r.avgStitchPerDay.round()),
      'day_avg' => fmt.format(r.dayAvgStitch.round()),
      'night_avg' => fmt.format(r.nightAvgStitch.round()),
      'total_amount' => '${forPdf ? 'Rs.' : '₹'}${amtFmt.format(r.totalAmount)}',
      'day_rank' => '#${r.dayAvgRank}',
      'workday_rank' => '#${r.workingDayAvgRank}',
      _ => '',
    };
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
    final report = ProductionAnalytics.analyze(
      rows,
      knownOperators: _scopedKnownOperators(state),
      sampleMode: _sampleFilter,
    );
    final sortedOps = _applyOpFilters(report.operatorRanks, prefs.lowStitchThreshold);
    final fmt = NumberFormat.decimalPattern('en_IN');

    final activeCount = switch (_tab) {
      0 => sortedOps.length,
      1 => report.shiftRanks.length,
      2 => report.khataRanks.length,
      _ => report.machineRanks.length,
    };
    if (_selectedRowIndex != null && _selectedRowIndex! >= activeCount) {
      _selectedRowIndex = activeCount > 0 ? activeCount - 1 : null;
    }

    final bindings = <ShortcutActivator, VoidCallback>{};
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.rankingsPdf, () => _openPdfPreview(report, rows, prefs));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.rankingsSearch, _searchFocus.requestFocus);
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.rankingsFields, () => _openFieldsDialog(state, prefs));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.rankingsReset, _resetFilters);

    return CallbackShortcuts(
      bindings: bindings,
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, ev) {
          if (ev is! KeyDownEvent || _searchFocus.hasFocus) return KeyEventResult.ignored;
          if (ev.logicalKey == LogicalKeyboardKey.arrowDown &&
              activeCount > 0 &&
              !(_tab == 0 && _khataWiseSeparate)) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! + 1).clamp(0, activeCount - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowUp &&
              activeCount > 0 &&
              !(_tab == 0 && _khataWiseSeparate)) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! - 1).clamp(0, activeCount - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          if ((ev.logicalKey == LogicalKeyboardKey.enter || ev.logicalKey == LogicalKeyboardKey.numpadEnter) &&
              _tab == 0 &&
              !_khataWiseSeparate &&
              _selectedRowIndex != null &&
              _selectedRowIndex! < sortedOps.length) {
            final focused = FocusManager.instance.primaryFocus?.context?.widget;
            if (focused is ButtonStyleButton || focused is IconButton) return KeyEventResult.ignored;
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => OperatorDetailScreen(operatorName: sortedOps[_selectedRowIndex!].operatorName)),
            );
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.escape) {
            if (_searchCtrl.text.isNotEmpty) {
              setState(() {
                _searchCtrl.clear();
                _selectedRowIndex = null;
              });
              return KeyEventResult.handled;
            }
            if (_selectedRowIndex != null) {
              setState(() => _selectedRowIndex = null);
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: Column(
        children: [
          RankingsFilterBar(
            state: state,
            prefs: prefs,
            accent: accent,
            border: border,
            tab: _tab,
            khataFilter: _khataFilter,
            machineFilter: _machineFilter,
            shiftFilter: _shiftFilter,
            operatorFilter: _operatorFilter,
            sampleFilter: _sampleFilter,
            calcMode: _calcMode,
            perfFilter: _perfFilter,
            khataWiseSeparate: _khataWiseSeparate,
            singleDateMode: _singleDateMode,
            singleDate: _singleDate,
            fromDate: _fromDate,
            toDate: _toDate,
            searchCtrl: _searchCtrl,
            searchFocus: _searchFocus,
            enabledFieldCount: _enabledOpCols.length,
            onKhataChanged: (v) => setState(() {
              _khataFilter = v;
              _machineFilter = AppStrings.allMachines;
              _selectedRowIndex = null;
            }),
            onMachineChanged: (v) => setState(() {
              _machineFilter = v;
              _selectedRowIndex = null;
            }),
            onShiftChanged: (v) => setState(() {
              _shiftFilter = v;
              _selectedRowIndex = null;
            }),
            onOperatorChanged: (v) => setState(() {
              _operatorFilter = v;
              _selectedRowIndex = null;
            }),
            onSampleChanged: (v) => setState(() {
              _sampleFilter = v;
              _selectedRowIndex = null;
            }),
            onCalcModeChanged: (v) => setState(() {
              _calcMode = v;
              _selectedRowIndex = null;
            }),
            onPerfChanged: (v) => setState(() {
              _perfFilter = v;
              _selectedRowIndex = null;
            }),
            onKhataWiseChanged: (v) => setState(() {
              _khataWiseSeparate = v;
              _selectedRowIndex = null;
            }),
            onSingleDateModeChanged: (v) => setState(() {
              _singleDateMode = v;
              _selectedRowIndex = null;
            }),
            onSingleDateChanged: (d) => setState(() {
              _singleDate = d;
              _selectedRowIndex = null;
            }),
            onFromDateChanged: (d) => setState(() {
              _fromDate = d;
              _selectedRowIndex = null;
            }),
            onToDateChanged: (d) => setState(() {
              _toDate = d;
              _selectedRowIndex = null;
            }),
            onSearchChanged: () => setState(() => _selectedRowIndex = null),
            onClearSearch: () => setState(() {
              _searchCtrl.clear();
              _selectedRowIndex = null;
            }),
            onOpenFields: () => _openFieldsDialog(state, prefs),
            onOpenPdf: () => _openPdfPreview(report, rows, prefs),
            onReset: _resetFilters,
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: AppTheme.surfaceSubtle(context, prefs),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppKpiChip('Period: ${report.periodLabel}', accent),
                AppKpiChip('Overall Avg Stitch: ${fmt.format(report.overallAvgStitch.round())}', AppTheme.infoBlue),
                if (sortedOps.isNotEmpty)
                  AppKpiChip('#1 (${_calcMode.label}): ${sortedOps.first.operatorName}', AppTheme.warningAmber),
                if (report.khataRanks.isNotEmpty)
                  AppKpiChip('#1 Khata: ${report.khataRanks.first.khataName}', AppTheme.successGreen),
                const SizedBox(width: 8),
                SegmentedButton<int>(
                  segments: [
                    ButtonSegment(value: 0, label: Text('Operators (${sortedOps.length})')),
                    const ButtonSegment(value: 1, label: Text('Day vs Night')),
                    ButtonSegment(value: 2, label: Text('Khatas (${report.khataRanks.length})')),
                    ButtonSegment(value: 3, label: Text('Machines (${report.machineRanks.length})')),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (v) => setState(() {
                    _tab = v.first;
                    _selectedRowIndex = null;
                  }),
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.06),
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                Text(
                  'Ranking by ${_calcMode.label}: ${switch (_calcMode) {
                    RankingCalcMode.totalStitch => 'Highest total stitches across selected period',
                    RankingCalcMode.workDayAvg => 'Total Stitch ÷ Working Days (daily consistency)',
                    RankingCalcMode.dayAvg => 'Day Shift Stitch ÷ Day Shifts',
                    RankingCalcMode.nightAvg => 'Night Shift Stitch ÷ Night Shifts',
                    RankingCalcMode.totalAmount => 'Highest earned amount (Rs.)',
                    RankingCalcMode.totalShifts => 'Most shifts worked (Day + Night)',
                  }}',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: accent),
                ),
                Text(
                  PerformanceClassifier.legendText(prefs.lowStitchThreshold),
                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, prefs)),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, prefs),
                border: Border.all(color: border),
                borderRadius: BorderRadius.circular(prefs.borderRadius),
              ),
              child: switch (_tab) {
                0 => _khataWiseSeparate
                    ? _buildKhataWiseOperatorTables(context, rows, prefs, border, accent)
                    : _buildOperatorTable(context, sortedOps, prefs, border, accent),
                1 => _buildShiftTable(context, report.shiftRanks, prefs, border, accent),
                2 => _buildKhataTable(context, report.khataRanks, prefs, border, accent),
                _ => _buildMachineTable(context, report.machineRanks, prefs, border, accent),
              },
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildKhataWiseOperatorTables(BuildContext context, List<ProductionEntry> entries, AppPreferences prefs, Color border, Color accent) {
    final byKhata = <String, List<ProductionEntry>>{};
    for (final e in entries) {
      byKhata.putIfAbsent(e.khataName, () => []).add(e);
    }
    final groups = <({String khata, List<OperatorAttendanceRank> ops})>[];
    for (final entry in byKhata.entries) {
      final kReport = ProductionAnalytics.analyze(entry.value, sampleMode: _sampleFilter);
      final kOps = _applyOpFilters(kReport.operatorRanks, prefs.lowStitchThreshold);
      if (kOps.isNotEmpty) groups.add((khata: entry.key, ops: kOps));
    }
    if (groups.isEmpty) {
      return const Center(child: Text('No operator data for active filters.'));
    }
    return ListView(
      padding: const EdgeInsets.all(8),
      children: groups.map((g) {
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(prefs.borderRadius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                color: accent.withValues(alpha: 0.12),
                child: Text(
                  '${g.khata} (${g.ops.length} operators)',
                  style: TextStyle(fontWeight: FontWeight.bold, color: accent, fontSize: 13),
                ),
              ),
              SizedBox(
                height: (g.ops.length * AppTheme.rowHeight(prefs)) + AppTheme.rowHeight(prefs) + 4,
                child: _buildOperatorTable(context, g.ops, prefs, border, accent),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildOperatorTable(BuildContext context, List<OperatorAttendanceRank> rows, AppPreferences prefs, Color border, Color accent) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    final amtFmt = NumberFormat('#,##,##0.00');
    final activeCols = _operatorCols.where((c) => _enabledOpCols.contains(c.id)).toList();

    return Column(
      children: [
        AppExcelHeader(
          columns: activeCols
              .map((c) => ExcelColumnDef(c.label, c.flex, c.rightAlign ? TextAlign.right : (c.centerAlign ? TextAlign.center : TextAlign.left)))
              .toList(),
          prefs: prefs,
          border: border,
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No operator data for active filters.'))
              : ListView.builder(
                  controller: _khataWiseSeparate ? null : _tableScroll,
                  itemExtent: AppTheme.rowHeight(prefs),
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    final displayRank = i + 1;
                    final tier = PerformanceClassifier.classify(r.avgStitchPerDay, prefs.lowStitchThreshold);
                    return AppExcelRow(
                      index: i,
                      prefs: prefs,
                      border: border,
                      selected: !_khataWiseSeparate && _selectedRowIndex == i,
                      onTap: () {
                        if (!_khataWiseSeparate) setState(() => _selectedRowIndex = i);
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => OperatorDetailScreen(operatorName: r.operatorName)),
                        );
                      },
                      cells: activeCols.map((c) {
                        final text = _opCellValue(r, displayRank, c.id, fmt, amtFmt, prefs.lowStitchThreshold);
                        Color? color;
                        if (c.id == 'rank' && displayRank <= 3) color = AppTheme.warningAmber;
                        if (c.id == 'perf') color = tier.color;
                        if (c.id == 'operator' || c.id == 'working_days') color = AppTheme.infoBlue;
                        if (c.id == 'off' && r.offCount > 0) color = AppTheme.dangerRed;
                        if (c.id == 'stitch_day') color = tier.color;
                        if (c.id == 'total_amount') color = AppTheme.successGreen;
                        return ExcelCellData(
                          text,
                          c.flex,
                          align: c.rightAlign ? TextAlign.right : (c.centerAlign ? TextAlign.center : TextAlign.left),
                          color: color,
                        );
                      }).toList(),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildShiftTable(BuildContext context, List<ShiftSummary> rows, AppPreferences prefs, Color border, Color accent) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    return Column(
      children: [
        AppExcelHeader(
          columns: const [
            ExcelColumnDef('Rank', 2, TextAlign.center),
            ExcelColumnDef('Shift', 3, TextAlign.left),
            ExcelColumnDef('Entries', 3, TextAlign.center),
            ExcelColumnDef('Off', 2, TextAlign.center),
            ExcelColumnDef('Top Operator', 5, TextAlign.left),
            ExcelColumnDef('Total Stitch', 4, TextAlign.right),
            ExcelColumnDef('Avg Stitch', 4, TextAlign.right),
            ExcelColumnDef('Total Amount', 4, TextAlign.right),
          ],
          prefs: prefs,
          border: border,
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No shift data for active filters.'))
              : ListView.builder(
            controller: _tableScroll,
            itemExtent: AppTheme.rowHeight(prefs),
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return AppExcelRow(
                index: i,
                prefs: prefs,
                border: border,
                selected: _selectedRowIndex == i,
                onTap: () => setState(() => _selectedRowIndex = i),
                cells: [
                  ExcelCellData('#${r.rank}', 2, align: TextAlign.center, color: r.rank == 1 ? AppTheme.warningAmber : null),
                  ExcelCellData(r.shift, 3, color: accent),
                  ExcelCellData('${r.entries}', 3, align: TextAlign.center),
                  ExcelCellData('${r.offCount}', 2, align: TextAlign.center, color: r.offCount > 0 ? AppTheme.dangerRed : null),
                  ExcelCellData(r.topOperator, 5),
                  ExcelCellData(fmt.format(r.totalStitch), 4, align: TextAlign.right),
                  ExcelCellData(fmt.format(r.avgStitch.round()), 4, align: TextAlign.right),
                  ExcelCellData('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 4, align: TextAlign.right, color: AppTheme.successGreen),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildKhataTable(BuildContext context, List<KhataRank> rows, AppPreferences prefs, Color border, Color accent) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    return Column(
      children: [
        AppExcelHeader(
          columns: const [
            ExcelColumnDef('Rank', 2, TextAlign.center),
            ExcelColumnDef('Khata', 5, TextAlign.left),
            ExcelColumnDef('Entries', 3, TextAlign.center),
            ExcelColumnDef('Off', 2, TextAlign.center),
            ExcelColumnDef('Total Stitch', 4, TextAlign.right),
            ExcelColumnDef('Avg Stitch', 4, TextAlign.right),
            ExcelColumnDef('Total Amount', 4, TextAlign.right),
          ],
          prefs: prefs,
          border: border,
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No Khata data for active filters.'))
              : ListView.builder(
            controller: _tableScroll,
            itemExtent: AppTheme.rowHeight(prefs),
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return AppExcelRow(
                index: i,
                prefs: prefs,
                border: border,
                selected: _selectedRowIndex == i,
                onTap: () => setState(() => _selectedRowIndex = i),
                cells: [
                  ExcelCellData('#${r.rank}', 2, align: TextAlign.center, color: r.rank == 1 ? AppTheme.warningAmber : null),
                  ExcelCellData(r.khataName, 5),
                  ExcelCellData('${r.entries}', 3, align: TextAlign.center),
                  ExcelCellData('${r.offCount}', 2, align: TextAlign.center, color: r.offCount > 0 ? AppTheme.dangerRed : null),
                  ExcelCellData(fmt.format(r.totalStitch), 4, align: TextAlign.right),
                  ExcelCellData(fmt.format(r.avgStitch.round()), 4, align: TextAlign.right),
                  ExcelCellData('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 4, align: TextAlign.right, color: AppTheme.successGreen),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMachineTable(BuildContext context, List<MachineRank> rows, AppPreferences prefs, Color border, Color accent) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    return Column(
      children: [
        AppExcelHeader(
          columns: const [
            ExcelColumnDef('Rank', 2, TextAlign.center),
            ExcelColumnDef('Khata', 4, TextAlign.left),
            ExcelColumnDef('M.No', 3, TextAlign.center),
            ExcelColumnDef('Entries', 3, TextAlign.center),
            ExcelColumnDef('Total Stitch', 4, TextAlign.right),
            ExcelColumnDef('Avg Stitch', 4, TextAlign.right),
            ExcelColumnDef('Total Amount', 4, TextAlign.right),
          ],
          prefs: prefs,
          border: border,
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No machine data for active filters.'))
              : ListView.builder(
            controller: _tableScroll,
            itemExtent: AppTheme.rowHeight(prefs),
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return AppExcelRow(
                index: i,
                prefs: prefs,
                border: border,
                selected: _selectedRowIndex == i,
                onTap: () => setState(() => _selectedRowIndex = i),
                cells: [
                  ExcelCellData('#${r.rank}', 2, align: TextAlign.center, color: r.rank <= 3 ? AppTheme.warningAmber : null),
                  ExcelCellData(r.khataName, 4),
                  ExcelCellData(r.machineNo, 3, align: TextAlign.center, color: accent),
                  ExcelCellData('${r.entries}', 3, align: TextAlign.center),
                  ExcelCellData(fmt.format(r.totalStitch), 4, align: TextAlign.right),
                  ExcelCellData(fmt.format(r.avgStitch.round()), 4, align: TextAlign.right),
                  ExcelCellData('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 4, align: TextAlign.right, color: AppTheme.successGreen),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
