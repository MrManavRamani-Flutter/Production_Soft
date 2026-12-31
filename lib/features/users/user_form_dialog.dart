import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/auth_user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/production_state.dart';

/// Opens the Add/Edit User modal dialog with role selection, optional phone,
/// required Email ID, and Khata scoping.
Future<void> showUserFormDialog(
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
                  DropdownButtonFormField<String>(
                    initialValue: auth.roles.any((r) => r.id == role) ? role : auth.roles.first.id,
                    decoration: InputDecoration(
                      labelText: 'Role / Access Scope',
                      prefixIcon: const Icon(Icons.shield_outlined, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    items: auth.roles.map((r) => DropdownMenuItem(value: r.id, child: Text(r.name))).toList(),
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

