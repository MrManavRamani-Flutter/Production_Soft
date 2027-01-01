import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/hotkey_catalog.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../models/app_preferences.dart';
import '../../providers/auth_provider.dart';
import '../../providers/production_state.dart';
import '../backup_restore/backup_restore_screen.dart';
import '../users/users_management_screen.dart';
import 'cloud_sync_users_screen.dart';
import 'hotkey_settings_screen.dart';

/// Upgraded Theme & Settings Studio with 9 curated themes, live global font scaling,
/// density/radius/accent controls, and instant auto-save (no Save button needed).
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
  late TextEditingController _targetCtrl;
  late TextEditingController _rateCtrl;
  late TextEditingController _headsCtrl;
  final TextEditingController _newItemCtrl = TextEditingController();
  Timer? _debounce;
  bool _justSaved = false;
  String _category = 'all';
  AppPreferences? _lastSyncedPrefs;
  ProductionState? _stateRef;
  double? _pendingFontScale;
  double? _pendingRadius;

  static const _palette = [
    '#2563EB', '#059669', '#7C3AED', '#EA580C',
    '#0891B2', '#DB2777', '#4F46E5', '#D97706', '#1E293B',
  ];

  String _formatDivider(double d) => d % 1 == 0 ? d.toStringAsFixed(0) : d.toString();

  @override
  void initState() {
    super.initState();
    final p = context.read<ProductionState>().prefs;
    _lastSyncedPrefs = p;
    _companyCtrl = TextEditingController(text: p.companyName);
    _hexCtrl = TextEditingController(text: p.accentColorHex);
    _dividerCtrl = TextEditingController(text: _formatDivider(p.stitchDivider));
    _thresholdCtrl = TextEditingController(text: '${p.lowStitchThreshold}');
    _targetCtrl = TextEditingController(text: '${p.dailyStitchTarget}');
    _rateCtrl = TextEditingController(text: p.defaultRate.toString());
    _headsCtrl = TextEditingController(text: '${p.defaultHeads}');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stateRef = context.read<ProductionState>();
    final p = _stateRef!.prefs;
    if (_debounce?.isActive ?? false) return;
    final ed = activeEditableText();
    final editingCalc = ed != null &&
        (ed.controller == _companyCtrl ||
            ed.controller == _hexCtrl ||
            ed.controller == _dividerCtrl ||
            ed.controller == _thresholdCtrl ||
            ed.controller == _targetCtrl ||
            ed.controller == _rateCtrl ||
            ed.controller == _headsCtrl);
    if (editingCalc) return;
    if (_lastSyncedPrefs != p) {
      _lastSyncedPrefs = p;
      _companyCtrl.text = p.companyName;
      _hexCtrl.text = p.accentColorHex;
      _dividerCtrl.text = _formatDivider(p.stitchDivider);
      _thresholdCtrl.text = '${p.lowStitchThreshold}';
      _targetCtrl.text = '${p.dailyStitchTarget}';
      _rateCtrl.text = p.defaultRate.toString();
      _headsCtrl.text = '${p.defaultHeads}';
    }
  }

  @override
  void dispose() {
    final hadPending = _debounce?.isActive ?? false;
    _debounce?.cancel();
    if (hadPending && _stateRef != null) {
      _commitCalculationFields(_stateRef!, notifyUi: false);
    }
    _companyCtrl.dispose();
    _hexCtrl.dispose();
    _dividerCtrl.dispose();
    _thresholdCtrl.dispose();
    _targetCtrl.dispose();
    _rateCtrl.dispose();
    _headsCtrl.dispose();
    _newItemCtrl.dispose();
    super.dispose();
  }

  void _autoSaveCalculationFields(ProductionState state) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _commitCalculationFields(state);
    });
  }

  Future<void> _commitCalculationFields(ProductionState state, {bool notifyUi = true}) async {
    final prefs = state.prefs;
    final div = double.tryParse(_dividerCtrl.text.trim());
    final thr = int.tryParse(_thresholdCtrl.text.trim());
    final tgt = int.tryParse(_targetCtrl.text.trim()) ?? prefs.dailyStitchTarget;
    final rate = double.tryParse(_rateCtrl.text.trim());
    final heads = int.tryParse(_headsCtrl.text.trim());
    final company = _companyCtrl.text.trim();

    if (company.isEmpty ||
        div == null ||
        div <= 0 ||
        thr == null ||
        thr <= 0 ||
        rate == null ||
        rate <= 0 ||
        heads == null ||
        heads <= 0) {
      if (notifyUi && mounted) {
        AppSnackBar.showWarning(
          context,
          message: 'Enter valid positive numbers for Divider, Threshold, Rate & Heads and non-empty Company Name.',
        );
      }
      return;
    }

    final next = prefs.copyWith(
      companyName: company,
      stitchDivider: div,
      lowStitchThreshold: thr,
      dailyStitchTarget: tgt > 0 ? tgt : prefs.dailyStitchTarget,
      defaultRate: rate,
      defaultHeads: heads,
    );
    _lastSyncedPrefs = next;
    await state.updatePreferences(next, notify: notifyUi);
    if (notifyUi && mounted) {
      setState(() => _justSaved = true);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _justSaved = false);
      });
    }
  }

  Future<void> _openKhataTargetsDialog(ProductionState state) async {
    final map = Map<String, int>.from(state.prefs.targetOverrides);
    final ctrls = <String, TextEditingController>{
      for (final k in state.khatas)
        k.name.trim().toLowerCase(): TextEditingController(
          text: map[k.name.trim().toLowerCase()]?.toString() ?? '',
        ),
    };
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Per-Khata Shift Target Stitch'),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Leave blank to use the global Shift Target Stitch.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                for (final k in state.khatas)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextField(
                      controller: ctrls[k.name.trim().toLowerCase()],
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: '${k.name} Target Stitch',
                        hintText: '${state.prefs.dailyStitchTarget}',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final nextMap = <String, int>{};
              for (final e in ctrls.entries) {
                final v = int.tryParse(e.value.text.trim());
                if (v != null && v > 0) nextMap[e.key] = v;
              }
              await state.updatePreferences(state.prefs.copyWith(targetOverrides: nextMap));
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save Targets'),
          ),
        ],
      ),
    );
    for (final c in ctrls.values) {
      c.dispose();
    }
  }

  Future<void> _resetDefaults(ProductionState state) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Reset Theme & Calculation Defaults?',
      message: 'Restore default theme, font scale, density, company name, divider, threshold, rate, and heads? Custom hotkeys and PDF/Ranking columns will be kept.',
      confirmLabel: 'Reset Defaults',
      confirmColor: AppTheme.dangerRed,
    );
    if (!ok || !mounted) return;
    _debounce?.cancel();
    _newItemCtrl.clear();
    const def = AppPreferences();
    final next = def.copyWith(
      hotkeysJson: state.prefs.hotkeysJson,
      rankingFields: state.prefs.rankingFields,
      pdfColumnsJson: state.prefs.pdfColumnsJson,
      designItems: state.prefs.designItems,
      editPin: state.prefs.editPin,
    );
    _lastSyncedPrefs = next;
    _companyCtrl.text = next.companyName;
    _hexCtrl.text = next.accentColorHex;
    _dividerCtrl.text = _formatDivider(next.stitchDivider);
    _thresholdCtrl.text = '${next.lowStitchThreshold}';
    _rateCtrl.text = '${next.defaultRate}';
    _headsCtrl.text = '${next.defaultHeads}';
    _pendingFontScale = null;
    _pendingRadius = null;
    await state.updatePreferences(next);
    if (mounted) AppSnackBar.showSuccess(context, message: 'Defaults restored.');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);

    final bindings = <ShortcutActivator, VoidCallback>{};
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.settingsReset, () => _resetDefaults(state));

    return CallbackShortcuts(
      bindings: bindings,
      child: Focus(
        autofocus: true,
        child: Column(
      children: [
        // Top Header Bar
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context, prefs),
            border: Border(bottom: BorderSide(color: border)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.palette_rounded, color: accent, size: 22),
                  const SizedBox(width: 8),
                  const Text(
                    'Theme Studio & Auto-Save Settings',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(width: 12),
                  AnimatedOpacity(
                    opacity: _justSaved ? 1.0 : 0.7,
                    duration: const Duration(milliseconds: 200),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppTheme.successGreen.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.successGreen.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.check_circle_rounded, size: 13, color: AppTheme.successGreen),
                          const SizedBox(width: 4),
                          Text(_justSaved ? 'Saved!' : 'Auto-Save Enabled', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.successGreen)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const CloudSyncUsersScreen(initialTab: 0)),
                    ),
                    icon: const Icon(Icons.cloud_sync_rounded, size: 16),
                    label: const Text('Backup & Restore'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(
                            title: const Text('Users & Roles Management'),
                            actions: [
                              Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: TextButton.icon(
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (_) => const CloudSyncUsersScreen(initialTab: 2)),
                                  ),
                                  icon: const Icon(Icons.history_rounded, size: 16),
                                  label: const Text('Audit Logs'),
                                ),
                              ),
                            ],
                          ),
                          body: const UsersManagementScreen(),
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.manage_accounts_rounded, size: 16),
                    label: const Text('Users & Roles'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: const Text('Local .json Backup, Restore & Trash')),
                          body: const BackupRestoreScreen(),
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.folder_zip_rounded, size: 16),
                    label: const Text('Local & Trash'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const HotkeySettingsScreen()),
                    ),
                    icon: const Icon(Icons.keyboard_command_key_rounded, size: 16),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Hotkeys Manager'),
                        const SizedBox(width: 6),
                        ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.globalHotkeys), prefs: prefs, inverted: true),
                      ],
                    ),
                    style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _resetDefaults(state),
                    icon: const Icon(Icons.restart_alt_rounded, size: 16),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(AppStrings.btnResetDefaults),
                        const SizedBox(width: 6),
                        ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.settingsReset), prefs: prefs),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Clean Category Filter Bar
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.cardBg(context, prefs),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border),
                      ),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final item in const [
                            ('all', 'All Settings', Icons.grid_view_rounded),
                            ('appearance', 'Appearance', Icons.palette_outlined),
                            ('calculations', 'Calculations', Icons.calculate_outlined),
                            ('items', 'Item Presets', Icons.label_outline_rounded),
                            ('security', 'Security & Lock', Icons.shield_outlined),
                          ])
                            ChoiceChip(
                              avatar: Icon(
                                item.$3,
                                size: 16,
                                color: _category == item.$1 ? accent : AppTheme.textSecondary(context, prefs),
                              ),
                              label: Text(item.$2, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                              selected: _category == item.$1,
                              selectedColor: accent.withValues(alpha: 0.16),
                              onSelected: (_) => setState(() => _category = item.$1),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 1. Multi-Theme Visual Selector
                    if (_category == 'all' || _category == 'appearance') ...[
                      _sectionCard(
                        context,
                        prefs,
                        title: 'Themes & Visual Style',
                        child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: AppTheme.presets.map((preset) {
                      final selected = prefs.themeMode == preset.id;
                      return InkWell(
                        onTap: () {
                          final hex = '#${preset.defaultAccent.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
                          _hexCtrl.text = hex;
                          state.updatePreferences(prefs.copyWith(themeMode: preset.id, accentColorHex: hex));
                        },
                        borderRadius: BorderRadius.circular(prefs.borderRadius),
                        child: Container(
                          width: 170,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: preset.card,
                            borderRadius: BorderRadius.circular(prefs.borderRadius),
                            border: Border.all(
                              color: selected ? accent : preset.border,
                              width: selected ? 2.5 : 1.0,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(width: 18, height: 18, decoration: BoxDecoration(color: preset.scaffold, shape: BoxShape.circle, border: Border.all(color: preset.border))),
                                  const SizedBox(width: 5),
                                  Container(width: 18, height: 18, decoration: BoxDecoration(color: preset.defaultAccent, shape: BoxShape.circle)),
                                  const Spacer(),
                                  if (selected) Icon(Icons.check_circle_rounded, size: 16, color: accent),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(preset.name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: preset.textPrimary)),
                              Text(preset.isDark ? 'Dark Theme' : 'Light Theme', style: TextStyle(fontSize: 10.5, color: preset.textSecondary)),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                      const SizedBox(height: 16),
                      // 2. Live Typography, Density, Radius & Accent
                      _sectionCard(
                        context,
                        prefs,
                        title: 'Typography, Density & Accent Color',
                        child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Global Font Scale: ${((_pendingFontScale ?? prefs.fontScale) * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w600)),
                                Slider(
                                  value: (_pendingFontScale ?? prefs.fontScale).clamp(0.85, 1.35),
                                  min: 0.85,
                                  max: 1.35,
                                  divisions: 10,
                                  onChanged: (v) => setState(() => _pendingFontScale = v),
                                  onChangeEnd: (v) async {
                                    await state.updatePreferences(prefs.copyWith(fontScale: v));
                                    if (mounted) setState(() => _pendingFontScale = null);
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Corner Radius: ${(_pendingRadius ?? prefs.borderRadius).round()} px', style: const TextStyle(fontWeight: FontWeight.w600)),
                                Slider(
                                  value: (_pendingRadius ?? prefs.borderRadius).clamp(4.0, 16.0),
                                  min: 4,
                                  max: 16,
                                  divisions: 12,
                                  onChanged: (v) => setState(() => _pendingRadius = v),
                                  onChangeEnd: (v) async {
                                    await state.updatePreferences(prefs.copyWith(borderRadius: v));
                                    if (mounted) setState(() => _pendingRadius = null);
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 20),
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
                      const SizedBox(height: 12),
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
                                    color: AppTheme.parseColor(prefs.accentColorHex).toARGB32() ==
                                            AppTheme.parseColor(hex).toARGB32()
                                        ? AppTheme.textPrimary(context, prefs)
                                        : Colors.transparent,
                                    width: 2.5,
                                  ),
                                ),
                              ),
                            ),
                          SizedBox(
                            width: 140,
                            child: AppTextField(
                              label: 'Custom Hex',
                              controller: _hexCtrl,
                              prefs: prefs,
                              onChanged: (val) {
                                var h = val.trim();
                                if (!h.startsWith('#')) h = '#$h';
                                if (RegExp(r'^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$').hasMatch(h)) {
                                  state.updatePreferences(prefs.copyWith(accentColorHex: h.toUpperCase()));
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                      const SizedBox(height: 16),
                    ],
                    // 3. Auto-Saving Calculation & Factory Defaults
                    if (_category == 'all' || _category == 'calculations' || _category == 'items') ...[
                      _sectionCard(
                        context,
                        prefs,
                        title: _category == 'items' ? 'Item Presets (Autocomplete)' : 'Factory & Calculation Defaults',
                        child: Column(
                          children: [
                            if (_category != 'items') ...[
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: AppTextField(
                              label: 'Company / Factory Name',
                              controller: _companyCtrl,
                              prefs: prefs,
                              onChanged: (_) => _autoSaveCalculationFields(state),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: AppTextField(
                              label: 'Stitch Divider (Default 1000)',
                              controller: _dividerCtrl,
                              prefs: prefs,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _autoSaveCalculationFields(state),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: AppTextField(
                              label: 'Low Stitch Alert (Red Highlight)',
                              controller: _thresholdCtrl,
                              prefs: prefs,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _autoSaveCalculationFields(state),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: AppTextField(
                              label: 'Shift Target Stitch',
                              controller: _targetCtrl,
                              prefs: prefs,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _autoSaveCalculationFields(state),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () => _openKhataTargetsDialog(state),
                            icon: const Icon(Icons.tune_rounded, size: 15),
                            label: Text(
                              prefs.targetOverrides.isEmpty
                                  ? 'Khata Targets'
                                  : 'Khata Targets (${prefs.targetOverrides.length})',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: AppTextField(
                              label: 'Default Rate',
                              controller: _rateCtrl,
                              prefs: prefs,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _autoSaveCalculationFields(state),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: AppTextField(
                              label: 'Default Heads',
                              controller: _headsCtrl,
                              prefs: prefs,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _autoSaveCalculationFields(state),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            flex: 2,
                            child: AppDropdown<String>(
                              label: 'Stitch Formula Mode',
                              value: prefs.stitchFormulaMode,
                              prefs: prefs,
                              items: const [
                                DropdownMenuItem(value: 'divided_heads_first', child: Text('(Stitch / Divider) × Heads × Rate')),
                                DropdownMenuItem(value: 'direct_rate', child: Text('(Stitch / Divider) × Rate')),
                              ],
                              onChanged: (v) {
                                if (v != null) state.updatePreferences(prefs.copyWith(stitchFormulaMode: v));
                              },
                            ),
                          ),
                        ],
                      ),
                      ],
                      if (_category == 'all') ...[
                        const SizedBox(height: 16),
                        Divider(color: border),
                        const SizedBox(height: 10),
                      ],
                      if (_category != 'calculations') ...[
                        Text('Item Presets (Autocomplete in Data Entry)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accent)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: prefs.designItems.map((item) {
                          final isNone = item.trim().toLowerCase() == 'none';
                          if (isNone) {
                            return Chip(
                              avatar: Icon(Icons.lock_outline_rounded, size: 13, color: AppTheme.textSecondary(context, prefs)),
                              label: Text(
                                item.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textPrimary(context, prefs),
                                ),
                              ),
                            );
                          }
                          return InputChip(
                            label: Text(item.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            onDeleted: () {
                              final next = prefs.designItems.where((x) => x != item).toList();
                              state.updatePreferences(prefs.copyWith(designItems: next));
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          SizedBox(
                            width: 240,
                            child: AppTextField(
                              label: 'Add Item Preset',
                              hintText: 'e.g. PALLU',
                              controller: _newItemCtrl,
                              prefs: prefs,
                              uppercase: true,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) {
                                final val = _newItemCtrl.text.trim().toUpperCase();
                                if (val.isEmpty) return;
                                final exists = prefs.designItems.any((x) => x.toUpperCase() == val);
                                if (exists) {
                                  AppSnackBar.showWarning(context, message: 'Item "$val" already exists.');
                                  return;
                                }
                                state.updatePreferences(prefs.copyWith(designItems: [...prefs.designItems, val]));
                                _newItemCtrl.clear();
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Padding(
                            padding: const EdgeInsets.only(top: 18),
                            child: ElevatedButton.icon(
                              onPressed: () {
                                final val = _newItemCtrl.text.trim().toUpperCase();
                                if (val.isEmpty) return;
                                final exists = prefs.designItems.any((x) => x.toUpperCase() == val);
                                if (exists) {
                                  AppSnackBar.showWarning(context, message: 'Item "$val" already exists.');
                                  return;
                                }
                                state.updatePreferences(prefs.copyWith(designItems: [...prefs.designItems, val]));
                                _newItemCtrl.clear();
                              },
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text('Add Item'),
                            ),
                          ),
                        ],
                      ),
                      ],
                    ],
                  ),
                ),
                      const SizedBox(height: 16),
                    ],
                    if (_category == 'all' || _category == 'security')
                      _buildSecurityCard(context, prefs),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
    ),
    );
  }

  Widget _buildSecurityCard(BuildContext context, AppPreferences prefs) {
    final auth = context.watch<AuthProvider>();
    final timeout = auth.sessionTimeoutMinutes;
    return _sectionCard(
      context,
      prefs,
      title: 'Security, Master Password & Auto-Lock',
      child: Wrap(
        spacing: 14,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Chip(
            avatar: const Icon(Icons.person_outline, size: 16),
            label: Text(
              'Operator: ${auth.currentUser?.username ?? 'OMMAVTAR36'}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          DropdownButton<int>(
            value: const [-1, 0, 1, 5, 15, 30, 60].contains(timeout) ? timeout : 5,
            underline: const SizedBox.shrink(),
            items: const [
              DropdownMenuItem(value: -1, child: Text('Auto-Lock: Never')),
              DropdownMenuItem(value: 0, child: Text('Auto-Lock: Immediate (Sleep)')),
              DropdownMenuItem(value: 1, child: Text('Auto-Lock: 1 min')),
              DropdownMenuItem(value: 5, child: Text('Auto-Lock: 5 min')),
              DropdownMenuItem(value: 15, child: Text('Auto-Lock: 15 min')),
              DropdownMenuItem(value: 30, child: Text('Auto-Lock: 30 min')),
              DropdownMenuItem(value: 60, child: Text('Auto-Lock: 60 min')),
            ],
            onChanged: (v) {
              if (v != null) auth.setSessionTimeoutMinutes(v);
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.key_rounded, size: 16),
            label: const Text('Change Master Password'),
            onPressed: () => _showChangePasswordDialog(context, auth),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
            icon: const Icon(Icons.logout_rounded, size: 16),
            label: const Text('Logout'),
            onPressed: () => auth.logout(),
          ),
        ],
      ),
    );
  }

  Future<void> _showChangePasswordDialog(
    BuildContext context,
    AuthProvider auth,
  ) async {
    final curCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change Master Password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: curCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Current Password'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: newCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New Password (min 4 chars)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: confirmCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirm New Password'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (newCtrl.text.trim() != confirmCtrl.text.trim()) {
                AppSnackBar.showError(context, message: 'New passwords do not match.');
                return;
              }
              final ok = await auth.changeMasterPassword(
                curCtrl.text,
                newCtrl.text,
              );
              if (!ctx.mounted) return;
              if (ok) {
                Navigator.pop(ctx);
                AppSnackBar.showSuccess(context, message: 'Master password updated.');
              } else {
                AppSnackBar.showError(
                  context,
                  message: 'Invalid current password or new password < 4 chars.',
                );
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
    curCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
  }

  Widget _sectionCard(BuildContext context, AppPreferences prefs, {required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, prefs),
        borderRadius: BorderRadius.circular(prefs.borderRadius),
        border: Border.all(color: AppTheme.border(context, prefs)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}
