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

/// Dedicated Desktop Users Tab Screen with clean modern cards, responsive grid,
/// role-wise tabs, summary KPIs, search, and synced profile/password activity logs.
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

  String _initials(AuthUser u) {
    final parts = u.displayName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    if (parts.isNotEmpty && parts[0].length >= 2) return parts[0].substring(0, 2).toUpperCase();
    final un = u.username.trim();
    return un.isEmpty ? 'U' : un.substring(0, un.length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final auth = context.watch<AuthProvider>();
    final sync = context.watch<DriveSyncManager>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final cardBg = AppTheme.cardBg(context, prefs);
    final textSec = AppTheme.textSecondary(context, prefs);
    final users = auth.users;
    final logs = sync.activityLogs;

    final activeCount = users.where((u) => u.isActive).length;
    final disabled = users.length - activeCount;
    final admins = users.where((u) => u.normalizedRole == UserRoles.ownerAdmin).length;
    final desktops = users.where((u) => u.normalizedRole == UserRoles.desktopOperator).length;
    final mobileAll = users.where((u) => u.normalizedRole == UserRoles.mobileViewer).length;
    final mobileKhata = users.where((u) => u.normalizedRole == UserRoles.mobileKhataViewer).length;
    final updatedCount = users.where((u) => u.lastUpdateSummary != null && u.lastUpdateSummary!.isNotEmpty).length;

    return DefaultTabController(
      length: 7,
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // --- Header Row ---
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: accent.withValues(alpha: 0.35)),
                    ),
                    child: Icon(Icons.manage_accounts_rounded, color: accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Users', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                        Text(
                          'Manage accounts, data access scope & synced profile updates',
                          style: TextStyle(fontSize: 12, color: textSec),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 280,
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search name, username or update...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        suffixIcon: _searchCtrl.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded, size: 16),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() {});
                                },
                              ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: (_busy || !sync.isConnected) ? null : () => _syncChanges(auth, sync),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: _busy
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(sync.isConnected ? Icons.sync_rounded : Icons.cloud_off_rounded, size: 16),
                    label: Text(sync.isConnected ? 'Sync Updates' : 'Drive Offline'),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    onPressed: () => _openUserDialog(context, state, auth),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: AppTheme.contrastText(accent),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.person_add_rounded, size: 17),
                    label: const Text('Add User', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // --- KPI Summary Strip ---
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  _kpiTile('Total Users', '${users.length}', Icons.group_rounded, accent, cardBg, border, textSec),
                  _kpiTile('Active', '$activeCount', Icons.verified_user_rounded, AppTheme.successGreen, cardBg, border, textSec),
                  _kpiTile('Disabled', '$disabled', Icons.block_rounded, AppTheme.dangerRed, cardBg, border, textSec),
                  _kpiTile('Mobile Viewers', '${mobileAll + mobileKhata}', Icons.phone_android_rounded, AppTheme.infoBlue, cardBg, border, textSec),
                  _kpiTile('Profile Updates', '$updatedCount', Icons.edit_note_rounded, AppTheme.warningAmber, cardBg, border, textSec),
                ],
              ),
              const SizedBox(height: 14),

              // --- Tab Strip ---
              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  border: Border.all(color: border),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  indicatorColor: accent,
                  indicatorWeight: 2.5,
                  dividerColor: Colors.transparent,
                  labelColor: accent,
                  unselectedLabelColor: textSec,
                  labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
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
              ),
              const SizedBox(height: 14),

              // --- Tab Content ---
              Expanded(
                child: TabBarView(
                  children: [
                    _buildUserGrid(context, state, auth, _filterUsers(users, 'ALL'), border, accent, groupByRole: true),
                    _buildUserGrid(context, state, auth, _filterUsers(users, UserRoles.ownerAdmin), border, accent),
                    _buildUserGrid(context, state, auth, _filterUsers(users, UserRoles.desktopOperator), border, accent),
                    _buildUserGrid(context, state, auth, _filterUsers(users, UserRoles.mobileViewer), border, accent),
                    _buildUserGrid(context, state, auth, _filterUsers(users, UserRoles.mobileKhataViewer), border, accent),
                    _buildUserGrid(context, state, auth, _filterUsers(users, 'DISABLED'), border, accent),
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

  Widget _kpiTile(
    String label,
    String value,
    IconData icon,
    Color color,
    Color cardBg,
    Color border,
    Color textSec,
  ) {
    return Container(
      constraints: const BoxConstraints(minWidth: 148),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              Text(label, style: TextStyle(fontSize: 11, color: textSec)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUserGrid(
    BuildContext context,
    ProductionState state,
    AuthProvider auth,
    List<AuthUser> list,
    Color border,
    Color accent, {
    bool groupByRole = false,
  }) {
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_search_rounded, size: 42, color: AppTheme.textSecondary(context, state.prefs).withValues(alpha: 0.5)),
            const SizedBox(height: 8),
            Text(
              'No users found in this tab.',
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(context, state.prefs)),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cols = width >= 1220 ? 3 : (width >= 760 ? 2 : 1);
        const spacing = 14.0;
        final cardWidth = (width - spacing * (cols - 1)) / cols;

        Widget wrapCards(List<AuthUser> items) => Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: items
                  .map(
                    (u) => SizedBox(
                      width: cardWidth,
                      child: _buildUserCard(context, state, auth, u, border, accent),
                    ),
                  )
                  .toList(),
            );

        if (!groupByRole) {
          return SingleChildScrollView(child: wrapCards(list));
        }

        final sections = <Widget>[];
        for (final role in UserRoles.all) {
          final group = list.where((u) => u.normalizedRole == role).toList();
          if (group.isEmpty) continue;
          sections.add(
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 10),
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 16,
                    decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2)),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    UserRoles.label(role),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: accent),
                  ),
                  const SizedBox(width: 8),
                  _pill('${group.length}', accent),
                ],
              ),
            ),
          );
          sections.add(wrapCards(group));
          sections.add(const SizedBox(height: 18));
        }
        return SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: sections));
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
    final textSec = AppTheme.textSecondary(context, state.prefs);
    final statusColor = u.isActive ? AppTheme.successGreen : AppTheme.dangerRed;

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context, state.prefs),
        border: Border.all(color: u.isActive ? border : AppTheme.dangerRed.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Avatar + Name + Status dot
                Row(
                  children: [
                    Stack(
                      children: [
                        CircleAvatar(
                          radius: 21,
                          backgroundColor: accent.withValues(alpha: 0.16),
                          child: Text(
                            _initials(u),
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accent),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 11,
                            height: 11,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppTheme.cardBg(context, state.prefs), width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            u.displayName,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            '@${u.username}',
                            style: TextStyle(fontSize: 12, color: textSec),
                          ),
                        ],
                      ),
                    ),
                    _pill(u.isActive ? 'Active' : 'Disabled', statusColor),
                  ],
                ),
                const SizedBox(height: 10),
                // Role & Permission Badges
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _pill(UserRoles.label(u.role), accent),
                    if (isOwner) _pill('Master Account', AppTheme.infoBlue),
                    if (u.canViewUsers) _pill('Can View Users', AppTheme.infoBlue),
                    if (u.boundDeviceId != null) _pill('Locked: ${u.deviceName ?? "Device"}', AppTheme.warningAmber),
                  ],
                ),
                const SizedBox(height: 10),
                // Structured Meta Rows
                if (u.isMobileKhataScoped)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: _metaRow(
                      Icons.layers_outlined,
                      'Khatas: ${u.allowedKhatas.isEmpty ? "None" : u.allowedKhatas.join(", ")}',
                      textSec,
                    ),
                  ),
                _metaRow(
                  Icons.login_rounded,
                  'Last Login: ${u.lastLogin != null ? _dtFmt.format(u.lastLogin!) : "Never"}',
                  textSec,
                ),
                const SizedBox(height: 3),
                _metaRow(
                  Icons.schedule_rounded,
                  'Last Active: ${u.lastActiveAt != null ? _dtFmt.format(u.lastActiveAt!) : "—"}',
                  textSec,
                ),
                if (hasUpdate) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppTheme.warningAmber.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.warningAmber.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.edit_note_rounded, size: 15, color: AppTheme.warningAmber),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${u.lastUpdateSummary!}${u.updatedAt != null ? '\n${_dtFmt.format(u.updatedAt!)}' : ''}',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          // Action Footer
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: border.withValues(alpha: 0.7))),
            ),
            child: Row(
              children: [
                if (isOwner)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Text(
                      'Protected Owner Account',
                      style: TextStyle(fontSize: 11, color: textSec, fontStyle: FontStyle.italic),
                    ),
                  )
                else ...[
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
                    label: Text(u.isActive ? 'Disable' : 'Enable', style: const TextStyle(fontSize: 12)),
                  ),
                  if (u.boundDeviceId != null)
                    IconButton(
                      tooltip: 'Reset Device Lock',
                      onPressed: () async {
                        await auth.resetUserDeviceLock(u.id);
                        if (context.mounted) {
                          AppSnackBar.showInfo(context, message: 'Device lock reset for ${u.username}.');
                        }
                      },
                      icon: const Icon(Icons.phonelink_erase_rounded, size: 17, color: AppTheme.warningAmber),
                    ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Edit User',
                    onPressed: () => _openUserDialog(context, state, auth, existing: u),
                    icon: Icon(Icons.edit_outlined, size: 17, color: accent),
                  ),
                  IconButton(
                    tooltip: 'Delete User',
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
                    icon: const Icon(Icons.delete_outline, size: 17, color: AppTheme.dangerRed),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaRow(IconData icon, String text, Color color) => Row(
        children: [
          Icon(icon, size: 13.5, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 11.5, color: color)),
          ),
        ],
      );

  Widget _pill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
      );

  Widget _buildLogsTab(
    BuildContext context,
    DriveSyncManager sync,
    List<UserActivityLog> logs,
    Color border,
    Color accent,
  ) {
    final prefs = context.read<ProductionState>().prefs;
    final textSec = AppTheme.textSecondary(context, prefs);
    if (logs.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.history_rounded, size: 42, color: textSec.withValues(alpha: 0.5)),
            const SizedBox(height: 8),
            Text(
              sync.isConnected
                  ? 'No activity logs yet. Click "Sync Updates" to load Mobile activity.'
                  : 'Connect Google Drive in Settings → Google Drive Sync to view activity logs.',
              style: TextStyle(fontSize: 12.5, color: textSec),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      itemCount: logs.length,
      itemBuilder: (_, i) {
        final l = logs[i];
        final isChange = l.eventType == ActivityEventTypes.profileUpdated ||
            l.eventType == ActivityEventTypes.passwordChanged;
        final color = isChange ? AppTheme.warningAmber : accent;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context, prefs),
            border: Border.all(color: isChange ? AppTheme.warningAmber.withValues(alpha: 0.5) : border),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  isChange ? Icons.edit_note_rounded : Icons.phone_android_rounded,
                  size: 18,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${l.username} • ${l.eventType}', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: color)),
                    if (l.details.isNotEmpty)
                      Text(l.details, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    Text(
                      '${l.platform.toUpperCase()} • ${l.deviceName}',
                      style: TextStyle(fontSize: 11, color: textSec),
                    ),
                  ],
                ),
              ),
              Text(_dtFmt.format(l.lastActiveAt), style: TextStyle(fontSize: 11, color: textSec)),
            ],
          ),
        );
      },
    );
  }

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
