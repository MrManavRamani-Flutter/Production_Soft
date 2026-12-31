import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/cloud/drive_sync_manager.dart';
import '../../core/cloud/google_drive_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_logo_badge.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/cloud_sync_badge.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../models/auth_user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/production_state.dart';
import '../backup_restore/backup_restore_screen.dart';

/// Desktop-only admin screen with 3 tabs:
/// 1. Google Drive Sync & Tiered Archives
/// 2. Registered Users, Roles & Device Locks
/// 3. Mobile Login & Active-User Audit Logs
class CloudSyncUsersScreen extends StatefulWidget {
  final int initialTab;

  const CloudSyncUsersScreen({super.key, this.initialTab = 0});

  @override
  State<CloudSyncUsersScreen> createState() => _CloudSyncUsersScreenState();
}

class _CloudSyncUsersScreenState extends State<CloudSyncUsersScreen> {
  final TextEditingController _passphraseCtrl = TextEditingController();
  bool _mergeBeforeUpload = false;
  bool _includeArchives = true;
  bool _autoBackup12h = true;
  bool _busy = false;
  bool _usingCustomPassphrase = true;
  Timer? _tickTimer;
  final DateFormat _dtFmt = DateFormat('dd-MM-yyyy hh:mm a');

  @override
  void initState() {
    super.initState();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final sync = context.read<DriveSyncManager>();
      if (sync.isInCooldown || _autoBackup12h) {
        setState(() {});
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final sync = context.read<DriveSyncManager>();
      _passphraseCtrl.text = await sync.authService.getSyncPassphrase();
      _usingCustomPassphrase = await sync.authService.isUsingCustomPassphrase();
      _autoBackup12h = await sync.authService.getAutoBackupEnabled();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _passphraseCtrl.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final total = d.inSeconds;
    if (total <= 0) return 'now';
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final auth = context.watch<AuthProvider>();
    final sync = context.watch<DriveSyncManager>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);

    return DefaultTabController(
      length: 3,
      initialIndex: widget.initialTab.clamp(0, 2),
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              AppLogoBadge(size: 26, borderRadius: 7, fallbackColor: accent, showBorder: true),
              const SizedBox(width: 10),
              const Text('Backup, Restore, Users & Audit Logs'),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Local .json / .db Backup, Restore & Trash')),
                      body: const BackupRestoreScreen(),
                    ),
                  ),
                ),
                icon: const Icon(Icons.folder_zip_rounded, size: 16),
                label: const Text('Local Backup & Trash'),
              ),
            ),
          ],
          bottom: TabBar(
            indicatorColor: accent,
            tabs: const [
              Tab(icon: Icon(Icons.cloud_sync_rounded, size: 18), text: 'Google Drive Sync'),
              Tab(icon: Icon(Icons.manage_accounts_rounded, size: 18), text: 'Users & Roles'),
              Tab(icon: Icon(Icons.history_rounded, size: 18), text: 'Mobile Audit Logs'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildSyncTab(context, state, auth, sync, border, accent),
            _buildUsersTab(context, state, auth, border, accent),
            _buildAuditTab(context, auth, sync, border, accent),
          ],
        ),
      ),
    );
  }

  Widget _buildSyncTab(
    BuildContext context,
    ProductionState state,
    AuthProvider auth,
    DriveSyncManager sync,
    Color border,
    Color accent,
  ) {
    final prefs = state.prefs;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _card(
          context,
          border,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    sync.isConnected ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                    color: sync.isConnected ? AppTheme.successGreen : AppTheme.warningAmber,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      sync.isConnected
                          ? 'Connected: ${sync.connectedEmail ?? 'Dedicated Google Drive'}'
                          : 'Google Drive Not Connected',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                  if (!sync.isConnected)
                    ElevatedButton.icon(
                      onPressed: _busy ? null : () => _run(() async {
                        await sync.connectGoogleDrive();
                        if (context.mounted) AppSnackBar.showSuccess(context, message: 'Google Drive connected.');
                      }),
                      icon: const Icon(Icons.login_rounded, size: 16),
                      label: const Text('Connect Google Drive'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _run(() async {
                        await sync.disconnectGoogleDrive();
                        if (context.mounted) AppSnackBar.showInfo(context, message: 'Google Drive disconnected.');
                      }),
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: const Text('Disconnect'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Root folder: ${GoogleDriveConfig.rootFolderName}/  •  Scope: drive.file (non-destructive, zero deletes)',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context, prefs)),
              ),
              if (!GoogleDriveConfig.hasDesktopCredentials) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.warningAmber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Note: Desktop OAuth credentials not embedded in this build. Pass --dart-define=GOOGLE_DESKTOP_CLIENT_ID=... and GOOGLE_DESKTOP_CLIENT_SECRET=... when building.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
              if (sync.isOffline) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.warningAmber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.warningAmber),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.wifi_off_rounded, size: 15, color: AppTheme.warningAmber),
                      SizedBox(width: 6),
                      Text(
                        'Offline — No internet connection. Sync will resume when online.',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ],
              if (sync.lastError != null) ...[
                const SizedBox(height: 8),
                Text('Last error: ${sync.lastError}', style: const TextStyle(color: AppTheme.dangerRed, fontSize: 12)),
              ],
              if (sync.lastSyncAt != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Last Backup: ${_dtFmt.format(sync.lastSyncAt!)}'
                  '${sync.lastBackupBy != null && sync.lastBackupBy!.isNotEmpty ? '  •  By: ${sync.lastBackupBy}' : ''}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.successGreen),
                ),
              ],
              if (_autoBackup12h && sync.isConnected && !sync.skipAutoRestore) ...[
                const SizedBox(height: 4),
                Text(
                  'Next Auto Backup in: ${_formatDuration(sync.nextAutoBackupIn ?? Duration.zero)}',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, prefs)),
                ),
              ],
              if (sync.isInCooldown) ...[
                const SizedBox(height: 4),
                Text(
                  'Backup cooldown: ${_formatDuration(sync.cooldownRemaining)}',
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.warningAmber, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          context,
          border,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Backup Encryption Key', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _passphraseCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Sync Encryption Passphrase',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () async {
                      final key = _passphraseCtrl.text.trim();
                      if (key.length < 6) {
                        AppSnackBar.showWarning(context, message: 'Use at least 6 characters.');
                        return;
                      }
                      await sync.authService.setSyncPassphrase(key);
                      _usingCustomPassphrase = await sync.authService.isUsingCustomPassphrase();
                      if (mounted) setState(() {});
                      if (context.mounted) AppSnackBar.showSuccess(context, message: 'Encryption passphrase saved securely.');
                    },
                    child: const Text('Save Key'),
                  ),
                ],
              ),
              if (!_usingCustomPassphrase) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.warningAmber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Security tip: Currently using the default sync passphrase. Set a custom key (min 6 chars) for stronger backup protection.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _autoBackup12h,
                onChanged: (v) async {
                  setState(() => _autoBackup12h = v);
                  await sync.authService.setAutoBackupEnabled(v);
                  if (v) await sync.setSkipAutoRestore(false);
                  if (context.mounted) {
                    AppSnackBar.showInfo(
                      context,
                      message: v
                          ? 'Auto Backup & Sync enabled (every 12 hours).'
                          : 'Auto Backup & Sync paused.',
                    );
                  }
                },
                title: const Text('Auto Backup & Sync (Every 12 Hours)'),
                subtitle: const Text(
                  'Automatically merges remote updates and uploads encrypted backup every 12 hours.',
                  style: TextStyle(fontSize: 11),
                ),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _mergeBeforeUpload,
                onChanged: (v) => setState(() => _mergeBeforeUpload = v ?? false),
                title: const Text('Smart Merge remote LiveSync backup before uploading'),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _includeArchives,
                onChanged: (v) => setState(() => _includeArchives = v ?? true),
                title: const Text('Also upload Daily / Weekly / Monthly / Yearly archives'),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: (_busy || !sync.isConnected)
                    ? null
                    : () => _openBackupRestoreDialog(context, state, auth, sync, accent),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: AppTheme.contrastText(accent),
                ),
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: Text(_busy ? '${(sync.progress * 100).round()}% • ${sync.progressLabel ?? 'Working...'}' : 'Backup & Restore'),
              ),
              if (_busy || sync.isSyncing) ...[
                const SizedBox(height: 10),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: sync.progress),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  builder: (_, val, __) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: val > 0 ? val : null,
                                minHeight: 8,
                                color: accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${(val * 100).round()}%',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: accent),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        sync.progressTotalSteps > 0
                            ? 'Step ${sync.progressStep} of ${sync.progressTotalSteps} • ${sync.progressLabel ?? 'Working...'}'
                            : (sync.progressLabel ?? 'Preparing...'),
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, prefs)),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          context,
          AppTheme.dangerRed.withValues(alpha: 0.5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.delete_sweep_rounded, color: AppTheme.dangerRed, size: 20),
                  SizedBox(width: 8),
                  Text('Clear Local App Data (Drive Safe)', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Removes only local production, machine, operator, khata, and recycle-bin data on this computer. Google Drive backups and synced users are NOT changed or deleted.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context, prefs)),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                          final ok = await showConfirmDialog(
                            context,
                            title: 'Clear Local Data?',
                            message:
                                'All local production entries, machines, operators, khatas, and recycle-bin records on this device will be removed. Google Drive data will remain untouched.',
                            confirmLabel: 'Continue',
                            confirmColor: AppTheme.dangerRed,
                          );
                          if (!ok || !context.mounted) return;
                          final activeUser = auth.currentUser?.username ?? AuthProvider.defaultUsername;
                          final authed = await showPasswordConfirmDialog(
                            context,
                            title: 'Confirm Password',
                            message:
                                'Enter login password for "$activeUser" to clear local data on this device (Google Drive is safe).',
                            confirmLabel: 'Clear Local Data',
                            confirmColor: AppTheme.dangerRed,
                          );
                          if (!authed) return;
                          await sync.setSkipAutoRestore(true);
                          await state.clearLocalData();
                          if (context.mounted) {
                            AppSnackBar.showSuccess(
                              context,
                              message: 'Local app data cleared. Auto-backup/restore paused until you restore manually.',
                            );
                          }
                        }),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.dangerRed,
                  side: const BorderSide(color: AppTheme.dangerRed),
                ),
                icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                label: const Text('Clear Local Data'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUsersTab(
    BuildContext context,
    ProductionState state,
    AuthProvider auth,
    Color border,
    Color accent,
  ) {
    final users = auth.users;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Text('Registered Users (${users.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: () => _openUserDialog(context, state, auth),
                icon: const Icon(Icons.person_add_rounded, size: 16),
                label: const Text('Add User'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: users.length,
            itemBuilder: (_, i) {
              final u = users[i];
              final isOwner = AuthProvider.isProtectedAccount(u.username);
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.cardBg(context, state.prefs),
                  border: Border.all(color: border),
                  borderRadius: BorderRadius.circular(state.prefs.borderRadius),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(u.isActive ? Icons.verified_user_rounded : Icons.block_rounded,
                        color: u.isActive ? AppTheme.successGreen : AppTheme.dangerRed, size: 20),
                    CloudSyncBadge(synced: isSyncedWithDrive(context, u.updatedAt ?? u.createdAt), showLabel: true),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${u.username} (${u.displayName})', style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text(
                          '${UserRoles.label(u.role)}'
                          '${u.isMobileKhataScoped ? ' • Khatas: ${u.allowedKhatas.join(", ")}' : ''}'
                          '${u.canViewUsers ? ' • Can View Users' : ''}'
                          '${u.boundDeviceId != null ? ' • Locked: ${u.deviceName ?? u.boundDeviceId}' : ''}'
                          '${u.lastUpdateSummary != null ? ' • Last Update: ${u.lastUpdateSummary}' : ''}',
                          style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, state.prefs)),
                        ),
                      ],
                    ),
                    if (!isOwner) ...[
                      TextButton(
                        onPressed: () async {
                          await auth.toggleUserActive(u.id);
                          if (context.mounted) {
                            AppSnackBar.showInfo(context, message: '${u.username} ${u.isActive ? 'disabled' : 'enabled'}. Upload backup to sync Mobile.');
                          }
                        },
                        child: Text(u.isActive ? 'Disable' : 'Enable'),
                      ),
                      if (u.boundDeviceId != null)
                        TextButton(
                          onPressed: () async {
                            await auth.resetUserDeviceLock(u.id);
                            if (context.mounted) AppSnackBar.showInfo(context, message: 'Device lock reset for ${u.username}.');
                          },
                          child: const Text('Reset Device'),
                        ),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _openUserDialog(context, state, auth, existing: u),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18, color: AppTheme.dangerRed),
                        onPressed: () async {
                          final ok = await showConfirmDialog(
                            context,
                            title: 'Delete User?',
                            message: 'Remove user "${u.username}"?',
                            confirmLabel: 'Delete',
                            confirmColor: AppTheme.dangerRed,
                          );
                          if (ok) await auth.deleteUser(u.id);
                        },
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAuditTab(
    BuildContext context,
    AuthProvider auth,
    DriveSyncManager sync,
    Color border,
    Color accent,
  ) {
    final logs = sync.activityLogs;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Text('Mobile Login & Active Audit (${logs.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: (_busy || !sync.isConnected)
                    ? null
                    : () => _run(() async {
                          final fetched = await sync.refreshActivityLogs(bindDevicesTo: auth);
                          if (context.mounted) AppSnackBar.showInfo(context, message: 'Loaded ${fetched.length} activity logs.');
                        }),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Refresh Logs'),
              ),
            ],
          ),
        ),
        Expanded(
          child: logs.isEmpty
              ? const Center(child: Text('No Mobile activity logs synced yet.'))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: logs.length,
                  itemBuilder: (_, i) {
                    final l = logs[i];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        border: Border.all(color: border),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.phone_android_rounded, size: 18, color: accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${l.username} • ${l.eventType}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                Text('${l.platform} • ${l.deviceName} (${l.deviceId})', style: const TextStyle(fontSize: 11.5)),
                                Text('Login: ${_dtFmt.format(l.loginAt)}  •  Active: ${_dtFmt.format(l.lastActiveAt)}', style: const TextStyle(fontSize: 11)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _openUserDialog(
    BuildContext context,
    ProductionState state,
    AuthProvider auth, {
    AuthUser? existing,
  }) async {
    final userCtrl = TextEditingController(text: existing?.username ?? '');
    final nameCtrl = TextEditingController(text: existing?.displayName ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final passCtrl = TextEditingController();
    var role = existing?.normalizedRole ?? UserRoles.mobileViewer;
    var canViewUsers = existing?.canViewUsers ?? false;
    final selectedKhatas = <String>{...(existing?.allowedKhatas ?? const [])};
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Add User' : 'Edit User'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: userCtrl, decoration: const InputDecoration(labelText: 'Username', isDense: true)),
                  const SizedBox(height: 8),
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Display Name', isDense: true)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email ID *', isDense: true),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone Number (optional)', isDense: true),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: existing == null ? 'Password (min 4 chars)' : 'New Password (optional)',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: role,
                    decoration: const InputDecoration(labelText: 'Role', isDense: true),
                    items: UserRoles.all
                        .map((r) => DropdownMenuItem(value: r, child: Text(UserRoles.label(r))))
                        .toList(),
                    onChanged: (v) => setDlg(() => role = v ?? UserRoles.mobileViewer),
                  ),
                  if (role == UserRoles.mobileKhataViewer) ...[
                    const SizedBox(height: 10),
                    const Text('Allowed Khatas:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: state.khatas.map((k) {
                        final on = selectedKhatas.contains(k.name);
                        return FilterChip(
                          label: Text(k.name),
                          selected: on,
                          onSelected: (v) => setDlg(() {
                            if (v) {
                              selectedKhatas.add(k.name);
                            } else {
                              selectedKhatas.remove(k.name);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 8),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: canViewUsers,
                    onChanged: (v) => setDlg(() => canViewUsers = v),
                    title: const Text(
                      'Allow viewing Users list on Mobile',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Owner Admin and Desktop Operator always have access.',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!, style: const TextStyle(color: AppTheme.dangerRed, fontSize: 12)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                try {
                  final cleanEmail = emailCtrl.text.trim();
                  final cleanPhone = phoneCtrl.text.trim();
                  final digits = cleanPhone.replaceAll(RegExp(r'\D'), '');
                  if (cleanEmail.isEmpty || !cleanEmail.contains('@') || !cleanEmail.contains('.')) {
                    setDlg(() => err = 'Please enter a valid Email ID.');
                    return;
                  }
                  if (cleanPhone.isNotEmpty && digits.length < 10) {
                    setDlg(() => err = 'Phone Number must have at least 10 digits (or leave blank).');
                    return;
                  }
                  final newPass = passCtrl.text.trim();
                  if (existing != null && newPass.isNotEmpty && newPass.length < 4) {
                    setDlg(() => err = 'New password must be at least 4 characters (or leave blank to keep current).');
                    return;
                  }
                  if (existing == null) {
                    await auth.addUser(
                      username: userCtrl.text,
                      password: passCtrl.text,
                      displayName: nameCtrl.text,
                      email: cleanEmail,
                      phone: cleanPhone,
                      role: role,
                      allowedKhatas: selectedKhatas.toList(),
                      canViewUsers: canViewUsers,
                    );
                  } else {
                    await auth.updateUser(
                      existing.copyWith(
                        username: userCtrl.text,
                        displayName: nameCtrl.text,
                        email: cleanEmail,
                        phone: cleanPhone,
                        role: role,
                        allowedKhatas: selectedKhatas.toList(),
                        canViewUsers: canViewUsers,
                      ),
                      newPlainPassword: newPass.isEmpty ? null : newPass,
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                } catch (e) {
                  setDlg(() => err = e.toString().replaceFirst('Bad state: ', ''));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    userCtrl.dispose();
    nameCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();
    passCtrl.dispose();
  }

  Widget _card(BuildContext context, Color border, {required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: child,
      );

  Future<void> _openBackupRestoreDialog(
    BuildContext context,
    ProductionState state,
    AuthProvider auth,
    DriveSyncManager sync,
    Color accent,
  ) async {
    final hasLocalData = state.entries.isNotEmpty || state.machines.isNotEmpty || state.khatas.isNotEmpty;
    final hasRemoteBackup = sync.remoteMeta != null;
    final inCooldown = sync.isInCooldown;
    final canBackup = hasLocalData && !inCooldown;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.cloud_sync_rounded, size: 22),
            SizedBox(width: 8),
            Text('Backup & Restore'),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _autoBackup12h && !sync.skipAutoRestore
                    ? 'Auto Backup & Sync is ON (next in ${_formatDuration(sync.nextAutoBackupIn ?? Duration.zero)}).'
                    : 'Auto Backup & Sync is paused.',
                style: const TextStyle(fontSize: 12),
              ),
              if (inCooldown) ...[
                const SizedBox(height: 4),
                Text(
                  'Please wait ${_formatDuration(sync.cooldownRemaining)} before next backup.',
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.warningAmber, fontWeight: FontWeight.w600),
                ),
              ],
              if (!hasLocalData) ...[
                const SizedBox(height: 4),
                const Text(
                  'No local data to back up yet.',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.warningAmber),
                ),
              ],
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: canBackup ? () => Navigator.pop(ctx, 'backup') : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: AppTheme.contrastText(accent),
                ),
                icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                label: Text(inCooldown ? 'Backup Cooldown (${_formatDuration(sync.cooldownRemaining)})' : 'Backup Now (Upload to Drive)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: canBackup ? () => Navigator.pop(ctx, 'smart') : null,
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: const Text('Smart Auto-Merge & Backup'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: (hasRemoteBackup || sync.isConnected) ? () => Navigator.pop(ctx, 'restore') : null,
                icon: const Icon(Icons.cloud_download_rounded, size: 18),
                label: Text(hasRemoteBackup ? 'Restore Latest from Drive' : 'Restore Latest (Check Drive)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (action == null || !context.mounted) return;
    if (action == 'backup') {
      await _run(() async {
        await sync.setSkipAutoRestore(false);
        await sync.uploadDesktopBackup(
          state: state,
          auth: auth,
          mergeRemoteFirst: _mergeBeforeUpload,
          includeArchives: _includeArchives,
        );
        if (context.mounted) {
          AppSnackBar.showSuccess(context, message: 'Encrypted backup & users uploaded to Google Drive.');
        }
      });
    } else if (action == 'smart') {
      await _run(() async {
        await sync.setSkipAutoRestore(false);
        await sync.uploadDesktopBackup(
          state: state,
          auth: auth,
          mergeRemoteFirst: true,
          includeArchives: _includeArchives,
        );
        if (context.mounted) {
          AppSnackBar.showSuccess(context, message: 'Remote merged & latest backup uploaded to Google Drive.');
        }
      });
    } else if (action == 'restore') {
      await _run(() async {
        final ok = await sync.pullLatestFromDrive(state: state, auth: auth);
        if (context.mounted) {
          AppSnackBar.showInfo(
            context,
            message: ok ? 'Latest Drive backup restored.' : 'No backup found on Drive.',
          );
        }
      });
    }
  }

  Future<void> _run(Future<void> Function() task) async {
    setState(() => _busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, message: e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
