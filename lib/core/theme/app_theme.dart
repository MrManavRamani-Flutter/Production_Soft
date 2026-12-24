import 'package:flutter/material.dart';
import '../../models/app_preferences.dart';

/// Dynamic, resizable design system for Production Pulse.
/// Respects live theme mode, custom accent hex, font scale, UI density, and border radius.
abstract final class AppTheme {
  static const Color successGreen = Color(0xFF10B981);
  static const Color successGreenDark = Color(0xFF059669);
  static const Color warningAmber = Color(0xFFF59E0B);
  static const Color dangerRed = Color(0xFFEF4444);
  static const Color infoBlue = Color(0xFF3B82F6);
  static const Color samplePurple = Color(0xFF8B5CF6);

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

  static Color scaffoldBg(BuildContext context, AppPreferences prefs) {
    switch (prefs.themeMode) {
      case 'light':
        return const Color(0xFFF1F5F9);
      case 'midnight':
        return const Color(0xFF060B16);
      default:
        return const Color(0xFF0B1220);
    }
  }

  static Color cardBg(BuildContext context, AppPreferences prefs) {
    switch (prefs.themeMode) {
      case 'light':
        return Colors.white;
      case 'midnight':
        return const Color(0xFF0F172A);
      default:
        return const Color(0xFF111B2E);
    }
  }

  static Color surfaceSubtle(BuildContext context, AppPreferences prefs) {
    switch (prefs.themeMode) {
      case 'light':
        return const Color(0xFFF8FAFC);
      case 'midnight':
        return const Color(0xFF162033);
      default:
        return const Color(0xFF18243C);
    }
  }

  static Color border(BuildContext context, AppPreferences prefs) {
    return prefs.isDark ? const Color(0xFF26354F) : const Color(0xFFCBD5E1);
  }

  static Color textPrimary(BuildContext context, AppPreferences prefs) {
    return prefs.isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
  }

  static Color textSecondary(BuildContext context, AppPreferences prefs) {
    return prefs.isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
  }

  static double scaled(double base, AppPreferences prefs) =>
      (base * prefs.fontScale).clamp(9.0, 28.0);

  static double rowHeight(AppPreferences prefs) {
    switch (prefs.uiDensity) {
      case 'compact':
        return 34.0;
      case 'comfortable':
        return 46.0;
      default:
        return 40.0;
    }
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

  static ThemeData buildTheme(AppPreferences prefs) {
    final accent = parseColor(prefs.accentColorHex);
    final isDark = prefs.isDark;
    final radius = prefs.borderRadius;

    final scheme = ColorScheme(
      brightness: isDark ? Brightness.dark : Brightness.light,
      primary: accent,
      onPrimary: contrastText(accent),
      secondary: successGreen,
      onSecondary: Colors.white,
      error: dangerRed,
      onError: Colors.white,
      surface: isDark ? const Color(0xFF111B2E) : Colors.white,
      onSurface: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark
          ? (prefs.themeMode == 'midnight' ? const Color(0xFF060B16) : const Color(0xFF0B1220))
          : const Color(0xFFF1F5F9),
      textTheme: Typography.material2021().englishLike.apply(
        bodyColor: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
        displayColor: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
        fontSizeFactor: prefs.fontScale,
      ),
      dataTableTheme: DataTableThemeData(
        headingTextStyle: TextStyle(
          fontSize: scaled(12, prefs),
          fontWeight: FontWeight.w700,
          color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
        ),
        dataTextStyle: TextStyle(
          fontSize: scaled(12, prefs),
          color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
        ),
      ),
      cardTheme: CardThemeData(
        color: isDark ? const Color(0xFF111B2E) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        ),
      ),
    );
  }
}

