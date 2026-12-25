import 'package:flutter/material.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/hotkey_catalog.dart';
import '../../../core/utils/production_analytics.dart';
import '../../../core/utils/rankings_pdf_builder.dart';
import '../../../core/widgets/app_date_field.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/shortcut_badge.dart';
import '../../../models/app_preferences.dart';
import '../../../providers/production_state.dart';

/// Clean two-row filter & action header for [RankingsScreen] so dropdown labels
/// (such as "All Machines") never wrap onto two lines or clip vertically.
class RankingsFilterBar extends StatelessWidget {
  final ProductionState state;
  final AppPreferences prefs;
  final Color accent;
  final Color border;
  final int tab;
  final String khataFilter;
  final String machineFilter;
  final String shiftFilter;
  final String operatorFilter;
  final String sampleFilter;
  final RankingCalcMode calcMode;
  final PerformanceTier? perfFilter;
  final bool machineWiseOperators;
  final String groupBy; // 'none' | 'khata' | 'machine'
  final bool singleDateMode;
  final DateTime? singleDate;
  final DateTime? fromDate;
  final DateTime? toDate;
  final TextEditingController searchCtrl;
  final FocusNode searchFocus;
  final int enabledFieldCount;
  final ValueChanged<String> onKhataChanged;
  final ValueChanged<String> onMachineChanged;
  final ValueChanged<String> onShiftChanged;
  final ValueChanged<String> onOperatorChanged;
  final ValueChanged<String> onSampleChanged;
  final ValueChanged<RankingCalcMode> onCalcModeChanged;
  final ValueChanged<PerformanceTier?> onPerfChanged;
  final ValueChanged<bool> onMachineWiseChanged;
  final ValueChanged<String> onGroupByChanged;
  final ValueChanged<bool> onSingleDateModeChanged;
  final ValueChanged<DateTime?> onSingleDateChanged;
  final ValueChanged<DateTime?> onFromDateChanged;
  final ValueChanged<DateTime?> onToDateChanged;
  final VoidCallback onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onOpenFields;
  final VoidCallback onOpenPdf;
  final VoidCallback onReset;

  const RankingsFilterBar({
    super.key,
    required this.state,
    required this.prefs,
    required this.accent,
    required this.border,
    required this.tab,
    required this.khataFilter,
    required this.machineFilter,
    required this.shiftFilter,
    required this.operatorFilter,
    required this.sampleFilter,
    required this.calcMode,
    required this.perfFilter,
    required this.machineWiseOperators,
    required this.groupBy,
    required this.singleDateMode,
    required this.singleDate,
    required this.fromDate,
    required this.toDate,
    required this.searchCtrl,
    required this.searchFocus,
    required this.enabledFieldCount,
    required this.onKhataChanged,
    required this.onMachineChanged,
    required this.onShiftChanged,
    required this.onOperatorChanged,
    required this.onSampleChanged,
    required this.onCalcModeChanged,
    required this.onPerfChanged,
    required this.onMachineWiseChanged,
    required this.onGroupByChanged,
    required this.onSingleDateModeChanged,
    required this.onSingleDateChanged,
    required this.onFromDateChanged,
    required this.onToDateChanged,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onOpenFields,
    required this.onOpenPdf,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final machines = state.machinesForKhata(khataFilter);
    final showKhataSuffix = khataFilter == AppStrings.allKhatas;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, prefs),
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Title + Search + Primary Actions
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.emoji_events_rounded, color: accent, size: 20),
                  const SizedBox(width: 6),
                  const Text(
                    'Rankings & Attendance',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                  ),
                ],
              ),
              SizedBox(
                width: 210,
                child: TextField(
                  controller: searchCtrl,
                  focusNode: searchFocus,
                  onChanged: (_) => onSearchChanged(),
                  decoration: InputDecoration(
                    hintText: 'Search Op, M.No, D.No...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 16),
                    suffixIcon: searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16),
                            tooltip: 'Clear Search',
                            onPressed: onClearSearch,
                          )
                        : Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                ShortcutBadge(
                                  HotkeyCatalog.label(prefs, HotkeyCatalog.rankingsSearch),
                                  prefs: prefs,
                                ),
                              ],
                            ),
                          ),
                    isDense: true,
                  ),
                ),
              ),
              if (tab == 0)
                OutlinedButton.icon(
                  onPressed: onOpenFields,
                  icon: const Icon(Icons.view_column_rounded, size: 16),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Fields ($enabledFieldCount)'),
                      const SizedBox(width: 5),
                      ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.rankingsFields), prefs: prefs),
                    ],
                  ),
                ),
              ElevatedButton.icon(
                onPressed: onOpenPdf,
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('PDF Preview'),
                    const SizedBox(width: 5),
                    ShortcutBadge(
                      HotkeyCatalog.label(prefs, HotkeyCatalog.rankingsPdf),
                      prefs: prefs,
                      inverted: true,
                    ),
                  ],
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: AppTheme.contrastText(accent),
                ),
              ),
              OutlinedButton.icon(
                onPressed: onReset,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Reset'),
                    const SizedBox(width: 5),
                    ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.rankingsReset), prefs: prefs),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Row 2: Cleanly spaced single-line Filters & Date Controls
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 145,
                child: AppDropdown<String>(
                  label: '',
                  value: khataFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: AppStrings.allKhatas, child: Text(AppStrings.allKhatas)),
                    ...state.activeKhatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))),
                  ],
                  onChanged: (v) => onKhataChanged(v ?? AppStrings.allKhatas),
                ),
              ),
              SizedBox(
                width: 165,
                child: AppDropdown<String>(
                  label: '',
                  value: machineFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: AppStrings.allMachines, child: Text(AppStrings.allMachines)),
                    ...machines.map((m) {
                      final key = '${m.khataName}::${m.machineNo}';
                      final label = showKhataSuffix ? '${m.machineNo} (${m.khataName})' : m.machineNo;
                      return DropdownMenuItem(value: key, child: Text(label));
                    }),
                  ],
                  onChanged: (v) => onMachineChanged(v ?? AppStrings.allMachines),
                ),
              ),
              SizedBox(
                width: 118,
                child: AppDropdown<String>(
                  label: '',
                  value: shiftFilter,
                  prefs: prefs,
                  items: const [
                    DropdownMenuItem(value: AppStrings.shiftAll, child: Text(AppStrings.shiftAll)),
                    DropdownMenuItem(value: AppStrings.shiftDay, child: Text(AppStrings.shiftDay)),
                    DropdownMenuItem(value: AppStrings.shiftNight, child: Text(AppStrings.shiftNight)),
                  ],
                  onChanged: (v) => onShiftChanged(v ?? AppStrings.shiftAll),
                ),
              ),
              SizedBox(
                width: 160,
                child: AppDropdown<String>(
                  label: '',
                  value: operatorFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: AppStrings.allOperators, child: Text(AppStrings.allOperators)),
                    ...state.activeOperators.map((o) => DropdownMenuItem(value: o.name, child: Text(o.name))),
                  ],
                  onChanged: (v) => onOperatorChanged(v ?? AppStrings.allOperators),
                ),
              ),
              SizedBox(
                width: 125,
                child: AppDropdown<String>(
                  label: '',
                  value: sampleFilter,
                  prefs: prefs,
                  items: const [
                    DropdownMenuItem(value: 'Real', child: Text('Real Only')),
                    DropdownMenuItem(value: 'Sample', child: Text('Sample Only')),
                    DropdownMenuItem(value: 'All', child: Text('All')),
                  ],
                  onChanged: (v) => onSampleChanged(v ?? 'Real'),
                ),
              ),
              SizedBox(
                width: 185,
                child: AppDropdown<RankingCalcMode>(
                  label: '',
                  value: calcMode,
                  prefs: prefs,
                  items: RankingCalcMode.values
                      .map((m) => DropdownMenuItem(value: m, child: Text('Rank: ${m.label}')))
                      .toList(),
                  onChanged: (v) => onCalcModeChanged(v ?? RankingCalcMode.totalStitch),
                ),
              ),
              SizedBox(
                width: 155,
                child: AppDropdown<PerformanceTier?>(
                  label: '',
                  value: perfFilter,
                  prefs: prefs,
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All Perf Tiers')),
                    ...PerformanceTier.values.map((t) => DropdownMenuItem(value: t, child: Text(t.filterLabel))),
                  ],
                  onChanged: onPerfChanged,
                ),
              ),
              if (tab == 0) ...[
                SizedBox(
                  width: 175,
                  child: AppDropdown<bool>(
                    label: '',
                    value: machineWiseOperators,
                    prefs: prefs,
                    items: const [
                      DropdownMenuItem(value: false, child: Text('Op: Combined (+M.No)')),
                      DropdownMenuItem(value: true, child: Text('Op + M.No (Per Machine)')),
                    ],
                    onChanged: (v) => onMachineWiseChanged(v ?? false),
                  ),
                ),
                SizedBox(
                  width: 155,
                  child: AppDropdown<String>(
                    label: '',
                    value: groupBy,
                    prefs: prefs,
                    items: const [
                      DropdownMenuItem(value: 'none', child: Text('Table: Single List')),
                      DropdownMenuItem(value: 'khata', child: Text('Group: Khata-wise')),
                      DropdownMenuItem(value: 'machine', child: Text('Group: Machine-wise')),
                    ],
                    onChanged: (v) => onGroupByChanged(v ?? 'none'),
                  ),
                ),
              ],
              ChoiceChip(
                label: const Text('Single Date'),
                selected: singleDateMode,
                onSelected: (_) => onSingleDateModeChanged(true),
              ),
              ChoiceChip(
                label: const Text('Range'),
                selected: !singleDateMode,
                onSelected: (_) => onSingleDateModeChanged(false),
              ),
              if (singleDateMode)
                SizedBox(
                  width: 165,
                  child: AppDateField(
                    value: singleDate,
                    hint: 'Single Date',
                    prefs: prefs,
                    allowClear: true,
                    onChanged: onSingleDateChanged,
                  ),
                )
              else ...[
                SizedBox(
                  width: 165,
                  child: AppDateField(
                    value: fromDate,
                    hint: 'From Date',
                    prefs: prefs,
                    allowClear: true,
                    onChanged: onFromDateChanged,
                  ),
                ),
                SizedBox(
                  width: 165,
                  child: AppDateField(
                    value: toDate,
                    hint: 'To Date',
                    prefs: prefs,
                    allowClear: true,
                    onChanged: onToDateChanged,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

