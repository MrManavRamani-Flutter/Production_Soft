import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../models/app_preferences.dart';
import '../theme/app_theme.dart';

/// Platform-aware modifier label (`⌘` on macOS, `Ctrl+` elsewhere).
abstract final class ShortcutLabels {
  static bool get isMac => defaultTargetPlatform == TargetPlatform.macOS;
  static String get mod => isMac ? '⌘' : 'Ctrl+';
  static String combo(String key) => '$mod$key';
}

/// Compact, high-contrast keycap badge used inline on buttons, headers, and shortcut bars
/// so keyboard-first users immediately see which key activates each action.
class ShortcutBadge extends StatelessWidget {
  final String keys;
  final AppPreferences? prefs;
  final Color? color;
  final bool inverted;

  const ShortcutBadge(
    this.keys, {
    super.key,
    this.prefs,
    this.color,
    this.inverted = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = color ??
        (prefs != null
            ? AppTheme.parseColor(prefs!.accentColorHex)
            : Theme.of(context).colorScheme.primary);
    final fontSize = prefs != null ? AppTheme.scaled(10, prefs!) : 10.0;

    final bg = inverted
        ? Colors.white.withValues(alpha: 0.22)
        : accent.withValues(alpha: 0.14);
    final borderColor = inverted
        ? Colors.white.withValues(alpha: 0.45)
        : accent.withValues(alpha: 0.45);
    final fg = inverted ? Colors.white : accent;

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

