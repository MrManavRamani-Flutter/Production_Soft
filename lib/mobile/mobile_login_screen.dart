import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';

import '../core/cloud/drive_sync_manager.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/app_logo_badge.dart';
import '../models/user_activity_log.dart';
import '../providers/auth_provider.dart';
import '../providers/production_state.dart';

/// Mobile read-only viewer login screen enforcing role, active status,
/// optional single-device lock, and writing login metadata to `ActivityLogs/`.
class MobileLoginScreen extends StatefulWidget {
  final VoidCallback onLoggedIn;

  const MobileLoginScreen({super.key, required this.onLoggedIn});

  @override
  State<MobileLoginScreen> createState() => _MobileLoginScreenState();
}

class _MobileLoginScreenState extends State<MobileLoginScreen> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _storage = const FlutterSecureStorage();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<String> _getDeviceId() async {
    const key = 'pp_mobile_device_id_v1';
    final existing = await _storage.read(key: key);
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = 'dev_${DateTime.now().microsecondsSinceEpoch}';
    await _storage.write(key: key, value: generated);
    return generated;
  }

  Future<void> _submit() async {
    final username = _userCtrl.text.trim();
    final pass = _passCtrl.text.trim();
    if (username.isEmpty || pass.isEmpty) {
      setState(() => _error = 'Enter username and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = context.read<AuthProvider>();
    final sync = context.read<DriveSyncManager>();
    try {
      final deviceId = await _getDeviceId();
      final platform = Platform.operatingSystem;
      final deviceName = '${platform.toUpperCase()} Phone';
      final ok = await auth.login(
        username,
        pass,
        rememberMe: false,
        deviceId: deviceId,
        deviceName: deviceName,
      );
      final now = DateTime.now();
      await sync.writeActivityLog(UserActivityLog(
        id: '${now.microsecondsSinceEpoch}',
        userId: auth.currentUser?.id ?? username.toUpperCase(),
        username: username.toUpperCase(),
        role: auth.currentUser?.normalizedRole ?? '',
        eventType: ok ? ActivityEventTypes.loginSuccess : ActivityEventTypes.loginBlocked,
        deviceId: deviceId,
        deviceName: deviceName,
        platform: platform,
        loginAt: now,
        lastActiveAt: now,
        details: ok ? '' : (auth.lastLoginError ?? 'Login blocked'),
      ));
      if (!mounted) return;
      if (ok) {
        widget.onLoggedIn();
      } else {
        setState(() => _error = auth.lastLoginError ?? 'Invalid username or password.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<ProductionState>().prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: AppLogoBadge(size: 64, borderRadius: 16, fallbackColor: accent, showBorder: true)),
                  const SizedBox(height: 12),
                  const Text(
                    'Production Pulse Mobile',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sign in to view synced production data (Read-Only)',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary(context, prefs)),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _userCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passCtrl,
                    obscureText: _obscure,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.key_rounded),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(color: AppTheme.dangerRed, fontWeight: FontWeight.w600, fontSize: 12.5),
                    ),
                  ],
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: _busy ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: AppTheme.contrastText(accent),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.login_rounded),
                    label: Text(_busy ? 'Signing in...' : 'Sign In'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

