import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/production_analytics.dart';
import '../../../core/widgets/app_excel_table.dart';
import '../../../models/app_preferences.dart';

/// Shared Excel-style table scaffold used by Shift, Khata, and Machine ranking tabs.
class _RankingsSummaryScaffold<T> extends StatelessWidget {
  final List<ExcelColumnDef> columns;
  final List<T> rows;
  final String emptyMessage;
  final AppPreferences prefs;
  final Color border;
  final ScrollController scrollController;
  final int? selectedRowIndex;
  final ValueChanged<int> onSelectRow;
  final List<ExcelCellData> Function(T row) buildCells;

  const _RankingsSummaryScaffold({
    required this.columns,
    required this.rows,
    required this.emptyMessage,
    required this.prefs,
    required this.border,
    required this.scrollController,
    required this.selectedRowIndex,
    required this.onSelectRow,
    required this.buildCells,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AppExcelHeader(columns: columns, prefs: prefs, border: border),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text(emptyMessage))
              : ListView.builder(
                  controller: scrollController,
                  itemExtent: AppTheme.rowHeight(prefs),
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    return AppExcelRow(
                      index: i,
                      prefs: prefs,
                      border: border,
                      selected: selectedRowIndex == i,
                      onTap: () => onSelectRow(i),
                      cells: buildCells(rows[i]),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Day vs Night shift ranking table for [RankingsScreen].
class RankingsShiftTable extends StatelessWidget {
  final List<ShiftSummary> rows;
  final AppPreferences prefs;
  final Color border;
  final Color accent;
  final ScrollController scrollController;
  final int? selectedRowIndex;
  final ValueChanged<int> onSelectRow;

  const RankingsShiftTable({
    super.key,
    required this.rows,
    required this.prefs,
    required this.border,
    required this.accent,
    required this.scrollController,
    required this.selectedRowIndex,
    required this.onSelectRow,
  });

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    final amtFmt = NumberFormat('#,##,##0.00');
    return _RankingsSummaryScaffold<ShiftSummary>(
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
      rows: rows,
      emptyMessage: 'No shift data for active filters.',
      prefs: prefs,
      border: border,
      scrollController: scrollController,
      selectedRowIndex: selectedRowIndex,
      onSelectRow: onSelectRow,
      buildCells: (r) => [
        ExcelCellData('#${r.rank}', 2, align: TextAlign.center, color: r.rank == 1 ? AppTheme.warningAmber : null),
        ExcelCellData(r.shift, 3, color: accent),
        ExcelCellData('${r.entries}', 3, align: TextAlign.center),
        ExcelCellData('${r.offCount}', 2, align: TextAlign.center, color: r.offCount > 0 ? AppTheme.dangerRed : null),
        ExcelCellData(r.topOperator, 5),
        ExcelCellData(fmt.format(r.totalStitch), 4, align: TextAlign.right),
        ExcelCellData(fmt.format(r.avgStitch.round()), 4, align: TextAlign.right),
        ExcelCellData('₹${amtFmt.format(r.totalAmount)}', 4, align: TextAlign.right, color: AppTheme.successGreen),
      ],
    );
  }
}

/// Khata-wise ranking table for [RankingsScreen].
class RankingsKhataTable extends StatelessWidget {
  final List<KhataRank> rows;
  final AppPreferences prefs;
  final Color border;
  final Color accent;
  final ScrollController scrollController;
  final int? selectedRowIndex;
  final ValueChanged<int> onSelectRow;

  const RankingsKhataTable({
    super.key,
    required this.rows,
    required this.prefs,
    required this.border,
    required this.accent,
    required this.scrollController,
    required this.selectedRowIndex,
    required this.onSelectRow,
  });

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    final amtFmt = NumberFormat('#,##,##0.00');
    return _RankingsSummaryScaffold<KhataRank>(
      columns: const [
        ExcelColumnDef('Rank', 2, TextAlign.center),
        ExcelColumnDef('Khata', 5, TextAlign.left),
        ExcelColumnDef('Entries', 3, TextAlign.center),
        ExcelColumnDef('Off', 2, TextAlign.center),
        ExcelColumnDef('Total Stitch', 4, TextAlign.right),
        ExcelColumnDef('Avg Stitch', 4, TextAlign.right),
        ExcelColumnDef('Total Amount', 4, TextAlign.right),
      ],
      rows: rows,
      emptyMessage: 'No Khata data for active filters.',
      prefs: prefs,
      border: border,
      scrollController: scrollController,
      selectedRowIndex: selectedRowIndex,
      onSelectRow: onSelectRow,
      buildCells: (r) => [
        ExcelCellData('#${r.rank}', 2, align: TextAlign.center, color: r.rank == 1 ? AppTheme.warningAmber : null),
        ExcelCellData(r.khataName, 5),
        ExcelCellData('${r.entries}', 3, align: TextAlign.center),
        ExcelCellData('${r.offCount}', 2, align: TextAlign.center, color: r.offCount > 0 ? AppTheme.dangerRed : null),
        ExcelCellData(fmt.format(r.totalStitch), 4, align: TextAlign.right),
        ExcelCellData(fmt.format(r.avgStitch.round()), 4, align: TextAlign.right),
        ExcelCellData('₹${amtFmt.format(r.totalAmount)}', 4, align: TextAlign.right, color: AppTheme.successGreen),
      ],
    );
  }
}

/// Machine-wise ranking table for [RankingsScreen].
class RankingsMachineTable extends StatelessWidget {
  final List<MachineRank> rows;
  final AppPreferences prefs;
  final Color border;
  final Color accent;
  final ScrollController scrollController;
  final int? selectedRowIndex;
  final ValueChanged<int> onSelectRow;

  const RankingsMachineTable({
    super.key,
    required this.rows,
    required this.prefs,
    required this.border,
    required this.accent,
    required this.scrollController,
    required this.selectedRowIndex,
    required this.onSelectRow,
  });

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    final amtFmt = NumberFormat('#,##,##0.00');
    return _RankingsSummaryScaffold<MachineRank>(
      columns: const [
        ExcelColumnDef('Rank', 2, TextAlign.center),
        ExcelColumnDef('Khata', 4, TextAlign.left),
        ExcelColumnDef('M.No', 3, TextAlign.center),
        ExcelColumnDef('Entries', 3, TextAlign.center),
        ExcelColumnDef('Total Stitch', 4, TextAlign.right),
        ExcelColumnDef('Avg Stitch', 4, TextAlign.right),
        ExcelColumnDef('Total Amount', 4, TextAlign.right),
      ],
      rows: rows,
      emptyMessage: 'No machine data for active filters.',
      prefs: prefs,
      border: border,
      scrollController: scrollController,
      selectedRowIndex: selectedRowIndex,
      onSelectRow: onSelectRow,
      buildCells: (r) => [
        ExcelCellData('#${r.rank}', 2, align: TextAlign.center, color: r.rank <= 3 ? AppTheme.warningAmber : null),
        ExcelCellData(r.khataName, 4),
        ExcelCellData(r.machineNo, 3, align: TextAlign.center, color: accent),
        ExcelCellData('${r.entries}', 3, align: TextAlign.center),
        ExcelCellData(fmt.format(r.totalStitch), 4, align: TextAlign.right),
        ExcelCellData(fmt.format(r.avgStitch.round()), 4, align: TextAlign.right),
        ExcelCellData('₹${amtFmt.format(r.totalAmount)}', 4, align: TextAlign.right, color: AppTheme.successGreen),
      ],
    );
  }
}

