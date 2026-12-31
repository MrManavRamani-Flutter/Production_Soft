import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../models/app_preferences.dart';
import 'mobile_analytics.dart';

/// Mobile Tab 2: Search, Filter (`All`, `Day`, `Night`, `Low`, `Idle`), Sort (`M.No`, `Amt ↓`, `Stitch ↓`, `Low ↑`)
/// with Wrap chips, zero ellipsis, zero horizontal scroll, and read-only detail bottom sheet.
class MobileMachinesTab extends StatefulWidget {
  final MobileSnapshot snapshot;
  final AppPreferences prefs;
  final Color accent;
  final Color border;
  final Widget filterHeader;
  final Future<void> Function() onRefresh;

  const MobileMachinesTab({
    super.key,
    required this.snapshot,
    required this.prefs,
    required this.accent,
    required this.border,
    required this.filterHeader,
    required this.onRefresh,
  });

  @override
  State<MobileMachinesTab> createState() => _MobileMachinesTabState();
}

class _MobileMachinesTabState extends State<MobileMachinesTab> {
  final _searchCtrl = TextEditingController();
  String _filter = 'All';
  String _sort = 'M.No';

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
              final kCmp = a.machine.khataName.compareTo(b.machine.khataName);
              return kCmp != 0 ? kCmp : a.machine.machineNo.compareTo(b.machine.machineNo);
            }(),
        });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filteredRows();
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
          const SizedBox(height: 10),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No machines match the active filters.')),
            )
          else
            for (final r in rows)
              InkWell(
                onTap: () => _openDetailSheet(context, r),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBg(context, widget.prefs),
                    border: Border.all(color: widget.border),
                    borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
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
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: widget.accent),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: (r.statusTag == 'OK'
                                      ? AppTheme.successGreen
                                      : (r.isLow ? AppTheme.warningAmber : AppTheme.dangerRed))
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              r.statusTag,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: r.statusTag == 'OK'
                                    ? AppTheme.successGreen
                                    : (r.isLow ? AppTheme.warningAmber : AppTheme.dangerRed),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text('Stitch: ${AppFormatters.formatInt(r.totalStitch)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          Text('${widget.prefs.currencySymbol}${AppFormatters.formatAmount(r.totalAmount)}', style: const TextStyle(fontSize: 12, color: AppTheme.successGreen, fontWeight: FontWeight.bold)),
                          Text('Day: ${r.dayCount} • Night: ${r.nightCount}', style: const TextStyle(fontSize: 11.5)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  void _openDetailSheet(BuildContext context, MobileMachineRow row) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                '${row.machine.khataName} • ${row.machine.machineNo} (Read-Only)',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                'Heads: ${row.machine.headCapacity} • Total Stitch: ${AppFormatters.formatInt(row.totalStitch)} • ${widget.prefs.currencySymbol}${AppFormatters.formatAmount(row.totalAmount)}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              const Divider(height: 20),
              if (row.entries.isEmpty)
                const Text('No production entries in the selected period.')
              else
                for (final e in row.entries)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(color: widget.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${DateParseUtils.formatDmy(e.date)} • ${e.shift} • ${e.operatorName}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 3),
                        Text('Stitch: ${AppFormatters.formatInt(e.totalStitch)} • Design: ${e.designNo.isEmpty ? '-' : e.designNo} • Frame: ${e.frame.isEmpty ? '-' : e.frame} • T.Break: ${e.threadBreakCount}', style: const TextStyle(fontSize: 12)),
                        Text('Amount: ${widget.prefs.currencySymbol}${AppFormatters.formatAmount(e.finalAmount)} • Time: ${e.embTime}', style: const TextStyle(fontSize: 12, color: AppTheme.successGreen, fontWeight: FontWeight.w600)),
                        if (e.notes.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text('Notes: ${e.notes}', style: const TextStyle(fontSize: 11.5)),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

