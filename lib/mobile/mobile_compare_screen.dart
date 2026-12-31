import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../models/app_preferences.dart';
import '../models/auth_user.dart';
import '../models/machine_unit.dart';
import '../models/production_entry.dart';
import 'mobile_analytics.dart';

/// Full-screen Side-by-Side Comparison (Period A vs B, or Khata A vs Khata B).
class MobileCompareScreen extends StatefulWidget {
  final List<ProductionEntry> allEntries;
  final List<MachineUnit> activeMachines;
  final AppPreferences prefs;
  final AuthUser? user;
  final List<String> khatas;

  const MobileCompareScreen({
    super.key,
    required this.allEntries,
    required this.activeMachines,
    required this.prefs,
    this.user,
    required this.khatas,
  });

  @override
  State<MobileCompareScreen> createState() => _MobileCompareScreenState();
}

class _MobileCompareScreenState extends State<MobileCompareScreen> {
  String _mode = 'Period'; // Period | Khata
  MobileDatePreset _presetA = MobileDatePreset.today;
  MobileDatePreset _presetB = MobileDatePreset.yesterday;
  late String _khataA = widget.khatas.length > 1 ? widget.khatas[1] : 'All';
  late String _khataB = widget.khatas.length > 2 ? widget.khatas[2] : 'All';

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(widget.prefs.accentColorHex);
    final border = AppTheme.border(context, widget.prefs);

    final snapA = MobileSnapshot.build(
      allEntries: widget.allEntries,
      activeMachines: widget.activeMachines,
      range: MobileDateRange.resolve(_presetA),
      khataFilter: _mode == 'Khata' ? _khataA : 'All',
      lowStitchThreshold: widget.prefs.lowStitchThreshold,
      user: widget.user,
    );
    final snapB = MobileSnapshot.build(
      allEntries: widget.allEntries,
      activeMachines: widget.activeMachines,
      range: MobileDateRange.resolve(_mode == 'Period' ? _presetB : _presetA),
      khataFilter: _mode == 'Khata' ? _khataB : 'All',
      lowStitchThreshold: widget.prefs.lowStitchThreshold,
      user: widget.user,
    );

    final stitchDiff = snapA.totalStitch - snapB.totalStitch;
    final amtDiff = snapA.totalAmount - snapB.totalAmount;

    return Scaffold(
      appBar: AppBar(title: const Text('Side-by-Side Compare')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Compare Dates'),
                selected: _mode == 'Period',
                onSelected: (_) => setState(() => _mode = 'Period'),
              ),
              ChoiceChip(
                label: const Text('Compare Khatas'),
                selected: _mode == 'Khata',
                onSelected: (_) => setState(() => _mode = 'Khata'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_mode == 'Period') ...[
            _presetSelector('Side A', _presetA, (p) => setState(() => _presetA = p), border),
            const SizedBox(height: 8),
            _presetSelector('Side B', _presetB, (p) => setState(() => _presetB = p), border),
          ] else ...[
            _presetSelector('Date Range', _presetA, (p) => setState(() => _presetA = p), border),
            const SizedBox(height: 8),
            _khataSelector('Khata A', _khataA, (k) => setState(() => _khataA = k), border),
            const SizedBox(height: 8),
            _khataSelector('Khata B', _khataB, (k) => setState(() => _khataB = k), border),
          ],
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _sideCard(_mode == 'Period' ? snapA.range.label : _khataA, snapA, accent, border)),
              const SizedBox(width: 8),
              Expanded(child: _sideCard(_mode == 'Period' ? snapB.range.label : _khataB, snapB, AppTheme.infoBlue, border)),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: (stitchDiff >= 0 ? AppTheme.successGreen : AppTheme.dangerRed).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: stitchDiff >= 0 ? AppTheme.successGreen : AppTheme.dangerRed),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Difference (A − B)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 4),
                Text(
                  'Stitch: ${stitchDiff >= 0 ? '+' : ''}${AppFormatters.formatInt(stitchDiff)}',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: stitchDiff >= 0 ? AppTheme.successGreen : AppTheme.dangerRed),
                ),
                Text(
                  'Amount: ${amtDiff >= 0 ? '+' : ''}${widget.prefs.currencySymbol}${AppFormatters.formatAmount(amtDiff)}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _presetSelector(String title, MobileDatePreset val, ValueChanged<MobileDatePreset> onPick, Color border) {
    const items = [
      (MobileDatePreset.today, 'Today'),
      (MobileDatePreset.yesterday, 'Yesterday'),
      (MobileDatePreset.thisMonth, 'This Month'),
      (MobileDatePreset.prevMonth, 'Prev Month'),
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('$title:', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
        for (final item in items)
          ChoiceChip(
            label: Text(item.$2, style: const TextStyle(fontSize: 11.5)),
            selected: val == item.$1,
            onSelected: (_) => onPick(item.$1),
          ),
      ],
    );
  }

  Widget _khataSelector(String title, String val, ValueChanged<String> onPick, Color border) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('$title:', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
        for (final k in widget.khatas)
          ChoiceChip(
            label: Text(k, style: const TextStyle(fontSize: 11.5)),
            selected: val == k,
            onSelected: (_) => onPick(k),
          ),
      ],
    );
  }

  Widget _sideCard(String title, MobileSnapshot s, Color color, Color border) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, widget.prefs),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: color)),
          const Divider(height: 14),
          Text('Stitch: ${AppFormatters.formatInt(s.totalStitch)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 3),
          Text('Amt: ${widget.prefs.currencySymbol}${AppFormatters.formatAmount(s.totalAmount)}', style: const TextStyle(fontSize: 12, color: AppTheme.successGreen, fontWeight: FontWeight.bold)),
          const SizedBox(height: 3),
          Text('Shifts: ${s.entries.length}/${s.expectedSlots}', style: const TextStyle(fontSize: 11.5)),
          Text('Day: ${s.dayCount} • Night: ${s.nightCount}', style: const TextStyle(fontSize: 11.5)),
          Text('OFF: ${s.offCount}', style: const TextStyle(fontSize: 11.5, color: AppTheme.dangerRed)),
        ],
      ),
    );
  }
}

