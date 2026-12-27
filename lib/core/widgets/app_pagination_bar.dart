import 'package:flutter/material.dart';
import '../../models/app_preferences.dart';
import '../theme/app_theme.dart';
import 'shortcut_badge.dart';

/// Reusable pagination bar supporting 25 / 50 / 100 / All rows per page.
class AppPaginationBar extends StatelessWidget {
  final int currentPage;
  final int totalPages;
  final int totalItems;
  final int rowsPerPage;
  final AppPreferences prefs;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int> onRowsPerPageChanged;

  const AppPaginationBar({
    super.key,
    required this.currentPage,
    required this.totalPages,
    required this.totalItems,
    required this.rowsPerPage,
    required this.prefs,
    required this.onPageChanged,
    required this.onRowsPerPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    const allowedSizes = {25, 50, 100, -1};
    final safeRowsPerPage = allowedSizes.contains(rowsPerPage) ? rowsPerPage : 25;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, prefs),
        border: Border(top: BorderSide(color: AppTheme.border(context, prefs))),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Text(
            'Total: $totalItems entries',
            style: TextStyle(
              fontSize: AppTheme.scaled(12, prefs),
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary(context, prefs),
            ),
          ),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Rows:',
                style: TextStyle(
                  fontSize: AppTheme.scaled(12, prefs),
                  color: AppTheme.textSecondary(context, prefs),
                ),
              ),
              const SizedBox(width: 4),
              DropdownButton<int>(
                value: safeRowsPerPage,
                underline: const SizedBox.shrink(),
                dropdownColor: AppTheme.cardBg(context, prefs),
                style: TextStyle(
                  fontSize: AppTheme.scaled(12, prefs),
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary(context, prefs),
                ),
                items: const [
                  DropdownMenuItem(value: 25, child: Text('25')),
                  DropdownMenuItem(value: 50, child: Text('50')),
                  DropdownMenuItem(value: 100, child: Text('100')),
                  DropdownMenuItem(value: -1, child: Text('All')),
                ],
                onChanged: (v) {
                  if (v != null) onRowsPerPageChanged(v);
                },
              ),
              const SizedBox(width: 8),
              ShortcutBadge('PgUp', prefs: prefs),
              IconButton(
                tooltip: 'Previous Page (PgUp)',
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                onPressed: currentPage > 1 ? () => onPageChanged(currentPage - 1) : null,
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(prefs.borderRadius),
                ),
                child: Text(
                  'Page $currentPage of $totalPages',
                  style: TextStyle(
                    fontSize: AppTheme.scaled(12, prefs),
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next Page (PgDn)',
                icon: const Icon(Icons.chevron_right_rounded, size: 18),
                onPressed: currentPage < totalPages ? () => onPageChanged(currentPage + 1) : null,
              ),
              ShortcutBadge('PgDn', prefs: prefs),
            ],
          ),
        ],
      ),
    );
  }
}

