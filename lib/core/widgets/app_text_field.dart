import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/app_preferences.dart';
import '../theme/app_theme.dart';
import '../utils/scroll_helper.dart';
import 'upper_case_formatter.dart';

/// Stateful focus-safe text field respecting live [AppPreferences] sizing and radius.
class AppTextField extends StatefulWidget {
  final String label;
  final TextEditingController controller;
  final AppPreferences prefs;
  final String? hintText;
  final IconData? prefixIcon;
  final TextInputType keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final bool readOnly;
  final bool enabled;
  final bool uppercase;
  final FocusNode? focusNode;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onFieldSubmitted;

  const AppTextField({
    super.key,
    required this.label,
    required this.controller,
    required this.prefs,
    this.hintText,
    this.prefixIcon,
    this.keyboardType = TextInputType.text,
    this.inputFormatters,
    this.validator,
    this.onChanged,
    this.readOnly = false,
    this.enabled = true,
    this.uppercase = false,
    this.focusNode,
    this.textInputAction = TextInputAction.next,
    this.onFieldSubmitted,
  });

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(widget.prefs.accentColorHex);
    final border = AppTheme.border(context, widget.prefs);
    final isLocked = !widget.enabled || widget.readOnly;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: TextStyle(
            fontSize: AppTheme.scaled(12, widget.prefs),
            fontWeight: FontWeight.w600,
            color: _focused ? accent : AppTheme.textSecondary(context, widget.prefs),
          ),
        ),
        const SizedBox(height: 5),
        Focus(
          skipTraversal: true,
          onFocusChange: (f) {
            setState(() => _focused = f);
            if (f) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) ScrollHelper.ensureContextVisible(context);
              });
            }
          },
          child: TextFormField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            enabled: widget.enabled,
            readOnly: widget.readOnly,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            inputFormatters: [
              if (widget.uppercase) const UpperCaseTextFormatter(),
              ...?widget.inputFormatters,
            ],
            validator: widget.validator,
            onChanged: widget.onChanged,
            onFieldSubmitted: widget.onFieldSubmitted ?? (_) => FocusScope.of(context).nextFocus(),
            style: TextStyle(
              fontSize: AppTheme.scaled(13, widget.prefs),
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimary(context, widget.prefs),
            ),
            decoration: InputDecoration(
              hintText: widget.hintText,
              hintStyle: TextStyle(
                color: AppTheme.textSecondary(context, widget.prefs).withValues(alpha: isLocked ? 0.30 : 0.60),
              ),
              filled: true,
              fillColor: isLocked
                  ? AppTheme.surfaceSubtle(context, widget.prefs).withValues(alpha: 0.45)
                  : AppTheme.surfaceSubtle(context, widget.prefs),
              prefixIcon: widget.prefixIcon != null ? Icon(widget.prefixIcon, size: 16) : null,
              contentPadding: AppTheme.cellPadding(widget.prefs),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
                borderSide: BorderSide(color: isLocked ? border.withValues(alpha: 0.30) : border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
                borderSide: BorderSide(color: isLocked ? border.withValues(alpha: 0.30) : border),
              ),
              disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
                borderSide: BorderSide(color: border.withValues(alpha: 0.30), width: 0.8),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(widget.prefs.borderRadius),
                borderSide: BorderSide(
                  color: isLocked ? border.withValues(alpha: 0.45) : accent,
                  width: isLocked ? 1.0 : 1.8,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

