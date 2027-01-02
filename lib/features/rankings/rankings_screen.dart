import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_formatters.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/utils/hotkey_catalog.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/utils/rankings_pdf_builder.dart';
import '../../core/utils/scroll_helper.dart';
import '../../core/widgets/app_excel_table.dart';
import '../../core/widgets/app_pdf_viewer.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../models/app_preferences.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';
import '../masters/operator_detail_screen.dart';
import 'widgets/rankings_filter_bar.dart';
import 'widgets/rankings_summary_tables.dart';

typedef _RankingsPdfJob = ({
  String title,
  String periodLabel,
  String filterSummary,
  RankingCalcMode calcMode,
  AppPreferences prefs,
  List<String> headers,
  List<List<String>> rows,
  List<bool> rightAligns,
  List<({String title, List<List<String>> rows})>? sections,
});

Future<Uint8List> _runRankingsPdfIsolate(_RankingsPdfJob job) => RankingsPdfBuilder.build(
      title: job.title,
      periodLabel: job.periodLabel,
      filterSummary: job.filterSummary,
      calcMode: job.calcMode,
      prefs: job.prefs,
      headers: job.headers,
      rows: job.rows,
      rightAligns: job.rightAligns,
      sections: job.sections,
    );

/// Dedicated Rankings & Operator Attendance screen with single clean Rank column,
/// user-selectable ranking calculation modes, customizable columns, and live PDF preview.
class RankingsScreen extends StatefulWidget {
  const RankingsScreen({super.key});

  @override
  State<RankingsScreen> createState() => _RankingsScreenState();
}

class _RankingsScreenState extends State<RankingsScreen> {
  static final NumberFormat _intFmt = AppFormatters.intFmt;
  static final NumberFormat _amtFmt = AppFormatters.amtFmt;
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
  bool _machineWiseOperators = false;
  String _groupBy = 'none'; // 'none' | 'khata' | 'machine'

  String _cachedAnalysisSig = '';
  List<ProductionEntry> _cachedRows = const [];
  ProductionAnalyticsReport? _cachedReport;
  String _cachedSortedSig = '';
  List<OperatorAttendanceRank> _cachedSortedOps = const [];
  String _cachedGroupedSig = '';
  List<({String label, List<OperatorAttendanceRank> ops})> _cachedGroupedOps = const [];

  static const List<RankingColumnSpec> _operatorCols = [
    RankingColumnSpec(id: 'rank', label: 'St.#', flex: 2, centerAlign: true, locked: true),
    RankingColumnSpec(id: 'amt_rank', label: 'Amt.#', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'perf', label: 'Perf', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'operator', label: 'Operator', flex: 5, locked: true),
    RankingColumnSpec(id: 'khata', label: 'Khata', flex: 3, centerAlign: true),
    RankingColumnSpec(id: 'machine', label: 'M.No', flex: 4, centerAlign: true),
    RankingColumnSpec(id: 'working_days', label: 'Days', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'day', label: 'Day', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'night', label: 'Night', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'shifts', label: 'Shifts', flex: 3, centerAlign: true),
    RankingColumnSpec(id: 'off', label: 'Off', flex: 2, centerAlign: true),
    RankingColumnSpec(id: 'total_stitch', label: 'Total Stitch', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'stitch_day', label: 'Stitch/Day', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'day_avg', label: 'Day Avg', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'night_avg', label: 'Night Avg', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'total_amount', label: 'Total Amount', flex: 4, rightAlign: true),
    RankingColumnSpec(id: 'day_rank', label: 'Day Rank', flex: 3, centerAlign: true),
    RankingColumnSpec(id: 'workday_rank', label: 'Work Rank', flex: 3, centerAlign: true),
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

  bool get _hasNarrowingFilter =>
      _shiftFilter != AppStrings.shiftAll ||
      _sampleFilter != 'Real' ||
      (_singleDateMode ? _singleDate != null : (_fromDate != null || _toDate != null)) ||
      _searchCtrl.text.trim().isNotEmpty;

  List<String> _scopedKnownOperators(ProductionState state) {
    if (_hasNarrowingFilter) return const [];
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
    final khataTarget = _khataFilter.trim().toLowerCase();
    final opTarget = _operatorFilter.trim().toLowerCase();
    return state.entries.where((e) {
      if (_khataFilter != AppStrings.allKhatas && e.khataName.trim().toLowerCase() != khataTarget) return false;
      if (_machineFilter != AppStrings.allMachines) {
        final parts = _machineFilter.split('::');
        if (parts.length == 2) {
          if (e.khataName.trim().toLowerCase() != parts[0].trim().toLowerCase() ||
              e.machineNo.trim().toUpperCase() != parts[1].trim().toUpperCase()) {
            return false;
          }
        } else if (e.machineNo.trim().toUpperCase() != _machineFilter.trim().toUpperCase()) {
          return false;
        }
      }
      if (_shiftFilter != AppStrings.shiftAll &&
          e.shift.trim().toLowerCase() != _shiftFilter.trim().toLowerCase()) {
        return false;
      }
      if (_operatorFilter != AppStrings.allOperators && e.operatorName.trim().toLowerCase() != opTarget) return false;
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

  Map<String, List<String>> _scopedOperatorMachines(ProductionState state) {
    if (_hasNarrowingFilter) return const {};
    final out = <String, List<String>>{};
    for (final o in state.activeOperators) {
      if (_operatorFilter != AppStrings.allOperators &&
          o.name.trim().toUpperCase() != _operatorFilter.trim().toUpperCase()) {
        continue;
      }
      final list = o.assignedMachines.where((raw) {
        final parts = raw.split('::');
        if (parts.length != 2) return false;
        if (_machineFilter != AppStrings.allMachines) {
          final mParts = _machineFilter.split('::');
          if (mParts.length == 2) {
            return parts[0].trim().toLowerCase() == mParts[0].trim().toLowerCase() &&
                parts[1].trim().toUpperCase() == mParts[1].trim().toUpperCase();
          }
          return parts[1].trim().toUpperCase() == _machineFilter.trim().toUpperCase();
        }
        if (_khataFilter != AppStrings.allKhatas) {
          return parts[0].trim().toLowerCase() == _khataFilter.trim().toLowerCase();
        }
        return true;
      }).toList();
      out[o.name.trim().toUpperCase()] = list;
    }
    return out;
  }

  void _resetFilters() {
    setState(() {
      _khataFilter = AppStrings.allKhatas;
      _machineFilter = AppStrings.allMachines;
      _shiftFilter = AppStrings.shiftAll;
      _operatorFilter = AppStrings.allOperators;
      _sampleFilter = 'Real';
      _perfFilter = null;
      _machineWiseOperators = false;
      _groupBy = 'none';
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
      if (_tab == 0 && _machineWiseOperators) 'Mode: Op + Machine',
      if (_tab == 0 && _groupBy != 'none') 'Group: ${_groupBy == 'khata' ? 'Khata-wise' : 'Machine-wise'}',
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

  List<RankingColumnSpec> _activeOperatorCols({bool forMachineGroup = false, bool forKhataGroup = false}) {
    return _operatorCols.where((c) {
      if (forMachineGroup && (c.id == 'machine' || c.id == 'khata')) return false;
      if (forKhataGroup && c.id == 'khata') return false;
      if (_machineWiseOperators && (c.id == 'machine' || c.id == 'khata')) return true;
      return _enabledOpCols.contains(c.id);
    }).toList();
  }

  void _openPdfPreview(ProductionAnalyticsReport report, List<ProductionEntry> filteredEntries, AppPreferences prefs) {
    final fmt = _intFmt;
    final amtFmt = _amtFmt;
    final activeCols = _activeOperatorCols(
      forMachineGroup: _tab == 0 && _groupBy == 'machine',
      forKhataGroup: _tab == 0 && _groupBy == 'khata',
    );

    late final String title;
    late final List<String> headers;
    late final List<bool> rightAligns;
    List<List<String>> pdfRows = const [];
    List<({String title, List<List<String>> rows})>? pdfSections;

    switch (_tab) {
      case 0:
        headers = activeCols.map((c) => c.label).toList();
        rightAligns = activeCols.map((c) => c.rightAlign).toList();
        if (_groupBy != 'none') {
          final isMachineGroup = _groupBy == 'machine';
          title = isMachineGroup
              ? 'Operator Rankings (Machine-wise)'
              : (_machineWiseOperators ? 'Operator Rankings (Khata-wise • Op + M.No)' : 'Operator Rankings (Khata-wise)');
          final groups = _buildGroupedOperatorList(filteredEntries, prefs);
          pdfSections = [
            for (final g in groups)
              (
                title: '${g.label} (${g.ops.length})',
                rows: [
                  for (int i = 0; i < g.ops.length; i++)
                    activeCols
                        .map((c) => _opCellValue(g.ops[i], i + 1, c.id, fmt, amtFmt, prefs.lowStitchThreshold, forPdf: true))
                        .toList(),
                ],
              ),
          ];
        } else {
          title = _machineWiseOperators
              ? 'Machine-wise Operator Rankings (Op + M.No)'
              : 'Operator Rankings & Attendance';
          final source = _machineWiseOperators ? report.machineOperatorRanks : report.operatorRanks;
          final sorted = _applyOpFilters(source, prefs.lowStitchThreshold);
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
                child: AppPdfViewer(
                  versionKey: '$title|${pdfRows.length}',
                  fileName: 'ProductionPulse_${title.replaceAll(' ', '_')}.pdf',
                  buildPdf: () {
                    final job = (
                      title: title,
                      periodLabel: report.periodLabel,
                      filterSummary: _filterSummary(),
                      calcMode: _tab == 0 ? _calcMode : RankingCalcMode.totalStitch,
                      prefs: prefs,
                      headers: headers,
                      rows: pdfRows,
                      rightAligns: rightAligns,
                      sections: pdfSections,
                    );
                    return compute(_runRankingsPdfIsolate, job);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<OperatorAttendanceRank> _applyOpFilters(List<OperatorAttendanceRank> input, int lowThreshold) {
    final khataNames = context.read<ProductionState>().activeKhatas.map((k) => k.name).toList();
    var list = RankingsPdfBuilder.sortOperators(input, _calcMode, khataOrder: khataNames);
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
      'rank' => '#${r.rank}',
      'amt_rank' => '#${r.amountRank > 0 ? r.amountRank : displayRank}',
      'perf' => PerformanceClassifier.classify(r.avgStitchPerDay, lowThreshold).shortLabel,
      'operator' => r.operatorName,
      'khata' => r.khataName.isEmpty ? '-' : r.khataName,
      'machine' => r.machineNo.isEmpty ? '-' : r.machineNo,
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

    final q = _searchCtrl.text.trim();
    final filterSig = '${state.revision}|$_khataFilter|$_machineFilter|$_shiftFilter|$_operatorFilter|$_sampleFilter|$_singleDateMode|$_singleDate|$_fromDate|$_toDate|$q';
    final List<ProductionEntry> rows;
    final ProductionAnalyticsReport report;
    if (_cachedAnalysisSig == filterSig && _cachedReport != null) {
      rows = _cachedRows;
      report = _cachedReport!;
    } else {
      rows = _filtered(state);
      report = ProductionAnalytics.analyze(
        rows,
        knownOperators: _scopedKnownOperators(state),
        knownOperatorMachines: _scopedOperatorMachines(state),
        sampleMode: _sampleFilter,
      );
      _cachedAnalysisSig = filterSig;
      _cachedRows = rows;
      _cachedReport = report;
    }

    final sortSig = '$filterSig|$_machineWiseOperators|$_calcMode|$_perfFilter|${prefs.lowStitchThreshold}';
    final List<OperatorAttendanceRank> sortedOps;
    if (_cachedSortedSig == sortSig) {
      sortedOps = _cachedSortedOps;
    } else {
      final baseOpList = _machineWiseOperators ? report.machineOperatorRanks : report.operatorRanks;
      sortedOps = _applyOpFilters(baseOpList, prefs.lowStitchThreshold);
      _cachedSortedSig = sortSig;
      _cachedSortedOps = sortedOps;
    }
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
              !(_tab == 0 && _groupBy != 'none')) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! + 1).clamp(0, activeCount - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowUp &&
              activeCount > 0 &&
              !(_tab == 0 && _groupBy != 'none')) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! - 1).clamp(0, activeCount - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          if ((ev.logicalKey == LogicalKeyboardKey.enter || ev.logicalKey == LogicalKeyboardKey.numpadEnter) &&
              _tab == 0 &&
              _groupBy == 'none' &&
              _selectedRowIndex != null &&
              _selectedRowIndex! < sortedOps.length) {
            if (isButtonFocusActive()) return KeyEventResult.ignored;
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
            machineWiseOperators: _machineWiseOperators,
            groupBy: _groupBy,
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
            onMachineWiseChanged: (v) => setState(() {
              _machineWiseOperators = v;
              _selectedRowIndex = null;
            }),
            onGroupByChanged: (v) => setState(() {
              _groupBy = v;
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
                AppKpiChip(report.periodLabel, accent),
                AppKpiChip('Avg: ${fmt.format(report.overallAvgStitch.round())}', AppTheme.infoBlue),
                if (sortedOps.isNotEmpty)
                  AppKpiChip(
                    '#1: ${sortedOps.first.operatorName}${_machineWiseOperators ? ' (${sortedOps.first.machineNo})' : ''}',
                    AppTheme.warningAmber,
                  ),
                if (report.khataRanks.isNotEmpty)
                  AppKpiChip('#1 Khata: ${report.khataRanks.first.khataName}', AppTheme.successGreen),
                const SizedBox(width: 8),
                SegmentedButton<int>(
                  segments: [
                    ButtonSegment(value: 0, label: Text('${_machineWiseOperators ? 'Op + M.No' : 'Operators'} (${sortedOps.length})')),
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
                  'Sort: ${_calcMode.label}',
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
                0 => _groupBy != 'none'
                    ? _buildGroupedOperatorTables(context, rows, prefs, border, accent)
                    : _buildOperatorTable(context, sortedOps, prefs, border, accent),
                1 => RankingsShiftTable(
                    rows: report.shiftRanks,
                    prefs: prefs,
                    border: border,
                    accent: accent,
                    scrollController: _tableScroll,
                    selectedRowIndex: _selectedRowIndex,
                    onSelectRow: (i) => setState(() => _selectedRowIndex = i),
                  ),
                2 => RankingsKhataTable(
                    rows: report.khataRanks,
                    prefs: prefs,
                    border: border,
                    accent: accent,
                    scrollController: _tableScroll,
                    selectedRowIndex: _selectedRowIndex,
                    onSelectRow: (i) => setState(() => _selectedRowIndex = i),
                  ),
                _ => RankingsMachineTable(
                    rows: report.machineRanks,
                    prefs: prefs,
                    border: border,
                    accent: accent,
                    scrollController: _tableScroll,
                    selectedRowIndex: _selectedRowIndex,
                    onSelectRow: (i) => setState(() => _selectedRowIndex = i),
                  ),
              },
            ),
          ),
        ],
      ),
      ),
    );
  }

  List<({String label, List<OperatorAttendanceRank> ops})> _buildGroupedOperatorList(
    List<ProductionEntry> entries,
    AppPreferences prefs,
  ) {
    final gSig = '$_cachedAnalysisSig|$_groupBy|$_machineWiseOperators|${_calcMode.name}|${_perfFilter?.name}|${prefs.lowStitchThreshold}';
    if (_cachedGroupedSig == gSig) return _cachedGroupedOps;
    final state = context.read<ProductionState>();
    final khatas = state.activeKhatas.toList()..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    final orderMap = <String, int>{
      for (var i = 0; i < khatas.length; i++) khatas[i].name.trim().toLowerCase(): i,
    };
    final isMachineGroup = _groupBy == 'machine';
    final byGroup = <String, ({String khata, String machine, List<ProductionEntry> entries})>{};
    for (final e in entries) {
      final k = e.khataName.trim();
      final kLower = k.toLowerCase();
      final m = e.machineNo.trim().toUpperCase();
      final key = isMachineGroup ? '$kLower\u0000$m' : kLower;
      byGroup.putIfAbsent(key, () => (khata: k, machine: m, entries: [])).entries.add(e);
    }
    final keys = byGroup.keys.toList()
      ..sort((a, b) {
        final ga = byGroup[a]!;
        final gb = byGroup[b]!;
        final oa = orderMap[ga.khata.toLowerCase()] ?? 9999;
        final ob = orderMap[gb.khata.toLowerCase()] ?? 9999;
        if (oa != ob) return oa.compareTo(ob);
        final kCmp = ga.khata.toLowerCase().compareTo(gb.khata.toLowerCase());
        if (kCmp != 0) return kCmp;
        return isMachineGroup ? ProductionAnalytics.compareMachineNo(ga.machine, gb.machine) : 0;
      });

    final groups = <({String label, List<OperatorAttendanceRank> ops})>[];
    for (final key in keys) {
      final grp = byGroup[key]!;
      final kReport = ProductionAnalytics.analyze(
        grp.entries,
        knownOperators: _hasNarrowingFilter
            ? const []
            : (_operatorFilter != AppStrings.allOperators
                ? [_operatorFilter]
                : state.activeOperators
                    .where((o) => isMachineGroup
                        ? o.isAssignedTo(grp.khata, grp.machine)
                        : o.assignedMachines.any((m) => m.trim().toLowerCase().startsWith('${grp.khata.toLowerCase()}::')))
                    .map((o) => o.name)
                    .toList()),
        sampleMode: _sampleFilter,
      );
      final src = _machineWiseOperators ? kReport.machineOperatorRanks : kReport.operatorRanks;
      final kOps = _applyOpFilters(src, prefs.lowStitchThreshold);
      if (kOps.isNotEmpty) {
        final label = isMachineGroup ? '${grp.khata} • ${grp.machine}' : grp.khata;
        groups.add((label: label, ops: kOps));
      }
    }
    _cachedGroupedSig = gSig;
    _cachedGroupedOps = groups;
    return groups;
  }

  Widget _buildGroupedOperatorTables(BuildContext context, List<ProductionEntry> entries, AppPreferences prefs, Color border, Color accent) {
    final isMachineGroup = _groupBy == 'machine';
    final groups = _buildGroupedOperatorList(entries, prefs);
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
                  '${g.label} (${g.ops.length} ${_machineWiseOperators || !isMachineGroup ? 'entries' : 'operators'})',
                  style: TextStyle(fontWeight: FontWeight.bold, color: accent, fontSize: 13),
                ),
              ),
              SizedBox(
                height: (g.ops.length * AppTheme.rowHeight(prefs)) + AppTheme.rowHeight(prefs) + 4,
                child: _buildOperatorTable(
                  context,
                  g.ops,
                  prefs,
                  border,
                  accent,
                  forMachineGroup: isMachineGroup,
                  forKhataGroup: _groupBy == 'khata',
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildOperatorTable(
    BuildContext context,
    List<OperatorAttendanceRank> rows,
    AppPreferences prefs,
    Color border,
    Color accent, {
    bool forMachineGroup = false,
    bool forKhataGroup = false,
  }) {
    final activeCols = _activeOperatorCols(forMachineGroup: forMachineGroup, forKhataGroup: forKhataGroup);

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
                  controller: _groupBy != 'none' ? null : _tableScroll,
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
                      selected: _groupBy == 'none' && _selectedRowIndex == i,
                      onTap: () {
                        if (_groupBy == 'none') setState(() => _selectedRowIndex = i);
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => OperatorDetailScreen(operatorName: r.operatorName)),
                        );
                      },
                      cells: activeCols.map((c) {
                        final text = _opCellValue(r, displayRank, c.id, _intFmt, _amtFmt, prefs.lowStitchThreshold);
                        Color? color;
                        if (c.id == 'rank' && r.rank <= 3) color = AppTheme.warningAmber;
                        if (c.id == 'amt_rank') color = r.amountRank <= 3 ? AppTheme.successGreen : AppTheme.textSecondary(context, prefs);
                        if (c.id == 'perf') color = tier.color;
                        if (c.id == 'operator' || c.id == 'working_days') color = AppTheme.infoBlue;
                        if (c.id == 'machine') color = accent;
                        if (c.id == 'off' && r.offCount > 0) color = AppTheme.dangerRed;
                        if (c.id == 'stitch_day') color = tier.color;
                        if (c.id == 'total_amount') color = AppTheme.successGreen;
                        return ExcelCellData(
                          text,
                          c.flex,
                          align: c.rightAlign ? TextAlign.right : (c.centerAlign ? TextAlign.center : TextAlign.left),
                          color: color,
                          weight: c.id == 'machine' ? FontWeight.w600 : null,
                        );
                      }).toList(),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
