import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/database/operator_ledger_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_formatters.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/utils/rankings_pdf_builder.dart';
import '../../core/utils/scroll_helper.dart';
import '../../core/widgets/app_date_field.dart';
import '../../core/widgets/app_pdf_viewer.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../models/app_preferences.dart';
import '../../models/operator_advance.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';

typedef _OperatorPdfJob = ({
  String title,
  String periodLabel,
  String filterSummary,
  AppPreferences prefs,
  List<String> headers,
  List<List<String>> rows,
  List<bool> rightAligns,
});

Future<Uint8List> _runOperatorPdfIsolate(_OperatorPdfJob job) => RankingsPdfBuilder.build(
      title: job.title,
      periodLabel: job.periodLabel,
      filterSummary: job.filterSummary,
      calcMode: RankingCalcMode.totalStitch,
      prefs: job.prefs,
      headers: job.headers,
      rows: job.rows,
      rightAligns: job.rightAligns,
    );

/// Detailed Operator Attendance & Work History screen:
/// - Total work done (Total Stitch, Working-Day Avg, Day/Night Avg, Total Amount)
/// - Attendance across all factory working days (Present Days, Absent Days, Day/Night Shifts)
/// - Date-wise Excel-format work & attendance log
class OperatorDetailScreen extends StatefulWidget {
  final String operatorName;

  const OperatorDetailScreen({super.key, required this.operatorName});

  @override
  State<OperatorDetailScreen> createState() => _OperatorDetailScreenState();
}

class _OperatorDetailScreenState extends State<OperatorDetailScreen> {
  static final NumberFormat _intFmt = AppFormatters.intFmt;
  DateTime? _fromDate;
  DateTime? _toDate;
  final ScrollController _tableScroll = ScrollController();
  int? _selectedRowIndex;
  String _cachedSig = '';
  List<DateTime> _cachedFactoryDates = const [];
  OperatorAttendanceRank? _cachedStats;
  int _cachedPresentDays = 0;
  int _cachedAbsentDays = 0;
  List<_TimelineRow> _cachedTimelineRows = const [];
  List<OperatorAdvanceEntry> _ledger = const [];

  @override
  void initState() {
    super.initState();
    _loadLedger();
  }

  Future<void> _loadLedger() async {
    final rows = await OperatorLedgerService.loadForOperator(widget.operatorName);
    if (mounted) setState(() => _ledger = rows);
  }

  Future<void> _openLedgerDialog(AppPreferences prefs, double earnedAmount) async {
    final amtCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var type = 'Advance';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final totalPaid = OperatorLedgerService.totalPaidOrAdvance(_ledger);
          final net = earnedAmount - totalPaid;
          return AlertDialog(
            title: Text('${widget.operatorName} — Advance / Hisab Ledger'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Earned: ${prefs.currencySymbol}${AppFormatters.formatAmount(earnedAmount)}  •  '
                    'Advance/Paid: ${prefs.currencySymbol}${AppFormatters.formatAmount(totalPaid)}  •  '
                    'Net: ${prefs.currencySymbol}${AppFormatters.formatAmount(net)}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      DropdownButton<String>(
                        value: type,
                        items: const [
                          DropdownMenuItem(value: 'Advance', child: Text('Advance')),
                          DropdownMenuItem(value: 'Kharch', child: Text('Kharch')),
                          DropdownMenuItem(value: 'Payment', child: Text('Payment')),
                          DropdownMenuItem(value: 'Bonus', child: Text('Bonus (+)')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDlg(() => type = v);
                        },
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: amtCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Amount', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: notesCtrl,
                          decoration: const InputDecoration(labelText: 'Notes', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ElevatedButton(
                        onPressed: () async {
                          final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                          if (amt <= 0) return;
                          await OperatorLedgerService.addEntry(
                            OperatorAdvanceEntry(
                              id: '${DateTime.now().microsecondsSinceEpoch}',
                              date: DateTime.now(),
                              operatorName: widget.operatorName,
                              type: type,
                              amount: amt,
                              notes: notesCtrl.text.trim(),
                            ),
                          );
                          amtCtrl.clear();
                          notesCtrl.clear();
                          await _loadLedger();
                          setDlg(() {});
                        },
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  if (_ledger.isEmpty)
                    const Text('No advance or payment records yet.', style: TextStyle(fontSize: 12))
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: _ledger.length,
                        itemBuilder: (_, i) {
                          final r = _ledger[i];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${r.type} • ${prefs.currencySymbol}${AppFormatters.formatAmount(r.amount)}'),
                            subtitle: Text('${DateParseUtils.formatDmy(r.date)}${r.notes.isNotEmpty ? ' • ${r.notes}' : ''}'),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, size: 17, color: AppTheme.dangerRed),
                              onPressed: () async {
                                await OperatorLedgerService.deleteEntry(r.id);
                                await _loadLedger();
                                setDlg(() {});
                              },
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          );
        },
      ),
    );
    amtCtrl.dispose();
    notesCtrl.dispose();
  }

  @override
  void dispose() {
    _tableScroll.dispose();
    super.dispose();
  }

  void _ensureComputed(ProductionState state) {
    final sig = '${state.revision}|${widget.operatorName}|$_fromDate|$_toDate';
    if (_cachedSig == sig) return;
    _cachedSig = sig;
    final fromD = _fromDate != null ? DateParseUtils.dateOnly(_fromDate!) : null;
    final toD = _toDate != null ? DateParseUtils.dateOnly(_toDate!) : null;
    final opKey = widget.operatorName.trim().toUpperCase();

    final allInPeriod = state.entries.where((e) {
      if (e.isSample) return false;
      final d = DateParseUtils.dateOnly(e.date);
      if (fromD != null && d.isBefore(fromD)) return false;
      if (toD != null && d.isAfter(toD)) return false;
      return true;
    }).toList();

    final opEntries = allInPeriod.where((e) => e.operatorName.trim().toUpperCase() == opKey).toList();
    final factoryDates = allInPeriod.map((e) => DateParseUtils.dateOnly(e.date)).toSet().toList()
      ..sort((a, b) => b.compareTo(a));

    final opReport = ProductionAnalytics.analyze(opEntries, knownOperators: [widget.operatorName]);
    final stats = opReport.operatorRanks.firstOrNull;
    final presentDays = stats?.presentDays ?? 0;
    final opDates = opEntries.map((e) => DateParseUtils.dateOnly(e.date)).toSet();
    final absentDays = factoryDates.where((d) => !opDates.contains(d)).length;

    final entriesByIso = <String, List<ProductionEntry>>{};
    for (final e in opEntries) {
      entriesByIso.putIfAbsent(DateParseUtils.formatIso(e.date), () => []).add(e);
    }
    final timelineRows = <_TimelineRow>[];
    for (final dt in factoryDates) {
      final iso = DateParseUtils.formatIso(dt);
      final dayList = entriesByIso[iso];
      if (dayList == null || dayList.isEmpty) {
        timelineRows.add(_TimelineRow(date: dt, status: 'ABSENT', entry: null));
      } else {
        for (final e in dayList) {
          timelineRows.add(_TimelineRow(
            date: dt,
            status: e.isBreakdown ? 'OFF' : 'PRESENT',
            entry: e,
          ));
        }
      }
    }

    _cachedFactoryDates = factoryDates;
    _cachedStats = stats;
    _cachedPresentDays = presentDays;
    _cachedAbsentDays = absentDays;
    _cachedTimelineRows = timelineRows;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final fmt = _intFmt;
    _ensureComputed(state);
    final factoryDates = _cachedFactoryDates;
    final stats = _cachedStats;
    final presentDays = _cachedPresentDays;
    final absentDays = _cachedAbsentDays;
    final timelineRows = _cachedTimelineRows;

    void openOperatorPdf() {
      final periodLabel = (_fromDate != null || _toDate != null)
          ? '${_fromDate != null ? DateParseUtils.formatDmy(_fromDate!) : '...'} to ${_toDate != null ? DateParseUtils.formatDmy(_toDate!) : '...'}'
          : 'All Dates';
      final headers = ['#', 'Date', 'Status', 'Khata', 'M.No', 'Shift', 'D.No', 'Stitch', 'Amount', 'Notes'];
      final rightAligns = [false, false, false, false, false, false, false, true, true, false];
      final pdfRows = [
        for (int i = 0; i < timelineRows.length; i++)
          () {
            final r = timelineRows[i];
            final e = r.entry;
            return [
              '${i + 1}',
              DateParseUtils.formatDmy(r.date),
              r.status,
              e?.khataName ?? '-',
              e?.machineNo ?? '-',
              e?.shift ?? '-',
              (e?.designNo ?? '').isEmpty ? '-' : e!.designNo,
              e != null && e.totalStitch > 0 ? fmt.format(e.totalStitch) : '-',
              e != null ? 'Rs.${e.finalAmount.toStringAsFixed(2)}' : '-',
              (e?.notes ?? '').isEmpty ? '-' : e!.notes,
            ];
          }(),
      ];
      showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.all(24),
          child: SizedBox(
            width: 920,
            height: 640,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      const Icon(Icons.picture_as_pdf_rounded),
                      const SizedBox(width: 8),
                      Expanded(child: Text('${widget.operatorName} — Attendance PDF Preview', style: const TextStyle(fontWeight: FontWeight.bold))),
                      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close (Esc)')),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: AppPdfViewer(
                    versionKey: '${widget.operatorName}|${pdfRows.length}',
                    fileName: '${widget.operatorName}_Attendance.pdf',
                    buildPdf: () {
                      final opName = widget.operatorName;
                      final summary = 'Present: $presentDays/${factoryDates.length} | Shifts: ${stats?.totalShifts ?? 0} | Total Stitch: ${fmt.format(stats?.totalStitch ?? 0)}';
                      final job = (
                        title: '$opName Attendance & Work Log',
                        periodLabel: periodLabel,
                        filterSummary: summary,
                        prefs: prefs,
                        headers: headers,
                        rows: pdfRows,
                        rightAligns: rightAligns,
                      );
                      return compute(_runOperatorPdfIsolate, job);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): openOperatorPdf,
        const SingleActivator(LogicalKeyboardKey.keyP, meta: true): openOperatorPdf,
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, ev) {
          if (ev is! KeyDownEvent) return KeyEventResult.ignored;
          if (ev.logicalKey == LogicalKeyboardKey.escape) {
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          if (isEditableFocusActive()) {
            return KeyEventResult.ignored;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowDown && timelineRows.isNotEmpty) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! + 1).clamp(0, timelineRows.length - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowUp && timelineRows.isNotEmpty) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! - 1).clamp(0, timelineRows.length - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context, prefs),
      appBar: AppBar(
        backgroundColor: AppTheme.cardBg(context, prefs),
        title: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: accent,
              child: Text(widget.operatorName.isNotEmpty ? widget.operatorName[0] : '?',
                  style: TextStyle(color: AppTheme.contrastText(accent), fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 10),
            Text('${widget.operatorName} — Attendance & Work Details', style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          SizedBox(
            width: 165,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: AppDateField(
                value: _fromDate,
                hint: 'From Date',
                prefs: prefs,
                allowClear: true,
                onChanged: (d) => setState(() => _fromDate = d),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 165,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: AppDateField(
                value: _toDate,
                hint: 'To Date',
                prefs: prefs,
                allowClear: true,
                onChanged: (d) => setState(() => _toDate = d),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: OutlinedButton.icon(
              onPressed: () => _openLedgerDialog(prefs, stats?.totalAmount ?? 0),
              icon: const Icon(Icons.account_balance_wallet_outlined, size: 16),
              label: Text(_ledger.isEmpty ? 'Advance / Hisab' : 'Hisab (${_ledger.length})'),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ElevatedButton.icon(
              onPressed: openOperatorPdf,
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('PDF'),
                  const SizedBox(width: 5),
                  ShortcutBadge(ShortcutLabels.combo('P'), prefs: prefs, inverted: true),
                ],
              ),
              style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Column(
        children: [
          // Summary KPI Cards
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.surfaceSubtle(context, prefs),
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                _statCard('Present Days', '$presentDays / ${factoryDates.length}', AppTheme.successGreen, prefs, border, context),
                _statCard('Absent Days', '$absentDays', absentDays > 0 ? AppTheme.dangerRed : AppTheme.textSecondary(context, prefs), prefs, border, context),
                _statCard('Day / Night Shifts', '${stats?.dayShifts ?? 0} D  /  ${stats?.nightShifts ?? 0} N', AppTheme.infoBlue, prefs, border, context),
                _statCard('Total Stitch', fmt.format(stats?.totalStitch ?? 0), accent, prefs, border, context),
                _statCard('Stitch / Working Day', fmt.format((stats?.avgStitchPerDay ?? 0).round()), AppTheme.warningAmber, prefs, border, context),
                _statCard('Day Avg / Night Avg', '${fmt.format((stats?.dayAvgStitch ?? 0).round())} / ${fmt.format((stats?.nightAvgStitch ?? 0).round())}', AppTheme.samplePurple, prefs, border, context),
                _statCard('Total Amount', '${prefs.currencySymbol}${AppFormatters.formatAmount(stats?.totalAmount ?? 0)}', AppTheme.successGreen, prefs, border, context),
                if (_ledger.isNotEmpty) ...() {
                  final fromD = _fromDate != null ? DateParseUtils.dateOnly(_fromDate!) : null;
                  final toD = _toDate != null ? DateParseUtils.dateOnly(_toDate!) : null;
                  final periodLedger = _ledger.where((item) {
                    final d = DateParseUtils.dateOnly(item.date);
                    if (fromD != null && d.isBefore(fromD)) return false;
                    if (toD != null && d.isAfter(toD)) return false;
                    return true;
                  }).toList();
                  final paid = OperatorLedgerService.totalPaidOrAdvance(periodLedger);
                  return [
                    _statCard(
                      'Advance / Paid',
                      '${prefs.currencySymbol}${AppFormatters.formatAmount(paid)}',
                      AppTheme.warningAmber,
                      prefs,
                      border,
                      context,
                    ),
                    _statCard(
                      'Net Balance',
                      '${prefs.currencySymbol}${AppFormatters.formatAmount((stats?.totalAmount ?? 0) - paid)}',
                      AppTheme.infoBlue,
                      prefs,
                      border,
                      context,
                    ),
                  ];
                }(),
              ],
            ),
          ),
          // Excel-format Date-wise Attendance & Work Table
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, prefs),
                border: Border.all(color: border),
                borderRadius: BorderRadius.circular(prefs.borderRadius),
              ),
              child: Column(
                children: [
                  _headerRow(context, prefs, border),
                  Expanded(
                    child: timelineRows.isEmpty
                        ? const Center(child: Text('No attendance or production data in selected period.'))
                        : ListView.builder(
                            controller: _tableScroll,
                            itemCount: timelineRows.length,
                            itemBuilder: (_, i) {
                              final row = timelineRows[i];
                              final e = row.entry;
                              final isAbsent = row.status == 'ABSENT';
                              final isOff = row.status == 'OFF';
                              final isSelected = _selectedRowIndex == i;
                              final statusColor = isAbsent
                                  ? AppTheme.dangerRed
                                  : (isOff ? AppTheme.warningAmber : AppTheme.successGreen);
                              final bg = isSelected
                                  ? accent.withValues(alpha: 0.14)
                                  : (isAbsent
                                      ? AppTheme.dangerRed.withValues(alpha: 0.08)
                                      : (i.isEven ? Colors.transparent : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.35)));

                              return InkWell(
                                onTap: () => setState(() => _selectedRowIndex = i),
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
                                        _cell(context, '${i + 1}', 2, border, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
                                        _cell(context, DateParseUtils.formatDmy(row.date), 4, border),
                                        _cell(context, row.status, 4, border, align: TextAlign.center, color: statusColor, weight: FontWeight.bold),
                                        _cell(context, e?.khataName ?? '-', 4, border),
                                        _cell(context, e?.machineNo ?? '-', 3, border, align: TextAlign.center, color: accent, weight: FontWeight.bold),
                                        _cell(context, e?.shift ?? '-', 3, border, align: TextAlign.center),
                                        _cell(context, (e?.designNo ?? '').isEmpty ? '-' : e!.designNo, 4, border, align: TextAlign.center),
                                        _cell(context, e != null && e.totalStitch > 0 ? fmt.format(e.totalStitch) : '-', 4, border, align: TextAlign.right),
                                        _cell(context, e != null ? '${prefs.currencySymbol}${e.finalAmount.toStringAsFixed(2)}' : '-', 4, border, align: TextAlign.right, color: AppTheme.successGreen, weight: FontWeight.w600),
                                        _cell(context, (e?.notes ?? '').isEmpty ? '-' : e!.notes, 9, border, wrapText: true),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
      ),
    );
  }

  Widget _statCard(String label, String value, Color color, AppPreferences prefs, Color border, BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, prefs),
        borderRadius: BorderRadius.circular(prefs.borderRadius),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, prefs))),
          const SizedBox(height: 3),
          Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }

  Widget _headerRow(BuildContext context, AppPreferences prefs, Color border) {
    const cols = [
      ('#', 2, TextAlign.center),
      ('Date', 4, TextAlign.left),
      ('Attendance', 4, TextAlign.center),
      ('Khata', 4, TextAlign.left),
      ('M.No', 3, TextAlign.center),
      ('Shift', 3, TextAlign.center),
      ('D.No', 4, TextAlign.center),
      ('Stitch', 4, TextAlign.right),
      ('Amount', 4, TextAlign.right),
      ('Notes', 9, TextAlign.left),
    ];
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
                    child: Text(c.$1, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _cell(BuildContext context, String text, int flex, Color border, {TextAlign align = TextAlign.left, Color? color, FontWeight? weight, bool wrapText = false}) {
    return Expanded(
      flex: flex,
      child: Container(
        alignment: align == TextAlign.right
            ? Alignment.centerRight
            : (align == TextAlign.center ? Alignment.center : Alignment.centerLeft),
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: wrapText ? 4 : 0),
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: border.withValues(alpha: 0.4), width: 0.6),
            bottom: BorderSide(color: border.withValues(alpha: 0.5), width: 0.6),
          ),
        ),
        child: Text(
          text,
          maxLines: wrapText ? null : 1,
          softWrap: wrapText,
          overflow: wrapText ? null : TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: color, fontWeight: weight),
        ),
      ),
    );
  }
}

class _TimelineRow {
  final DateTime date;
  final String status;
  final ProductionEntry? entry;

  _TimelineRow({required this.date, required this.status, required this.entry});
}

