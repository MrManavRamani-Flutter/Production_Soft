import 'package:flutter/material.dart';

import '../core/database/operator_ledger_service.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../models/app_preferences.dart';
import '../models/operator_advance.dart';
import 'mobile_analytics.dart';
import 'widgets/mobile_excel_table.dart';

/// Full-screen Mobile Operator / Karigar Performance & Attendance page.
class MobileOperatorsScreen extends StatefulWidget {
  final MobileSnapshot snapshot;
  final AppPreferences prefs;

  const MobileOperatorsScreen({
    super.key,
    required this.snapshot,
    required this.prefs,
  });

  @override
  State<MobileOperatorsScreen> createState() => _MobileOperatorsScreenState();
}

class _MobileOperatorsScreenState extends State<MobileOperatorsScreen> {
  final _searchCtrl = TextEditingController();
  String _sort = 'Stitch ↓';
  bool _excelMode = true;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<MobileOperatorStat> _filtered() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final list = widget.snapshot.operatorStats.where((o) {
      if (q.isEmpty) return true;
      return o.operatorName.toLowerCase().contains(q) ||
          o.machines.any((m) => m.toLowerCase().contains(q));
    }).toList();
    list.sort((a, b) => switch (_sort) {
          'Amt ↓' => b.totalAmount.compareTo(a.totalAmount),
          'Shifts ↓' => b.totalShifts.compareTo(a.totalShifts),
          'Name' => a.operatorName.compareTo(b.operatorName),
          _ => b.totalStitch.compareTo(a.totalStitch),
        });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(widget.prefs.accentColorHex);
    final border = AppTheme.border(context, widget.prefs);
    final rows = _filtered();
    final maxStitch = rows.isEmpty
        ? 1
        : rows.map((r) => r.totalStitch).reduce((a, b) => a > b ? a : b).clamp(1, 1 << 30);

    return Scaffold(
      appBar: AppBar(title: Text('Operators (${rows.length})')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search operator or machine...',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(widget.prefs.borderRadius)),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Sort:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              for (final s in const ['Stitch ↓', 'Amt ↓', 'Shifts ↓', 'Name'])
                ChoiceChip(
                  label: Text(s, style: const TextStyle(fontSize: 11.5)),
                  selected: _sort == s,
                  onSelected: (_) => setState(() => _sort = s),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Card View', style: TextStyle(fontSize: 11.5)),
                selected: !_excelMode,
                onSelected: (_) => setState(() => _excelMode = false),
              ),
              ChoiceChip(
                label: const Text('Excel Table', style: TextStyle(fontSize: 11.5)),
                selected: _excelMode,
                onSelected: (_) => setState(() => _excelMode = true),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No active operator records in this period.')),
            )
          else if (_excelMode)
            _buildTable(context, rows, accent, border)
          else
            for (int i = 0; i < rows.length; i++)
              _buildCard(context, rows[i], i + 1, maxStitch, accent, border),
        ],
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    MobileOperatorStat o,
    int rank,
    int maxStitch,
    Color accent,
    Color border,
  ) {
    final ratio = (o.totalStitch / maxStitch).clamp(0.0, 1.0);
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => MobileOperatorDetailScreen(stat: o, prefs: widget.prefs)),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context, widget.prefs),
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('#$rank ${o.operatorName}', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: accent)),
                Text('${o.presentDays} Days • ${o.totalShifts} Shifts (D:${o.dayShifts}/N:${o.nightShifts})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
              color: accent,
              backgroundColor: border.withValues(alpha: 0.35),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('Stitch: ${AppFormatters.formatInt(o.totalStitch)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                Text('Avg: ${AppFormatters.formatInt(o.avgStitch)}', style: const TextStyle(fontSize: 12)),
                Text('${widget.prefs.currencySymbol}${AppFormatters.formatAmount(o.totalAmount)}', style: const TextStyle(fontSize: 12, color: AppTheme.successGreen, fontWeight: FontWeight.bold)),
              ],
            ),
            if (o.machines.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Machines: ${o.machines.join(', ')}', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, widget.prefs))),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTable(BuildContext context, List<MobileOperatorStat> rows, Color accent, Color border) {
    final totalStitch = rows.fold<int>(0, (s, o) => s + o.totalStitch);
    final totalAmount = rows.fold<double>(0.0, (s, o) => s + o.totalAmount);
    return MobileZoomableExcelTable(
      title: 'Operators Excel (${rows.length})',
      accent: accent,
      border: border,
      cardBg: AppTheme.cardBg(context, widget.prefs),
      headers: const ['#', 'Operator', 'D/Sh', 'Avg', 'Stitch', 'Amount'],
      rightAligns: const [false, false, false, true, true, true],
      onRowTap: (i) => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => MobileOperatorDetailScreen(stat: rows[i], prefs: widget.prefs)),
      ),
      rows: [
        for (int i = 0; i < rows.length; i++)
          () {
            final o = rows[i];
            return [
              MobileZoomableExcelTable.cell('${i + 1}'),
              MobileZoomableExcelTable.cell(o.operatorName, color: accent, weight: FontWeight.bold),
              MobileZoomableExcelTable.cell('${o.presentDays}/${o.totalShifts}'),
              MobileZoomableExcelTable.cell(AppFormatters.formatInt(o.avgStitch)),
              MobileZoomableExcelTable.cell(AppFormatters.formatInt(o.totalStitch), weight: FontWeight.w600),
              MobileZoomableExcelTable.cell('${widget.prefs.currencySymbol}${AppFormatters.formatAmount(o.totalAmount)}', color: AppTheme.successGreen, weight: FontWeight.bold),
            ];
          }(),
      ],
      footerRow: [
        '',
        'Total (${rows.length})',
        '',
        '',
        AppFormatters.formatInt(totalStitch),
        '${widget.prefs.currencySymbol}${AppFormatters.formatAmount(totalAmount)}',
      ],
    );
  }
}

/// Full-screen Operator Work & Attendance Detail Page.
class MobileOperatorDetailScreen extends StatelessWidget {
  final MobileOperatorStat stat;
  final AppPreferences prefs;

  const MobileOperatorDetailScreen({
    super.key,
    required this.stat,
    required this.prefs,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final textSec = AppTheme.textSecondary(context, prefs);

    return Scaffold(
      appBar: AppBar(title: Text(stat.operatorName)),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(stat.operatorName, style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: accent)),
                const SizedBox(height: 4),
                Text('Present: ${stat.presentDays} Days • Day: ${stat.dayShifts} • Night: ${stat.nightShifts}', style: TextStyle(fontSize: 12.5, color: textSec)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    Text('Total Stitch: ${AppFormatters.formatInt(stat.totalStitch)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    Text('Avg / Shift: ${AppFormatters.formatInt(stat.avgStitch)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    Text('${prefs.currencySymbol}${AppFormatters.formatAmount(stat.totalAmount)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppTheme.successGreen)),
                  ],
                ),
                if (stat.machines.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Machines Worked: ${stat.machines.join(', ')}', style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder<List<OperatorAdvanceEntry>>(
            future: OperatorLedgerService.loadForOperator(stat.operatorName),
            builder: (context, snap) {
              final ledger = snap.data ?? const [];
              if (ledger.isEmpty) return const SizedBox.shrink();
              final paid = OperatorLedgerService.totalPaidOrAdvance(ledger);
              final net = stat.totalAmount - paid;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: MobileZoomableExcelTable(
                  title: 'Advance / Hisab (Net: ${prefs.currencySymbol}${AppFormatters.formatAmount(net)})',
                  accent: accent,
                  border: border,
                  cardBg: AppTheme.cardBg(context, prefs),
                  headers: const ['Date', 'Type', 'Amount', 'Notes'],
                  rightAligns: const [false, false, true, false],
                  rows: [
                    for (final r in ledger)
                      [
                        MobileZoomableExcelTable.cell(DateParseUtils.formatDmy(r.date)),
                        MobileZoomableExcelTable.cell(r.type, color: accent, weight: FontWeight.w600),
                        MobileZoomableExcelTable.cell('${prefs.currencySymbol}${AppFormatters.formatAmount(r.amount)}', color: AppTheme.warningAmber, weight: FontWeight.bold),
                        MobileZoomableExcelTable.cell(r.notes.isEmpty ? '-' : r.notes),
                      ],
                  ],
                  footerRow: [
                    'Total Paid',
                    '${ledger.length}',
                    '${prefs.currencySymbol}${AppFormatters.formatAmount(paid)}',
                    'Net: ${prefs.currencySymbol}${AppFormatters.formatAmount(net)}',
                  ],
                ),
              );
            },
          ),
          Text('Shift Work Log (${stat.entries.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 8),
          for (final e in stat.entries)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, prefs),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${DateParseUtils.formatDmy(e.date)} • ${e.khataName} ${e.machineNo} • ${e.shift}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 3),
                  Text('Stitch: ${AppFormatters.formatInt(e.totalStitch)} • Amt: ${prefs.currencySymbol}${AppFormatters.formatAmount(e.finalAmount)} • Design: ${e.designNo.isEmpty ? '-' : e.designNo}', style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

