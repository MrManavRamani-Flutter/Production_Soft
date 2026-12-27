import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/hotkey_catalog.dart';
import '../../core/utils/scroll_helper.dart';
import '../../core/widgets/app_excel_table.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../models/app_preferences.dart';
import '../../providers/production_state.dart';

/// Separate EmCAD-style Hotkeys Manager screen allowing users to search,
/// record custom key combinations, detect conflicts, reset individual/all hotkeys,
/// and export/import hotkey presets (also backed up automatically in DB & JSON backups).
class HotkeySettingsScreen extends StatefulWidget {
  const HotkeySettingsScreen({super.key});

  @override
  State<HotkeySettingsScreen> createState() => _HotkeySettingsScreenState();
}

class _HotkeySettingsScreenState extends State<HotkeySettingsScreen> {
  String _category = 'All';
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _tableScroll = ScrollController();
  int? _selectedRowIndex;

  static const _categories = [
    'All',
    'Global',
    'Data Entry',
    'Production Sheet',
    'Rankings',
    'Masters',
    'PDF Export',
    'Backup',
    'Settings',
  ];

  static final Set<LogicalKeyboardKey> _modifierKeys = {
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.meta,
    LogicalKeyboardKey.capsLock,
  };

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  Future<void> _saveMap(ProductionState state, Map<String, HotkeyBinding> next) async {
    final json = HotkeyCatalog.encodeJsonMap(next);
    await state.updatePreferences(state.prefs.copyWith(hotkeysJson: json));
  }

  Future<void> _recordHotkey(BuildContext context, ProductionState state, HotkeyActionDef action) async {
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    HotkeyBinding? captured = HotkeyCatalog.resolve(prefs, action.id);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final conflict = captured != null
              ? HotkeyCatalog.findConflict(prefs, action.id, captured!)
              : null;
          final isReserved = captured != null && HotkeyCatalog.isReservedSystemShortcut(captured!);
          return Focus(
            autofocus: true,
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              if (_modifierKeys.contains(ev.logicalKey) || ev.logicalKey == LogicalKeyboardKey.tab) {
                return ev.logicalKey == LogicalKeyboardKey.tab
                    ? KeyEventResult.ignored
                    : KeyEventResult.handled;
              }
              if (isButtonFocusActive() &&
                  (ev.logicalKey == LogicalKeyboardKey.enter ||
                      ev.logicalKey == LogicalKeyboardKey.numpadEnter ||
                      ev.logicalKey == LogicalKeyboardKey.space)) {
                return KeyEventResult.ignored;
              }
              final ctrl = HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isMetaPressed;
              final alt = HardwareKeyboard.instance.isAltPressed;
              final shift = HardwareKeyboard.instance.isShiftPressed;

              if (ev.logicalKey == LogicalKeyboardKey.escape && !ctrl && !alt && !shift) {
                Navigator.pop(ctx);
                return KeyEventResult.handled;
              }
              setDlg(() {
                captured = HotkeyBinding(
                  keyId: ev.logicalKey.keyId,
                  ctrl: ctrl,
                  alt: alt,
                  shift: shift,
                );
              });
              return KeyEventResult.handled;
            },
            child: AlertDialog(
              title: Row(
                children: [
                  Icon(Icons.keyboard_rounded, color: accent),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Assign Hotkey — ${action.title}')),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(action.description, style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(ctx, prefs))),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(prefs.borderRadius),
                        border: Border.all(color: accent, width: 1.5),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'Press any key combination on your keyboard...',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 10),
                          ShortcutBadge(
                            captured?.formatLabel() ?? '-',
                            prefs: prefs,
                          ),
                        ],
                      ),
                    ),
                    if (isReserved) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.dangerRed.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(prefs.borderRadius),
                          border: Border.all(color: AppTheme.dangerRed),
                        ),
                        child: const Text(
                          'Reserved OS/Clipboard key (Ctrl+C/V/X/A/Z/Q/W or Ctrl+/). Pick a different shortcut.',
                          style: TextStyle(fontSize: 11.5, color: AppTheme.dangerRed, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ] else if (conflict != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.dangerRed.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(prefs.borderRadius),
                          border: Border.all(color: AppTheme.dangerRed),
                        ),
                        child: Text(
                          'Conflict with "${conflict.title}" (${conflict.category}). Pick another shortcut before saving.',
                          style: const TextStyle(fontSize: 11.5, color: AppTheme.dangerRed, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    setDlg(() => captured = action.defaultBinding);
                  },
                  child: Text('Use Default (${action.defaultBinding.formatLabel()})'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel (Esc)'),
                ),
                ElevatedButton(
                  onPressed: captured == null || conflict != null || isReserved
                      ? null
                      : () async {
                          final next = Map<String, HotkeyBinding>.from(state.prefs.hotkeysMap);
                          if (captured!.sameAs(action.defaultBinding)) {
                            next.remove(action.id);
                          } else {
                            next[action.id] = captured!;
                          }
                          await _saveMap(state, next);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) {
                            AppSnackBar.showSuccess(
                              context,
                              message: 'Hotkey updated: ${action.title} → ${captured!.formatLabel()}',
                            );
                          }
                        },
                  style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
                  child: const Text('Save Hotkey'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _exportHotkeys(AppPreferences prefs) async {
    final jsonStr = const JsonEncoder.withIndent('  ').convert({
      'app': 'Production Pulse Hotkeys',
      'hotkeys': {for (final e in prefs.hotkeysMap.entries) e.key: e.value.toMap()},
    });
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export Hotkeys Preset (.json)',
      fileName: 'ProductionPulse_Hotkeys.json',
      bytes: utf8.encode(jsonStr),
    );
    if (saved != null && mounted) {
      AppSnackBar.showSuccess(context, message: 'Hotkeys exported: $saved');
    }
  }

  Future<void> _importHotkeys(ProductionState state) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Import Hotkeys Preset (.json)',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked == null) return;
    try {
      final raw = jsonDecode(utf8.decode(await picked.readAsBytes()));
      if (raw is! Map || raw['hotkeys'] is! Map) {
        if (mounted) AppSnackBar.showError(context, message: 'Invalid hotkeys JSON file.');
        return;
      }
      final parsed = HotkeyCatalog.parseJsonMap(jsonEncode(raw['hotkeys']));
      await _saveMap(state, parsed);
      if (mounted) AppSnackBar.showSuccess(context, message: 'Imported ${parsed.length} custom hotkeys.');
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, message: 'Import failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final customMap = prefs.hotkeysMap;
    final q = _searchCtrl.text.trim().toLowerCase();

    final list = HotkeyCatalog.actions.where((a) {
      if (_category != 'All' && a.category != _category) return false;
      if (q.isEmpty) return true;
      return a.title.toLowerCase().contains(q) ||
          a.description.toLowerCase().contains(q) ||
          a.category.toLowerCase().contains(q) ||
          HotkeyCatalog.label(prefs, a.id).toLowerCase().contains(q);
    }).toList();

    if (_selectedRowIndex != null && _selectedRowIndex! >= list.length) {
      _selectedRowIndex = list.isNotEmpty ? list.length - 1 : null;
    }

    final rowHeight = AppTheme.rowHeight(prefs) + 2;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _searchFocus.requestFocus,
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, ev) {
          if (ev is! KeyDownEvent) return KeyEventResult.ignored;
          if (ev.logicalKey == LogicalKeyboardKey.escape) {
            if (_searchFocus.hasFocus || _searchCtrl.text.isNotEmpty) {
              _searchFocus.unfocus();
              if (_searchCtrl.text.isNotEmpty) setState(() { _searchCtrl.clear(); _selectedRowIndex = null; });
              return KeyEventResult.handled;
            }
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          if (_searchFocus.hasFocus) return KeyEventResult.ignored;
          if (ev.logicalKey == LogicalKeyboardKey.arrowDown && list.isNotEmpty) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! + 1).clamp(0, list.length - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, rowHeight);
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowUp && list.isNotEmpty) {
            final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! - 1).clamp(0, list.length - 1);
            setState(() => _selectedRowIndex = next);
            ScrollHelper.ensureIndexVisible(_tableScroll, next, rowHeight);
            return KeyEventResult.handled;
          }
          if ((ev.logicalKey == LogicalKeyboardKey.enter || ev.logicalKey == LogicalKeyboardKey.numpadEnter) &&
              _selectedRowIndex != null &&
              _selectedRowIndex! < list.length) {
            final focused = FocusManager.instance.primaryFocus?.context?.widget;
            if (focused is ButtonStyleButton || focused is IconButton) return KeyEventResult.ignored;
            _recordHotkey(context, state, list[_selectedRowIndex!]);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
        backgroundColor: AppTheme.scaffoldBg(context, prefs),
        appBar: AppBar(
          backgroundColor: AppTheme.cardBg(context, prefs),
          title: Row(
            children: [
              Icon(Icons.keyboard_command_key_rounded, color: accent),
              const SizedBox(width: 8),
              const Text('Hotkeys & Keyboard Shortcuts Manager'),
              const SizedBox(width: 10),
              AppKpiChip('${customMap.length} Custom', customMap.isEmpty ? AppTheme.infoBlue : AppTheme.warningAmber),
            ],
          ),
          actions: [
            OutlinedButton.icon(
              onPressed: () => _exportHotkeys(prefs),
              icon: const Icon(Icons.download_rounded, size: 16),
              label: const Text('Export'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => _importHotkeys(state),
              icon: const Icon(Icons.upload_rounded, size: 16),
              label: const Text('Import'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: customMap.isEmpty
                  ? null
                  : () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: 'Reset All Hotkeys?',
                        message: 'Restore all ${customMap.length} customized hotkeys back to defaults?',
                        confirmLabel: 'Reset All',
                        confirmColor: AppTheme.dangerRed,
                      );
                      if (!ok) return;
                      await _saveMap(state, {});
                      if (context.mounted) AppSnackBar.showSuccess(context, message: 'All hotkeys reset to defaults.');
                    },
              style: OutlinedButton.styleFrom(
                foregroundColor: customMap.isEmpty ? AppTheme.textSecondary(context, prefs) : AppTheme.dangerRed,
              ),
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Reset All'),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close (Esc)'),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context, prefs),
                border: Border(bottom: BorderSide(color: border)),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _searchCtrl,
                      focusNode: _searchFocus,
                      onChanged: (_) => setState(() => _selectedRowIndex = null),
                      decoration: InputDecoration(
                        hintText: 'Search action or key (Ctrl+F)...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 16),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 16),
                                onPressed: () => setState(() {
                                  _searchCtrl.clear();
                                  _selectedRowIndex = null;
                                }),
                              )
                            : null,
                        isDense: true,
                      ),
                    ),
                  ),
                  for (final cat in _categories)
                    ChoiceChip(
                      label: Text(cat),
                      selected: _category == cat,
                      onSelected: (_) => setState(() {
                        _category = cat;
                        _selectedRowIndex = null;
                      }),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.cardBg(context, prefs),
                  border: Border.all(color: border),
                  borderRadius: BorderRadius.circular(prefs.borderRadius),
                ),
                child: Column(
                  children: [
                    AppExcelHeader(
                      columns: const [
                        ExcelColumnDef('#', 1, TextAlign.center),
                        ExcelColumnDef('Category', 3, TextAlign.left),
                        ExcelColumnDef('Action', 5, TextAlign.left),
                        ExcelColumnDef('Description', 8, TextAlign.left),
                        ExcelColumnDef('Hotkey', 4, TextAlign.center),
                        ExcelColumnDef('Default', 3, TextAlign.center),
                        ExcelColumnDef('Manage', 5, TextAlign.center),
                      ],
                      prefs: prefs,
                      border: border,
                    ),
                    Expanded(
                      child: ListView.builder(
                        controller: _tableScroll,
                        itemExtent: rowHeight,
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final a = list[i];
                          final current = HotkeyCatalog.resolve(prefs, a.id);
                          final isCustom = customMap.containsKey(a.id);
                          final isSelected = _selectedRowIndex == i;
                          final bg = isSelected
                              ? accent.withValues(alpha: 0.14)
                              : (i.isEven
                                  ? Colors.transparent
                                  : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.35));
                          return InkWell(
                            onTap: () {
                              _searchFocus.unfocus();
                              setState(() => _selectedRowIndex = i);
                            },
                            child: Container(
                              height: rowHeight,
                              decoration: BoxDecoration(
                                color: bg,
                                border: isSelected ? Border(left: BorderSide(color: accent, width: 3)) : null,
                              ),
                              child: Row(
                              children: [
                                Expanded(
                                  flex: 1,
                                  child: Center(
                                    child: Text('${i + 1}', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, prefs))),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6),
                                    child: Text(a.category, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: accent)),
                                  ),
                                ),
                                Expanded(
                                  flex: 5,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6),
                                    child: Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                ),
                                Expanded(
                                  flex: 8,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6),
                                    child: Text(a.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, prefs))),
                                  ),
                                ),
                                Expanded(
                                  flex: 4,
                                  child: Center(
                                    child: ShortcutBadge(
                                      current.formatLabel(),
                                      prefs: prefs,
                                      color: isCustom ? AppTheme.warningAmber : accent,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Center(
                                    child: Text(a.defaultBinding.formatLabel(), style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, prefs))),
                                  ),
                                ),
                                Expanded(
                                  flex: 5,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        TextButton.icon(
                                          onPressed: () => _recordHotkey(context, state, a),
                                          icon: const Icon(Icons.edit_rounded, size: 14),
                                          label: const Text('Edit'),
                                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                        ),
                                        if (isCustom)
                                          IconButton(
                                            tooltip: 'Reset to ${a.defaultBinding.formatLabel()}',
                                            icon: const Icon(Icons.restart_alt_rounded, size: 16, color: AppTheme.warningAmber),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                            onPressed: () async {
                                              final next = Map<String, HotkeyBinding>.from(customMap)..remove(a.id);
                                              await _saveMap(state, next);
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

