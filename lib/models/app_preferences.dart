import 'dart:convert';
import '../core/database/schema/db_schema.dart';
import '../core/utils/calculation_engine.dart';
import '../core/utils/hotkey_catalog.dart';

/// Immutable OOP preferences model controlling calculation, theme, typography, and layout sizing.
class AppPreferences {
  final String companyName;
  final String currencySymbol;
  final double stitchDivider;
  final String stitchFormulaMode;
  final double defaultRate;
  final int defaultHeads;
  final List<double> availableRates;
  final List<int> availableHeads;
  final List<String> designItems;
  final int lowStitchThreshold;
  final int dailyStitchTarget;
  final Map<String, int> targetOverrides;
  final String themeMode; // 'dark', 'light', 'midnight'
  final String accentColorHex;
  final double fontScale; // 0.85 .. 1.35
  final String uiDensity; // 'compact', 'standard', 'comfortable'
  final double borderRadius; // 4 .. 16
  final String dateFormat;
  final String numberFormat;
  final String editPin;
  final List<String> rankingFields;
  final String pdfColumnsJson;
  final String hotkeysJson;

  Map<String, HotkeyBinding> get hotkeysMap => HotkeyCatalog.parseJsonMap(hotkeysJson);

  static const List<String> defaultRankingFields = [
    'rank',
    'amt_rank',
    'perf',
    'operator',
    'khata',
    'machine',
    'working_days',
    'day',
    'night',
    'shifts',
    'off',
    'total_stitch',
    'stitch_day',
    'day_avg',
    'night_avg',
    'total_amount',
  ];

  const AppPreferences({
    this.companyName = 'Production Pulse',
    this.currencySymbol = '₹',
    this.stitchDivider = 1000.0,
    this.stitchFormulaMode = CalculationEngine.modeDividedHeadsFirst,
    this.defaultRate = 1.25,
    this.defaultHeads = 12,
    this.availableRates = const [0.60, 0.80, 1.00, 1.25, 1.40, 1.50, 1.60, 1.75, 2.00, 2.50, 3.00],
    this.availableHeads = const [12, 18, 22, 23, 24, 26, 28, 30, 32, 38],
    this.designItems = const ['None', 'Sequins', 'Beads', 'Cording', 'Zari', 'Multi'],
    this.lowStitchThreshold = 300000,
    this.dailyStitchTarget = 350000,
    this.targetOverrides = const {},
    this.themeMode = 'dark',
    this.accentColorHex = '#2563EB',
    this.fontScale = 1.0,
    this.uiDensity = 'standard',
    this.borderRadius = 8.0,
    this.dateFormat = 'dd-MM-yyyy',
    this.numberFormat = 'en_IN',
    this.editPin = '1234',
    this.rankingFields = defaultRankingFields,
    this.pdfColumnsJson = '',
    this.hotkeysJson = '{}',
  });

  bool get isDark => themeMode != 'light' && themeMode != 'cream';

  /// Resolves per-machine (`khata|M-01`) or per-khata (`khata`) shift target stitch,
  /// falling back to [dailyStitchTarget].
  int targetFor(String khataName, [String? machineNo]) {
    final kLow = khataName.trim().toLowerCase();
    if (machineNo != null && machineNo.trim().isNotEmpty) {
      final mk = '$kLow|${machineNo.trim().toUpperCase()}';
      final mHit = targetOverrides[mk];
      if (mHit != null && mHit > 0) return mHit;
    }
    final kHit = targetOverrides[kLow];
    if (kHit != null && kHit > 0) return kHit;
    return dailyStitchTarget;
  }

  AppPreferences copyWith({
    String? companyName,
    String? currencySymbol,
    double? stitchDivider,
    String? stitchFormulaMode,
    double? defaultRate,
    int? defaultHeads,
    List<double>? availableRates,
    List<int>? availableHeads,
    List<String>? designItems,
    int? lowStitchThreshold,
    int? dailyStitchTarget,
    Map<String, int>? targetOverrides,
    String? themeMode,
    String? accentColorHex,
    double? fontScale,
    String? uiDensity,
    double? borderRadius,
    String? dateFormat,
    String? numberFormat,
    String? editPin,
    List<String>? rankingFields,
    String? pdfColumnsJson,
    String? hotkeysJson,
  }) {
    return AppPreferences(
      companyName: companyName ?? this.companyName,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      stitchDivider: stitchDivider ?? this.stitchDivider,
      stitchFormulaMode: stitchFormulaMode ?? this.stitchFormulaMode,
      defaultRate: defaultRate ?? this.defaultRate,
      defaultHeads: defaultHeads ?? this.defaultHeads,
      availableRates: availableRates ?? this.availableRates,
      availableHeads: availableHeads ?? this.availableHeads,
      designItems: designItems ?? this.designItems,
      lowStitchThreshold: lowStitchThreshold ?? this.lowStitchThreshold,
      dailyStitchTarget: dailyStitchTarget ?? this.dailyStitchTarget,
      targetOverrides: targetOverrides ?? this.targetOverrides,
      themeMode: themeMode ?? this.themeMode,
      accentColorHex: accentColorHex ?? this.accentColorHex,
      fontScale: fontScale ?? this.fontScale,
      uiDensity: uiDensity ?? this.uiDensity,
      borderRadius: borderRadius ?? this.borderRadius,
      dateFormat: dateFormat ?? this.dateFormat,
      numberFormat: numberFormat ?? this.numberFormat,
      editPin: editPin ?? this.editPin,
      rankingFields: rankingFields ?? this.rankingFields,
      pdfColumnsJson: pdfColumnsJson ?? this.pdfColumnsJson,
      hotkeysJson: hotkeysJson ?? this.hotkeysJson,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      SettingsCols.id: 1,
      SettingsCols.companyName: companyName,
      SettingsCols.currencySymbol: currencySymbol,
      SettingsCols.stitchDivider: stitchDivider,
      SettingsCols.stitchFormulaMode: stitchFormulaMode,
      SettingsCols.defaultRate: defaultRate,
      SettingsCols.defaultHeads: defaultHeads,
      SettingsCols.availableRates: jsonEncode(availableRates),
      SettingsCols.availableHeads: jsonEncode(availableHeads),
      SettingsCols.designItems: jsonEncode(designItems),
      SettingsCols.lowStitchThreshold: lowStitchThreshold,
      SettingsCols.themeMode: themeMode,
      SettingsCols.accentColorHex: accentColorHex,
      SettingsCols.fontScale: fontScale,
      SettingsCols.uiDensity: uiDensity,
      SettingsCols.borderRadius: borderRadius,
      SettingsCols.dateFormat: dateFormat,
      SettingsCols.numberFormat: numberFormat,
      SettingsCols.editPin: editPin,
      SettingsCols.rankingFields: jsonEncode(rankingFields),
      SettingsCols.pdfColumnsJson: pdfColumnsJson,
      SettingsCols.hotkeysJson: hotkeysJson,
    };
  }

  factory AppPreferences.fromMap(Map<String, dynamic> map) {
    double toDouble(dynamic v, double fallback) {
      if (v is num) return v.toDouble();
      if (v is String) {
        return double.tryParse(v.replaceAll(',', '').trim()) ?? fallback;
      }
      return fallback;
    }

    int toInt(dynamic v, int fallback) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) {
        final cleaned = v.replaceAll(',', '').trim();
        return int.tryParse(cleaned) ?? double.tryParse(cleaned)?.toInt() ?? fallback;
      }
      return fallback;
    }

    List<double> parseDoubles(dynamic raw, List<double> fallback) {
      if (raw is List) {
        final list = raw.map((e) => toDouble(e, double.nan)).where((e) => !e.isNaN).toList();
        return list.isEmpty ? fallback : list;
      }
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            final list = decoded.map((e) => toDouble(e, double.nan)).where((e) => !e.isNaN).toList();
            return list.isEmpty ? fallback : list;
          }
        } catch (_) {}
      }
      return fallback;
    }

    List<int> parseInts(dynamic raw, List<int> fallback) {
      if (raw is List) {
        final list = raw.map((e) => toInt(e, -1)).where((e) => e >= 0).toList();
        return list.isEmpty ? fallback : list;
      }
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            final list = decoded.map((e) => toInt(e, -1)).where((e) => e >= 0).toList();
            return list.isEmpty ? fallback : list;
          }
        } catch (_) {}
      }
      return fallback;
    }

    List<String> parseStrings(dynamic raw, List<String> fallback) {
      if (raw is List) {
        final list = raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
        return list.isEmpty ? fallback : list;
      }
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          final list = (jsonDecode(raw) as List).map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
          return list.isEmpty ? fallback : list;
        } catch (_) {}
      }
      return fallback;
    }

    Map<String, int> parseTargetMap(dynamic raw) {
      final out = <String, int>{};
      if (raw is Map) {
        raw.forEach((k, v) {
          final val = toInt(v, 0);
          if (val > 0) out[k.toString().trim()] = val;
        });
      } else if (raw is String && raw.trim().isNotEmpty) {
        try {
          final dec = jsonDecode(raw);
          if (dec is Map) {
            dec.forEach((k, v) {
              final val = toInt(v, 0);
              if (val > 0) out[k.toString().trim()] = val;
            });
          }
        } catch (_) {}
      }
      return out;
    }

    const defaults = AppPreferences();
    final rawFormula = (map[SettingsCols.stitchFormulaMode] ?? defaults.stitchFormulaMode).toString().trim();
    final stitchFormulaMode = (rawFormula == CalculationEngine.modeDirectTotal || rawFormula == 'direct_rate')
        ? CalculationEngine.modeDirectTotal
        : CalculationEngine.modeDividedHeadsFirst;
    return AppPreferences(
      companyName: (map[SettingsCols.companyName] ?? defaults.companyName).toString(),
      currencySymbol: (map[SettingsCols.currencySymbol] ?? defaults.currencySymbol).toString(),
      stitchDivider: toDouble(map[SettingsCols.stitchDivider], defaults.stitchDivider),
      stitchFormulaMode: stitchFormulaMode,
      defaultRate: toDouble(map[SettingsCols.defaultRate], defaults.defaultRate),
      defaultHeads: toInt(map[SettingsCols.defaultHeads], defaults.defaultHeads),
      availableRates: parseDoubles(map[SettingsCols.availableRates], defaults.availableRates),
      availableHeads: parseInts(map[SettingsCols.availableHeads], defaults.availableHeads),
      designItems: parseStrings(map[SettingsCols.designItems], defaults.designItems),
      lowStitchThreshold: toInt(map[SettingsCols.lowStitchThreshold], defaults.lowStitchThreshold),
      dailyStitchTarget: toInt(map['daily_stitch_target'], defaults.dailyStitchTarget),
      targetOverrides: parseTargetMap(map['target_overrides']),
      themeMode: (map[SettingsCols.themeMode] ?? defaults.themeMode).toString(),
      accentColorHex: (map[SettingsCols.accentColorHex] ?? defaults.accentColorHex).toString(),
      fontScale: toDouble(map[SettingsCols.fontScale], defaults.fontScale).clamp(0.85, 1.35),
      uiDensity: (map[SettingsCols.uiDensity] ?? defaults.uiDensity).toString(),
      borderRadius: toDouble(map[SettingsCols.borderRadius], defaults.borderRadius).clamp(4.0, 16.0),
      dateFormat: (map[SettingsCols.dateFormat] ?? defaults.dateFormat).toString(),
      numberFormat: (map[SettingsCols.numberFormat] ?? defaults.numberFormat).toString(),
      editPin: (map[SettingsCols.editPin] ?? defaults.editPin).toString(),
      rankingFields: parseStrings(map[SettingsCols.rankingFields], defaults.rankingFields),
      pdfColumnsJson: (map[SettingsCols.pdfColumnsJson] ?? '').toString(),
      hotkeysJson: (map[SettingsCols.hotkeysJson] ?? '{}').toString(),
    );
  }
}

