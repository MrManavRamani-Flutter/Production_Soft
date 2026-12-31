import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../models/app_preferences.dart';
import '../models/machine_unit.dart';
import '../models/production_entry.dart';
import 'mobile_analytics.dart';
import 'mobile_machine_detail_screen.dart';

/// Full-screen Global Search across all authorized entries (Design, Operator, Machine, Frame, Notes).
class MobileSearchScreen extends StatefulWidget {
  final List<ProductionEntry> allEntries;
  final List<MachineUnit> activeMachines;
  final AppPreferences prefs;
  final MobileSnapshot currentSnapshot;

  const MobileSearchScreen({
    super.key,
    required this.allEntries,
    required this.activeMachines,
    required this.prefs,
    required this.currentSnapshot,
  });

  @override
  State<MobileSearchScreen> createState() => _MobileSearchScreenState();
}

class _MobileSearchScreenState extends State<MobileSearchScreen> {
  final _ctrl = TextEditingController();
  String _mode = 'All';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<ProductionEntry> _results() {
    final q = _ctrl.text.trim().toLowerCase();
    final list = widget.allEntries.where((e) {
      if (_mode == 'Sample' && !e.isSample) return false;
      if (_mode == 'OFF' && !e.isBreakdown) return false;
      if (_mode == 'Day' && e.shift.toLowerCase() != 'day') return false;
      if (_mode == 'Night' && e.shift.toLowerCase() != 'night') return false;
      if (q.isEmpty) return true;
      return e.designNo.toLowerCase().contains(q) ||
          e.operatorName.toLowerCase().contains(q) ||
          e.machineNo.toLowerCase().contains(q) ||
          e.khataName.toLowerCase().contains(q) ||
          e.frame.toLowerCase().contains(q) ||
          e.notes.toLowerCase().contains(q);
    }).toList();
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(widget.prefs.accentColorHex);
    final border = AppTheme.border(context, widget.prefs);
    final rows = _results();
    final shown = rows.take(120).toList();
    final totalStitch = rows.fold<int>(0, (s, e) => s + e.totalStitch);
    final totalAmount = rows.fold<double>(0.0, (s, e) => s + e.finalAmount);

    return Scaffold(
      appBar: AppBar(title: const Text('Global Search')),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, widget.prefs),
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _ctrl,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search Design, Operator, Machine, Frame, Notes...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _ctrl.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _ctrl.clear();
                              setState(() {});
                            },
                          ),
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(widget.prefs.borderRadius)),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: const ['All', 'Day', 'Night', 'OFF', 'Sample']
                      .map((m) => ChoiceChip(
                            label: Text(m, style: const TextStyle(fontSize: 11.5)),
                            selected: _mode == m,
                            onSelected: (_) => setState(() => _mode = m),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 6),
                Text(
                  'Matches: ${rows.length} entries • Stitch: ${AppFormatters.formatInt(totalStitch)} • ${widget.prefs.currencySymbol}${AppFormatters.formatAmount(totalAmount)}',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? const Center(child: Text('No matching entries found.'))
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final e = shown[i];
                      return InkWell(
                        onTap: () {
                          final existing = widget.currentSnapshot.machineRows
                              .where((r) =>
                                  r.machine.khataName.toLowerCase() == e.khataName.toLowerCase() &&
                                  r.machine.machineNo.toUpperCase() == e.machineNo.toUpperCase())
                              .firstOrNull;
                          final mRow = existing ??
                              () {
                                final mEntries = widget.allEntries
                                    .where((x) =>
                                        x.khataName.toLowerCase() == e.khataName.toLowerCase() &&
                                        x.machineNo.toUpperCase() == e.machineNo.toUpperCase())
                                    .toList()
                                  ..sort((a, b) => b.date.compareTo(a.date));
                                return MobileMachineRow(
                                  machine: MachineUnit(
                                    machineNo: e.machineNo,
                                    khataName: e.khataName,
                                    headCapacity: e.heads,
                                    isActive: false,
                                  ),
                                  totalStitch: mEntries.fold(0, (s, x) => s + x.totalStitch),
                                  totalAmount: mEntries.fold(0.0, (s, x) => s + x.finalAmount),
                                  dayCount: mEntries.where((x) => x.shift.toLowerCase() != 'night').length,
                                  nightCount: mEntries.where((x) => x.shift.toLowerCase() == 'night').length,
                                  offCount: mEntries.where((x) => x.isBreakdown).length,
                                  isIdle: false,
                                  isLow: false,
                                  statusTag: 'HISTORY',
                                  entries: mEntries,
                                );
                              }();
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => MobileMachineDetailScreen(
                                row: mRow,
                                snapshot: widget.currentSnapshot,
                                prefs: widget.prefs,
                              ),
                            ),
                          );
                        },
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context, widget.prefs),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: e.isBreakdown ? AppTheme.dangerRed.withValues(alpha: 0.45) : border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 2,
                                children: [
                                  Text(
                                    '${DateParseUtils.formatDmy(e.date)} • ${e.khataName} ${e.machineNo} (${e.shift})',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: accent),
                                  ),
                                  if (e.isBreakdown)
                                    const Text('OFF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.dangerRed)),
                                  if (e.isSample)
                                    const Text('SAMPLE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.samplePurple)),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Op: ${e.operatorName.isEmpty ? '-' : e.operatorName} • Design: ${e.designNo.isEmpty ? '-' : e.designNo} • Stitch: ${AppFormatters.formatInt(e.totalStitch)} • ${widget.prefs.currencySymbol}${AppFormatters.formatAmount(e.finalAmount)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              if (e.notes.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text('Notes: ${e.notes}', style: const TextStyle(fontSize: 11.5)),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

