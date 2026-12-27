import 'package:flutter/material.dart';
import '../../models/app_preferences.dart';

class ThemePreset {
  final String id;
  final String name;
  final bool isDark;
  final Color scaffold;
  final Color card;
  final Color subtle;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color defaultAccent;

  const ThemePreset({
    required this.id,
    required this.name,
    required this.isDark,
    required this.scaffold,
    required this.card,
    required this.subtle,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.defaultAccent,
  });
}

/// Dynamic, resizable design system for Production Pulse.
/// Supports 9 curated themes, custom accent hex, global font scaling, UI density, and border radius.
abstract final class AppTheme {
  static const Color successGreen = Color(0xFF10B981);
  static const Color successGreenDark = Color(0xFF059669);
  static const Color warningAmber = Color(0xFFF59E0B);
  static const Color dangerRed = Color(0xFFEF4444);
  static const Color infoBlue = Color(0xFF3B82F6);
  static const Color samplePurple = Color(0xFF8B5CF6);

  static const List<ThemePreset> presets = [
    ThemePreset(
      id: 'dark',
      name: 'Dark Slate',
      isDark: true,
      scaffold: Color(0xFF0B1220),
      card: Color(0xFF111B2E),
      subtle: Color(0xFF18243C),
      border: Color(0xFF26354F),
      textPrimary: Color(0xFFF1F5F9),
      textSecondary: Color(0xFF94A3B8),
      defaultAccent: Color(0xFF2563EB),
    ),
    ThemePreset(
      id: 'midnight',
      name: 'Midnight OLED',
      isDark: true,
      scaffold: Color(0xFF050811),
      card: Color(0xFF0B101E),
      subtle: Color(0xFF131B2E),
      border: Color(0xFF1E293B),
      textPrimary: Color(0xFFF8FAFC),
      textSecondary: Color(0xFF94A3B8),
      defaultAccent: Color(0xFF3B82F6),
    ),
    ThemePreset(
      id: 'forest',
      name: 'Emerald Forest',
      isDark: true,
      scaffold: Color(0xFF071412),
      card: Color(0xFF0D201C),
      subtle: Color(0xFF142D28),
      border: Color(0xFF1F423B),
      textPrimary: Color(0xFFECFDF5),
      textSecondary: Color(0xFF86EFAC),
      defaultAccent: Color(0xFF10B981),
    ),
    ThemePreset(
      id: 'indigo',
      name: 'Royal Indigo',
      isDark: true,
      scaffold: Color(0xFF0D0B1F),
      card: Color(0xFF161332),
      subtle: Color(0xFF1E1A45),
      border: Color(0xFF312E68),
      textPrimary: Color(0xFFEEF2FF),
      textSecondary: Color(0xFFA5B4FC),
      defaultAccent: Color(0xFF7C3AED),
    ),
    ThemePreset(
      id: 'ocean',
      name: 'Ocean Teal',
      isDark: true,
      scaffold: Color(0xFF06131C),
      card: Color(0xFF0B1E2B),
      subtle: Color(0xFF122B3C),
      border: Color(0xFF1E4057),
      textPrimary: Color(0xFFF0F9FF),
      textSecondary: Color(0xFF7DD3FC),
      defaultAccent: Color(0xFF0891B2),
    ),
    ThemePreset(
      id: 'sunset',
      name: 'Sunset Espresso',
      isDark: true,
      scaffold: Color(0xFF160E0A),
      card: Color(0xFF221610),
      subtle: Color(0xFF2E1E16),
      border: Color(0xFF473024),
      textPrimary: Color(0xFFFFF7ED),
      textSecondary: Color(0xFFFDBA74),
      defaultAccent: Color(0xFFEA580C),
    ),
    ThemePreset(
      id: 'rose',
      name: 'Rose Plum',
      isDark: true,
      scaffold: Color(0xFF170B15),
      card: Color(0xFF241121),
      subtle: Color(0xFF31172D),
      border: Color(0xFF4C2446),
      textPrimary: Color(0xFFFDF2F8),
      textSecondary: Color(0xFFF9A8D4),
      defaultAccent: Color(0xFFDB2777),
    ),
    ThemePreset(
      id: 'light',
      name: 'Clean Light',
      isDark: false,
      scaffold: Color(0xFFF1F5F9),
      card: Color(0xFFFFFFFF),
      subtle: Color(0xFFF8FAFC),
      border: Color(0xFFCBD5E1),
      textPrimary: Color(0xFF0F172A),
      textSecondary: Color(0xFF475569),
      defaultAccent: Color(0xFF2563EB),
    ),
    ThemePreset(
      id: 'cream',
      name: 'Warm Paper',
      isDark: false,
      scaffold: Color(0xFFF5F0E6),
      card: Color(0xFFFFFDF8),
      subtle: Color(0xFFFAF6EC),
      border: Color(0xFFD6CCBA),
      textPrimary: Color(0xFF1C1917),
      textSecondary: Color(0xFF57534E),
      defaultAccent: Color(0xFFD97706),
    ),
  ];

  static ThemePreset presetFor(AppPreferences prefs) {
    for (final p in presets) {
      if (p.id == prefs.themeMode) return p;
    }
    return presets.first;
  }

  static Color parseColor(String hex, [Color fallback = const Color(0xFF2563EB)]) {
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final parsed = int.tryParse('FF$clean', radix: 16);
      if (parsed != null) return Color(parsed);
    } else if (clean.length == 8) {
      final parsed = int.tryParse(clean, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return fallback;
  }

  static Color contrastText(Color bg) =>
      bg.computeLuminance() > 0.5 ? const Color(0xFF0F172A) : Colors.white;

  static Color scaffoldBg(BuildContext context, AppPreferences prefs) => presetFor(prefs).scaffold;
  static Color cardBg(BuildContext context, AppPreferences prefs) => presetFor(prefs).card;
  static Color surfaceSubtle(BuildContext context, AppPreferences prefs) => presetFor(prefs).subtle;
  static Color border(BuildContext context, AppPreferences prefs) => presetFor(prefs).border;
  static Color textPrimary(BuildContext context, AppPreferences prefs) => presetFor(prefs).textPrimary;
  static Color textSecondary(BuildContext context, AppPreferences prefs) => presetFor(prefs).textSecondary;

  /// Global scaling is applied uniformly via MediaQuery.textScaler in MaterialApp.builder,
  /// so scaled() returns the base logical size without double-scaling.
  static double scaled(double base, AppPreferences prefs) => base;

  static double rowHeight(AppPreferences prefs) {
    final scale = prefs.fontScale.clamp(0.85, 1.35);
    final base = switch (prefs.uiDensity) {
      'compact' => 34.0,
      'comfortable' => 46.0,
      _ => 40.0,
    };
    return base * (0.65 + 0.35 * scale);
  }

  static EdgeInsets cellPadding(AppPreferences prefs) {
    switch (prefs.uiDensity) {
      case 'compact':
        return const EdgeInsets.symmetric(horizontal: 6, vertical: 3);
      case 'comfortable':
        return const EdgeInsets.symmetric(horizontal: 10, vertical: 8);
      default:
        return const EdgeInsets.symmetric(horizontal: 8, vertical: 5);
    }
  }

  static String _cachedThemeSig = '';
  static ThemeData? _cachedTheme;

  static ThemeData buildTheme(AppPreferences prefs) {
    final sig = '${prefs.themeMode}|${prefs.accentColorHex}|${prefs.borderRadius}|${prefs.uiDensity}';
    if (_cachedTheme != null && _cachedThemeSig == sig) return _cachedTheme!;
    final preset = presetFor(prefs);
    final accent = parseColor(prefs.accentColorHex, preset.defaultAccent);
    final isDark = preset.isDark;
    final radius = prefs.borderRadius;

    final scheme = ColorScheme(
      brightness: isDark ? Brightness.dark : Brightness.light,
      primary: accent,
      onPrimary: contrastText(accent),
      secondary: successGreen,
      onSecondary: Colors.white,
      error: dangerRed,
      onError: Colors.white,
      surface: preset.card,
      onSurface: preset.textPrimary,
    );

    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: preset.scaffold,
      cardTheme: CardThemeData(
        color: preset.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: preset.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: preset.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: accent, width: 1.6),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: preset.border.withValues(alpha: 0.30), width: 0.8),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        ),
      ),
    );
    _cachedThemeSig = sig;
    _cachedTheme = theme;
    return theme;
  }
}
