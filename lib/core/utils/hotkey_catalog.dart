import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/app_preferences.dart';

/// Serializable keyboard shortcut binding (e.g. `Ctrl+S`, `Alt+M`, `F1`).
class HotkeyBinding {
  final int keyId;
  final bool ctrl;
  final bool alt;
  final bool shift;

  const HotkeyBinding({
    required this.keyId,
    this.ctrl = false,
    this.alt = false,
    this.shift = false,
  });

  LogicalKeyboardKey get logicalKey =>
      LogicalKeyboardKey.findKeyByKeyId(keyId) ?? LogicalKeyboardKey(keyId);

  SingleActivator toActivator() => SingleActivator(
        logicalKey,
        control: ctrl,
        alt: alt,
        shift: shift,
      );

  /// On macOS, `Ctrl+` bindings also match `Cmd+` for convenience.
  SingleActivator? toMacMetaActivator() =>
      (ctrl && !kIsWeb && Platform.isMacOS)
          ? SingleActivator(logicalKey, meta: true, alt: alt, shift: shift)
          : null;

  bool sameAs(HotkeyBinding other) =>
      keyId == other.keyId &&
      ctrl == other.ctrl &&
      alt == other.alt &&
      shift == other.shift;

  String formatLabel() {
    final parts = <String>[
      if (ctrl) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      _prettyKeyName(logicalKey),
    ];
    return parts.join('+');
  }

  static String _prettyKeyName(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) return '↵';
    if (key == LogicalKeyboardKey.escape) return 'Esc';
    if (key == LogicalKeyboardKey.arrowUp) return '↑';
    if (key == LogicalKeyboardKey.arrowDown) return '↓';
    if (key == LogicalKeyboardKey.arrowLeft) return '←';
    if (key == LogicalKeyboardKey.arrowRight) return '→';
    if (key == LogicalKeyboardKey.pageUp) return 'PgUp';
    if (key == LogicalKeyboardKey.pageDown) return 'PgDn';
    if (key == LogicalKeyboardKey.delete) return 'Del';
    if (key == LogicalKeyboardKey.slash) return '/';
    if (key == LogicalKeyboardKey.space) return 'Space';
    final label = key.keyLabel.trim();
    if (label.isNotEmpty) return label.toUpperCase();
    return key.debugName?.toUpperCase() ?? 'KEY';
  }

  Map<String, dynamic> toMap() => {
        'keyId': keyId,
        'ctrl': ctrl,
        'alt': alt,
        'shift': shift,
      };

  factory HotkeyBinding.fromMap(Map<String, dynamic> m) => HotkeyBinding(
        keyId: (m['keyId'] as num).toInt(),
        ctrl: m['ctrl'] as bool? ?? false,
        alt: m['alt'] as bool? ?? false,
        shift: m['shift'] as bool? ?? false,
      );
}

class HotkeyActionDef {
  final String id;
  final String category;
  final String title;
  final String description;
  final HotkeyBinding defaultBinding;

  const HotkeyActionDef({
    required this.id,
    required this.category,
    required this.title,
    required this.description,
    required this.defaultBinding,
  });
}

/// Centralized catalog of every customizable keyboard shortcut in Production Pulse.
abstract final class HotkeyCatalog {
  static const String globalTab1 = 'global.tab1';
  static const String globalTab2 = 'global.tab2';
  static const String globalTab3 = 'global.tab3';
  static const String globalTab4 = 'global.tab4';
  static const String globalTab5 = 'global.tab5';
  static const String globalTab6 = 'global.tab6';
  static const String globalTab7 = 'global.tab7';
  static const String globalHelp = 'global.help';
  static const String globalHotkeys = 'global.hotkeys';

  static const String matrixSaveAll = 'matrix.save_all';
  static const String matrixSaveRow = 'matrix.save_row';
  static const String matrixMeter = 'matrix.meter';
  static const String matrixOff = 'matrix.off';
  static const String matrixSample = 'matrix.sample';
  static const String matrixSwap = 'matrix.swap';
  static const String matrixEdit = 'matrix.edit';
  static const String matrixPrevDate = 'matrix.prev_date';
  static const String matrixNextDate = 'matrix.next_date';
  static const String matrixAllShifts = 'matrix.all_shifts';
  static const String matrixDayShift = 'matrix.day_shift';
  static const String matrixNightShift = 'matrix.night_shift';
  static const String matrixHideSaved = 'matrix.hide_saved';
  static const String matrixToggleMode = 'matrix.toggle_mode';

  static const String sheetDataEntry = 'sheet.data_entry';
  static const String sheetQuickAdd = 'sheet.quick_add';
  static const String sheetSearch = 'sheet.search';
  static const String sheetFilters = 'sheet.filters';
  static const String sheetEditRow = 'sheet.edit_row';

  static const String rankingsPdf = 'rankings.pdf';
  static const String rankingsFields = 'rankings.fields';
  static const String rankingsSearch = 'rankings.search';
  static const String rankingsReset = 'rankings.reset';

  static const String mastersAdd = 'masters.add';
  static const String mastersSearch = 'masters.search';
  static const String mastersReset = 'masters.reset';

  static const String pdfSave = 'pdf.save';
  static const String pdfSearch = 'pdf.search';

  static const String backupExport = 'backup.export';
  static const String backupImport = 'backup.import';

  static const String settingsReset = 'settings.reset';

  static final List<HotkeyActionDef> actions = [
    // Global
    HotkeyActionDef(id: globalTab1, category: 'Global', title: 'Production Sheet Tab', description: 'Switch to Production Sheet screen', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.digit1.keyId, ctrl: true)),
    HotkeyActionDef(id: globalTab2, category: 'Global', title: 'Data Entry Tab', description: 'Switch to Data Entry Matrix screen', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.digit2.keyId, ctrl: true)),
    HotkeyActionDef(id: globalTab3, category: 'Global', title: 'Rankings Tab', description: 'Switch to Rankings & Attendance screen', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.digit3.keyId, ctrl: true)),
    HotkeyActionDef(id: globalTab4, category: 'Global', title: 'PDF Export Tab', description: 'Switch to PDF Export Studio screen', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.digit4.keyId, ctrl: true)),
    HotkeyActionDef(id: globalTab5, category: 'Global', title: 'Masters Tab', description: 'Switch to Khata, Machine & Operator screen', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.digit5.keyId, ctrl: true)),
    HotkeyActionDef(id: globalTab6, category: 'Global', title: 'Backup & Restore Tab', description: 'Switch to Backup & Trash screen', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.digit6.keyId, ctrl: true)),
    HotkeyActionDef(id: globalTab7, category: 'Global', title: 'Theme & Settings Tab', description: 'Switch to Theme & Settings screen', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.digit7.keyId, ctrl: true)),
    HotkeyActionDef(id: globalHelp, category: 'Global', title: 'Shortcuts Guide', description: 'Open keyboard shortcuts cheat sheet', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.f1.keyId)),
    HotkeyActionDef(id: globalHotkeys, category: 'Global', title: 'Hotkeys Manager', description: 'Open Hotkeys customization screen', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyK.keyId, ctrl: true)),

    // Data Entry
    HotkeyActionDef(id: matrixSaveAll, category: 'Data Entry', title: 'Save All Rows', description: 'Save all pending rows in Data Entry', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyS.keyId, ctrl: true)),
    HotkeyActionDef(id: matrixSaveRow, category: 'Data Entry', title: 'Save Focused Row', description: 'Save active row and jump to next unlocked row', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.enter.keyId, ctrl: true)),
    HotkeyActionDef(id: matrixMeter, category: 'Data Entry', title: 'Toggle Meter?', description: 'Toggle Meter calculation mode on focused row', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyM.keyId, alt: true)),
    HotkeyActionDef(id: matrixOff, category: 'Data Entry', title: 'Toggle Off (Breakdown)', description: 'Toggle Machine Off on focused row', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyO.keyId, alt: true)),
    HotkeyActionDef(id: matrixSample, category: 'Data Entry', title: 'Toggle Sample', description: 'Toggle Sample flag on focused row', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyP.keyId, alt: true)),
    HotkeyActionDef(id: matrixSwap, category: 'Data Entry', title: 'Swap Row', description: 'Select/swap focused row with another row', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyX.keyId, alt: true)),
    HotkeyActionDef(id: matrixEdit, category: 'Data Entry', title: 'Edit Saved Row', description: 'Unlock saved row for editing', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyE.keyId, alt: true)),
    HotkeyActionDef(id: matrixPrevDate, category: 'Data Entry', title: 'Previous Date', description: 'Move to previous production date', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.arrowLeft.keyId, alt: true)),
    HotkeyActionDef(id: matrixNextDate, category: 'Data Entry', title: 'Next Date', description: 'Move to next production date', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.arrowRight.keyId, alt: true)),
    HotkeyActionDef(id: matrixAllShifts, category: 'Data Entry', title: 'Show All Shifts', description: 'Filter Data Entry to Day + Night', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyA.keyId, alt: true)),
    HotkeyActionDef(id: matrixDayShift, category: 'Data Entry', title: 'Filter Day Shift', description: 'Filter Data Entry to Day shift', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyD.keyId, alt: true)),
    HotkeyActionDef(id: matrixNightShift, category: 'Data Entry', title: 'Filter Night Shift', description: 'Filter Data Entry to Night shift', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyN.keyId, alt: true)),
    HotkeyActionDef(id: matrixHideSaved, category: 'Data Entry', title: 'Toggle Hide Saved', description: 'Show or hide already saved rows', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyH.keyId, alt: true)),
    HotkeyActionDef(id: matrixToggleMode, category: 'Data Entry', title: 'Toggle Machine/Shift View', description: 'Switch between Machine-wise and Shift-wise', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyW.keyId, alt: true)),

    // Production Sheet
    HotkeyActionDef(id: sheetDataEntry, category: 'Production Sheet', title: 'Open Data Entry', description: 'Open Batch Matrix Data Entry', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyD.keyId, ctrl: true)),
    HotkeyActionDef(id: sheetQuickAdd, category: 'Production Sheet', title: 'Quick Add Entry', description: 'Open single-entry Add dialog', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyN.keyId, ctrl: true)),
    HotkeyActionDef(id: sheetSearch, category: 'Production Sheet', title: 'Focus Search', description: 'Focus Production Sheet search field', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyF.keyId, ctrl: true)),
    HotkeyActionDef(id: sheetFilters, category: 'Production Sheet', title: 'Toggle Filters Drawer', description: 'Open or close Production Sheet filter drawer', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyF.keyId, alt: true)),
    HotkeyActionDef(id: sheetEditRow, category: 'Production Sheet', title: 'Edit Selected Row', description: 'Open Edit dialog for selected table row', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyE.keyId, alt: true)),

    // Rankings
    HotkeyActionDef(id: rankingsPdf, category: 'Rankings', title: 'Rankings PDF Preview', description: 'Open live Rankings PDF preview', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyP.keyId, ctrl: true)),
    HotkeyActionDef(id: rankingsFields, category: 'Rankings', title: 'Customize Fields', description: 'Choose visible columns in Rankings', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyC.keyId, alt: true)),
    HotkeyActionDef(id: rankingsSearch, category: 'Rankings', title: 'Focus Search', description: 'Focus Rankings search field', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyF.keyId, ctrl: true)),
    HotkeyActionDef(id: rankingsReset, category: 'Rankings', title: 'Reset Filters', description: 'Reset all Rankings filters', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyR.keyId, alt: true)),

    // Masters
    HotkeyActionDef(id: mastersAdd, category: 'Masters', title: 'Add Khata / Machine / Operator', description: 'Open Add dialog for current Masters tab', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyN.keyId, ctrl: true)),
    HotkeyActionDef(id: mastersSearch, category: 'Masters', title: 'Focus Search', description: 'Focus Masters search field', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyF.keyId, ctrl: true)),
    HotkeyActionDef(id: mastersReset, category: 'Masters', title: 'Reset Filters', description: 'Reset Masters search and filters', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyR.keyId, alt: true)),

    // PDF Export
    HotkeyActionDef(id: pdfSave, category: 'PDF Export', title: 'Save Final PDF', description: 'Export current preview as PDF file', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyS.keyId, ctrl: true)),
    HotkeyActionDef(id: pdfSearch, category: 'PDF Export', title: 'Focus Search', description: 'Focus PDF Export search filter', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyF.keyId, ctrl: true)),

    // Backup
    HotkeyActionDef(id: backupExport, category: 'Backup', title: 'Create JSON Backup', description: 'Export full database backup JSON', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyS.keyId, ctrl: true)),
    HotkeyActionDef(id: backupImport, category: 'Backup', title: 'Choose Restore File', description: 'Select .json or .db file to restore', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyO.keyId, ctrl: true)),

    // Settings
    HotkeyActionDef(id: settingsReset, category: 'Settings', title: 'Reset Defaults', description: 'Restore default theme & calculation settings', defaultBinding: HotkeyBinding(keyId: LogicalKeyboardKey.keyR.keyId, ctrl: true)),
  ];

  static final Map<String, HotkeyActionDef> byId = {
    for (final a in actions) a.id: a,
  };

  static Map<String, HotkeyBinding> parseJsonMap(String jsonStr) {
    if (jsonStr.trim().isEmpty || jsonStr.trim() == '{}') return {};
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map) return {};
      final result = <String, HotkeyBinding>{};
      for (final e in decoded.entries) {
        final key = e.key.toString();
        if (e.value is Map && byId.containsKey(key)) {
          try {
            result[key] = HotkeyBinding.fromMap(Map<String, dynamic>.from(e.value as Map));
          } catch (err) {
            debugPrint('Hotkey binding parse skipped for $key: $err');
          }
        }
      }
      return result;
    } catch (err) {
      debugPrint('Hotkey map parse failed: $err');
      return {};
    }
  }

  static String encodeJsonMap(Map<String, HotkeyBinding> map) {
    return jsonEncode({for (final e in map.entries) e.key: e.value.toMap()});
  }

  static HotkeyBinding resolve(AppPreferences prefs, String actionId) {
    final custom = prefs.hotkeysMap[actionId];
    if (custom != null) return custom;
    return byId[actionId]!.defaultBinding;
  }

  static String label(AppPreferences prefs, String actionId) =>
      resolve(prefs, actionId).formatLabel();

  /// Registers [actionId]'s primary shortcut (plus macOS Cmd alias if `ctrl` is set) into [target].
  static void bind(
    Map<ShortcutActivator, VoidCallback> target,
    AppPreferences prefs,
    String actionId,
    VoidCallback callback,
  ) {
    final b = resolve(prefs, actionId);
    target[b.toActivator()] = callback;
    final macAlias = b.toMacMetaActivator();
    if (macAlias != null) {
      target[macAlias] = callback;
    }
  }

  static final Set<int> _reservedCtrlKeys = {
    LogicalKeyboardKey.keyC.keyId,
    LogicalKeyboardKey.keyV.keyId,
    LogicalKeyboardKey.keyX.keyId,
    LogicalKeyboardKey.keyA.keyId,
    LogicalKeyboardKey.keyZ.keyId,
    LogicalKeyboardKey.keyQ.keyId,
    LogicalKeyboardKey.keyW.keyId,
    LogicalKeyboardKey.slash.keyId,
  };

  static bool isReservedSystemShortcut(HotkeyBinding b) =>
      b.ctrl && !b.alt && !b.shift && _reservedCtrlKeys.contains(b.keyId);

  /// Finds any conflicting action in the same category or Global scope.
  static HotkeyActionDef? findConflict(
    AppPreferences prefs,
    String candidateActionId,
    HotkeyBinding candidate,
  ) {
    final self = byId[candidateActionId];
    if (self == null) return null;
    for (final other in actions) {
      if (other.id == candidateActionId) continue;
      final sharesScope = other.category == self.category ||
          other.category == 'Global' ||
          self.category == 'Global';
      if (!sharesScope) continue;
      if (resolve(prefs, other.id).sameAs(candidate)) {
        return other;
      }
    }
    if (candidate.alt && !candidate.ctrl && !candidate.shift && candidate.keyId == LogicalKeyboardKey.keyE.keyId) {
      if (self.category == 'Masters') return byId[mastersAdd];
    }
    return null;
  }
}

