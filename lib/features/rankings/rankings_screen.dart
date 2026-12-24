import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/widgets/app_date_field.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../models/app_preferences.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';
import '../masters/operator_detail_screen.dart';

/// Dedicated Rankings & Operator Attendance screen with full Production filters,
/// Day Avg Ranking, Working-Day Avg Stitch (Total Stitch / Working Days),
/// Khata-wise, Day vs Night, and Machine-wise rankings in Excel format.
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
  int _tab = 0; // 0: Operator, 1: Day vs Night, 2: Khata, 3: Machine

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

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final rows = _filtered(state);
    final report = ProductionAnalytics.analyze(
      rows,
      knownOperators: _operatorFilter == AppStrings.allOperators
          ? state.activeOperators.map((o) => o.name).toList()
          : [_operatorFilter],
    );
    final fmt = NumberFormat.decimalPattern('en_IN');

    return Column(
      children: [
        // Filter Toolbar
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context, prefs),
            border: Border(bottom: BorderSide(color: border)),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.emoji_events_rounded, color: accent, size: 20),
                  const SizedBox(width: 6),
                  const Text('Rankings & Attendance', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                ],
              ),
              SizedBox(
                width: 140,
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
                  }),
                ),
              ),
              SizedBox(
                width: 140,
                child: AppDropdown<String>(
                  label: '',
                  value: _machineFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: AppStrings.allMachines, child: Text(AppStrings.allMachines)),
                    ...state.machinesForKhata(_khataFilter).map((m) => DropdownMenuItem(value: m.machineNo, child: Text(m.machineNo))),
                  ],
                  onChanged: (v) => setState(() => _machineFilter = v ?? AppStrings.allMachines),
                ),
              ),
              SizedBox(
                width: 120,
                child: AppDropdown<String>(
                  label: '',
                  value: _shiftFilter,
                  prefs: prefs,
                  items: const [
                    DropdownMenuItem(value: AppStrings.shiftAll, child: Text(AppStrings.shiftAll)),
                    DropdownMenuItem(value: AppStrings.shiftDay, child: Text(AppStrings.shiftDay)),
                    DropdownMenuItem(value: AppStrings.shiftNight, child: Text(AppStrings.shiftNight)),
                  ],
                  onChanged: (v) => setState(() => _shiftFilter = v ?? AppStrings.shiftAll),
                ),
              ),
              SizedBox(
                width: 150,
                child: AppDropdown<String>(
                  label: '',
                  value: _operatorFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: AppStrings.allOperators, child: Text(AppStrings.allOperators)),
                    ...state.activeOperators.map((o) => DropdownMenuItem(value: o.name, child: Text(o.name))),
                  ],
                  onChanged: (v) => setState(() => _operatorFilter = v ?? AppStrings.allOperators),
                ),
              ),
              SizedBox(
                width: 120,
                child: AppDropdown<String>(
                  label: '',
                  value: _sampleFilter,
                  prefs: prefs,
                  items: const [
                    DropdownMenuItem(value: 'Real', child: Text('Real Only')),
                    DropdownMenuItem(value: 'Sample', child: Text('Sample Only')),
                    DropdownMenuItem(value: 'All', child: Text('All')),
                  ],
                  onChanged: (v) => setState(() => _sampleFilter = v ?? 'Real'),
                ),
              ),
              SizedBox(
                width: 180,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Search M.No, Op, D.No...',
                    prefixIcon: Icon(Icons.search_rounded, size: 16),
                    isDense: true,
                  ),
                ),
              ),
              ChoiceChip(
                label: const Text('Single Date'),
                selected: _singleDateMode,
                onSelected: (_) => setState(() => _singleDateMode = true),
              ),
              ChoiceChip(
                label: const Text('Range'),
                selected: !_singleDateMode,
                onSelected: (_) => setState(() => _singleDateMode = false),
              ),
              if (_singleDateMode)
                SizedBox(
                  width: 170,
                  child: AppDateField(
                    value: _singleDate,
                    hint: 'Single Date',
                    prefs: prefs,
                    allowClear: true,
                    onChanged: (d) => setState(() => _singleDate = d),
                  ),
                )
              else ...[
                SizedBox(
                  width: 170,
                  child: AppDateField(
                    value: _fromDate,
                    hint: 'From Date',
                    prefs: prefs,
                    allowClear: true,
                    onChanged: (d) => setState(() => _fromDate = d),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: AppDateField(
                    value: _toDate,
                    hint: 'To Date',
                    prefs: prefs,
                    allowClear: true,
                    onChanged: (d) => setState(() => _toDate = d),
                  ),
                ),
              ],
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _khataFilter = AppStrings.allKhatas;
                  _machineFilter = AppStrings.allMachines;
                  _shiftFilter = AppStrings.shiftAll;
                  _operatorFilter = AppStrings.allOperators;
                  _sampleFilter = 'Real';
                  _singleDate = null;
                  _fromDate = null;
                  _toDate = null;
                  _searchCtrl.clear();
                }),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Reset'),
              ),
            ],
          ),
        ),
        // KPI Strip
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: AppTheme.surfaceSubtle(context, prefs),
          child: Wrap(
            spacing: 16,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _kpiChip('Period: ${report.periodLabel}', accent),
              _kpiChip('Overall Avg Stitch: ${fmt.format(report.overallAvgStitch.round())}', AppTheme.infoBlue),
              if (report.operatorRanks.isNotEmpty)
                _kpiChip('#1 Total: ${report.operatorRanks.first.operatorName}', AppTheme.warningAmber),
              if (report.khataRanks.isNotEmpty)
                _kpiChip('#1 Khata: ${report.khataRanks.first.khataName}', AppTheme.successGreen),
              const SizedBox(width: 8),
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 0, label: Text('Operators (${report.operatorRanks.length})')),
                  const ButtonSegment(value: 1, label: Text('Day vs Night')),
                  ButtonSegment(value: 2, label: Text('Khatas (${report.khataRanks.length})')),
                  ButtonSegment(value: 3, label: Text('Machines (${report.machineRanks.length})')),
                ],
                selected: {_tab},
                onSelectionChanged: (v) => setState(() => _tab = v.first),
              ),
            ],
          ),
        ),
        // Excel Table Content
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              border: Border.all(color: border),
              borderRadius: BorderRadius.circular(prefs.borderRadius),
            ),
            child: switch (_tab) {
              0 => _buildOperatorTable(context, report.operatorRanks, prefs, border, accent),
              1 => _buildShiftTable(context, report.shiftRanks, prefs, border, accent),
              2 => _buildKhataTable(context, report.khataRanks, prefs, border, accent),
              _ => _buildMachineTable(context, report.machineRanks, prefs, border, accent),
            },
          ),
        ),
      ],
    );
  }

  Widget _kpiChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(text, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5, color: color)),
    );
  }

  Widget _excelHeader(BuildContext context, List<(String, int, TextAlign)> cols, AppPreferences prefs, Color border) {
    return Container(
      height: AppTheme.rowHeight(prefs),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle(context, prefs),
        border: Border(bottom: BorderSide(color: border, width: 1.2)),
      ),
      child: Row(
        children: cols
            .map((c) => Expanded(
                  flex: c.$2,
                  child: Container(
                    alignment: c.$3 == TextAlign.right
                        ? Alignment.centerRight
                        : (c.$3 == TextAlign.center ? Alignment.center : Alignment.centerLeft),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(border: Border(right: BorderSide(color: border.withValues(alpha: 0.45), width: 0.6))),
                    child: Text(c.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _excelRow(BuildContext context, List<(String, int, TextAlign, Color?)> cells, int idx, AppPreferences prefs, Color border) {
    final bg = idx.isEven ? Colors.transparent : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.35);
    return Container(
      height: AppTheme.rowHeight(prefs),
      color: bg,
      child: Row(
        children: cells
            .map((c) => Expanded(
                  flex: c.$2,
                  child: Container(
                    height: double.infinity,
                    alignment: c.$3 == TextAlign.right
                        ? Alignment.centerRight
                        : (c.$3 == TextAlign.center ? Alignment.center : Alignment.centerLeft),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(border: Border(right: BorderSide(color: border.withValues(alpha: 0.4), width: 0.6), bottom: BorderSide(color: border.withValues(alpha: 0.5), width: 0.6))),
                    child: Text(
                      c.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: c.$4, fontWeight: c.$4 != null ? FontWeight.w600 : null),
                    ),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _buildOperatorTable(BuildContext context, List<OperatorAttendanceRank> rows, AppPreferences prefs, Color border, Color accent) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    return Column(
      children: [
        _excelHeader(context, const [
          ('Rank', 2, TextAlign.center),
          ('Day Rank', 2, TextAlign.center),
          ('WorkDay Rank', 3, TextAlign.center),
          ('Operator', 5, TextAlign.left),
          ('Working Days', 3, TextAlign.center),
          ('Day', 2, TextAlign.center),
          ('Night', 2, TextAlign.center),
          ('Shifts', 2, TextAlign.center),
          ('Off', 2, TextAlign.center),
          ('Total Stitch', 4, TextAlign.right),
          ('Stitch / Day', 4, TextAlign.right),
          ('Day Avg', 4, TextAlign.right),
          ('Night Avg', 4, TextAlign.right),
          ('Total Amount', 4, TextAlign.right),
        ], prefs, border),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No operator data for active filters.'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    return InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => OperatorDetailScreen(operatorName: r.operatorName)),
                      ),
                      child: _excelRow(context, [
                        ('#${r.rank}', 2, TextAlign.center, r.rank <= 3 ? AppTheme.warningAmber : null),
                        ('#${r.dayAvgRank}', 2, TextAlign.center, AppTheme.infoBlue),
                        ('#${r.workingDayAvgRank}', 3, TextAlign.center, accent),
                        (r.operatorName, 5, TextAlign.left, AppTheme.infoBlue),
                        ('${r.presentDays}', 3, TextAlign.center, AppTheme.infoBlue),
                        ('${r.dayShifts}', 2, TextAlign.center, null),
                        ('${r.nightShifts}', 2, TextAlign.center, null),
                        ('${r.totalShifts}', 2, TextAlign.center, null),
                        ('${r.offCount}', 2, TextAlign.center, r.offCount > 0 ? AppTheme.dangerRed : null),
                        (fmt.format(r.totalStitch), 4, TextAlign.right, null),
                        (fmt.format(r.avgStitchPerDay.round()), 4, TextAlign.right, accent),
                        (fmt.format(r.dayAvgStitch.round()), 4, TextAlign.right, null),
                        (fmt.format(r.nightAvgStitch.round()), 4, TextAlign.right, null),
                        ('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 4, TextAlign.right, AppTheme.successGreen),
                      ], i, prefs, border),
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
        _excelHeader(context, const [
          ('Rank', 2, TextAlign.center),
          ('Shift', 3, TextAlign.left),
          ('Entries', 3, TextAlign.center),
          ('Off', 2, TextAlign.center),
          ('Top Operator', 5, TextAlign.left),
          ('Total Stitch', 4, TextAlign.right),
          ('Avg Stitch', 4, TextAlign.right),
          ('Total Amount', 4, TextAlign.right),
        ], prefs, border),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return _excelRow(context, [
                ('#${r.rank}', 2, TextAlign.center, r.rank == 1 ? AppTheme.warningAmber : null),
                (r.shift, 3, TextAlign.left, accent),
                ('${r.entries}', 3, TextAlign.center, null),
                ('${r.offCount}', 2, TextAlign.center, r.offCount > 0 ? AppTheme.dangerRed : null),
                (r.topOperator, 5, TextAlign.left, null),
                (fmt.format(r.totalStitch), 4, TextAlign.right, null),
                (fmt.format(r.avgStitch.round()), 4, TextAlign.right, null),
                ('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 4, TextAlign.right, AppTheme.successGreen),
              ], i, prefs, border);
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
        _excelHeader(context, const [
          ('Rank', 2, TextAlign.center),
          ('Avg Rank', 2, TextAlign.center),
          ('Khata', 5, TextAlign.left),
          ('Entries', 3, TextAlign.center),
          ('Off', 2, TextAlign.center),
          ('Total Stitch', 4, TextAlign.right),
          ('Avg Stitch', 4, TextAlign.right),
          ('Total Amount', 4, TextAlign.right),
        ], prefs, border),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return _excelRow(context, [
                ('#${r.rank}', 2, TextAlign.center, r.rank == 1 ? AppTheme.warningAmber : null),
                ('#${r.avgRank}', 2, TextAlign.center, accent),
                (r.khataName, 5, TextAlign.left, null),
                ('${r.entries}', 3, TextAlign.center, null),
                ('${r.offCount}', 2, TextAlign.center, r.offCount > 0 ? AppTheme.dangerRed : null),
                (fmt.format(r.totalStitch), 4, TextAlign.right, null),
                (fmt.format(r.avgStitch.round()), 4, TextAlign.right, null),
                ('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 4, TextAlign.right, AppTheme.successGreen),
              ], i, prefs, border);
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
        _excelHeader(context, const [
          ('Rank', 2, TextAlign.center),
          ('Avg Rank', 2, TextAlign.center),
          ('Khata', 4, TextAlign.left),
          ('M.No', 3, TextAlign.center),
          ('Entries', 3, TextAlign.center),
          ('Total Stitch', 4, TextAlign.right),
          ('Avg Stitch', 4, TextAlign.right),
          ('Total Amount', 4, TextAlign.right),
        ], prefs, border),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final r = rows[i];
              return _excelRow(context, [
                ('#${r.rank}', 2, TextAlign.center, r.rank <= 3 ? AppTheme.warningAmber : null),
                ('#${r.avgRank}', 2, TextAlign.center, accent),
                (r.khataName, 4, TextAlign.left, null),
                (r.machineNo, 3, TextAlign.center, accent),
                ('${r.entries}', 3, TextAlign.center, null),
                (fmt.format(r.totalStitch), 4, TextAlign.right, null),
                (fmt.format(r.avgStitch.round()), 4, TextAlign.right, null),
                ('₹${NumberFormat('#,##,##0.00').format(r.totalAmount)}', 4, TextAlign.right, AppTheme.successGreen),
              ], i, prefs, border);
            },
          ),
        ),
      ],
    );
  }
}

