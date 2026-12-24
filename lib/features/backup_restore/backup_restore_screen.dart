import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/database/backup_restore_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../providers/production_state.dart';

/// Backup, Restore (.json and old .db SQLite), and Soft Trash recovery screen.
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
        jsonContent = utf8.decode(bytes);
      }

      final preview = state.backupService.verifyIntegrity(jsonContent);
      if (!preview.isValid) {
        if (mounted) AppSnackBar.showError(context, message: preview.error);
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
      if (mounted) AppSnackBar.showError(context, message: 'Failed to load backup: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runRestore(ProductionState state, {required bool merge}) async {
    if (_pendingJson == null) return;
    setState(() => _busy = true);
    try {
      await state.restoreBackupJson(_pendingJson!, merge: merge);
      if (!mounted) return;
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

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _card(
                      context,
                      prefs,
                      title: 'Export Backup (.json)',
                      subtitle: 'Save all Khatas, Machines, Operators, Production entries & Settings.',
                      child: ElevatedButton.icon(
                        onPressed: _busy ? null : () => _exportBackup(state),
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text(AppStrings.btnCreateBackup),
                        style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: AppTheme.contrastText(accent)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _card(
                      context,
                      prefs,
                      title: 'Restore (.json or Old .db)',
                      subtitle: 'Supports Production Pulse JSON and legacy emb_cal .json / .db backups.',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _busy ? null : () => _pickRestoreFile(state),
                            icon: const Icon(Icons.upload_file_rounded, size: 18),
                            label: const Text(AppStrings.btnChooseRestore),
                          ),
                          if (_preview != null) ...[
                            const SizedBox(height: 12),
                            Text('File: $_selectedName (${_preview!.version})', style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text(
                              'Khatas: ${_preview!.khataCount} • Machines: ${_preview!.machineCount} • Operators: ${_preview!.operatorCount} • Entries: ${_preview!.productionCount}',
                              style: TextStyle(fontSize: AppTheme.scaled(12, prefs)),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ElevatedButton.icon(
                                  onPressed: _busy ? null : () => _runRestore(state, merge: true),
                                  icon: const Icon(Icons.merge_type_rounded, size: 16),
                                  label: const Text('Smart Merge'),
                                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.successGreenDark, foregroundColor: Colors.white),
                                ),
                                ElevatedButton.icon(
                                  onPressed: _busy ? null : () => _runRestore(state, merge: false),
                                  icon: const Icon(Icons.restore_rounded, size: 16),
                                  label: const Text('Full Overwrite'),
                                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.dangerRed, foregroundColor: Colors.white),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _card(
                context,
                prefs,
                title: 'Deleted Entries Trash (${state.trash.length})',
                subtitle: 'Restore accidentally deleted production entries back to active records.',
                child: state.trash.isEmpty
                    ? const Text('Trash is empty.')
                    : Column(
                        children: state.trash.map((item) {
                          return ListTile(
                            dense: true,
                            title: Text((item['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text('Deleted: ${(item['deleted_at'] ?? '').toString()}'),
                            trailing: TextButton.icon(
                              onPressed: () async {
                                final id = (item['id'] as num?)?.toInt();
                                if (id != null) {
                                  await state.restoreFromTrash(id);
                                  if (context.mounted) AppSnackBar.showSuccess(context, message: 'Entry restored from Trash.');
                                }
                              },
                              icon: const Icon(Icons.restore_from_trash_rounded, size: 16),
                              label: const Text('Restore'),
                            ),
                          );
                        }).toList(),
                      ),
              ),
            ],
          ),
        );
  }

  Widget _card(BuildContext context, dynamic prefs, {required String title, required String subtitle, required Widget child}) {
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
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(fontSize: AppTheme.scaled(12, prefs), color: AppTheme.textSecondary(context, prefs))),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

