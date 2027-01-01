import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../providers/production_state.dart';
import 'mobile_appearance.dart';

/// Dedicated Mobile Settings screen controlling Phone-Local Theme, Accent Color,
/// and Global Font Size across the entire Mobile app.
class MobileSettingsScreen extends StatelessWidget {
  const MobileSettingsScreen({super.key});

  static const _palette = [
    '#2563EB',
    '#059669',
    '#7C3AED',
    '#EA580C',
    '#0891B2',
    '#DB2777',
    '#4F46E5',
    '#D97706',
  ];

  @override
  Widget build(BuildContext context) {
    final basePrefs = context.watch<ProductionState>().prefs;
    return ValueListenableBuilder<MobileAppearanceState>(
      valueListenable: MobileAppearanceController.instance,
      builder: (context, appState, _) {
        final prefs = MobileAppearanceController.instance.applyTo(basePrefs);
        final accent = AppTheme.parseColor(prefs.accentColorHex);
        final border = AppTheme.border(context, prefs);
        final cardBg = AppTheme.cardBg(context, prefs);
        final curScale = appState.fontScale ?? prefs.fontScale;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Mobile Display & Settings'),
            actions: [
              TextButton(
                onPressed: () => MobileAppearanceController.instance.resetAll(),
                child: const Text('Reset'),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              _card(
                cardBg,
                border,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'App Font Size (${(curScale * 100).round()}%)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: accent),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Scales text cleanly across Overview, Machines, Operators, Excel Tables & Reports.',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Slider(
                      value: curScale.clamp(0.85, 1.35),
                      min: 0.85,
                      max: 1.35,
                      divisions: 10,
                      label: '${(curScale * 100).round()}%',
                      onChanged: (v) => MobileAppearanceController.instance.setFontScale(v),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final opt in const [
                          (0.90, 'Small (90%)'),
                          (1.00, 'Normal (100%)'),
                          (1.15, 'Large (115%)'),
                          (1.30, 'XL (130%)'),
                        ])
                          ChoiceChip(
                            label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                            selected: (curScale - opt.$1).abs() < 0.03,
                            onSelected: (_) => MobileAppearanceController.instance.setFontScale(opt.$1),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _card(
                cardBg,
                border,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('App Theme', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: accent)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final opt in const [
                          ('', 'Default (Desktop)'),
                          ('dark', 'Dark'),
                          ('light', 'Light'),
                          ('midnight', 'Midnight'),
                        ])
                          ChoiceChip(
                            label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                            selected: (appState.themeMode ?? '') == opt.$1,
                            onSelected: (_) => MobileAppearanceController.instance.setThemeMode(opt.$1),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _card(
                cardBg,
                border,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Accent Color', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: accent)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final hex in _palette)
                          InkWell(
                            onTap: () => MobileAppearanceController.instance.setAccentColor(hex),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AppTheme.parseColor(hex),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: prefs.accentColorHex.toUpperCase() == hex
                                      ? AppTheme.textPrimary(context, prefs)
                                      : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _card(
                cardBg,
                border,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Live Preview', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    const SizedBox(height: 6),
                    Text(
                      'Beads • M-01 • 4,20,000 Stitch • ${prefs.currencySymbol}5,500.00',
                      style: TextStyle(fontWeight: FontWeight.bold, color: accent),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _card(Color cardBg, Color border, {required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: child,
      );
}

