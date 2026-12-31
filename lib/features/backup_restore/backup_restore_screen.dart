import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/cloud/drive_sync_manager.dart';
import '../../core/database/backup_restore_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/hotkey_catalog.dart';
import '../../core/utils/scroll_helper.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../providers/auth_provider.dart';
import '../../providers/production_state.dart';
import '../settings/cloud_sync_users_screen.dart';

String _decodeUtf8Bytes(List<int> bytes) => utf8.decode(bytes);

/// Upgraded full-screen Backup, Restore (.json / .db), and Excel-format Trash recovery center.
class BackupRestoreScreen extends StatefulWidget {
  const BackupRestoreScreen({super.key});

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  String? _pendingJson;
  BackupPreview? _preview;
  String _selectedName = '';
  bool _busy = false;
  final ScrollController _trashScroll = ScrollController();
  int? _selectedTrashIndex;

  @override
  void dispose() {
    _trashScroll.dispose();
    super.dispose();
  }

  Future<void> _exportBackup(ProductionState state) async {
    setState(() => _busy = true);
    try {
      final jsonStr = await state.backupService.exportBackupJson();
      final bytes = utf8.encode(jsonStr);
      final stamp = DateFormat('dd-MMM-yyyy_HH-mm-ss').format(DateTime.now());
      final fileName = 'ProductionPulse_Backup_$stamp.json';
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save Backup JSON',
        fileName: fileName,
        bytes: bytes,
      );
      if (saved != null && mounted) {
        AppSnackBar.showSuccess(context, message: 'Backup saved: $saved');
      }
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, message: 'Backup failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickRestoreFile(ProductionState state) async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: AppStrings.btnChooseRestore,
        type: FileType.custom,
        allowedExtensions: ['json', 'txt', 'db'],
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final isSqlite = bytes.length >= 15 &&
          ascii.decode(bytes.sublist(0, 15), allowInvalid: true) == 'SQLite format 3';
      final String jsonContent;
      if (picked.name.toLowerCase().endsWith('.db') || isSqlite) {
        final tmpDir = await getTemporaryDirectory();
        final tmpFile = File('${tmpDir.path}${Platform.pathSeparator}legacy_${DateTime.now().millisecondsSinceEpoch}.db');
        try {
          await tmpFile.writeAsBytes(bytes, flush: true);
          jsonContent = await state.backupService.convertSqliteFileToJson(tmpFile.path);
        } finally {
          if (await tmpFile.exists()) await tmpFile.delete();
        }
      } else {
        jsonContent = await compute(_decodeUtf8Bytes, bytes);
      }

      final preview = await state.backupService.verifyIntegrityAsync(jsonContent);
      if (!preview.isValid) {
        if (mounted) {
          setState(() {
            _pendingJson = null;
            _preview = null;
            _selectedName = '';
          });
          AppSnackBar.showError(context, message: preview.error);
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _pendingJson = jsonContent;
        _preview = preview;
        _selectedName = picked.name;
      });
      AppSnackBar.showSuccess(context, message: 'Verified "${picked.name}" (${preview.productionCount} entries).');
    } catch (e) {
      if (mounted) {
        setState(() {
          _pendingJson = null;
          _preview = null;
          _selectedName = '';
        });
        AppSnackBar.showError(context, message: 'Failed to load backup: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runRestore(ProductionState state, {required bool merge}) async {
    if (_pendingJson == null) return;
    if (!merge) {
      final ok = await showConfirmDialog(
        context,
        title: 'Confirm Full Overwrite?',
        message: 'This will replace ALL current Khatas, Machines, Operators, Production Entries, and Trash with the backup file. Continue?',
        confirmLabel: 'Overwrite All',
        confirmColor: AppTheme.dangerRed,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await state.restoreBackupJson(_pendingJson!, merge: merge);
      if (!mounted) return;
      if (!merge) {
        try {
          await context.read<AuthProvider>().initialize();
        } catch (e) {
          if (mounted) {
            AppSnackBar.showWarning(
              context,
              message: 'Data restored, but login session refresh failed: $e',
            );
          }
        }
      }
      if (!mounted) return;
      setState(() => _selectedTrashIndex = null);
      AppSnackBar.showSuccess(context, message: AppStrings.msgRestored);
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, message: 'Restore failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    if (_selectedTrashIndex != null && _selectedTrashIndex! >= state.trash.length) {
      _selectedTrashIndex = state.trash.isNotEmpty ? state.trash.length - 1 : null;
    }

    final bindings = <ShortcutActivator, VoidCallback>{};
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.backupExport, () {
      if (!_busy) _exportBackup(state);
    });
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.backupImport, () {
      if (!_busy) _pickRestoreFile(state);
    });

    return CallbackShortcuts(
      bindings: bindings,
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, ev) {
          if (ev is! KeyDownEvent || state.trash.isEmpty) return KeyEventResult.ignored;
          if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
            final next = _selectedTrashIndex == null ? 0 : (_selectedTrashIndex! + 1).clamp(0, state.trash.length - 1);
            setState(() => _selectedTrashIndex = next);
            ScrollHelper.ensureIndexVisible(_trashScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
            final next = _selectedTrashIndex == null ? 0 : (_selectedTrashIndex! - 1).clamp(0, state.trash.length - 1);
            setState(() => _selectedTrashIndex = next);
            ScrollHelper.ensureIndexVisible(_trashScroll, next, AppTheme.rowHeight(prefs));
            return KeyEventResult.handled;
          }
          if ((ev.logicalKey == LogicalKeyboardKey.enter || ev.logicalKey == LogicalKeyboardKey.numpadEnter) &&
              _selectedTrashIndex != null &&
              _selectedTrashIndex! < state.trash.length) {
            if (isButtonFocusActive()) return KeyEventResult.ignored;
            final id = (state.trash[_selectedTrashIndex!]['id'] as num?)?.toInt();
            if (id != null) {
              state.restoreFromTrash(id).then((_) {
                if (context.mounted) {
                  setState(() => _selectedTrashIndex = null);
                  AppSnackBar.showSuccess(context, message: 'Entry restored from Trash.');
                }
              }).catchError((Object e) {
                if (context.mounted) {
                  AppSnackBar.showError(context, message: e.toString().replaceFirst('Bad state: ', ''));
                }
              });
            }
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.delete &&
              _selectedTrashIndex != null &&
              _selectedTrashIndex! < state.trash.length) {
            final item = state.trash[_selectedTrashIndex!];
            final id = (item['id'] as num?)?.toInt();
            final title = (item['title'] ?? 'this entry').toString();
            if (id != null) {
              showConfirmDialog(
                context,
                title: 'Delete Permanently?',
                message: 'Permanently delete "$title" from Trash?',
                confirmLabel: 'Delete',
                confirmColor: AppTheme.dangerRed,
              ).then((ok) async {
                if (!ok) return;
                await state.deleteTrashItem(id);
                if (context.mounted) setState(() => _selectedTrashIndex = null);
              });
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
      children: [
        // Top Header & Live Database Stats Strip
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
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_sync_rounded, color: accent, size: 22),
                      const SizedBox(width: 8),
                      const Text('Backup, Restore & Trash Recovery', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const CloudSyncUsersScreen(initialTab: 0)),
                    ),
                    icon: const Icon(Icons.cloud_done_rounded, size: 16),
                    label: Builder(
                      builder: (ctx) {
                        DriveSyncManager? sync;
                        try {
                          sync = ctx.watch<DriveSyncManager>();
                        } catch (_) {}
                        final connected = sync?.isConnected ?? false;
                        return Text(connected ? 'Google Drive Cloud Sync (Connected)' : 'Google Drive Cloud Backup & Restore');
                      },
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: AppTheme.contrastText(accent),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _statPill('Khatas: ${state.khatas.length}', accent),
                  _statPill('Machines: ${state.machines.length}', AppTheme.infoBlue),
                  _statPill('Operators: ${state.operators.length}', AppTheme.samplePurple),
                  _statPill('Entries: ${state.entries.length}', AppTheme.successGreen),
                  _statPill('Trash: ${state.trash.length}', state.trash.isEmpty ? AppTheme.textSecondary(context, prefs) : AppTheme.warningAmber),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Export & Restore Side-by-Side Cards
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _actionCard(
                        context,
                        prefs,
                        border,
                        icon: Icons.download_for_offline_rounded,
                        iconColor: accent,
                        title: 'Create Full JSON Backup',
                        subtitle: 'Exports all Khatas, Machines, Operators, Production Entries & Theme Settings in a portable .json file.',
                        child: Row(
                          children: [
                            ElevatedButton.icon(
                              onPressed: _busy ? null : () => _exportBackup(state),
                              icon: const Icon(Icons.download_rounded, size: 18),
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(AppStrings.btnCreateBackup),
                                  const SizedBox(width: 6),
                                  ShortcutBadge(
                                    HotkeyCatalog.label(prefs, HotkeyCatalog.backupExport),
                                    prefs: prefs,
                                    inverted: true,
                                    disabled: _busy,
                                  ),
                                ],
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: AppTheme.contrastText(accent),
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              ),
                            ),
                            if (_busy) ...[
                              const SizedBox(width: 12),
                              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _actionCard(
                        context,
                        prefs,
                        border,
                        icon: Icons.restore_page_rounded,
                        iconColor: AppTheme.successGreen,
                        title: 'Restore from .json or Legacy .db',
                        subtitle: 'Verify backup integrity before restoring. Supports Smart Merge (keeps existing) or Full Overwrite.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _busy ? null : () => _pickRestoreFile(state),
                              icon: const Icon(Icons.folder_open_rounded, size: 18),
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(AppStrings.btnChooseRestore),
                                  const SizedBox(width: 6),
                                  ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.backupImport), prefs: prefs),
                                ],
                              ),
                              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
                            ),
                            if (_preview != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppTheme.successGreen.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(prefs.borderRadius),
                                  border: Border.all(color: AppTheme.successGreen.withValues(alpha: 0.4)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Verified: $_selectedName (${_preview!.version})', style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.successGreen)),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Khatas: ${_preview!.khataCount}  •  Machines: ${_preview!.machineCount}  •  Operators: ${_preview!.operatorCount}  •  Entries: ${_preview!.productionCount}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        ElevatedButton.icon(
                                          onPressed: _busy ? null : () => _runRestore(state, merge: true),
                                          icon: const Icon(Icons.merge_type_rounded, size: 16),
                                          label: const Text('Smart Merge'),
                                          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.successGreenDark, foregroundColor: Colors.white),
                                        ),
                                        const SizedBox(width: 10),
                                        ElevatedButton.icon(
                                          onPressed: _busy ? null : () => _runRestore(state, merge: false),
                                          icon: const Icon(Icons.warning_amber_rounded, size: 16),
                                          label: const Text('Full Overwrite'),
                                          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.dangerRed, foregroundColor: Colors.white),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Full-width Excel-format Deleted Entries Trash Table
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context, prefs),
                      borderRadius: BorderRadius.circular(prefs.borderRadius),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceSubtle(context, prefs),
                            borderRadius: BorderRadius.vertical(top: Radius.circular(prefs.borderRadius)),
                            border: Border(bottom: BorderSide(color: border)),
                          ),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Icon(Icons.delete_sweep_rounded, size: 18, color: AppTheme.warningAmber),
                              Text('Recycle Bin / Trash (${state.trash.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
                              ShortcutHintItem(keys: '↑/↓', label: 'Select', prefs: prefs),
                              ShortcutHintItem(keys: '↵', label: 'Restore', prefs: prefs),
                              ShortcutHintItem(keys: 'Del', label: 'Delete', prefs: prefs),
                              Text('Restore deleted khatas, machines, operators & entries cleanly', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, prefs))),
                              if (state.trash.isNotEmpty) ...[
                                TextButton.icon(
                                  onPressed: () async {
                                    final ok = await showConfirmDialog(
                                      context,
                                      title: 'Restore All Trash?',
                                      message: 'Restore all ${state.trash.length} deleted khatas, machines, operators & entries?',
                                      confirmLabel: 'Restore All',
                                      confirmColor: AppTheme.successGreenDark,
                                    );
                                    if (!ok) return;
                                    try {
                                      final restoredCount = await state.restoreAllFromTrash();
                                      if (context.mounted) {
                                        setState(() => _selectedTrashIndex = null);
                                        AppSnackBar.showSuccess(context, message: 'Restored $restoredCount items from Trash.');
                                      }
                                    } catch (e) {
                                      if (context.mounted) AppSnackBar.showError(context, message: 'Restore All failed: $e');
                                    }
                                  },
                                  icon: const Icon(Icons.restore_rounded, size: 15),
                                  label: const Text('Restore All'),
                                ),
                                TextButton.icon(
                                  onPressed: () async {
                                    final ok = await showConfirmDialog(
                                      context,
                                      title: 'Empty Trash?',
                                      message: 'Permanently delete all ${state.trash.length} entries in Trash? This cannot be undone.',
                                      confirmLabel: 'Empty Trash',
                                      confirmColor: AppTheme.dangerRed,
                                    );
                                    if (!ok) return;
                                    await state.emptyTrash();
                                    if (context.mounted) {
                                      setState(() => _selectedTrashIndex = null);
                                      AppSnackBar.showSuccess(context, message: 'Trash emptied.');
                                    }
                                  },
                                  icon: const Icon(Icons.delete_forever_rounded, size: 15, color: AppTheme.dangerRed),
                                  label: const Text('Empty Trash', style: TextStyle(color: AppTheme.dangerRed)),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (state.trash.isEmpty)
                          Expanded(
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.check_circle_outline_rounded, size: 36, color: AppTheme.textSecondary(context, prefs).withValues(alpha: 0.5)),
                                  const SizedBox(height: 8),
                                  Text('Trash is empty. Deleted entries will appear here.', style: TextStyle(color: AppTheme.textSecondary(context, prefs))),
                                ],
                              ),
                            ),
                          )
                        else ...[
                          Container(
                            height: AppTheme.rowHeight(prefs),
                            color: AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.6),
                            child: Row(
                              children: const [
                                Expanded(flex: 1, child: Center(child: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)))),
                                Expanded(flex: 6, child: Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('Entry Summary', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)))),
                                Expanded(flex: 3, child: Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('Deleted At', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)))),
                                Expanded(flex: 3, child: Center(child: Text('Action', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)))),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
                              controller: _trashScroll,
                              itemExtent: AppTheme.rowHeight(prefs),
                              itemCount: state.trash.length,
                              itemBuilder: (_, i) {
                                final item = state.trash[i];
                                final isSelected = _selectedTrashIndex == i;
                                final bg = isSelected
                                    ? accent.withValues(alpha: 0.14)
                                    : (i.isEven ? Colors.transparent : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.3));
                                return InkWell(
                                  onTap: () => setState(() => _selectedTrashIndex = i),
                                  child: Container(
                                    height: AppTheme.rowHeight(prefs),
                                    decoration: BoxDecoration(
                                      color: bg,
                                      border: Border(
                                        left: isSelected ? BorderSide(color: accent, width: 3) : BorderSide.none,
                                        bottom: BorderSide(color: border.withValues(alpha: 0.4)),
                                      ),
                                    ),
                                    child: Row(
                                    children: [
                                      Expanded(flex: 1, child: Center(child: Text('${i + 1}', style: TextStyle(color: AppTheme.textSecondary(context, prefs))))),
                                      Expanded(
                                        flex: 6,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 8),
                                          child: Row(
                                            children: [
                                              Builder(builder: (_) {
                                                final t = (item['entry_type'] ?? '').toString();
                                                final badge = switch (t) {
                                                  'khata_accounts' => ('KHATA', AppTheme.samplePurple),
                                                  'machines' => ('MACHINE', AppTheme.infoBlue),
                                                  'operators' => ('OPERATOR', AppTheme.successGreen),
                                                  _ => ('ENTRY', AppTheme.warningAmber),
                                                };
                                                return Container(
                                                  margin: const EdgeInsets.only(right: 6),
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: badge.$2.withValues(alpha: 0.16),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    badge.$1,
                                                    style: TextStyle(
                                                      fontSize: 9.5,
                                                      fontWeight: FontWeight.bold,
                                                      color: badge.$2,
                                                    ),
                                                  ),
                                                );
                                              }),
                                              Expanded(
                                                child: Text(
                                                  (item['title'] ?? '').toString(),
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Expanded(flex: 3, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text((item['deleted_at'] ?? '').toString(), overflow: TextOverflow.ellipsis))),
                                      Expanded(
                                        flex: 3,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              TextButton.icon(
                                                onPressed: () async {
                                                  final id = (item['id'] as num?)?.toInt();
                                                  final t = (item['entry_type'] ?? '').toString();
                                                  if (id != null) {
                                                    try {
                                                      await state.restoreFromTrash(id);
                                                      if (context.mounted) {
                                                        setState(() => _selectedTrashIndex = null);
                                                        final msg = switch (t) {
                                                          'khata_accounts' => 'Khata restored from Trash.',
                                                          'machines' => 'Machine restored from Trash.',
                                                          'operators' => 'Operator restored from Trash.',
                                                          _ => 'Entry restored from Trash.',
                                                        };
                                                        AppSnackBar.showSuccess(context, message: msg);
                                                      }
                                                    } catch (e) {
                                                      if (context.mounted) {
                                                        AppSnackBar.showError(context, message: e.toString().replaceFirst('Bad state: ', ''));
                                                      }
                                                    }
                                                  }
                                                },
                                                icon: const Icon(Icons.restore_from_trash_rounded, size: 16),
                                                label: const Text('Restore'),
                                              ),
                                              IconButton(
                                                tooltip: 'Delete Permanently',
                                                icon: const Icon(Icons.delete_forever_outlined, size: 16, color: AppTheme.dangerRed),
                                                padding: EdgeInsets.zero,
                                                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                                onPressed: () async {
                                                  final id = (item['id'] as num?)?.toInt();
                                                  final title = (item['title'] ?? 'this entry').toString();
                                                  if (id != null) {
                                                    final ok = await showConfirmDialog(
                                                      context,
                                                      title: 'Delete Permanently?',
                                                      message: 'Permanently delete "$title" from Trash?',
                                                      confirmLabel: 'Delete',
                                                      confirmColor: AppTheme.dangerRed,
                                                    );
                                                    if (!ok) return;
                                                    await state.deleteTrashItem(id);
                                                    if (context.mounted) setState(() => _selectedTrashIndex = null);
                                                  }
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
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
    ),
    );
  }

  Widget _statPill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(text, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5, color: color)),
    );
  }

  Widget _actionCard(
    BuildContext context,
    dynamic prefs,
    Color border, {
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, prefs),
        borderRadius: BorderRadius.circular(prefs.borderRadius),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(prefs.borderRadius),
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context, prefs))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}
