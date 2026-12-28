import 'package:flutter/material.dart';
import '../../models/app_preferences.dart';
import '../theme/app_theme.dart';

/// Column definition for [AppExcelHeader] and [AppExcelRow].
class ExcelColumnDef {
  final String title;
  final int flex;
  final TextAlign align;

  const ExcelColumnDef(this.title, this.flex, [this.align = TextAlign.left]);
}

/// Cell value & styling for [AppExcelRow].
class ExcelCellData {
  final String text;
  final int flex;
  final TextAlign align;
  final Color? color;
  final FontWeight? weight;
  final bool wrapText;

  const ExcelCellData(
    this.text,
    this.flex, {
    this.align = TextAlign.left,
    this.color,
    this.weight,
    this.wrapText = false,
  });
}

/// Reusable Excel-style table header row with crisp grid borders.
class AppExcelHeader extends StatelessWidget {
  final List<ExcelColumnDef> columns;
  final AppPreferences prefs;
  final Color border;
  final double? fontSize;

  const AppExcelHeader({
    super.key,
    required this.columns,
    required this.prefs,
    required this.border,
    this.fontSize,
  });

  @override
  Widget build(BuildContext context) {
    final fs = fontSize ?? AppTheme.scaled(11.5, prefs);
    return Container(
      height: AppTheme.rowHeight(prefs),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle(context, prefs),
        border: Border(bottom: BorderSide(color: border, width: 1.2)),
      ),
      child: Row(
        children: columns
            .map((c) => Expanded(
                  flex: c.flex,
                  child: Container(
                    alignment: c.align == TextAlign.right
                        ? Alignment.centerRight
                        : (c.align == TextAlign.center ? Alignment.center : Alignment.centerLeft),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      border: Border(
                        right: BorderSide(color: border.withValues(alpha: 0.45), width: 0.6),
                      ),
                    ),
                    child: Text(
                      c.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: fs),
                    ),
                  ),
                ))
            .toList(),
      ),
    );
  }
}

/// Reusable Excel-style data row with alternating background, optional tap, and tooltips.
class AppExcelRow extends StatelessWidget {
  final List<ExcelCellData> cells;
  final int index;
  final AppPreferences prefs;
  final Color border;
  final VoidCallback? onTap;
  final Widget? trailing;
  final double? fontSize;
  final bool selected;

  const AppExcelRow({
    super.key,
    required this.cells,
    required this.index,
    required this.prefs,
    required this.border,
    this.onTap,
    this.trailing,
    this.fontSize,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final fs = fontSize ?? AppTheme.scaled(11.5, prefs);
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final bg = selected
        ? accent.withValues(alpha: 0.14)
        : (index.isEven
            ? Colors.transparent
            : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.35));

    final hasWrap = cells.any((c) => c.wrapText);
    final rowContent = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...cells.map((c) => Expanded(
              flex: c.flex,
              child: Container(
                alignment: c.align == TextAlign.right
                    ? Alignment.centerRight
                    : (c.align == TextAlign.center ? Alignment.center : Alignment.centerLeft),
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: c.wrapText ? 4 : 0),
                decoration: BoxDecoration(
                  border: Border(
                    right: BorderSide(color: border.withValues(alpha: 0.4), width: 0.6),
                    bottom: BorderSide(color: border.withValues(alpha: 0.5), width: 0.6),
                  ),
                ),
                child: c.wrapText
                    ? Text(
                        c.text,
                        softWrap: true,
                        textAlign: c.align,
                        style: TextStyle(
                          fontSize: fs,
                          color: c.color,
                          fontWeight: c.weight ?? (c.color != null ? FontWeight.w600 : null),
                        ),
                      )
                    : Tooltip(
                        message: c.text,
                        waitDuration: const Duration(milliseconds: 500),
                        child: Text(
                          c.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: c.align,
                          style: TextStyle(
                            fontSize: fs,
                            color: c.color,
                            fontWeight: c.weight ?? (c.color != null ? FontWeight.w600 : null),
                          ),
                        ),
                      ),
              ),
            )),
        if (trailing != null) trailing!,
      ],
    );

    final row = Container(
      height: hasWrap ? null : AppTheme.rowHeight(prefs),
      constraints: hasWrap ? BoxConstraints(minHeight: AppTheme.rowHeight(prefs)) : null,
      decoration: BoxDecoration(
        color: bg,
        border: selected ? Border(left: BorderSide(color: accent, width: 3)) : null,
      ),
      child: hasWrap ? IntrinsicHeight(child: rowContent) : rowContent,
    );

    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

/// Reusable KPI summary pill.
class AppKpiChip extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;

  const AppKpiChip(this.text, this.color, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5, color: color),
          ),
        ],
      ),
    );
  }
}

