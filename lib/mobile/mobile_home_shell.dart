import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/cloud/app_update_service.dart';
import '../core/cloud/drive_sync_manager.dart';
import '../core/database/app_database.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../core/widgets/app_logo_badge.dart';
import '../core/widgets/app_snack_bar.dart';
import '../core/widgets/production_calendar_dialog.dart';
import '../models/auth_user.dart';
import '../models/user_activity_log.dart';
import '../providers/auth_provider.dart';
import '../providers/production_state.dart';
import 'mobile_analytics.dart';
import 'mobile_appearance.dart';
import 'mobile_login_screen.dart';
import 'mobile_machines_tab.dart';
import 'mobile_overview_tab.dart';
import 'mobile_profile_sheet.dart';
import 'mobile_reports_tab.dart';
import 'mobile_search_screen.dart';
import 'mobile_settings_screen.dart';

/// Root Android/iOS Read-Only Viewer Shell implementing:
/// - Always-on Read-Only DB enforcement
/// - Google Drive connect banner when disconnected -> auto-restore -> MobileLoginScreen
/// - When Drive IS connected across restarts -> auto-restore newer backup + ALWAYS require MobileLoginScreen
/// - 3-Tab high-density viewer (`Overview`, `Machines`, `Reports`)
class MobileHomeShell extends StatefulWidget {
  const MobileHomeShell({super.key});

  @override
  State<MobileHomeShell> createState() => _MobileHomeShellState();
}

class _MobileHomeShellState extends State<MobileHomeShell> with WidgetsBindingObserver {
  int _tab = 0;
  bool _booting = true;
  bool _needsLogin = false;
  bool _clearedNotice = false;
  bool _didAutoSelectDate = false;
  Timer? _retryTimer;
  MobileDatePreset _preset = MobileDatePreset.today;
  DateTime? _pickedDate;
  DateTime? _pickedMonth;
  DateTime? _rangeStart;
  DateTime? _rangeEnd;
  String _khataFilter = 'All';
  Set<String> _pinnedMachines = {};
  AppUpdateInfo? _updateInfo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      MobileAppearanceController.instance.load();
      _loadMobileAppearance();
      _startup();
      AppUpdateService.checkForUpdate().then((info) {
        if (mounted && info != null) setState(() => _updateInfo = info);
      });
    });
    _retryTimer = Timer.periodic(const Duration(seconds: 30), (_) => _retryIfPendingOrOffline());
  }

  Future<void> _loadMobileAppearance() async {
    try {
      final p = await AppDatabase.instance.getAuthValue('mobile_pinned_machines_v1');
      if (!mounted) return;
      final pins = <String>{};
      if (p != null && p.trim().isNotEmpty) {
        try {
          final dec = jsonDecode(p);
          if (dec is List) pins.addAll(dec.map((e) => e.toString()));
        } catch (_) {}
      }
      setState(() {
        _pinnedMachines = pins;
      });
    } catch (_) {}
  }

  Future<void> _togglePinMachine(String compositeKey) async {
    final next = Set<String>.from(_pinnedMachines);
    if (!next.add(compositeKey)) {
      next.remove(compositeKey);
    }
    setState(() => _pinnedMachines = next);
    await AppDatabase.instance.setAuthValue('mobile_pinned_machines_v1', jsonEncode(next.toList()));
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _autoSyncOnOpenOrResume();
    }
  }

  Future<void> _retryIfPendingOrOffline() async {
    if (!mounted) return;
    final sync = context.read<DriveSyncManager>();
    if (!sync.isOffline && !sync.hasPendingUserBackup && sync.pendingLogsCount == 0) return;
    final online = await sync.checkOnline();
    if (online && sync.isConnected && (sync.hasPendingUserBackup || sync.pendingLogsCount > 0)) {
      await _autoSyncOnOpenOrResume();
    }
  }

  Future<void> _autoSyncOnOpenOrResume() async {
    if (!mounted) return;
    final state = context.read<ProductionState>();
    final auth = context.read<AuthProvider>();
    final sync = context.read<DriveSyncManager>();
    final online = await sync.checkOnline();
    if (!online || !sync.isConnected) return;
    // Always push pending Mobile profile/password updates BEFORE pulling remote backup
    await sync.flushPendingMobileBackup(auth);
    if (sync.skipAutoRestore) return;
    final restored = await sync.pullLatestFromDrive(
      state: state,
      auth: auth,
      onlyIfNewer: state.entries.isNotEmpty,
    );
    if (restored && mounted && _clearedNotice) {
      setState(() => _clearedNotice = false);
    }
    if (!auth.isAuthenticated && mounted) {
      setState(() => _needsLogin = true);
    }
  }

  Future<void> _startup() async {
    final state = context.read<ProductionState>();
    final auth = context.read<AuthProvider>();
    final sync = context.read<DriveSyncManager>();
    state.setReadOnlyMode(true);

    final connected = await sync.init();
    if (connected) {
      final online = await sync.checkOnline();
      if (online) {
        await sync.flushPendingMobileBackup(auth);
        if (!sync.skipAutoRestore) {
          await sync.pullLatestFromDrive(
            state: state,
            auth: auth,
            onlyIfNewer: state.entries.isNotEmpty,
          );
        }
      }
      if (mounted) {
        setState(() {
          _clearedNotice = sync.skipAutoRestore;
          _needsLogin = true;
          _booting = false;
        });
        return;
      }
    }
    if (mounted) {
      setState(() {
        _clearedNotice = sync.skipAutoRestore;
        _needsLogin = false;
        _booting = false;
      });
    }
  }

  Future<void> _connectDrive() async {
    final state = context.read<ProductionState>();
    final auth = context.read<AuthProvider>();
    final sync = context.read<DriveSyncManager>();
    try {
      await sync.connectGoogleDrive();
      await sync.pullLatestFromDrive(state: state, auth: auth, onlyIfNewer: false);
      if (mounted) {
        setState(() {
          _clearedNotice = false;
          _needsLogin = true;
        });
      }
    } catch (e) {
      if (mounted) AppSnackBar.showError(context, message: 'Drive connect failed: $e');
    }
  }

  Future<void> _pullRefresh() async {
    final state = context.read<ProductionState>();
    final auth = context.read<AuthProvider>();
    final sync = context.read<DriveSyncManager>();
    if (!sync.isConnected) {
      if (mounted) AppSnackBar.showWarning(context, message: 'Connect Google Drive first to sync.');
      return;
    }
    final online = await sync.checkOnline();
    if (!online) {
      if (mounted) {
        AppSnackBar.showWarning(
          context,
          message: sync.hasPendingUserBackup
              ? 'Offline — Backup pending. Will auto-sync when internet returns.'
              : 'Offline — No internet connection.',
        );
      }
      return;
    }
    await sync.flushPendingMobileBackup(auth);
    final restored = await sync.pullLatestFromDrive(state: state, auth: auth);
    if (restored && mounted && _clearedNotice) {
      setState(() => _clearedNotice = false);
    }
    final user = auth.currentUser;
    if (user != null) {
      final devId = await const FlutterSecureStorage().read(key: 'pp_mobile_device_id_v1') ?? 'mobile';
      final now = DateTime.now();
      await sync.writeActivityLog(UserActivityLog(
        id: '${now.microsecondsSinceEpoch}',
        userId: user.id,
        username: user.username,
        role: user.normalizedRole,
        eventType: ActivityEventTypes.heartbeatActive,
        deviceId: devId,
        deviceName: '${Platform.operatingSystem.toUpperCase()} Phone',
        platform: Platform.operatingSystem,
        loginAt: user.lastLogin ?? now,
        lastActiveAt: now,
      ));
    }
    if (!auth.isAuthenticated && mounted) {
      setState(() => _needsLogin = true);
    }
  }

  Future<void> _logExport(String detail) async {
    final auth = context.read<AuthProvider>();
    final sync = context.read<DriveSyncManager>();
    final user = auth.currentUser;
    if (user == null || !sync.isConnected) return;
    final devId = await const FlutterSecureStorage().read(key: 'pp_mobile_device_id_v1') ?? 'mobile';
    final now = DateTime.now();
    await sync.writeActivityLog(UserActivityLog(
      id: '${now.microsecondsSinceEpoch}',
      userId: user.id,
      username: user.username,
      role: user.normalizedRole,
      eventType: ActivityEventTypes.exportReport,
      deviceId: devId,
      deviceName: '${Platform.operatingSystem.toUpperCase()} Phone',
      platform: Platform.operatingSystem,
      loginAt: user.lastLogin ?? now,
      lastActiveAt: now,
      details: detail,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final auth = context.watch<AuthProvider>();
    final sync = context.watch<DriveSyncManager>();
    final prefs = MobileAppearanceController.instance.applyTo(state.prefs);
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);
    final backupStale24h = sync.isConnected &&
        (sync.lastSyncAt == null || DateTime.now().difference(sync.lastSyncAt!).inHours >= 24);

    if (_booting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_didAutoSelectDate && state.entries.isNotEmpty) {
      _didAutoSelectDate = true;
      final today = DateParseUtils.dateOnly(DateTime.now());
      final user = auth.currentUser;
      DateTime? latest;
      var hasToday = false;
      for (final e in state.entries) {
        if (user != null && !user.canAccessKhata(e.khataName)) continue;
        final d = DateParseUtils.dateOnly(e.date);
        if (DateParseUtils.isSameDay(d, today)) hasToday = true;
        if (latest == null || d.isAfter(latest)) latest = d;
      }
      if (!hasToday && latest != null && _preset == MobileDatePreset.today) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _pickedDate = latest;
            _preset = MobileDatePreset.selectDate;
          });
        });
      }
    }
    if (_needsLogin || (sync.isConnected && !auth.isAuthenticated)) {
      return MobileLoginScreen(onLoggedIn: () async {
        final loggedUser = auth.currentUser;
        await state.setAllowedKhataScope(
          loggedUser != null && loggedUser.isMobileKhataScoped
              ? loggedUser.allowedKhatas
              : null,
        );
        if (!mounted) return;
        setState(() => _needsLogin = false);
        // Auto-open profile completion sheet if regular user is missing email or phone
        if (loggedUser != null &&
            !AuthProvider.isProtectedAccount(loggedUser.username) &&
            (loggedUser.email.trim().isEmpty || loggedUser.phone.trim().isEmpty)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            showMobileProfileSheet(
              context,
              promptCompleteProfile: true,
              onDataCleared: () {
                if (mounted) {
                  setState(() {
                    _clearedNotice = true;
                    _needsLogin = sync.isConnected;
                  });
                }
              },
            );
          });
        }
      });
    }

    final user = auth.currentUser;
    final availableKhatas = <String>[
      'All',
      ...state.activeKhatas
          .map((k) => k.name)
          .where((name) => user == null || user.canAccessKhata(name)),
    ];
    if (!availableKhatas.contains(_khataFilter)) {
      _khataFilter = 'All';
    }

    final range = MobileDateRange.resolve(
      _preset,
      pickedDate: _pickedDate,
      pickedMonth: _pickedMonth,
      rangeStart: _rangeStart,
      rangeEnd: _rangeEnd,
    );
    final snapshot = MobileSnapshot.build(
      allEntries: state.entries,
      activeMachines: state.activeMachines,
      range: range,
      khataFilter: _khataFilter,
      lowStitchThreshold: prefs.lowStitchThreshold,
      user: user,
    );

    final filterHeader = _buildFilterHeader(context, availableKhatas);
    final statusBanner = !sync.isConnected
        ? Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.warningAmber.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(prefs.borderRadius),
              border: Border.all(color: AppTheme.warningAmber),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _clearedNotice
                      ? 'Local data cleared — Connect Google Drive to restore (Drive is untouched).'
                      : 'Connect Google Drive to Sync Latest Backup',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: sync.isSyncing ? null : _connectDrive,
                  icon: const Icon(Icons.cloud_sync_rounded, size: 16),
                  label: const Text('Connect Google Drive'),
                ),
              ],
            ),
          )
        : (sync.isOffline || sync.hasPendingUserBackup || _clearedNotice || sync.newBackupNotice != null || backupStale24h || _updateInfo != null)
            ? Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (sync.isOffline || sync.hasPendingUserBackup || backupStale24h
                          ? AppTheme.warningAmber
                          : sync.newBackupNotice != null
                              ? AppTheme.successGreen
                              : AppTheme.infoBlue)
                      .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(prefs.borderRadius),
                  border: Border.all(
                    color: sync.isOffline || sync.hasPendingUserBackup || backupStale24h
                        ? AppTheme.warningAmber
                        : sync.newBackupNotice != null
                            ? AppTheme.successGreen
                            : AppTheme.infoBlue,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (sync.newBackupNotice != null) ...[
                      Row(
                        children: [
                          const Icon(Icons.notifications_active_rounded, size: 16, color: AppTheme.successGreen),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              () {
                                final n = sync.newBackupNotice!;
                                final parsed = DateTime.tryParse(n.updatedAt);
                                final when = parsed != null ? DateFormat('dd-MM-yyyy hh:mm a').format(parsed) : n.updatedAt;
                                final by = n.updatedBy.isNotEmpty ? n.updatedBy : 'Desktop';
                                return 'New Backup Synced • By: $by • $when (${n.entryCount} entries)';
                              }(),
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: sync.dismissNewBackupNotice,
                          ),
                        ],
                      ),
                    ],
                    if (sync.isOffline)
                      Padding(
                        padding: EdgeInsets.only(top: sync.newBackupNotice != null ? 4 : 0),
                        child: const Row(
                          children: [
                            Icon(Icons.wifi_off_rounded, size: 16, color: AppTheme.warningAmber),
                            SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Offline — No internet connection.',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (sync.hasPendingUserBackup)
                      Padding(
                        padding: EdgeInsets.only(top: sync.isOffline ? 4 : 0),
                        child: const Row(
                          children: [
                            Icon(Icons.cloud_upload_outlined, size: 16, color: AppTheme.warningAmber),
                            SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Backup pending — Your profile/password change will auto-backup when internet returns.',
                                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_clearedNotice || sync.skipAutoRestore)
                      Padding(
                        padding: EdgeInsets.only(top: (sync.isOffline || sync.hasPendingUserBackup) ? 4 : 0),
                        child: const Text(
                          'Local data cleared — Auto-restore is paused. Pull down to refresh when you want to restore from Google Drive.',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                        ),
                      ),
                    if (backupStale24h)
                      Padding(
                        padding: EdgeInsets.only(top: (sync.isOffline || sync.hasPendingUserBackup || _clearedNotice) ? 4 : 0),
                        child: const Row(
                          children: [
                            Icon(Icons.schedule_rounded, size: 16, color: AppTheme.warningAmber),
                            SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Desktop backup is older than 24h. Ask Desktop Admin to upload latest backup.',
                                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_updateInfo != null)
                      Padding(
                        padding: EdgeInsets.only(top: (sync.isOffline || sync.hasPendingUserBackup || _clearedNotice || backupStale24h) ? 4 : 0),
                        child: Row(
                          children: [
                            const Icon(Icons.system_update_rounded, size: 16, color: AppTheme.infoBlue),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'New Update Available (${_updateInfo!.latestTag})',
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                              ),
                            ),
                            TextButton(
                              onPressed: () => launchUrl(Uri.parse(_updateInfo!.releaseUrl), mode: LaunchMode.externalApplication),
                              child: const Text('Update'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              )
            : null;

    final canOverview = user?.canViewProduction ?? true;
    final canMachines = user?.canViewMachines ?? true;
    final canReports = user?.canViewReports ?? true;
    final tabs = <({Widget view, NavigationDestination nav})>[
      if (canOverview)
        (
          view: MobileOverviewTab(
            snapshot: snapshot,
            prefs: prefs,
            accent: accent,
            border: border,
            filterHeader: filterHeader,
            onRefresh: _pullRefresh,
            topBanner: statusBanner,
            pinnedMachines: _pinnedMachines,
            allEntries: state.entries,
            activeMachines: state.activeMachines,
            user: user,
            khatas: availableKhatas,
          ),
          nav: const NavigationDestination(icon: Icon(Icons.dashboard_rounded), label: 'Overview'),
        ),
      if (canMachines)
        (
          view: MobileMachinesTab(
            snapshot: snapshot,
            prefs: prefs,
            accent: accent,
            border: border,
            filterHeader: filterHeader,
            onRefresh: _pullRefresh,
            pinnedMachines: _pinnedMachines,
            onTogglePin: _togglePinMachine,
          ),
          nav: const NavigationDestination(icon: Icon(Icons.precision_manufacturing_rounded), label: 'Machines'),
        ),
      if (canReports)
        (
          view: MobileReportsTab(
            snapshot: snapshot,
            prefs: prefs,
            accent: accent,
            border: border,
            filterHeader: filterHeader,
            onRefresh: _pullRefresh,
            onExportLogged: _logExport,
            allEntries: state.entries,
            activeMachines: state.activeMachines,
            user: user,
            khatas: availableKhatas,
          ),
          nav: const NavigationDestination(icon: Icon(Icons.assessment_rounded), label: 'Reports'),
        ),
    ];
    final safeTab = tabs.isEmpty ? 0 : _tab.clamp(0, tabs.length - 1);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            AppLogoBadge(size: 28, borderRadius: 8, fallbackColor: accent, showBorder: true),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Production Pulse',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Search All Entries',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.search_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => MobileSearchScreen(
                  allEntries: state.entries,
                  activeMachines: state.activeMachines,
                  prefs: prefs,
                  currentSnapshot: snapshot,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Sync Now',
            visualDensity: VisualDensity.compact,
            icon: sync.isSyncing
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync_rounded),
            onPressed: sync.isSyncing ? null : _pullRefresh,
          ),
          IconButton(
            tooltip: 'Display & Font Settings',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const MobileSettingsScreen()),
            ),
          ),
          if (auth.isAuthenticated) ...[
            IconButton(
              tooltip: 'Profile & Settings',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.account_circle_outlined),
              onPressed: () => showMobileProfileSheet(
                context,
                onDataCleared: () {
                  if (mounted) {
                    setState(() {
                      _clearedNotice = true;
                      _needsLogin = sync.isConnected;
                    });
                  }
                },
                onAppearanceChanged: _loadMobileAppearance,
              ),
            ),
            IconButton(
              tooltip: 'Sign Out',
              icon: const Icon(Icons.logout_rounded),
              onPressed: () async {
                await auth.logout();
                if (mounted) setState(() => _needsLogin = true);
              },
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          if (sync.isConnected && (sync.lastSyncAt != null || sync.isOffline))
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: sync.isOffline
                    ? AppTheme.warningAmber.withValues(alpha: 0.14)
                    : AppTheme.successGreen.withValues(alpha: 0.08),
                border: Border(bottom: BorderSide(color: border.withValues(alpha: 0.5))),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                    sync.isOffline ? Icons.cloud_off_rounded : Icons.cloud_done_rounded,
                    size: 14,
                    color: sync.isOffline ? AppTheme.warningAmber : AppTheme.successGreen,
                  ),
                  Text(
                    sync.isOffline
                        ? 'Offline Mode — Showing saved local data'
                        : 'Synced: ${DateFormat('dd-MM hh:mm a').format(sync.lastSyncAt!)}'
                            '${sync.lastBackupBy != null && sync.lastBackupBy!.isNotEmpty ? ' • By ${sync.lastBackupBy}' : ''}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          Expanded(
            child: tabs.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No view sections are currently enabled for this account. Contact the administrator.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : IndexedStack(
                    index: safeTab,
                    children: tabs.map((t) => t.view).toList(),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: tabs.length < 2
          ? null
          : NavigationBar(
              selectedIndex: safeTab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: tabs.map((t) => t.nav).toList(),
            ),
    );
  }

  void _stepDate(int delta) {
    final current = MobileDateRange.resolve(
      _preset,
      pickedDate: _pickedDate,
      pickedMonth: _pickedMonth,
      rangeStart: _rangeStart,
      rangeEnd: _rangeEnd,
    );
    setState(() {
      if (_preset == MobileDatePreset.thisMonth ||
          _preset == MobileDatePreset.prevMonth ||
          _preset == MobileDatePreset.pickMonth) {
        final base = DateTime(current.start.year, current.start.month + delta, 1);
        _pickedMonth = base;
        _preset = MobileDatePreset.pickMonth;
      } else {
        _pickedDate = current.start.add(Duration(days: delta));
        _preset = MobileDatePreset.selectDate;
      }
    });
  }

  Widget _buildFilterHeader(BuildContext context, List<String> khatas) {
    final presets = <(MobileDatePreset, String)>[
      (MobileDatePreset.today, 'Today'),
      (MobileDatePreset.yesterday, 'Yesterday'),
      (MobileDatePreset.thisMonth, 'This Month'),
      (MobileDatePreset.prevMonth, 'Prev Month'),
      (MobileDatePreset.pickMonth, 'Pick Month'),
      (MobileDatePreset.selectDate, 'Select Date'),
      (MobileDatePreset.customRange, 'Range'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ActionChip(
              avatar: const Icon(Icons.chevron_left_rounded, size: 16),
              label: const Text('Prev', style: TextStyle(fontSize: 11.5)),
              onPressed: () => _stepDate(-1),
            ),
            ...presets.map((p) {
              return ChoiceChip(
                label: Text(p.$2, style: const TextStyle(fontSize: 11.5)),
                selected: _preset == p.$1,
                onSelected: (_) async {
                  if (p.$1 == MobileDatePreset.customRange) {
                    final state = context.read<ProductionState>();
                    final user = context.read<AuthProvider>().currentUser;
                    final fallbackEnd = _latestEntryDate(state, user) ?? DateTime.now();
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2015),
                      lastDate: DateTime(2050),
                      initialDateRange: (_rangeStart != null && _rangeEnd != null)
                          ? DateTimeRange(start: _rangeStart!, end: _rangeEnd!)
                          : DateTimeRange(
                              start: fallbackEnd.subtract(const Duration(days: 6)),
                              end: fallbackEnd,
                            ),
                    );
                    if (picked != null && mounted) {
                      setState(() {
                        _rangeStart = picked.start;
                        _rangeEnd = picked.end;
                        _preset = MobileDatePreset.customRange;
                      });
                    }
                    return;
                  }
                  if (p.$1 == MobileDatePreset.selectDate) {
                    final state = context.read<ProductionState>();
                    final user = context.read<AuthProvider>().currentUser;
                    final latest = _latestEntryDate(state, user);
                    final picked = await showDialog<DateTime>(
                      context: context,
                      builder: (_) => ProductionCalendarDialog(
                        initialDate: _pickedDate ?? latest ?? DateTime.now(),
                        preferLatestIfEmpty: _pickedDate == null,
                      ),
                    );
                    if (picked != null && mounted) {
                      setState(() {
                        _pickedDate = picked;
                        _preset = MobileDatePreset.selectDate;
                      });
                    }
                    return;
                  }
                  if (p.$1 == MobileDatePreset.pickMonth) {
                    final state = context.read<ProductionState>();
                    final user = context.read<AuthProvider>().currentUser;
                    final picked = await _pickMonthDialog(context, state, user);
                    if (picked != null && mounted) {
                      setState(() {
                        _pickedMonth = DateTime(picked.year, picked.month, 1);
                        _preset = MobileDatePreset.pickMonth;
                      });
                    }
                    return;
                  }
                  setState(() => _preset = p.$1);
                },
              );
            }),
            ActionChip(
              avatar: const Icon(Icons.chevron_right_rounded, size: 16),
              label: const Text('Next', style: TextStyle(fontSize: 11.5)),
              onPressed: () => _stepDate(1),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: khatas
              .map((k) => ChoiceChip(
                    label: Text(k, style: const TextStyle(fontSize: 11.5)),
                    selected: _khataFilter == k,
                    onSelected: (_) => setState(() => _khataFilter = k),
                  ))
              .toList(),
        ),
      ],
    );
  }

  DateTime? _latestEntryDate(ProductionState state, AuthUser? user) {
    DateTime? latest;
    for (final e in state.entries) {
      if (user != null && !user.canAccessKhata(e.khataName)) continue;
      final d = DateParseUtils.dateOnly(e.date);
      if (latest == null || d.isAfter(latest)) latest = d;
    }
    return latest;
  }

  Future<DateTime?> _pickMonthDialog(
    BuildContext context,
    ProductionState state,
    AuthUser? user,
  ) async {
    final monthStats = <String, ({int count, int stitch, DateTime month})>{};
    for (final e in state.entries) {
      if (user != null && !user.canAccessKhata(e.khataName)) continue;
      final m = DateTime(e.date.year, e.date.month, 1);
      final key = '${m.year}-${m.month.toString().padLeft(2, '0')}';
      final prev = monthStats[key];
      monthStats[key] = (
        count: (prev?.count ?? 0) + 1,
        stitch: (prev?.stitch ?? 0) + (e.isSample ? 0 : e.totalStitch),
        month: m,
      );
    }
    final sortedMonths = monthStats.values.toList()
      ..sort((a, b) => b.month.compareTo(a.month));
    if (sortedMonths.isEmpty) {
      return showDatePicker(
        context: context,
        initialDate: _pickedMonth ?? DateTime.now(),
        firstDate: DateTime(2015),
        lastDate: DateTime(2050),
      );
    }
    return showDialog<DateTime>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Select Month', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: 320,
          height: (sortedMonths.length * 56.0).clamp(120.0, 360.0),
          child: ListView.separated(
            itemCount: sortedMonths.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final item = sortedMonths[i];
              final isSelected = _pickedMonth != null &&
                  _pickedMonth!.year == item.month.year &&
                  _pickedMonth!.month == item.month.month;
              return ListTile(
                dense: true,
                selected: isSelected,
                leading: Icon(
                  Icons.calendar_month_rounded,
                  color: isSelected ? Theme.of(ctx).colorScheme.primary : AppTheme.successGreen,
                ),
                title: Text(
                  DateFormat('MMMM yyyy').format(item.month),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${item.count} entries • ${AppFormatters.formatInt(item.stitch)} stitch'),
                onTap: () => Navigator.of(ctx).pop(item.month),
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
        ],
      ),
    );
  }
}

