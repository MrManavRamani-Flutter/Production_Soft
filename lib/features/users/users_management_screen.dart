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
import 'roles_manager_dialog.dart';
import 'user_details_screen.dart';

/// Dedicated Desktop Users Tab Screen with role-colored cards, clickable User Details,
/// main owner sorted last, polished Add/Edit dialog, KPIs, role-wise tabs & activity logs.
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

  bool _isMasterOwner(AuthUser u) => AuthProvider.isProtectedAccount(u.username);

  Color _roleColor(String role) => switch (UserRoles.normalize(role)) {
        UserRoles.ownerAdmin => AppTheme.warningAmber,
        UserRoles.desktopOperator => AppTheme.infoBlue,
        UserRoles.mobileViewer => AppTheme.successGreen,
        UserRoles.mobileKhataViewer => const Color(0xFFA855F7),
        _ => AppTheme.infoBlue,
      };

  List<AuthUser> _filterUsers(List<AuthUser> users, String tabKey) {
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = users.where((u) {
      if (tabKey == 'DISABLED') {
        if (u.isActive) return false;
      } else if (tabKey != 'ALL') {
        if (u.normalizedRole != tabKey) return false;
      }
      if (query.isEmpty) return true;
      return u.username.toLowerCase().contains(query) ||
          u.displayName.toLowerCase().contains(query) ||
          u.email.toLowerCase().contains(query) ||
          u.phone.toLowerCase().contains(query) ||
          (u.lastUpdateSummary ?? '').toLowerCase().contains(query);
    }).toList();

    // Always place the main owner account (OMMAVTAR36) last
    filtered.sort((a, b) {
      final aOwner = _isMasterOwner(a) ? 1 : 0;
      final bOwner = _isMasterOwner(b) ? 1 : 0;
      if (aOwner != bOwner) return aOwner.compareTo(bOwner);
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return filtered;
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
              // Header Bar
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [accent.withValues(alpha: 0.25), accent.withValues(alpha: 0.08)],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: accent.withValues(alpha: 0.4)),
                    ),
                    child: Icon(Icons.manage_accounts_rounded, color: accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Users', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
                        Text(
                          'Click any user card to inspect full profile, access scope & activity',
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
                    onPressed: () => showRolesManagerDialog(context),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.shield_outlined, size: 16),
                    label: const Text('Manage Roles'),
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

              // KPI Strip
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

              // Tab Strip
              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  border: Border.all(color: border),
                  borderRadius: BorderRadius.circular(12),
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
                    Tab(text: 'Developer ($admins)'),
                    Tab(text: 'Desktop Operator ($desktops)'),
                    Tab(text: 'Mobile All ($mobileAll)'),
                    Tab(text: 'Khata Viewer ($mobileKhata)'),
                    Tab(text: 'Disabled ($disabled)'),
                    Tab(text: 'Activity Logs (${logs.length})'),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Tab Content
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
  ) =>
      Container(
        constraints: const BoxConstraints(minWidth: 152),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color.withValues(alpha: 0.10), cardBg],
          ),
          border: Border.all(color: color.withValues(alpha: 0.25)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(width: 11),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                Text(label, style: TextStyle(fontSize: 11, color: textSec)),
              ],
            ),
          ],
        ),
      );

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
            Icon(Icons.person_search_rounded, size: 44, color: AppTheme.textSecondary(context, state.prefs).withValues(alpha: 0.5)),
            const SizedBox(height: 8),
            Text('No users found in this tab.', style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(context, state.prefs))),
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
                  .map((u) => SizedBox(width: cardWidth, child: _buildUserCard(context, state, auth, u, border, accent)))
                  .toList(),
            );

        if (!groupByRole) {
          return SingleChildScrollView(child: wrapCards(list));
        }

        // Order role sections so Owner Admin is shown LAST
        final roleOrder = [
          UserRoles.mobileViewer,
          UserRoles.mobileKhataViewer,
          UserRoles.desktopOperator,
          UserRoles.ownerAdmin,
        ];
        final sections = <Widget>[];
        for (final role in roleOrder) {
          final group = list.where((u) => u.normalizedRole == role).toList();
          if (group.isEmpty) continue;
          final rc = _roleColor(role);
          sections.add(
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 10),
              child: Row(
                children: [
                  Container(width: 4, height: 17, decoration: BoxDecoration(color: rc, borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 8),
                  Text(UserRoles.label(role), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: rc)),
                  const SizedBox(width: 8),
                  _pill('${group.length}', rc),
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
    final isOwner = _isMasterOwner(u);
    final roleColor = _roleColor(u.role);
    final hasUpdate = u.lastUpdateSummary != null && u.lastUpdateSummary!.isNotEmpty;
    final textSec = AppTheme.textSecondary(context, state.prefs);
    final statusColor = u.isActive ? AppTheme.successGreen : AppTheme.dangerRed;
    final cardBg = AppTheme.cardBg(context, state.prefs);

    return Material(
      color: cardBg,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => UserDetailsScreen(
              userId: u.id,
              onEditRequested: isOwner ? null : () => _openUserDialog(context, state, auth, existing: u),
            ),
          ),
        ),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: u.isActive ? border : AppTheme.dangerRed.withValues(alpha: 0.45)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Subtle Role Accent Top Bar
              Container(height: 3.5, color: u.isActive ? roleColor : AppTheme.dangerRed),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Stack(
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: roleColor.withValues(alpha: 0.18),
                              child: Text(
                                _initials(u),
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: roleColor),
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
                                  border: Border.all(color: cardBg, width: 2),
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
                              Text(u.displayName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                              Text('@${u.username}', style: TextStyle(fontSize: 12, color: textSec)),
                            ],
                          ),
                        ),
                        _pill(u.isActive ? 'Active' : 'Disabled', statusColor),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _pill(UserRoles.label(u.role), roleColor),
                        if (isOwner) _pill('Master Account', AppTheme.infoBlue),
                        if (u.canViewUsers) _pill('Can View Users', AppTheme.infoBlue),
                        if (u.boundDeviceId != null) _pill('Locked: ${u.deviceName ?? "Device"}', AppTheme.warningAmber),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (u.email.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: _metaRow(Icons.email_outlined, u.email, textSec),
                      ),
                    if (u.phone.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: _metaRow(Icons.phone_outlined, u.phone, textSec),
                      ),
                    if (u.isMobileKhataScoped)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: _metaRow(
                          Icons.layers_outlined,
                          'Khatas: ${u.allowedKhatas.isEmpty ? "None" : u.allowedKhatas.join(", ")}',
                          textSec,
                        ),
                      ),
                    _metaRow(Icons.login_rounded, 'Last Login: ${u.lastLogin != null ? _dtFmt.format(u.lastLogin!) : "Never"}', textSec),
                    const SizedBox(height: 3),
                    _metaRow(Icons.schedule_rounded, 'Last Active: ${u.lastActiveAt != null ? _dtFmt.format(u.lastActiveAt!) : "—"}', textSec),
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
                        child: Text(
                          'Last Update: ${u.lastUpdateSummary!}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: border.withValues(alpha: 0.7))),
                ),
                child: Row(
                  children: [
                    if (isOwner)
                      Text('View Details →', style: TextStyle(fontSize: 11.5, color: roleColor, fontWeight: FontWeight.w600))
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
                    if (isOwner) const Spacer(),
                    if (isOwner) Icon(Icons.chevron_right_rounded, size: 18, color: textSec),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metaRow(IconData icon, String text, Color color) => Row(
        children: [
          Icon(icon, size: 13.5, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: TextStyle(fontSize: 11.5, color: color))),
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
            Icon(Icons.history_rounded, size: 44, color: textSec.withValues(alpha: 0.5)),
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
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(9)),
                child: Icon(isChange ? Icons.edit_note_rounded : Icons.phone_android_rounded, size: 18, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${l.username} • ${l.eventType}', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: color)),
                    if (l.details.isNotEmpty)
                      Text(l.details, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    Text('${l.platform.toUpperCase()} • ${l.deviceName}', style: TextStyle(fontSize: 11, color: textSec)),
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
    final accent = AppTheme.parseColor(state.prefs.accentColorHex);
    final border = AppTheme.border(context, state.prefs);
    final cardBg = AppTheme.cardBg(context, state.prefs);
    final textSec = AppTheme.textSecondary(context, state.prefs);

    final userCtrl = TextEditingController(text: existing?.username ?? '');
    final nameCtrl = TextEditingController(text: existing?.displayName ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final passCtrl = TextEditingController();
    var role = existing?.normalizedRole ?? UserRoles.mobileViewer;
    var canViewUsers = existing?.canViewUsers ?? false;
    var obscurePass = true;
    final selectedKhatas = <String>{...(existing?.allowedKhatas ?? const [])};
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Dialog(
          backgroundColor: cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Dialog Header
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            existing == null ? Icons.person_add_rounded : Icons.manage_accounts_rounded,
                            color: accent,
                            size: 21,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                existing == null ? 'Add New User' : 'Edit User',
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                existing == null
                                    ? 'Create login credentials & data access scope'
                                    : 'Update profile, access scope or reset password',
                                style: TextStyle(fontSize: 12, color: textSec),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const Divider(height: 24),

                    // 2-Column Username & Display Name
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: userCtrl,
                            decoration: InputDecoration(
                              labelText: 'Username',
                              prefixIcon: const Icon(Icons.alternate_email_rounded, size: 18),
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            decoration: InputDecoration(
                              labelText: 'Display Name',
                              prefixIcon: const Icon(Icons.badge_outlined, size: 18),
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // 2-Column Required Email & Phone
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(
                              labelText: 'Email ID *',
                              prefixIcon: const Icon(Icons.email_outlined, size: 18),
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              labelText: 'Phone Number (optional)',
                              prefixIcon: const Icon(Icons.phone_outlined, size: 18),
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Password Field
                    TextField(
                      controller: passCtrl,
                      obscureText: obscurePass,
                      decoration: InputDecoration(
                        labelText: existing == null ? 'Password (min 4 chars)' : 'New Password (optional)',
                        prefixIcon: const Icon(Icons.key_rounded, size: 18),
                        suffixIcon: IconButton(
                          icon: Icon(obscurePass ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                          onPressed: () => setDlg(() => obscurePass = !obscurePass),
                        ),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Data Access Scope Dropdown (includes built-in + custom roles)
                    DropdownButtonFormField<String>(
                      initialValue: auth.roles.any((r) => r.id == role) ? role : auth.roles.first.id,
                      decoration: InputDecoration(
                        labelText: 'Role / Access Scope',
                        prefixIcon: const Icon(Icons.shield_outlined, size: 18),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      items: auth.roles
                          .map((r) => DropdownMenuItem(value: r.id, child: Text(r.name)))
                          .toList(),
                      onChanged: (v) => setDlg(() => role = v ?? UserRoles.mobileViewer),
                    ),
                    if (role == UserRoles.mobileKhataViewer) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Allowed Khatas (DB fetches only selected Khatas):',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: textSec),
                      ),
                      const SizedBox(height: 6),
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
                    const SizedBox(height: 14),

                    // Permission Card
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        border: Border.all(color: border),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: accent,
                        value: canViewUsers,
                        onChanged: (v) => setDlg(() => canViewUsers = v),
                        title: const Text('Allow viewing Users list on Mobile', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        subtitle: Text('Role labels always remain hidden from Mobile users.', style: TextStyle(fontSize: 11, color: textSec)),
                      ),
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.dangerRed.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(err!, style: const TextStyle(color: AppTheme.dangerRed, fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                    ],
                    const SizedBox(height: 20),

                    // Footer Buttons
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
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
                                final changes = <String>[];
                                if (existing.displayName != nameCtrl.text.trim()) {
                                  changes.add('Name: "${existing.displayName}" → "${nameCtrl.text.trim()}"');
                                }
                                if (existing.email != cleanEmail) {
                                  changes.add('Email updated');
                                }
                                if (existing.phone != cleanPhone) {
                                  changes.add('Phone updated');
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
                                    email: cleanEmail,
                                    phone: cleanPhone,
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
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: AppTheme.contrastText(accent),
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 17),
                          label: Text(existing == null ? 'Save User' : 'Update User', style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    userCtrl.dispose();
    nameCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();
    passCtrl.dispose();
  }
}
