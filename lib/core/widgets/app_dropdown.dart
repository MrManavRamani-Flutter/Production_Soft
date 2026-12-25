import 'package:flutter/material.dart';
import '../../models/app_preferences.dart';
import '../theme/app_theme.dart';

/// Value-synchronized dropdown that keeps focus intact on selection changes,
/// prevents two-line vertical clipping, and guards against missing/duplicate values.
class AppDropdown<T> extends StatefulWidget {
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
  State<AppDropdown<T>> createState() => _AppDropdownState<T>();
}

class _AppDropdownState<T> extends State<AppDropdown<T>> {
  final GlobalKey<FormFieldState<T>> _fieldKey = GlobalKey<FormFieldState<T>>();

  List<DropdownMenuItem<T>> get _dedupedItems {
    final seen = <T?>{};
    final out = <DropdownMenuItem<T>>[];
    for (final item in widget.items) {
      if (seen.add(item.value)) out.add(item);
    }
    return out;
  }

  T _resolveSafeValue(List<DropdownMenuItem<T>> unique) {
    final hasMatch = unique.any((item) => item.value == widget.value);
    return hasMatch ? widget.value : (unique.isNotEmpty ? unique.first.value as T : widget.value);
  }

  @override
  void didUpdateWidget(covariant AppDropdown<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final unique = _dedupedItems;
    final safeValue = _resolveSafeValue(unique);
    final current = _fieldKey.currentState?.value;
    if (current != safeValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _fieldKey.currentState != null && _fieldKey.currentState!.value != safeValue) {
          _fieldKey.currentState!.didChange(safeValue);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final border = AppTheme.border(context, widget.prefs);
    final unique = _dedupedItems;
    final safeValue = _resolveSafeValue(unique);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label.isNotEmpty) ...[
          Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppTheme.scaled(12, widget.prefs),
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary(context, widget.prefs),
            ),
          ),
          const SizedBox(height: 5),
        ],
        DropdownButtonFormField<T>(
          key: _fieldKey,
          initialValue: safeValue,
          items: unique,
          selectedItemBuilder: (ctx) => unique
              .map(
                (item) => Align(
                  alignment: Alignment.centerLeft,
                  child: DefaultTextStyle.merge(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: item.child,
                  ),
                ),
              )
              .toList(),
          onChanged: widget.onChanged,
          isExpanded: true,
          dropdownColor: AppTheme.cardBg(context, widget.prefs),
          style: TextStyle(
            fontSize: AppTheme.scaled(12.5, widget.prefs),
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary(context, widget.prefs),
          ),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: AppTheme.surfaceSubtle(context, widget.prefs),
            contentPadding: AppTheme.cellPadding(widget.prefs),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
              borderSide: BorderSide(color: border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
              borderSide: BorderSide(color: border),
            ),
          ),
        ),
      ],
    );
  }
}

