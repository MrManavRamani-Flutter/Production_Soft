import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/cloud/drive_sync_manager.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../models/auth_user.dart';
import '../../models/user_activity_log.dart';
import '../../providers/auth_provider.dart';
import '../../providers/production_state.dart';

/// Dedicated Desktop Users Tab Screen with separate role-wise tabs:
/// - Owner Admin
/// - Desktop Operator
/// - Mobile Viewer (All Khatas)
/// - Mobile Khata Viewer
/// - Disabled
/// - Activity Logs
class UsersManagementScreen extends StatefulWidget {
  const UsersManagementScreen({super.key});

  @override
  State<UsersManagementScreen> createState() => _UsersManagementScreenState();
}

class _UsersManagementScreenState extends State<UsersManagementScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final DateFormat _dtFmt = DateFormat('dd-MM-yyyy hh:mm a');
  bool _busy = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<AuthUser> _filterUsers(List<AuthUser> users, String tabKey) {
    final query = _searchCtrl.text.trim().toLowerCase();
    return users.where((u) {
      if (tabKey == 'DISABLED') {
        if (u.isActive) return false;
      } else if (tabKey != 'ALL') {
        if (u.normalizedRole != tabKey) return false;
      }
      if (query.isEmpty) return true;
      return u.username.toLowerCase().contains(query) ||
          u.displayName.toLowerCase().contains(query) ||
          (u.lastUpdateSummary ?? '').toLowerCase().contains(query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final auth = context.watch<AuthProvider>();
    final sync = context.watch<DriveSyncManager>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final users = auth.users;
    final logs = sync.activityLogs;

    final admins = users.where((u) => u.normalizedRole == UserRoles.ownerAdmin).length;
    final desktops = users.where((u) => u.normalizedRole == UserRoles.desktopOperator).length;
    final mobileAll = users.where((u) => u.normalizedRole == UserRoles.mobileViewer).length;
    final mobileKhata = users.where((u) => u.normalizedRole == UserRoles.mobileKhataViewer).length;
    final disabled = users.where((u) => !u.isActive).length;

    return DefaultTabController(
      length: 7,
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(Icons.manage_accounts_rounded, color: accent, size: 24),
                  const Text('Users', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'Filter name, username, update...',
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: (_busy || !sync.isConnected) ? null : () => _syncChanges(auth, sync),
                    icon: _busy
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.sync_rounded, size: 16),
                    label: Text(sync.isConnected ? 'Sync Updates' : 'Drive Offline'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openUserDialog(context, state, auth),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: AppTheme.contrastText(accent),
                    ),
                    icon: const Icon(Icons.person_add_rounded, size: 16),
                    label: const Text('Add User'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TabBar(
                isScrollable: true,
                indicatorColor: accent,
                tabs: [
                  Tab(text: 'All (${users.length})'),
                  Tab(text: 'Owner Admin ($admins)'),
                  Tab(text: 'Desktop Operator ($desktops)'),
                  Tab(text: 'Mobile All ($mobileAll)'),
                  Tab(text: 'Khata Viewer ($mobileKhata)'),
                  Tab(text: 'Disabled ($disabled)'),
                  Tab(text: 'Activity Logs (${logs.length})'),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildUserList(context, state, auth, _filterUsers(users, 'ALL'), border, accent, groupByRole: true),
                    _buildUserList(context, state, auth, _filterUsers(users, UserRoles.ownerAdmin), border, accent),
                    _buildUserList(context, state, auth, _filterUsers(users, UserRoles.desktopOperator), border, accent),
                    _buildUserList(context, state, auth, _filterUsers(users, UserRoles.mobileViewer), border, accent),
                    _buildUserList(context, state, auth, _filterUsers(users, UserRoles.mobileKhataViewer), border, accent),
                    _buildUserList(context, state, auth, _filterUsers(users, 'DISABLED'), border, accent),
                    _buildLogsTab(context, sync, logs, border, accent),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUserList(
    BuildContext context,
    ProductionState state,
    AuthProvider auth,
    List<AuthUser> list,
    Color border,
    Color accent, {
    bool groupByRole = false,
  }) {
    if (list.isEmpty) {
      return const Center(child: Text('No users found in this tab.'));
    }
    if (!groupByRole) {
      return ListView.builder(
        itemCount: list.length,
        itemBuilder: (_, i) => _buildUserCard(context, state, auth, list[i], border, accent),
      );
    }

    final children = <Widget>[];
    for (final role in UserRoles.all) {
      final group = list.where((u) => u.normalizedRole == role).toList();
      if (group.isEmpty) continue;
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 6),
          child: Text(
            '${UserRoles.label(role)} (${group.length})',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: accent),
          ),
        ),
      );
      for (final u in group) {
        children.add(_buildUserCard(context, state, auth, u, border, accent));
      }
    }
    return ListView(children: children);
  }

  Widget _buildLogsTab(
    BuildContext context,
    DriveSyncManager sync,
    List<UserActivityLog> logs,
    Color border,
    Color accent,
  ) {
    final prefs = context.read<ProductionState>().prefs;
    if (logs.isEmpty) {
      return Center(
        child: Text(
          sync.isConnected
              ? 'No logs yet. Click "Sync Updates" to fetch Mobile activity.'
              : 'Connect Google Drive in Settings → Drive Sync to view activity logs.',
          style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context, prefs)),
        ),
      );
    }
    return ListView.builder(
      itemCount: logs.length,
      itemBuilder: (_, i) {
        final l = logs[i];
        final isProfileChange = l.eventType == ActivityEventTypes.profileUpdated ||
            l.eventType == ActivityEventTypes.passwordChanged;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: isProfileChange ? AppTheme.warningAmber.withValues(alpha: 0.12) : null,
            border: Border.all(color: isProfileChange ? AppTheme.warningAmber : border),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${l.username} • ${l.eventType}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                  color: isProfileChange ? AppTheme.warningAmber : accent,
                ),
              ),
              if (l.details.isNotEmpty)
                Text(l.details, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              Text(
                '${l.platform.toUpperCase()} • ${l.deviceName} • ${_dtFmt.format(l.lastActiveAt)}',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, prefs)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUserCard(
    BuildContext context,
    ProductionState state,
    AuthProvider auth,
    AuthUser u,
    Color border,
    Color accent,
  ) {
    final isOwner = u.username.toUpperCase() == AuthProvider.defaultUsername;
    final hasUpdate = u.lastUpdateSummary != null && u.lastUpdateSummary!.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, state.prefs),
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                u.isActive ? Icons.verified_user_rounded : Icons.block_rounded,
                color: u.isActive ? AppTheme.successGreen : AppTheme.dangerRed,
                size: 19,
              ),
              Text('${u.displayName} (@${u.username})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
              _badge(UserRoles.label(u.role), accent),
              if (u.canViewUsers) _badge('Can View Users', AppTheme.infoBlue),
              if (!u.isActive) _badge('Disabled', AppTheme.dangerRed),
              if (u.boundDeviceId != null) _badge('Device: ${u.deviceName ?? u.boundDeviceId}', AppTheme.warningAmber),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${u.isMobileKhataScoped ? 'Khatas: ${u.allowedKhatas.isEmpty ? "None" : u.allowedKhatas.join(", ")}  •  ' : ''}'
            'Last Login: ${u.lastLogin != null ? _dtFmt.format(u.lastLogin!) : "Never"}'
            '${u.lastActiveAt != null ? '  •  Active: ${_dtFmt.format(u.lastActiveAt!)}' : ''}',
            style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, state.prefs)),
          ),
          if (hasUpdate) ...[
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.warningAmber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Last Update: ${u.lastUpdateSummary!}${u.updatedAt != null ? ' (${_dtFmt.format(u.updatedAt!)})' : ''}',
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          if (!isOwner) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              children: [
                TextButton.icon(
                  onPressed: () async {
                    final wasActive = u.isActive;
                    await auth.toggleUserActive(u.id);
                    if (context.mounted) {
                      AppSnackBar.showInfo(
                        context,
                        message: '${u.username} ${wasActive ? 'disabled' : 'enabled'}. Backup to sync Mobile.',
                      );
                    }
                  },
                  icon: Icon(u.isActive ? Icons.block_rounded : Icons.check_circle_outline_rounded, size: 15),
                  label: Text(u.isActive ? 'Disable' : 'Enable'),
                ),
                if (u.boundDeviceId != null)
                  TextButton.icon(
                    onPressed: () async {
                      await auth.resetUserDeviceLock(u.id);
                      if (context.mounted) {
                        AppSnackBar.showInfo(context, message: 'Device lock reset for ${u.username}.');
                      }
                    },
                    icon: const Icon(Icons.phonelink_erase_rounded, size: 15),
                    label: const Text('Reset Device'),
                  ),
                TextButton.icon(
                  onPressed: () => _openUserDialog(context, state, auth, existing: u),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Edit'),
                ),
                TextButton.icon(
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
                  icon: const Icon(Icons.delete_outline, size: 15, color: AppTheme.dangerRed),
                  label: const Text('Delete', style: TextStyle(color: AppTheme.dangerRed)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
      );

  Future<void> _syncChanges(AuthProvider auth, DriveSyncManager sync) async {
    setState(() => _busy = true);
    try {
      final ok = await sync.syncUsersAndChangesFromDrive(auth);
      if (mounted) {
        AppSnackBar.showInfo(
          context,
          message: ok
              ? 'Synced users, profile updates & ${sync.activityLogs.length} logs from Drive.'
              : 'Could not sync users from Drive.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openUserDialog(
    BuildContext context,
    ProductionState state,
    AuthProvider auth, {
    AuthUser? existing,
  }) async {
    final userCtrl = TextEditingController(text: existing?.username ?? '');
    final nameCtrl = TextEditingController(text: existing?.displayName ?? '');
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
                    decoration: const InputDecoration(labelText: 'Data Access Scope', isDense: true),
                    items: UserRoles.all
                        .map((r) => DropdownMenuItem(value: r, child: Text(UserRoles.label(r))))
                        .toList(),
                    onChanged: (v) => setDlg(() => role = v ?? UserRoles.mobileViewer),
                  ),
                  if (role == UserRoles.mobileKhataViewer) ...[
                    const SizedBox(height: 10),
                    const Text('Allowed Khatas (DB fetches only these):', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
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
                    title: const Text('Allow viewing Users list on Mobile', style: TextStyle(fontSize: 13)),
                    subtitle: const Text('Role labels stay hidden from Mobile users.', style: TextStyle(fontSize: 11)),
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
                      role: role,
                      allowedKhatas: selectedKhatas.toList(),
                      canViewUsers: canViewUsers,
                    );
                  } else {
                    final changes = <String>[];
                    if (existing.displayName != nameCtrl.text.trim()) {
                      changes.add('Name: "${existing.displayName}" → "${nameCtrl.text.trim()}"');
                    }
                    if (existing.normalizedRole != role) {
                      changes.add('Access updated');
                    }
                    if (newPass.isNotEmpty) {
                      changes.add('Password reset by Admin');
                    }
                    await auth.updateUser(
                      existing.copyWith(
                        username: userCtrl.text,
                        displayName: nameCtrl.text,
                        role: role,
                        allowedKhatas: selectedKhatas.toList(),
                        canViewUsers: canViewUsers,
                        lastUpdateSummary: changes.isEmpty ? existing.lastUpdateSummary : changes.join(' • '),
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
    passCtrl.dispose();
  }
}
