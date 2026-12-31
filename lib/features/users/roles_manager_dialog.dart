import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../models/custom_role.dart';
import '../../providers/auth_provider.dart';
import '../../providers/production_state.dart';

/// Opens the Roles & Default Permissions manager dialog where Admin/Developer
/// can create custom roles or rename/update permissions of existing roles.
Future<void> showRolesManagerDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _RolesManagerDialog(),
  );
}

class _RolesManagerDialog extends StatefulWidget {
  const _RolesManagerDialog();

  @override
  State<_RolesManagerDialog> createState() => _RolesManagerDialogState();
}

class _RolesManagerDialogState extends State<_RolesManagerDialog> {
  Future<void> _openRoleEditor(BuildContext context, {CustomRole? existing}) async {
    final auth = context.read<AuthProvider>();
    final state = context.read<ProductionState>();
    final accent = AppTheme.parseColor(state.prefs.accentColorHex);
    final border = AppTheme.border(context, state.prefs);
    final cardBg = AppTheme.cardBg(context, state.prefs);

    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    var isMobileOnly = existing?.isMobileOnly ?? true;
    var canProd = existing?.canViewProduction ?? true;
    var canMach = existing?.canViewMachines ?? true;
    var canOp = existing?.canViewOperators ?? true;
    var canAmt = existing?.canViewAmounts ?? true;
    var canRep = existing?.canViewReports ?? true;
    var canUsers = existing?.canViewUsers ?? false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Dialog(
          backgroundColor: cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.admin_panel_settings_rounded, color: accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            existing == null ? 'Create New Role' : 'Edit Role',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    TextField(
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Role Name *',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: accent,
                      value: isMobileOnly,
                      onChanged: existing?.id == 'OWNER_ADMIN'
                          ? null
                          : (v) => setDlg(() => isMobileOnly = v),
                      title: const Text('Mobile View Only', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      subtitle: const Text('Owner & viewer roles default to read-only Mobile view.', style: TextStyle(fontSize: 11)),
                    ),
                    const SizedBox(height: 6),
                    const Text('Default View Permissions:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                    SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, activeThumbColor: accent, value: canProd, onChanged: (v) => setDlg(() => canProd = v), title: const Text('Production Overview', style: TextStyle(fontSize: 12.5))),
                    SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, activeThumbColor: accent, value: canMach, onChanged: (v) => setDlg(() => canMach = v), title: const Text('Machines Section', style: TextStyle(fontSize: 12.5))),
                    SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, activeThumbColor: accent, value: canOp, onChanged: (v) => setDlg(() => canOp = v), title: const Text('Operators Section', style: TextStyle(fontSize: 12.5))),
                    SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, activeThumbColor: accent, value: canAmt, onChanged: (v) => setDlg(() => canAmt = v), title: const Text('Amount & Rate Values (₹)', style: TextStyle(fontSize: 12.5))),
                    SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, activeThumbColor: accent, value: canRep, onChanged: (v) => setDlg(() => canRep = v), title: const Text('Reports & Export', style: TextStyle(fontSize: 12.5))),
                    SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, activeThumbColor: accent, value: canUsers, onChanged: (v) => setDlg(() => canUsers = v), title: const Text('Users List on Mobile', style: TextStyle(fontSize: 12.5))),
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(err!, style: const TextStyle(color: AppTheme.dangerRed, fontSize: 12)),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: AppTheme.contrastText(accent),
                          ),
                          onPressed: () async {
                            try {
                              if (existing == null) {
                                await auth.addRole(CustomRole(
                                  id: '',
                                  name: nameCtrl.text,
                                  isMobileOnly: isMobileOnly,
                                  canViewProduction: canProd,
                                  canViewMachines: canMach,
                                  canViewOperators: canOp,
                                  canViewAmounts: canAmt,
                                  canViewReports: canRep,
                                  canViewUsers: canUsers,
                                ));
                              } else {
                                await auth.updateRole(existing.copyWith(
                                  name: nameCtrl.text,
                                  isMobileOnly: isMobileOnly,
                                  canViewProduction: canProd,
                                  canViewMachines: canMach,
                                  canViewOperators: canOp,
                                  canViewAmounts: canAmt,
                                  canViewReports: canRep,
                                  canViewUsers: canUsers,
                                ));
                              }
                              if (ctx.mounted) Navigator.pop(ctx);
                            } catch (e) {
                              setDlg(() => err = e.toString().replaceFirst('Bad state: ', ''));
                            }
                          },
                          child: Text(existing == null ? 'Create Role' : 'Save Role'),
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
    nameCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final state = context.watch<ProductionState>();
    final accent = AppTheme.parseColor(state.prefs.accentColorHex);
    final border = AppTheme.border(context, state.prefs);
    final cardBg = AppTheme.cardBg(context, state.prefs);
    final textSec = AppTheme.textSecondary(context, state.prefs);
    final roles = auth.roles;

    return Dialog(
      backgroundColor: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.shield_outlined, color: accent, size: 22),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Manage Roles & Permissions', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openRoleEditor(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: AppTheme.contrastText(accent),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('New Role'),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Create custom roles or rename & adjust permissions of existing roles.',
                style: TextStyle(fontSize: 12, color: textSec),
              ),
              const Divider(height: 20),
              Expanded(
                child: ListView.builder(
                  itemCount: roles.length,
                  itemBuilder: (_, i) {
                    final r = roles[i];
                    final perms = <String>[
                      if (r.canViewProduction) 'Production',
                      if (r.canViewMachines) 'Machines',
                      if (r.canViewOperators) 'Operators',
                      if (r.canViewAmounts) 'Amounts',
                      if (r.canViewReports) 'Reports',
                      if (r.canViewUsers) 'Users',
                    ];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        border: Border.all(color: border),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(r.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                                    if (r.isMobileOnly)
                                      _tag('Mobile View Only', AppTheme.infoBlue),
                                    if (AuthProvider.isLockedRoleId(r.id))
                                      _tag('Locked Default', AppTheme.warningAmber)
                                    else if (r.isSystem)
                                      _tag('Built-in', accent),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  perms.isEmpty ? 'No view permissions' : perms.join(' • '),
                                  style: TextStyle(fontSize: 11.5, color: textSec),
                                ),
                              ],
                            ),
                          ),
                          if (AuthProvider.isLockedRoleId(r.id))
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Icon(Icons.lock_rounded, size: 17, color: textSec),
                            )
                          else
                            IconButton(
                              tooltip: 'Edit Role',
                              icon: Icon(Icons.edit_outlined, size: 18, color: accent),
                              onPressed: () => _openRoleEditor(context, existing: r),
                            ),
                          if (!r.isSystem && !AuthProvider.isLockedRoleId(r.id))
                            IconButton(
                              tooltip: 'Delete Role',
                              icon: const Icon(Icons.delete_outline, size: 18, color: AppTheme.dangerRed),
                              onPressed: () async {
                                final ok = await showConfirmDialog(
                                  context,
                                  title: 'Delete Role?',
                                  message: 'Remove custom role "${r.name}"?',
                                  confirmLabel: 'Delete',
                                  confirmColor: AppTheme.dangerRed,
                                );
                                if (!ok) return;
                                await auth.deleteRole(r.id);
                                if (context.mounted) {
                                  AppSnackBar.showInfo(context, message: 'Role "${r.name}" deleted.');
                                }
                              },
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tag(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
      );
}

