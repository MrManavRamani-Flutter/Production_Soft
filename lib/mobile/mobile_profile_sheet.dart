import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';

import '../core/cloud/drive_sync_manager.dart';
import '../core/database/app_database.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/app_snack_bar.dart';
import '../core/widgets/confirm_dialog.dart';
import '../models/auth_user.dart';
import '../models/user_activity_log.dart';
import '../providers/auth_provider.dart';
import '../providers/production_state.dart';
import 'mobile_appearance.dart';
import 'mobile_settings_screen.dart';

/// Opens the Mobile Profile, Password, Optional Users List & Clear Local Data page (full-screen).
Future<void> showMobileProfileSheet(
  BuildContext context, {
  required VoidCallback onDataCleared,
  bool promptCompleteProfile = false,
  VoidCallback? onAppearanceChanged,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Profile & Sync Settings')),
        body: SafeArea(
          child: MobileProfileSheet(
            onDataCleared: onDataCleared,
            promptCompleteProfile: promptCompleteProfile,
            onAppearanceChanged: onAppearanceChanged,
          ),
        ),
      ),
    ),
  );
}

/// Mobile self-service sheet:
/// - Update own Display Name, Email ID & Phone Number (synced to Drive `pp_users.enc` only)
/// - Change own Password (Old -> New -> Re-enter New, synced to Drive `pp_users.enc` only)
/// - Phone-local Theme & Font Size switcher
/// - Read-only Registered Users list visible ONLY when `user.canViewUsersList == true`
/// - Clear Local App Data (Drive Safe: never modifies or deletes Google Drive data)
class MobileProfileSheet extends StatefulWidget {
  final VoidCallback onDataCleared;
  final bool promptCompleteProfile;
  final VoidCallback? onAppearanceChanged;

  const MobileProfileSheet({
    super.key,
    required this.onDataCleared,
    this.promptCompleteProfile = false,
    this.onAppearanceChanged,
  });

  @override
  State<MobileProfileSheet> createState() => _MobileProfileSheetState();
}

class _MobileProfileSheetState extends State<MobileProfileSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _oldPassCtrl = TextEditingController();
  final TextEditingController _newPassCtrl = TextEditingController();
  final TextEditingController _confirmPassCtrl = TextEditingController();
  bool _busy = false;
  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _statusMsg;
  bool _statusIsError = false;
  String _mobileTheme = '';
  double _mobileFontScale = 1.0;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().currentUser;
    _nameCtrl.text = user?.displayName ?? '';
    _emailCtrl.text = user?.email ?? '';
    _phoneCtrl.text = user?.phone ?? '';
    _loadAppearance();
  }

  Future<void> _loadAppearance() async {
    try {
      final t = await AppDatabase.instance.getAuthValue('mobile_theme_override_v1');
      final f = await AppDatabase.instance.getAuthValue('mobile_font_scale_v1');
      if (!mounted) return;
      setState(() {
        _mobileTheme = (t ?? '').trim();
        _mobileFontScale = double.tryParse((f ?? '').trim()) ?? 1.0;
      });
    } catch (_) {}
  }

  Future<void> _setTheme(String mode) async {
    await MobileAppearanceController.instance.setThemeMode(mode);
    if (mounted) setState(() => _mobileTheme = mode);
    widget.onAppearanceChanged?.call();
  }

  Future<void> _setFontScale(double scale) async {
    await MobileAppearanceController.instance.setFontScale(scale);
    if (mounted) setState(() => _mobileFontScale = scale);
    widget.onAppearanceChanged?.call();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _oldPassCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  Future<UserActivityLog> _buildProfileEvent(
    AuthUser user, {
    required String eventType,
    required String details,
  }) async {
    final devId = await const FlutterSecureStorage().read(key: 'pp_mobile_device_id_v1') ?? 'mobile';
    final now = DateTime.now();
    return UserActivityLog(
      id: '${now.microsecondsSinceEpoch}',
      userId: user.id,
      username: user.username,
      role: user.normalizedRole,
      eventType: eventType,
      deviceId: devId,
      deviceName: '${Platform.operatingSystem.toUpperCase()} Phone',
      platform: Platform.operatingSystem,
      loginAt: user.lastLogin ?? now,
      lastActiveAt: now,
      details: details,
    );
  }

  Future<void> _saveName() async {
    final auth = context.read<AuthProvider>();
    final sync = context.read<DriveSyncManager>();
    final oldName = auth.currentUser?.displayName ?? '';
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      await auth.updateOwnProfile(
        displayName: _nameCtrl.text,
        email: _emailCtrl.text,
        phone: _phoneCtrl.text,
      );
      final updated = auth.currentUser;
      final log = updated == null
          ? null
          : await _buildProfileEvent(
              updated,
              eventType: ActivityEventTypes.profileUpdated,
              details: 'Display Name: "$oldName" → "${updated.displayName}"',
            );
      var synced = false;
      final online = await sync.checkOnline();
      if (online && sync.isConnected) {
        try {
          synced = await sync.uploadUsersOnly(auth);
          if (synced && log != null) {
            await sync.writeActivityLog(log);
          }
        } catch (_) {
          synced = false;
        }
      }
      if (!synced) {
        await sync.markPendingUserBackup(true);
        if (log != null) await sync.queuePendingActivityLog(log);
      }
      if (!mounted) return;
      setState(() {
        _statusIsError = !synced;
        _statusMsg = synced
            ? 'Profile name saved and auto-backed up to Google Drive.'
            : !online
                ? 'Offline — Profile saved locally. Backup pending (will auto-sync when internet returns).'
                : 'Profile saved locally. Backup pending (will auto-retry on next sync).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusIsError = true;
        _statusMsg = e.toString().replaceFirst('Bad state: ', '');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePassword() async {
    final auth = context.read<AuthProvider>();
    final sync = context.read<DriveSyncManager>();
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      await auth.changeOwnPassword(
        oldPassword: _oldPassCtrl.text,
        newPassword: _newPassCtrl.text,
        confirmPassword: _confirmPassCtrl.text,
      );
      final updated = auth.currentUser;
      final log = updated == null
          ? null
          : await _buildProfileEvent(
              updated,
              eventType: ActivityEventTypes.passwordChanged,
              details: 'Password changed on Mobile',
            );
      var synced = false;
      final online = await sync.checkOnline();
      if (online && sync.isConnected) {
        try {
          synced = await sync.uploadUsersOnly(auth);
          if (synced && log != null) {
            await sync.writeActivityLog(log);
          }
        } catch (_) {
          synced = false;
        }
      }
      if (!synced) {
        await sync.markPendingUserBackup(true);
        if (log != null) await sync.queuePendingActivityLog(log);
      }
      _oldPassCtrl.clear();
      _newPassCtrl.clear();
      _confirmPassCtrl.clear();
      if (!mounted) return;
      setState(() {
        _statusIsError = !synced;
        _statusMsg = synced
            ? 'Password updated and auto-backed up to Google Drive.'
            : !online
                ? 'Offline — Password saved locally. Backup pending (will auto-sync when internet returns).'
                : 'Password saved locally. Backup pending (will auto-retry on next sync).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusIsError = true;
        _statusMsg = e.toString().replaceFirst('Bad state: ', '');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearLocalData() async {
    final state = context.read<ProductionState>();
    final auth = context.read<AuthProvider>();
    final sync = context.read<DriveSyncManager>();
    final ok = await showConfirmDialog(
      context,
      title: 'Clear Local App Data?',
      message:
          'This removes only the local data stored on this phone. Auto-restore will stay paused until you manually restore from Google Drive. Google Drive backups are NOT changed or deleted.',
      confirmLabel: 'Clear Data',
      confirmColor: AppTheme.dangerRed,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await sync.setSkipAutoRestore(true);
      await state.clearLocalData();
      await auth.logout();
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onDataCleared();
      AppSnackBar.showSuccess(
        context,
        message: 'Local app data cleared. Auto-restore is paused until you restore manually.',
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusIsError = true;
          _statusMsg = e.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final state = context.watch<ProductionState>();
    final sync = context.watch<DriveSyncManager>();
    final user = auth.currentUser;
    if (user == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('Not signed in.'),
      );
    }
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.account_circle_rounded, color: accent, size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.displayName,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      Text(
                        '@${user.username}',
                        style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context, prefs)),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            if (user.isMobileKhataScoped) ...[
              const SizedBox(height: 6),
              Text(
                'Allowed Khatas: ${user.allowedKhatas.isEmpty ? "None" : user.allowedKhatas.join(", ")}',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(context, prefs)),
              ),
            ],
            if (sync.isOffline || sync.hasPendingUserBackup) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.warningAmber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.warningAmber),
                ),
                child: Text(
                  sync.isOffline
                      ? (sync.hasPendingUserBackup
                          ? 'Offline — Backup pending. Will auto-sync when internet returns.'
                          : 'Offline — No internet connection.')
                      : 'Backup pending — Will auto-sync when online.',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            if (widget.promptCompleteProfile) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.infoBlue.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.infoBlue),
                ),
                child: const Text(
                  'Please complete your missing Email ID and Phone Number to finish your profile.',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            if (_statusMsg != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (_statusIsError ? AppTheme.dangerRed : AppTheme.successGreen)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _statusMsg!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _statusIsError ? AppTheme.dangerRed : AppTheme.successGreen,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            _sectionCard(
              border,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Profile Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Display Name',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email ID',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone Number',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _busy ? null : _saveName,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: AppTheme.contrastText(accent),
                      ),
                      icon: const Icon(Icons.save_outlined, size: 16),
                      label: const Text('Save Profile'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const MobileSettingsScreen()),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Full Font Slider & Theme Studio'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _sectionCard(
              border,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Change Password', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _oldPassCtrl,
                    obscureText: _obscureOld,
                    decoration: InputDecoration(
                      labelText: 'Old Password',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(_obscureOld ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                        onPressed: () => setState(() => _obscureOld = !_obscureOld),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _newPassCtrl,
                    obscureText: _obscureNew,
                    decoration: InputDecoration(
                      labelText: 'New Password (min 4 chars)',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(_obscureNew ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                        onPressed: () => setState(() => _obscureNew = !_obscureNew),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _confirmPassCtrl,
                    obscureText: _obscureConfirm,
                    decoration: InputDecoration(
                      labelText: 'Re-enter New Password',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(_obscureConfirm ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                        onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _busy ? null : _changePassword,
                      icon: const Icon(Icons.lock_reset_rounded, size: 16),
                      label: const Text('Update Password'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const MobileSettingsScreen()),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Full Font Slider & Theme Studio'),
                  ),
                ],
              ),
            ),
            if (user.canViewUsersList) ...[
              const SizedBox(height: 12),
              _sectionCard(
                border,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Registered Users (${auth.users.length})',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    const SizedBox(height: 6),
                    ...auth.users.map(
                      (u) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              u.isActive ? Icons.verified_user_rounded : Icons.block_rounded,
                              size: 16,
                              color: u.isActive ? AppTheme.successGreen : AppTheme.dangerRed,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${u.displayName} (@${u.username})',
                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                                  ),
                                  Text(
                                    u.isActive ? 'Active' : 'Disabled',
                                    style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, prefs)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            _sectionCard(
              border,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Phone Appearance (This Device Only)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Default', style: TextStyle(fontSize: 11.5)),
                        selected: _mobileTheme.isEmpty,
                        onSelected: (_) => _setTheme(''),
                      ),
                      ChoiceChip(
                        label: const Text('Dark', style: TextStyle(fontSize: 11.5)),
                        selected: _mobileTheme == 'dark',
                        onSelected: (_) => _setTheme('dark'),
                      ),
                      ChoiceChip(
                        label: const Text('Light', style: TextStyle(fontSize: 11.5)),
                        selected: _mobileTheme == 'light',
                        onSelected: (_) => _setTheme('light'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('Font:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      for (final opt in const [(0.9, 'Small'), (1.0, 'Normal'), (1.1, 'Large'), (1.2, 'XL')])
                        ChoiceChip(
                          label: Text(opt.$2, style: const TextStyle(fontSize: 11.5)),
                          selected: (_mobileFontScale - opt.$1).abs() < 0.03,
                          onSelected: (_) => _setFontScale(opt.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const MobileSettingsScreen()),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Full Font Slider & Theme Studio'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _sectionCard(
              AppTheme.dangerRed.withValues(alpha: 0.5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Clear Local App Data (Drive Safe)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppTheme.dangerRed),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Clears only this phone’s local database. Google Drive backups and user accounts are never touched.',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, prefs)),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _clearLocalData,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.dangerRed,
                        side: const BorderSide(color: AppTheme.dangerRed),
                      ),
                      icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                      label: const Text('Clear Local Data'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const MobileSettingsScreen()),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Full Font Slider & Theme Studio'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionCard(Color border, {required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: child,
      );
}

