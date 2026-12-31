import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../models/app_preferences.dart';
import '../models/production_entry.dart';
import 'mobile_analytics.dart';

/// Full-screen Sample & OFF / Breakdown Log showing exact dates, machines, operators & reasons/notes.
class MobileSampleOffScreen extends StatefulWidget {
  final List<ProductionEntry> allEntries;
  final MobileDateRange range;
  final String khataFilter;
  final AppPreferences prefs;

  const MobileSampleOffScreen({
    super.key,
    required this.allEntries,
    required this.range,
    required this.khataFilter,
    required this.prefs,
  });

  @override
  State<MobileSampleOffScreen> createState() => _MobileSampleOffScreenState();
}

class _MobileSampleOffScreenState extends State<MobileSampleOffScreen> {
  String _tab = 'OFF';

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(widget.prefs.accentColorHex);
    final border = AppTheme.border(context, widget.prefs);
    final inRange = widget.allEntries.where((e) {
      final d = DateParseUtils.dateOnly(e.date);
      if (d.isBefore(widget.range.start) || d.isAfter(widget.range.end)) return false;
      if (widget.khataFilter != 'All' && e.khataName.toLowerCase() != widget.khataFilter.toLowerCase()) {
        return false;
      }
      return true;
    }).toList();

    final offList = inRange.where((e) => e.isBreakdown).toList()..sort((a, b) => b.date.compareTo(a.date));
    final sampleList = inRange.where((e) => e.isSample).toList()..sort((a, b) => b.date.compareTo(a.date));
    final activeList = _tab == 'OFF' ? offList : sampleList;

    return Scaffold(
      appBar: AppBar(title: Text('Sample & OFF Log (${widget.range.label})')),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, widget.prefs),
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: Text('OFF / Breakdown (${offList.length})', style: const TextStyle(fontSize: 12)),
                  selected: _tab == 'OFF',
                  onSelected: (_) => setState(() => _tab = 'OFF'),
                ),
                ChoiceChip(
                  label: Text('Samples (${sampleList.length})', style: const TextStyle(fontSize: 12)),
                  selected: _tab == 'Samples',
                  onSelected: (_) => setState(() => _tab = 'Samples'),
                ),
              ],
            ),
          ),
          Expanded(
            child: activeList.isEmpty
                ? Center(
                    child: Text(
                      _tab == 'OFF' ? 'No OFF / Breakdown entries in this period.' : 'No Sample entries in this period.',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: activeList.length,
                    itemBuilder: (_, i) {
                      final e = activeList[i];
                      final color = _tab == 'OFF' ? AppTheme.dangerRed : AppTheme.samplePurple;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(context, widget.prefs),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: color.withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${DateParseUtils.formatDmy(e.date)} • ${e.khataName} ${e.machineNo} (${e.shift})',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accent),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Operator: ${e.operatorName.isEmpty ? '-' : e.operatorName} • Design: ${e.designNo.isEmpty ? '-' : e.designNo}'
                              '${_tab == 'Samples' ? ' • Stitch: ${AppFormatters.formatInt(e.totalStitch)}' : ''}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            if (e.notes.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text('Reason / Notes: ${e.notes}', style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
                              ),
                          ],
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

