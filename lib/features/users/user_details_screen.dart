import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/cloud/drive_sync_manager.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/cloud_sync_badge.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../models/auth_user.dart';
import '../../models/user_activity_log.dart';
import '../../providers/auth_provider.dart';
import '../../providers/production_state.dart';

/// Full Desktop User Details screen opened when clicking any user card.
class UserDetailsScreen extends StatelessWidget {
  final String userId;
  final VoidCallback? onEditRequested;

  const UserDetailsScreen({
    super.key,
    required this.userId,
    this.onEditRequested,
  });

  String _initials(AuthUser u) {
    final parts = u.displayName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    if (parts.isNotEmpty && parts[0].length >= 2) return parts[0].substring(0, 2).toUpperCase();
    final un = u.username.trim();
    return un.isEmpty ? 'U' : un.substring(0, un.length >= 2 ? 2 : 1).toUpperCase();
  }

  Color _roleColor(String role) => switch (UserRoles.normalize(role)) {
        UserRoles.ownerAdmin => AppTheme.warningAmber,
        UserRoles.desktopOperator => AppTheme.infoBlue,
        UserRoles.mobileViewer => AppTheme.successGreen,
        UserRoles.mobileKhataViewer => const Color(0xFFA855F7),
        _ => AppTheme.infoBlue,
      };

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final state = context.watch<ProductionState>();
    final sync = context.watch<DriveSyncManager>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final cardBg = AppTheme.cardBg(context, prefs);
    final textSec = AppTheme.textSecondary(context, prefs);
    final dtFmt = DateFormat('dd-MM-yyyy hh:mm a');

    final user = auth.users.where((u) => u.id == userId).firstOrNull;
    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('User Details')),
        body: const Center(child: Text('This user has been removed.')),
      );
    }

    final isOwner = AuthProvider.isProtectedAccount(user.username);
    final roleColor = _roleColor(user.role);
    final statusColor = user.isActive ? AppTheme.successGreen : AppTheme.dangerRed;
    final userLogs = sync.activityLogs
        .where((l) => l.userId == user.id || l.username.toUpperCase() == user.username.toUpperCase())
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(user.displayName),
        actions: [
          if (!isOwner && onEditRequested != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ElevatedButton.icon(
                onPressed: onEditRequested,
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: AppTheme.contrastText(accent),
                ),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit User'),
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Hero Profile Banner
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: roleColor.withValues(alpha: 0.4)),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        roleColor.withValues(alpha: 0.14),
                        cardBg,
                      ],
                    ),
                  ),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 14,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Stack(
                        children: [
                          CircleAvatar(
                            radius: 34,
                            backgroundColor: roleColor.withValues(alpha: 0.2),
                            child: Text(
                              _initials(user),
                              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: roleColor),
                            ),
                          ),
                          Positioned(
                            right: 2,
                            bottom: 2,
                            child: Container(
                              width: 15,
                              height: 15,
                              decoration: BoxDecoration(
                                color: statusColor,
                                shape: BoxShape.circle,
                                border: Border.all(color: cardBg, width: 2.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 220, maxWidth: 460),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(user.displayName, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 2),
                            Text('@${user.username}', style: TextStyle(fontSize: 13.5, color: textSec)),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                _pill(UserRoles.label(user.role), roleColor),
                                _pill(user.isActive ? 'Active' : 'Disabled', statusColor),
                                CloudSyncBadge(synced: sync.isItemSynced(user.updatedAt ?? user.createdAt), showLabel: true),
                                if (isOwner) _pill('Protected Master Account', AppTheme.infoBlue),
                                if (user.canViewUsers) _pill('Can View Users', AppTheme.infoBlue),
                                if (user.boundDeviceId != null) _pill('Device Locked', AppTheme.warningAmber),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (!isOwner)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () async {
                                final wasActive = user.isActive;
                                await auth.toggleUserActive(user.id);
                                if (context.mounted) {
                                  AppSnackBar.showInfo(
                                    context,
                                    message: '${user.username} ${wasActive ? 'disabled' : 'enabled'}. Backup to sync Mobile.',
                                  );
                                }
                              },
                              icon: Icon(user.isActive ? Icons.block_rounded : Icons.check_circle_outline_rounded, size: 16),
                              label: Text(user.isActive ? 'Disable' : 'Enable'),
                            ),
                            if (user.boundDeviceId != null)
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await auth.resetUserDeviceLock(user.id);
                                  if (context.mounted) {
                                    AppSnackBar.showInfo(context, message: 'Device lock reset for ${user.username}.');
                                  }
                                },
                                icon: const Icon(Icons.phonelink_erase_rounded, size: 16),
                                label: const Text('Reset Device'),
                              ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final ok = await showConfirmDialog(
                                  context,
                                  title: 'Delete User?',
                                  message: 'Remove user "${user.username}" permanently?',
                                  confirmLabel: 'Delete',
                                  confirmColor: AppTheme.dangerRed,
                                );
                                if (!ok) return;
                                await auth.deleteUser(user.id);
                                if (context.mounted) Navigator.of(context).pop();
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.dangerRed,
                                side: const BorderSide(color: AppTheme.dangerRed),
                              ),
                              icon: const Icon(Icons.delete_outline, size: 16),
                              label: const Text('Delete'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Two-column Details Grid
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 700;
                    final accessCard = _sectionCard(
                      cardBg,
                      border,
                      title: 'Account & Data Access',
                      icon: Icons.security_rounded,
                      color: roleColor,
                      children: [
                        _detailRow('User ID', user.id, textSec),
                        _detailRow('Username', '@${user.username}', textSec),
                        _detailRow('Display Name', user.displayName, textSec),
                        if (!isOwner) _detailRow('Email ID', user.email.isNotEmpty ? user.email : '—', textSec),
                        if (!isOwner) _detailRow('Phone Number', user.phone.isNotEmpty ? user.phone : '—', textSec),
                        _detailRow('Access Scope', UserRoles.label(user.role), textSec),
                        _detailRow(
                          'Allowed Khatas',
                          user.isMobileKhataScoped
                              ? (user.allowedKhatas.isEmpty ? 'None assigned' : user.allowedKhatas.join(', '))
                              : 'All Khatas',
                          textSec,
                        ),
                        _detailRow(
                          'Users List on Mobile',
                          user.canViewUsersList ? 'Allowed (Role labels hidden)' : 'Hidden',
                          textSec,
                        ),
                        _detailRow(
                          'Bound Device',
                          user.boundDeviceId != null
                              ? '${user.deviceName ?? "Mobile Device"} (${user.boundDeviceId})'
                              : 'Not locked to any device',
                          textSec,
                        ),
                      ],
                    );
                    final activityMetaCard = _sectionCard(
                      cardBg,
                      border,
                      title: 'Timeline & Last Update',
                      icon: Icons.schedule_rounded,
                      color: AppTheme.infoBlue,
                      children: [
                        _detailRow('Created At', dtFmt.format(user.createdAt), textSec),
                        _detailRow('Last Login', user.lastLogin != null ? dtFmt.format(user.lastLogin!) : 'Never', textSec),
                        _detailRow('Last Active', user.lastActiveAt != null ? dtFmt.format(user.lastActiveAt!) : '—', textSec),
                        _detailRow('Last Modified', user.updatedAt != null ? dtFmt.format(user.updatedAt!) : '—', textSec),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: (user.lastUpdateSummary != null ? AppTheme.warningAmber : border)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            user.lastUpdateSummary != null
                                ? 'Last Update: ${user.lastUpdateSummary}'
                                : 'No profile or password updates recorded yet.',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    );

                    if (!wide) {
                      return Column(
                        children: [
                          accessCard,
                          const SizedBox(height: 14),
                          activityMetaCard,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: accessCard),
                        const SizedBox(width: 14),
                        Expanded(child: activityMetaCard),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),

                // Granular View Access Permissions (controlled by Owner Admin)
                _sectionCard(
                  cardBg,
                  border,
                  title: 'View Access Permissions',
                  icon: Icons.visibility_outlined,
                  color: accent,
                  children: [
                    Text(
                      isOwner
                          ? 'Default Developer and Owner accounts have full view access across all data.'
                          : 'Choose exactly which sections this user can view. Operator names inside Khata-wise production remain visible for clarity.',
                      style: TextStyle(fontSize: 12, color: textSec),
                    ),
                    const SizedBox(height: 8),
                    _permSwitch(
                      context,
                      auth,
                      user,
                      label: 'Production Overview',
                      subtitle: 'Allow viewing summary & Khata-wise production data',
                      value: isOwner ? true : user.canViewProduction,
                      enabled: !isOwner,
                      accent: accent,
                      onChanged: (v) => user.copyWith(
                        canViewProduction: v,
                        lastUpdateSummary: 'Production view ${v ? "enabled" : "hidden"} by Admin',
                      ),
                    ),
                    _permSwitch(
                      context,
                      auth,
                      user,
                      label: 'Machines Section',
                      subtitle: 'Allow viewing machine-wise production cards & details',
                      value: isOwner ? true : user.canViewMachines,
                      enabled: !isOwner,
                      accent: accent,
                      onChanged: (v) => user.copyWith(
                        canViewMachines: v,
                        lastUpdateSummary: 'Machines view ${v ? "enabled" : "hidden"} by Admin',
                      ),
                    ),
                    _permSwitch(
                      context,
                      auth,
                      user,
                      label: 'Operators Section',
                      subtitle: 'Allow viewing operator details (names still show inside Khata production)',
                      value: isOwner ? true : user.canViewOperators,
                      enabled: !isOwner,
                      accent: accent,
                      onChanged: (v) => user.copyWith(
                        canViewOperators: v,
                        lastUpdateSummary: 'Operators view ${v ? "enabled" : "hidden"} by Admin',
                      ),
                    ),
                    _permSwitch(
                      context,
                      auth,
                      user,
                      label: 'Amount & Rate Values (₹)',
                      subtitle: 'Show financial amounts & rates in dashboards and exports',
                      value: isOwner ? true : user.canViewAmounts,
                      enabled: !isOwner,
                      accent: accent,
                      onChanged: (v) => user.copyWith(
                        canViewAmounts: v,
                        lastUpdateSummary: 'Amounts view ${v ? "enabled" : "hidden"} by Admin',
                      ),
                    ),
                    _permSwitch(
                      context,
                      auth,
                      user,
                      label: 'Reports & Export',
                      subtitle: 'Allow viewing Reports tab and PDF/Excel export',
                      value: isOwner ? true : user.canViewReports,
                      enabled: !isOwner,
                      accent: accent,
                      onChanged: (v) => user.copyWith(
                        canViewReports: v,
                        lastUpdateSummary: 'Reports view ${v ? "enabled" : "hidden"} by Admin',
                      ),
                    ),
                    _permSwitch(
                      context,
                      auth,
                      user,
                      label: 'Users List on Mobile',
                      subtitle: 'Allow seeing other users (role labels stay hidden)',
                      value: isOwner ? true : user.canViewUsers,
                      enabled: !isOwner,
                      accent: accent,
                      onChanged: (v) => user.copyWith(
                        canViewUsers: v,
                        lastUpdateSummary: 'Users list view ${v ? "enabled" : "hidden"} by Admin',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // User Activity History
                _sectionCard(
                  cardBg,
                  border,
                  title: 'Activity History (${userLogs.length})',
                  icon: Icons.history_rounded,
                  color: accent,
                  children: userLogs.isEmpty
                      ? [
                          Text(
                            sync.isConnected
                                ? 'No synced activity logs for this user yet.'
                                : 'Connect Google Drive in Settings → Google Drive Sync to load Mobile activity logs.',
                            style: TextStyle(fontSize: 12.5, color: textSec),
                          ),
                        ]
                      : userLogs.map((l) {
                          final isChange = l.eventType == ActivityEventTypes.profileUpdated ||
                              l.eventType == ActivityEventTypes.passwordChanged;
                          final c = isChange ? AppTheme.warningAmber : accent;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              border: Border.all(color: isChange ? AppTheme.warningAmber.withValues(alpha: 0.45) : border),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Icon(isChange ? Icons.edit_note_rounded : Icons.phone_android_rounded, size: 18, color: c),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(l.eventType, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: c)),
                                      if (l.details.isNotEmpty)
                                        Text(l.details, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                      Text('${l.platform.toUpperCase()} • ${l.deviceName}', style: TextStyle(fontSize: 11, color: textSec)),
                                    ],
                                  ),
                                ),
                                Text(dtFmt.format(l.lastActiveAt), style: TextStyle(fontSize: 11, color: textSec)),
                              ],
                            ),
                          );
                        }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionCard(
    Color cardBg,
    Color border, {
    required String title,
    required IconData icon,
    required Color color,
    required List<Widget> children,
  }) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardBg,
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
              ],
            ),
            const Divider(height: 20),
            ...children,
          ],
        ),
      );

  Widget _detailRow(String label, String value, Color labelColor) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 150,
              child: Text(label, style: TextStyle(fontSize: 12.5, color: labelColor)),
            ),
            Expanded(
              child: Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );

  Widget _permSwitch(
    BuildContext context,
    AuthProvider auth,
    AuthUser user, {
    required String label,
    required String subtitle,
    required bool value,
    required bool enabled,
    required Color accent,
    required AuthUser Function(bool next) onChanged,
  }) =>
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        activeThumbColor: accent,
        value: value,
        onChanged: enabled
            ? (v) async {
                await auth.updateUser(onChanged(v));
                if (context.mounted) {
                  AppSnackBar.showInfo(
                    context,
                    message: '$label updated for ${user.username}. Backup to sync Mobile.',
                  );
                }
              }
            : null,
        title: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
      );

  Widget _pill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
      );
}

