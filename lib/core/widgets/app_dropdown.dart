import 'package:flutter/material.dart';
import '../../models/app_preferences.dart';
import '../theme/app_theme.dart';

/// ValueKey-safe dropdown that stays synchronized whenever external state resets [value].
class AppDropdown<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final AppPreferences prefs;

  const AppDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    required this.prefs,
  });

  @override
  Widget build(BuildContext context) {
    final border = AppTheme.border(context, prefs);
    final hasMatch = items.any((item) => item.value == value);
    final safeValue = hasMatch ? value : (items.isNotEmpty ? items.first.value : value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty) ...[
          Text(
            label,
            style: TextStyle(
              fontSize: AppTheme.scaled(12, prefs),
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary(context, prefs),
            ),
          ),
          const SizedBox(height: 5),
        ],
        DropdownButtonFormField<T>(
          key: ValueKey(safeValue),
          initialValue: safeValue,
          items: items,
          onChanged: onChanged,
          isExpanded: true,
          dropdownColor: AppTheme.cardBg(context, prefs),
          style: TextStyle(
            fontSize: AppTheme.scaled(13, prefs),
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary(context, prefs),
          ),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: AppTheme.surfaceSubtle(context, prefs),
            contentPadding: AppTheme.cellPadding(prefs),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(prefs.borderRadius),
              borderSide: BorderSide(color: border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(prefs.borderRadius),
              borderSide: BorderSide(color: border),
            ),
          ),
        ),
      ],
    );
  }
}

