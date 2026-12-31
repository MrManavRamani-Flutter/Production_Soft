import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../models/app_preferences.dart';
import 'mobile_analytics.dart';
import 'mobile_excel_sheet_screen.dart';
import 'mobile_machine_detail_screen.dart';

/// Mobile Tab 2: Search, Filter (`All`, `Day`, `Night`, `Low`, `Idle`), Sort (`M.No`, `Amt ↓`, `Stitch ↓`, `Low ↑`),
/// Card / Excel Table view switcher, machine run progress bars, and full-screen Machine Detail page.
class MobileMachinesTab extends StatefulWidget {
  final MobileSnapshot snapshot;
  final AppPreferences prefs;
  final Color accent;
  final Color border;
  final Widget filterHeader;
  final Future<void> Function() onRefresh;
  final Set<String> pinnedMachines;
  final ValueChanged<String>? onTogglePin;

  const MobileMachinesTab({
    super.key,
    required this.snapshot,
    required this.prefs,
    required this.accent,
    required this.border,
    required this.filterHeader,
    required this.onRefresh,
    this.pinnedMachines = const {},
    this.onTogglePin,
  });

  @override
  State<MobileMachinesTab> createState() => _MobileMachinesTabState();
}

class _MobileMachinesTabState extends State<MobileMachinesTab> {
  final _searchCtrl = TextEditingController();
  String _filter = 'All';
  String _sort = 'M.No';
  bool _excelMode = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<MobileMachineRow> _filteredRows() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final list = widget.snapshot.machineRows.where((r) {
      if (_filter == 'Day' && r.dayCount == 0) return false;
      if (_filter == 'Night' && r.nightCount == 0) return false;
      if (_filter == 'Low' && !r.isLow) return false;
      if (_filter == 'Idle' && !r.isIdle) return false;
      if (q.isNotEmpty) {
        final matchM = r.machine.machineNo.toLowerCase().contains(q) ||
            r.machine.khataName.toLowerCase().contains(q) ||
            r.entries.any((e) => e.operatorName.toLowerCase().contains(q) || e.designNo.toLowerCase().contains(q));
        if (!matchM) return false;
      }
      return true;
    }).toList();

    list.sort((a, b) => switch (_sort) {
          'Amt ↓' => b.totalAmount.compareTo(a.totalAmount),
          'Stitch ↓' => b.totalStitch.compareTo(a.totalStitch),
          'Low ↑' => a.totalStitch.compareTo(b.totalStitch),
          _ => () {
              final pA = widget.pinnedMachines.contains(a.machine.compositeKey) ? 0 : 1;
              final pB = widget.pinnedMachines.contains(b.machine.compositeKey) ? 0 : 1;
              if (pA != pB) return pA.compareTo(pB);
              final kCmp = a.machine.khataName.compareTo(b.machine.khataName);
              return kCmp != 0 ? kCmp : a.machine.machineNo.compareTo(b.machine.machineNo);
            }(),
        });
    return list;
  }

  void _openDetail(BuildContext context, MobileMachineRow row) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MobileMachineDetailScreen(
          row: row,
          snapshot: widget.snapshot,
          prefs: widget.prefs,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filteredRows();
    final maxStitch = rows.isEmpty
        ? 1
        : rows.map((r) => r.totalStitch).reduce((a, b) => a > b ? a : b).clamp(1, 1 << 30);

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          widget.filterHeader,
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search machine, khata, operator, design',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(widget.prefs.borderRadius)),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: ['All', 'Day', 'Night', 'Low', 'Idle']
                .map((f) => ChoiceChip(
                      label: Text(f, style: const TextStyle(fontSize: 12)),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ))
                .toList(),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Sort:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              for (final s in const ['M.No', 'Amt ↓', 'Stitch ↓', 'Low ↑'])
                ChoiceChip(
                  label: Text(s, style: const TextStyle(fontSize: 11.5)),
                  selected: _sort == s,
                  onSelected: (_) => setState(() => _sort = s),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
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
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MobileExcelSheetScreen(snapshot: widget.snapshot, prefs: widget.prefs),
                  ),
                ),
                icon: const Icon(Icons.table_chart_rounded, size: 15),
                label: const Text('Full Excel Sheet', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No machines match the active filters.')),
            )
          else if (_excelMode)
            _buildExcelSummaryTable(context, rows)
          else
            for (final r in rows) _buildMachineCard(context, r, maxStitch),
        ],
      ),
    );
  }

  Widget _buildMachineCard(BuildContext context, MobileMachineRow r, int maxStitch) {
    final statusColor = r.statusTag == 'OK'
        ? AppTheme.successGreen
        : (r.isLow ? AppTheme.warningAmber : AppTheme.dangerRed);
    final ops = r.entries.map((e) => e.operatorName.trim()).where((o) => o.isNotEmpty).toSet().join(', ');
    final designs = r.entries.map((e) => e.designNo.trim()).where((d) => d.isNotEmpty).toSet().join(', ');
    final ratio = (r.totalStitch / maxStitch).clamp(0.0, 1.0);
    final mTarget = widget.snapshot.range.dayCount * 2 * widget.prefs.dailyStitchTarget;
    final mTargetPct = mTarget <= 0 ? 0 : ((r.totalStitch / mTarget) * 100).round();

    return InkWell(
      onTap: () => _openDetail(context, r),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context, widget.prefs),
          border: Border.all(color: widget.border),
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
                Text(
                  '${r.machine.khataName} • ${r.machine.machineNo}',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: widget.accent),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    r.statusTag,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: statusColor),
                  ),
                ),
                Text('(${r.machine.headCapacity}H)', style: const TextStyle(fontSize: 11.5)),
                if (widget.onTogglePin != null)
                  InkWell(
                    onTap: () => widget.onTogglePin!(r.machine.compositeKey),
                    child: Icon(
                      widget.pinnedMachines.contains(r.machine.compositeKey)
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      size: 18,
                      color: widget.pinnedMachines.contains(r.machine.compositeKey)
                          ? AppTheme.warningAmber
                          : AppTheme.textSecondary(context, widget.prefs),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
              color: statusColor,
              backgroundColor: widget.border.withValues(alpha: 0.35),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('Stitch: ${AppFormatters.formatInt(r.totalStitch)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                Text('${widget.prefs.currencySymbol}${AppFormatters.formatAmount(r.totalAmount)}', style: const TextStyle(fontSize: 12, color: AppTheme.successGreen, fontWeight: FontWeight.bold)),
                Text('Day: ${r.dayCount} • Night: ${r.nightCount}', style: const TextStyle(fontSize: 11.5)),
                if (mTarget > 0)
                  Text('Target: $mTargetPct%', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: mTargetPct >= 85 ? AppTheme.successGreen : AppTheme.warningAmber)),
              ],
            ),
            if (ops.isNotEmpty || designs.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '${ops.isNotEmpty ? 'Op: $ops' : ''}'
                '${ops.isNotEmpty && designs.isNotEmpty ? '  •  ' : ''}'
                '${designs.isNotEmpty ? 'Design: $designs' : ''}',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, widget.prefs)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExcelSummaryTable(BuildContext context, List<MobileMachineRow> rows) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, widget.prefs),
        border: Border.all(color: widget.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: widget.accent.withValues(alpha: 0.14),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            ),
            child: const Row(
              children: [
                Expanded(flex: 3, child: Text('Machine', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                Expanded(flex: 2, child: Text('D/N', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                Expanded(flex: 3, child: Text('Stitch', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                Expanded(flex: 3, child: Text('Amount', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                Expanded(flex: 2, child: Text('Sts', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
              ],
            ),
          ),
          for (int i = 0; i < rows.length; i++)
            () {
              final r = rows[i];
              final statusColor = r.statusTag == 'OK'
                  ? AppTheme.successGreen
                  : (r.isLow ? AppTheme.warningAmber : AppTheme.dangerRed);
              return InkWell(
                onTap: () => _openDetail(context, r),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: i.isEven ? Colors.transparent : widget.border.withValues(alpha: 0.12),
                    border: Border(top: BorderSide(color: widget.border.withValues(alpha: 0.45), width: 0.6)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${r.machine.khataName} ${r.machine.machineNo}',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5, color: widget.accent),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text('${r.dayCount}/${r.nightCount}', style: const TextStyle(fontSize: 11.5)),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          AppFormatters.formatInt(r.totalStitch),
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${widget.prefs.currencySymbol}${AppFormatters.formatAmount(r.totalAmount)}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.successGreen),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          r.statusTag,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: statusColor),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}
