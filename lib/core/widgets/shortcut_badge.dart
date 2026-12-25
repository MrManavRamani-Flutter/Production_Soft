import 'package:flutter/material.dart';
import '../../models/app_preferences.dart';
import '../theme/app_theme.dart';

/// Windows-style modifier label (`Ctrl+`) for consistent cross-platform keyboard hints.
abstract final class ShortcutLabels {
  static const String mod = 'Ctrl+';
  static String combo(String key) => '$mod$key';
}

/// Compact, high-contrast keycap badge used inline on buttons, headers, and shortcut bars
/// so keyboard-first users immediately see which key activates each action.
class ShortcutBadge extends StatelessWidget {
  final String keys;
  final AppPreferences? prefs;
  final Color? color;
  final bool inverted;
  final bool disabled;

  const ShortcutBadge(
    this.keys, {
    super.key,
    this.prefs,
    this.color,
    this.inverted = false,
    this.disabled = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = color ??
        (prefs != null
            ? AppTheme.parseColor(prefs!.accentColorHex)
            : Theme.of(context).colorScheme.primary);
    final fontSize = prefs != null ? AppTheme.scaled(10, prefs!) : 10.0;

    final Color bg;
    final Color borderColor;
    final Color fg;

    if (disabled) {
      final onSurface = Theme.of(context).colorScheme.onSurface;
      bg = onSurface.withValues(alpha: 0.10);
      borderColor = onSurface.withValues(alpha: 0.28);
      fg = onSurface.withValues(alpha: 0.55);
    } else if (inverted) {
      final contrastFg = AppTheme.contrastText(accent);
      bg = contrastFg.withValues(alpha: 0.18);
      borderColor = contrastFg.withValues(alpha: 0.45);
      fg = contrastFg;
    } else {
      bg = accent.withValues(alpha: 0.14);
      borderColor = accent.withValues(alpha: 0.45);
      fg = accent;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: borderColor, width: 0.9),
      ),
      child: Text(
        keys,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: fg,
          height: 1.15,
        ),
      ),
    );
  }
}

/// Inline pair of a highlighted [ShortcutBadge] and a short description label.
class ShortcutHintItem extends StatelessWidget {
  final String keys;
  final String label;
  final AppPreferences prefs;

  const ShortcutHintItem({
    super.key,
    required this.keys,
    required this.label,
    required this.prefs,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ShortcutBadge(keys, prefs: prefs),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.scaled(11, prefs),
            fontWeight: FontWeight.w600,
            color: AppTheme.textSecondary(context, prefs),
          ),
        ),
      ],
    );
  }
}

