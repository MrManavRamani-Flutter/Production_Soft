import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../models/app_preferences.dart';
import '../../providers/production_state.dart';

/// Live customizable Theme, Color, Font Size, UI Density, Radius & Calculation Settings screen.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _companyCtrl;
  late TextEditingController _hexCtrl;
  late TextEditingController _dividerCtrl;
  late TextEditingController _thresholdCtrl;

  static const _palette = [
    '#2563EB', '#059669', '#7C3AED', '#EA580C',
    '#0891B2', '#DB2777', '#4F46E5', '#1E293B',
  ];

  @override
  void initState() {
    super.initState();
    final p = context.read<ProductionState>().prefs;
    _companyCtrl = TextEditingController(text: p.companyName);
    _hexCtrl = TextEditingController(text: p.accentColorHex);
    _dividerCtrl = TextEditingController(text: p.stitchDivider.toStringAsFixed(0));
    _thresholdCtrl = TextEditingController(text: '${p.lowStitchThreshold}');
  }

  @override
  void dispose() {
    _companyCtrl.dispose();
    _hexCtrl.dispose();
    _dividerCtrl.dispose();
    _thresholdCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
              _sectionCard(
                context,
                prefs,
                title: 'Theme, Colors & Live Resizing',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: AppDropdown<String>(
                            label: 'Theme Mode',
                            value: prefs.themeMode,
                            prefs: prefs,
                            items: const [
                              DropdownMenuItem(value: 'dark', child: Text('Dark Slate')),
                              DropdownMenuItem(value: 'midnight', child: Text('Midnight OLED')),
                              DropdownMenuItem(value: 'light', child: Text('Clean Light')),
                            ],
                            onChanged: (v) {
                              if (v != null) state.updatePreferences(prefs.copyWith(themeMode: v));
                            },
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: AppDropdown<String>(
                            label: 'UI Density (Row & Padding Size)',
                            value: prefs.uiDensity,
                            prefs: prefs,
                            items: const [
                              DropdownMenuItem(value: 'compact', child: Text('Compact (Dense Excel)')),
                              DropdownMenuItem(value: 'standard', child: Text('Standard')),
                              DropdownMenuItem(value: 'comfortable', child: Text('Comfortable (Large)')),
                            ],
                            onChanged: (v) {
                              if (v != null) state.updatePreferences(prefs.copyWith(uiDensity: v));
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Font Scale: ${(prefs.fontScale * 100).round()}%',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: AppTheme.scaled(13, prefs))),
                    Slider(
                      value: prefs.fontScale,
                      min: 0.85,
                      max: 1.35,
                      divisions: 10,
                      onChanged: (v) => state.updatePreferences(prefs.copyWith(fontScale: v)),
                    ),
                    Text('Corner Radius: ${prefs.borderRadius.round()} px',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: AppTheme.scaled(13, prefs))),
                    Slider(
                      value: prefs.borderRadius,
                      min: 4,
                      max: 16,
                      divisions: 12,
                      onChanged: (v) => state.updatePreferences(prefs.copyWith(borderRadius: v)),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final hex in _palette)
                          InkWell(
                            onTap: () {
                              _hexCtrl.text = hex;
                              state.updatePreferences(prefs.copyWith(accentColorHex: hex));
                            },
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: AppTheme.parseColor(hex),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: prefs.accentColorHex.toUpperCase() == hex ? Colors.white : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                            ),
                          ),
                        SizedBox(
                          width: 140,
                          child: AppTextField(label: 'Custom Hex', controller: _hexCtrl, prefs: prefs),
                        ),
                        ElevatedButton(
                          onPressed: () {
                            var h = _hexCtrl.text.trim();
                            if (!h.startsWith('#')) h = '#$h';
                            if (RegExp(r'^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$').hasMatch(h)) {
                              state.updatePreferences(prefs.copyWith(accentColorHex: h.toUpperCase()));
                            } else {
                              AppSnackBar.showError(context, message: 'Enter valid 6-digit hex (e.g. #2563EB)');
                            }
                          },
                          child: const Text('Apply Hex'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _sectionCard(
                context,
                prefs,
                title: 'Calculation & Defaults',
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: AppTextField(label: 'Company / Factory Name', controller: _companyCtrl, prefs: prefs)),
                        const SizedBox(width: 14),
                        Expanded(child: AppTextField(label: 'Stitch Divider (Default 1000)', controller: _dividerCtrl, prefs: prefs, keyboardType: TextInputType.number)),
                        const SizedBox(width: 14),
                        Expanded(child: AppTextField(label: 'Low Stitch Alert', controller: _thresholdCtrl, prefs: prefs, keyboardType: TextInputType.number)),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            const def = AppPreferences();
                            _companyCtrl.text = def.companyName;
                            _hexCtrl.text = def.accentColorHex;
                            _dividerCtrl.text = def.stitchDivider.toStringAsFixed(0);
                            _thresholdCtrl.text = '${def.lowStitchThreshold}';
                            await state.updatePreferences(def);
                            if (context.mounted) AppSnackBar.showSuccess(context, message: AppStrings.msgSettingsSaved);
                          },
                          icon: const Icon(Icons.restart_alt_rounded, size: 16),
                          label: const Text(AppStrings.btnResetDefaults),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          onPressed: () async {
                            final div = double.tryParse(_dividerCtrl.text.trim()) ?? 1000.0;
                            final thr = int.tryParse(_thresholdCtrl.text.trim()) ?? 300000;
                            await state.updatePreferences(prefs.copyWith(
                              companyName: _companyCtrl.text.trim().isEmpty ? AppStrings.appTitle : _companyCtrl.text.trim(),
                              stitchDivider: div <= 0 ? 1000.0 : div,
                              lowStitchThreshold: thr <= 0 ? 300000 : thr,
                            ));
                            if (context.mounted) AppSnackBar.showSuccess(context, message: AppStrings.msgSettingsSaved);
                          },
                          icon: const Icon(Icons.save_rounded, size: 16),
                          label: const Text(AppStrings.btnSave),
                          style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
  }

  Widget _sectionCard(BuildContext context, AppPreferences prefs, {required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, prefs),
        borderRadius: BorderRadius.circular(prefs.borderRadius),
        border: Border.all(color: AppTheme.border(context, prefs)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: AppTheme.scaled(16, prefs), fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

