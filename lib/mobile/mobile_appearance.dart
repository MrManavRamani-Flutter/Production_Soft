import 'package:flutter/foundation.dart';

import '../core/database/app_database.dart';
import '../models/app_preferences.dart';

typedef MobileAppearanceState = ({
  String? themeMode,
  double? fontScale,
  String? accentColorHex,
});

/// Global phone-local appearance controller so Theme, Accent & Font Scale apply
/// across BOTH `MobileHomeShell` and all pushed `Navigator` pages.
class MobileAppearanceController extends ValueNotifier<MobileAppearanceState> {
  MobileAppearanceController._()
      : super((themeMode: null, fontScale: null, accentColorHex: null));

  static final MobileAppearanceController instance = MobileAppearanceController._();

  static const _kTheme = 'mobile_theme_override_v1';
  static const _kFont = 'mobile_font_scale_v1';
  static const _kAccent = 'mobile_accent_override_v1';

  Future<void> load() async {
    try {
      final t = await AppDatabase.instance.getAuthValue(_kTheme);
      final f = await AppDatabase.instance.getAuthValue(_kFont);
      final a = await AppDatabase.instance.getAuthValue(_kAccent);
      final parsedFont = double.tryParse((f ?? '').trim());
      value = (
        themeMode: (t != null && t.trim().isNotEmpty) ? t.trim() : null,
        fontScale: parsedFont?.clamp(0.85, 1.35),
        accentColorHex: (a != null && a.trim().isNotEmpty) ? a.trim() : null,
      );
    } catch (_) {}
  }

  Future<void> setThemeMode(String? mode) async {
    final clean = (mode != null && mode.trim().isNotEmpty) ? mode.trim() : '';
    await AppDatabase.instance.setAuthValue(_kTheme, clean);
    value = (
      themeMode: clean.isEmpty ? null : clean,
      fontScale: value.fontScale,
      accentColorHex: value.accentColorHex,
    );
  }

  Future<void> setFontScale(double? scale) async {
    final clamped = scale?.clamp(0.85, 1.35);
    await AppDatabase.instance.setAuthValue(
      _kFont,
      clamped == null ? '' : clamped.toStringAsFixed(2),
    );
    value = (
      themeMode: value.themeMode,
      fontScale: clamped,
      accentColorHex: value.accentColorHex,
    );
  }

  Future<void> setAccentColor(String? hex) async {
    final clean = (hex != null && hex.trim().isNotEmpty) ? hex.trim() : '';
    await AppDatabase.instance.setAuthValue(_kAccent, clean);
    value = (
      themeMode: value.themeMode,
      fontScale: value.fontScale,
      accentColorHex: clean.isEmpty ? null : clean,
    );
  }

  Future<void> resetAll() async {
    await AppDatabase.instance.setAuthValue(_kTheme, '');
    await AppDatabase.instance.setAuthValue(_kFont, '');
    await AppDatabase.instance.setAuthValue(_kAccent, '');
    value = (themeMode: null, fontScale: null, accentColorHex: null);
  }

  AppPreferences applyTo(AppPreferences base) => base.copyWith(
        themeMode: value.themeMode ?? base.themeMode,
        fontScale: value.fontScale ?? base.fontScale,
        accentColorHex: value.accentColorHex ?? base.accentColorHex,
      );
}
