import 'package:flutter/material.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/pdf_report_models.dart';
import '../../../core/utils/rankings_pdf_builder.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../models/app_preferences.dart';
import '../../../models/khata_account.dart';

/// Reusable collapsible group card for organizing PDF Export Studio controls cleanly.
class PdfFilterGroupCard extends StatefulWidget {
  final String title;
  final IconData icon;
  final AppPreferences prefs;
  final Color border;
  final Color accent;
  final String? badgeText;
  final Color? badgeColor;
  final Widget? headerAction;
  final bool initiallyExpanded;
  final List<Widget> children;

  const PdfFilterGroupCard({
    super.key,
    required this.title,
    required this.icon,
    required this.prefs,
    required this.border,
    required this.accent,
    this.badgeText,
    this.badgeColor,
    this.headerAction,
    this.initiallyExpanded = true,
    required this.children,
  });

  @override
  State<PdfFilterGroupCard> createState() => _PdfFilterGroupCardState();
}

class _PdfFilterGroupCardState extends State<PdfFilterGroupCard> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final subtle = AppTheme.surfaceSubtle(context, widget.prefs);
    final badgeBg = (widget.badgeColor ?? widget.accent).withValues(alpha: 0.14);
    final badgeFg = widget.badgeColor ?? widget.accent;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: subtle.withValues(alpha: 0.45),
        border: Border.all(color: widget.border),
        borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(widget.prefs.borderRadius),
              bottom: _expanded ? Radius.zero : Radius.circular(widget.prefs.borderRadius),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: subtle,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(widget.prefs.borderRadius - 1),
                  bottom: _expanded ? Radius.zero : Radius.circular(widget.prefs.borderRadius - 1),
                ),
                border: _expanded ? Border(bottom: BorderSide(color: widget.border)) : null,
              ),
              child: Row(
                children: [
                  Icon(widget.icon, size: 15, color: widget.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.2,
                        color: AppTheme.textPrimary(context, widget.prefs),
                      ),
                    ),
                  ),
                  if (widget.badgeText != null && widget.badgeText!.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        widget.badgeText!,
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeFg),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (widget.headerAction != null) ...[
                    widget.headerAction!,
                    const SizedBox(width: 2),
                  ],
                  Icon(
                    _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    size: 18,
                    color: AppTheme.textSecondary(context, widget.prefs),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: widget.children,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Separate Stitch-wise & Amount-wise filter controls card for PDF Export Studio.
class PdfStitchAmountFilterGroup extends StatelessWidget {
  final AppPreferences prefs;
  final Color border;
  final Color accent;
  final StitchFilterOption stitchFilter;
  final AmountFilterOption amountFilter;
  final bool includeAmount;
  final ValueChanged<StitchFilterOption> onStitchChanged;
  final ValueChanged<AmountFilterOption> onAmountChanged;
  final VoidCallback onReset;

  const PdfStitchAmountFilterGroup({
    super.key,
    required this.prefs,
    required this.border,
    required this.accent,
    required this.stitchFilter,
    required this.amountFilter,
    required this.includeAmount,
    required this.onStitchChanged,
    required this.onAmountChanged,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final activeCount = (stitchFilter != StitchFilterOption.all ? 1 : 0) +
        (amountFilter != AmountFilterOption.all ? 1 : 0);

    return PdfFilterGroupCard(
      title: 'Stitch & Amount Filters',
      icon: Icons.filter_alt_rounded,
      prefs: prefs,
      border: border,
      accent: accent,
      badgeText: activeCount > 0 ? '$activeCount active' : 'Separate',
      badgeColor: activeCount > 0 ? AppTheme.warningAmber : accent,
      headerAction: activeCount > 0
          ? TextButton(
              onPressed: onReset,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                minimumSize: const Size(0, 24),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Clear', style: TextStyle(fontSize: 11)),
            )
          : null,
      children: [
        _FilterSubLabel(
          label: 'Stitch-wise Filter (St.# / Perf)',
          color: accent,
        ),
        const SizedBox(height: 5),
        AppDropdown<StitchFilterOption>(
          label: 'Stitch Filter',
          value: stitchFilter,
          prefs: prefs,
          items: StitchFilterOption.values
              .map((o) => DropdownMenuItem(value: o, child: Text(o.label)))
              .toList(),
          onChanged: (v) => onStitchChanged(v ?? StitchFilterOption.all),
        ),
        const SizedBox(height: 10),
        _FilterSubLabel(
          label: includeAmount
              ? 'Amount-wise Filter (Amt.#)'
              : 'Amount-wise Filter (Amt.# hidden in PDF)',
          color: AppTheme.successGreen,
        ),
        const SizedBox(height: 5),
        AppDropdown<AmountFilterOption>(
          label: 'Amount Filter',
          value: amountFilter,
          prefs: prefs,
          items: AmountFilterOption.values
              .map((o) => DropdownMenuItem(value: o, child: Text(o.label)))
              .toList(),
          onChanged: (v) => onAmountChanged(v ?? AmountFilterOption.all),
        ),
      ],
    );
  }
}

class _FilterSubLabel extends StatelessWidget {
  final String label;
  final Color color;

  const _FilterSubLabel({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
  }
}

/// Collapsible Columns & Table Display customization card for PDF Export Studio.
class PdfColumnsStyleGroup extends StatelessWidget {
  final AppPreferences prefs;
  final Color border;
  final Color accent;
  final String reportType;
  final Set<String> rankingFields;
  final List<KhataAccount> orderedKhatas;
  final String selectedColKhata;
  final PdfColumnConfig colCfg;
  final bool autoHideEmptyItemMeter;
  final bool khataWiseSeparate;
  final bool highlightLowStitch;
  final bool showSummaryBar;
  final void Function(String fieldId, bool selected) onToggleRankingField;
  final ValueChanged<String> onSelectedColKhataChanged;
  final ValueChanged<PdfColumnConfig> onUpdateActiveCols;
  final ValueChanged<bool> onAutoHideChanged;
  final ValueChanged<bool> onKhataSeparateChanged;
  final ValueChanged<bool> onHighlightChanged;
  final ValueChanged<bool> onSummaryBarChanged;

  const PdfColumnsStyleGroup({
    super.key,
    required this.prefs,
    required this.border,
    required this.accent,
    required this.reportType,
    required this.rankingFields,
    required this.orderedKhatas,
    required this.selectedColKhata,
    required this.colCfg,
    required this.autoHideEmptyItemMeter,
    required this.khataWiseSeparate,
    required this.highlightLowStitch,
    required this.showSummaryBar,
    required this.onToggleRankingField,
    required this.onSelectedColKhataChanged,
    required this.onUpdateActiveCols,
    required this.onAutoHideChanged,
    required this.onKhataSeparateChanged,
    required this.onHighlightChanged,
    required this.onSummaryBarChanged,
  });

  Widget _chip(String label, bool selected, ValueChanged<bool> onChanged) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: selected,
      onSelected: onChanged,
      visualDensity: VisualDensity.compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PdfFilterGroupCard(
      title: reportType == 'operator_ranking'
          ? 'Visible Ranking Fields'
          : 'Columns & Table Options',
      icon: Icons.view_column_rounded,
      prefs: prefs,
      border: border,
      accent: accent,
      initiallyExpanded: false,
      children: [
        if (reportType == 'operator_ranking')
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final item in const [
                ('rank', 'St.#'),
                ('amt_rank', 'Amt.#'),
                ('perf', 'Perf (R/O/G)'),
                ('khata', 'Khata'),
                ('machine', 'M.No'),
                ('working_days', 'W.Days'),
                ('day', 'Day'),
                ('night', 'Night'),
                ('shifts', 'Shifts'),
                ('off', 'Off'),
                ('total_stitch', 'Total Stitch'),
                ('stitch_day', 'Stitch/Day'),
                ('day_avg', 'Day Avg'),
                ('night_avg', 'Night Avg'),
                ('day_rank', 'Day Rank'),
                ('workday_rank', 'WorkDay Rank'),
              ])
                _chip(
                  item.$2,
                  rankingFields.contains(item.$1),
                  (v) => onToggleRankingField(item.$1, v),
                ),
            ],
          )
        else ...[
          AppDropdown<String>(
            label: 'Customize Columns For',
            value: selectedColKhata,
            prefs: prefs,
            items: [
              const DropdownMenuItem(value: AppStrings.allKhatas, child: Text('Default (All Khatas)')),
              ...orderedKhatas.map((k) => DropdownMenuItem(value: k.name, child: Text('${k.name} (Custom)'))),
            ],
            onChanged: (v) => onSelectedColKhataChanged(v ?? AppStrings.allKhatas),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _chip('St.# Rank', colCfg.showStitchRank, (v) => onUpdateActiveCols(colCfg.copyWith(showStitchRank: v))),
              _chip('Amt.# Rank', colCfg.showAmountRank, (v) => onUpdateActiveCols(colCfg.copyWith(showAmountRank: v))),
              _chip('Frame', colCfg.showFrame, (v) => onUpdateActiveCols(colCfg.copyWith(showFrame: v))),
              _chip('T.Break', colCfg.showTBreak, (v) => onUpdateActiveCols(colCfg.copyWith(showTBreak: v))),
              _chip('Time', colCfg.showTime, (v) => onUpdateActiveCols(colCfg.copyWith(showTime: v))),
              _chip('Item', colCfg.showItem, (v) => onUpdateActiveCols(colCfg.copyWith(showItem: v))),
              _chip('Meter', colCfg.showMeter, (v) => onUpdateActiveCols(colCfg.copyWith(showMeter: v))),
              _chip('Heads', colCfg.showHeads, (v) => onUpdateActiveCols(colCfg.copyWith(showHeads: v))),
              _chip('Rate', colCfg.showRate, (v) => onUpdateActiveCols(colCfg.copyWith(showRate: v))),
              _chip('Off (Break)', colCfg.showOff, (v) => onUpdateActiveCols(colCfg.copyWith(showOff: v))),
              _chip('Sample', colCfg.showSample, (v) => onUpdateActiveCols(colCfg.copyWith(showSample: v))),
              _chip('Notes', colCfg.showNotes, (v) => onUpdateActiveCols(colCfg.copyWith(showNotes: v))),
              _chip('Meter?', colCfg.showMeterSwitch, (v) => onUpdateActiveCols(colCfg.copyWith(showMeterSwitch: v))),
            ],
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto-hide Empty Item / Meter', style: TextStyle(fontSize: 12)),
            value: autoHideEmptyItemMeter,
            onChanged: onAutoHideChanged,
          ),
        ],
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Khata-wise Separate Tables', style: TextStyle(fontSize: 12)),
          value: khataWiseSeparate,
          onChanged: onKhataSeparateChanged,
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Highlight Performance (G / O / R)', style: TextStyle(fontSize: 12)),
          value: highlightLowStitch,
          onChanged: onHighlightChanged,
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Show Summary Bar', style: TextStyle(fontSize: 12)),
          value: showSummaryBar,
          onChanged: onSummaryBarChanged,
        ),
      ],
    );
  }
}

/// Collapsible Header & Footer customization card for PDF Export Studio.
class PdfHeaderFooterGroup extends StatelessWidget {
  final AppPreferences prefs;
  final Color border;
  final Color accent;
  final TextEditingController headerTitleCtrl;
  final TextEditingController headerSubCtrl;
  final TextEditingController footerLeftCtrl;
  final TextEditingController footerRightCtrl;
  final VoidCallback onChanged;

  const PdfHeaderFooterGroup({
    super.key,
    required this.prefs,
    required this.border,
    required this.accent,
    required this.headerTitleCtrl,
    required this.headerSubCtrl,
    required this.footerLeftCtrl,
    required this.footerRightCtrl,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return PdfFilterGroupCard(
      title: 'PDF Header & Footer',
      icon: Icons.text_fields_rounded,
      prefs: prefs,
      border: border,
      accent: accent,
      initiallyExpanded: false,
      children: [
        AppTextField(label: 'Header Title', controller: headerTitleCtrl, prefs: prefs, onChanged: (_) => onChanged()),
        const SizedBox(height: 8),
        AppTextField(label: 'Header Subtitle', controller: headerSubCtrl, prefs: prefs, onChanged: (_) => onChanged()),
        const SizedBox(height: 8),
        AppTextField(label: 'Footer Left', controller: footerLeftCtrl, prefs: prefs, onChanged: (_) => onChanged()),
        const SizedBox(height: 8),
        AppTextField(label: 'Footer Right (optional)', controller: footerRightCtrl, prefs: prefs, onChanged: (_) => onChanged()),
      ],
    );
  }
}

