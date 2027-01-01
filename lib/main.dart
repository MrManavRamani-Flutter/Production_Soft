import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/cloud/app_update_service.dart';
import 'core/cloud/auto_backup_scheduler.dart';
import 'core/cloud/drive_sync_manager.dart';
import 'core/constants/app_strings.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/hotkey_catalog.dart';
import 'core/widgets/app_logo_badge.dart';
import 'core/widgets/shortcut_badge.dart';
import 'features/auth/login_screen.dart';
import 'features/backup_restore/backup_restore_screen.dart';
import 'features/masters/masters_screen.dart';
import 'features/pdf_export/pdf_export_screen.dart';
import 'features/production/batch_matrix_screen.dart';
import 'features/production/production_sheet_screen.dart';
import 'features/rankings/rankings_screen.dart';
import 'features/settings/cloud_sync_users_screen.dart';
import 'features/settings/hotkey_settings_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/splash/splash_screen.dart';
import 'features/users/users_management_screen.dart';
import 'mobile/mobile_appearance.dart';
import 'mobile/mobile_home_shell.dart';
import 'models/app_preferences.dart';
import 'providers/auth_provider.dart';
import 'providers/production_state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => ProductionState()),
        ChangeNotifierProvider(create: (_) => DriveSyncManager()),
      ],
      child: const ProductionPulseApp(),
    ),
  );
}

class ProductionPulseApp extends StatefulWidget {
  const ProductionPulseApp({super.key});

  @override
  State<ProductionPulseApp> createState() => _ProductionPulseAppState();
}

class _ProductionPulseAppState extends State<ProductionPulseApp> {
  bool _booted = false;

  @override
  Widget build(BuildContext context) {
    final themeKey = context.select<ProductionState, String>(
      (s) => '${s.prefs.themeMode}|${s.prefs.accentColorHex}|${s.prefs.borderRadius}|${s.prefs.uiDensity}|${s.prefs.fontScale}',
    );
    final basePrefs = context.read<ProductionState>().prefs;
    final auth = context.watch<AuthProvider>();
    final isMobile = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
    assert(themeKey.isNotEmpty);
    return ValueListenableBuilder<MobileAppearanceState>(
      valueListenable: MobileAppearanceController.instance,
      builder: (context, _, __) {
        final prefs = isMobile ? MobileAppearanceController.instance.applyTo(basePrefs) : basePrefs;
        return MaterialApp(
          title: AppStrings.appTitle,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.buildTheme(prefs),
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: prefs.fontScale,
            maxScaleFactor: prefs.fontScale,
            child: child ?? const SizedBox.shrink(),
          ),
          home: !_booted
              ? SplashScreen(onReady: () => setState(() => _booted = true))
              : isMobile
                  ? const MobileHomeShell()
                  : auth.isLoading
                      ? const Scaffold(
                          body: Center(child: CircularProgressIndicator()),
                        )
                      : !auth.isAuthenticated
                          ? const LoginScreen()
                          : const MainShell(),
        );
      },
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _index = 0;
  final Set<int> _visitedTabs = {0};
  AutoBackupScheduler? _autoBackup;
  AppUpdateInfo? _updateInfo;

  static const List<Widget> _pages = [
    ProductionSheetScreen(),
    BatchMatrixScreen(),
    RankingsScreen(),
    PdfExportScreen(),
    MastersScreen(),
    BackupRestoreScreen(),
    SettingsScreen(),
    UsersManagementScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<DriveSyncManager>().init();
      AppUpdateService.checkForUpdate().then((info) {
        if (mounted && info != null) setState(() => _updateInfo = info);
      });
    });
    _autoBackup = AutoBackupScheduler(
      onTick: () async {
        if (!mounted) return;
        final sync = context.read<DriveSyncManager>();
        if (!sync.isConnected || sync.skipAutoRestore) return;
        final autoOn = await sync.authService.getAutoBackupEnabled();
        if (!autoOn || !mounted) return;
        await sync.uploadDesktopBackup(
          state: context.read<ProductionState>(),
          auth: context.read<AuthProvider>(),
          mergeRemoteFirst: true,
          includeArchives: true,
        );
      },
    )..start();
  }

  @override
  void dispose() {
    _autoBackup?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final auth = context.read<AuthProvider>();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      auth.onAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      auth.onAppResumed();
    }
  }

  void _selectTab(int i) {
    if (i >= 0 && i < _pages.length) {
      setState(() {
        _visitedTabs.add(i);
        _index = i;
      });
    }
  }

  void _openHotkeysScreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const HotkeySettingsScreen()),
    );
  }

  void _showShortcutsHelp(BuildContext context, AppPreferences prefs) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Focus(
        autofocus: true,
        onKeyEvent: (_, ev) {
          if (ev is! KeyDownEvent) return KeyEventResult.ignored;
          if (ev.logicalKey == LogicalKeyboardKey.escape) {
            Navigator.pop(ctx);
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.enter ||
              ev.logicalKey == LogicalKeyboardKey.numpadEnter) {
            final focused = FocusManager.instance.primaryFocus?.context?.widget;
            if (focused is ButtonStyleButton || focused is IconButton) return KeyEventResult.ignored;
            Navigator.pop(ctx);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.keyboard_rounded),
              const SizedBox(width: 8),
              const Expanded(child: Text('Keyboard Shortcuts')),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openHotkeysScreen(context);
                },
                icon: const Icon(Icons.tune_rounded, size: 15),
                label: Text('Customize (${HotkeyCatalog.label(prefs, HotkeyCatalog.globalHotkeys)})'),
              ),
            ],
          ),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Global Navigation', style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(13, prefs))),
                  const SizedBox(height: 6),
                  ShortcutHintItem(keys: '${HotkeyCatalog.label(prefs, HotkeyCatalog.globalTab1)} – ${HotkeyCatalog.label(prefs, HotkeyCatalog.globalTab7)}', label: 'Switch between screens', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.globalHelp), label: 'Show this shortcuts guide', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.globalHotkeys), label: 'Open Hotkeys Manager (EmCAD style)', prefs: prefs),
                  const Divider(height: 18),
                  Text('Data Entry (Batch Matrix)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(13, prefs))),
                  const SizedBox(height: 6),
                  ShortcutHintItem(keys: '↵ / →', label: 'Next enabled field (skips disabled)', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: '← / Shift+↵', label: 'Previous field', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'Ctrl+↑/↓ / PgUp/Dn', label: 'Previous / Next Row', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: '↑ / ↓ (Operator)', label: 'Pick Operator suggestion (↵ to select)', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSaveRow), label: 'Save active row & jump to next', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSaveAll), label: 'Save All pending rows', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: '${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixMeter)} / ${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixOff)} / ${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSample)} / ${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixSwap)}', label: 'Meter? / Off / Sample / Swap', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.matrixEdit), label: 'Unlock saved row for Edit', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: '${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixPrevDate)} / ${HotkeyCatalog.label(prefs, HotkeyCatalog.matrixNextDate)}', label: 'Previous / Next Date', prefs: prefs),
                  const Divider(height: 18),
                  Text('Production Sheet & Dialogs', style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(13, prefs))),
                  const SizedBox(height: 6),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.sheetDataEntry), label: 'Open Data Entry', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.sheetQuickAdd), label: 'Open Quick Add dialog', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: HotkeyCatalog.label(prefs, HotkeyCatalog.sheetSearch), label: 'Focus Search box', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: '${HotkeyCatalog.label(prefs, HotkeyCatalog.sheetFilters)} / Esc', label: 'Toggle / Close Filter drawer', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'PgUp / PgDn', label: 'Previous / Next Page', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'F4 / Alt+↓', label: 'Open Date Calendar', prefs: prefs),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _railIcon(IconData icon) => Icon(icon);

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);

    final tabActions = [
      HotkeyCatalog.globalTab1,
      HotkeyCatalog.globalTab2,
      HotkeyCatalog.globalTab3,
      HotkeyCatalog.globalTab4,
      HotkeyCatalog.globalTab5,
      HotkeyCatalog.globalTab6,
      HotkeyCatalog.globalTab7,
    ];

    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.slash, meta: true): () => _showShortcutsHelp(context, prefs),
      const SingleActivator(LogicalKeyboardKey.slash, control: true): () => _showShortcutsHelp(context, prefs),
    };
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.globalHelp, () => _showShortcutsHelp(context, prefs));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.globalHotkeys, () => _openHotkeysScreen(context));
    for (int i = 0; i < tabActions.length; i++) {
      final idx = i;
      HotkeyCatalog.bind(bindings, prefs, tabActions[i], () => _selectTab(idx));
    }

    return CallbackShortcuts(
      bindings: bindings,
      child: Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: false,
            minWidth: 62,
            labelType: NavigationRailLabelType.none,
            backgroundColor: AppTheme.cardBg(context, prefs),
            selectedIndex: _index,
            onDestinationSelected: _selectTab,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Tooltip(
                    message: '${AppStrings.appTitle} (${AppStrings.versionLabel})',
                    child: AppLogoBadge(
                      size: 36,
                      borderRadius: 10,
                      fallbackColor: accent,
                      showBorder: true,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    AppStrings.versionLabel,
                    style: TextStyle(fontSize: 9.5, color: AppTheme.textSecondary(context, prefs)),
                  ),
                ],
              ),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: IconButton(
                    tooltip: 'Logout (${context.read<AuthProvider>().currentUser?.username ?? 'Operator'})',
                    icon: const Icon(Icons.logout_rounded, size: 20, color: Colors.redAccent),
                    onPressed: () => context.read<AuthProvider>().logout(),
                  ),
                ),
              ),
            ),
            selectedIconTheme: IconThemeData(color: accent),
            destinations: [
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navSheet, child: _railIcon(Icons.table_chart_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navSheet, child: _railIcon(Icons.table_chart_rounded)),
                label: const Text(AppStrings.navSheet),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navMatrix, child: _railIcon(Icons.grid_on_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navMatrix, child: _railIcon(Icons.grid_on_rounded)),
                label: const Text(AppStrings.navMatrix),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: 'Rankings & Attendance', child: _railIcon(Icons.emoji_events_outlined)),
                selectedIcon: Tooltip(message: 'Rankings & Attendance', child: _railIcon(Icons.emoji_events_rounded)),
                label: const Text('Rankings'),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: 'PDF Export & Preview', child: _railIcon(Icons.picture_as_pdf_outlined)),
                selectedIcon: Tooltip(message: 'PDF Export & Preview', child: _railIcon(Icons.picture_as_pdf_rounded)),
                label: const Text('PDF Export'),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navMasters, child: _railIcon(Icons.precision_manufacturing_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navMasters, child: _railIcon(Icons.precision_manufacturing_rounded)),
                label: const Text(AppStrings.navMasters),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navBackup, child: _railIcon(Icons.backup_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navBackup, child: _railIcon(Icons.backup_rounded)),
                label: const Text(AppStrings.navBackup),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navSettings, child: _railIcon(Icons.tune_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navSettings, child: _railIcon(Icons.tune_rounded)),
                label: const Text(AppStrings.navSettings),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: 'Users', child: _railIcon(Icons.manage_accounts_outlined)),
                selectedIcon: Tooltip(message: 'Users', child: _railIcon(Icons.manage_accounts_rounded)),
                label: const Text('Users'),
              ),
            ],
          ),
          VerticalDivider(width: 1, color: AppTheme.border(context, prefs)),
          Expanded(
            child: Column(
              children: [
                Builder(
                  builder: (ctx) {
                    DriveSyncManager? sync;
                    try {
                      sync = ctx.watch<DriveSyncManager>();
                    } catch (_) {}
                    final isStale24h = sync != null &&
                        sync.isConnected &&
                        (sync.lastSyncAt == null || DateTime.now().difference(sync.lastSyncAt!).inHours >= 24);
                    if (!isStale24h) return const SizedBox.shrink();
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      color: AppTheme.warningAmber.withValues(alpha: 0.16),
                      child: Row(
                        children: [
                          const Icon(Icons.cloud_upload_outlined, size: 16, color: AppTheme.warningAmber),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Cloud Backup Overdue (>24h): Upload latest backup to Google Drive so Mobile stays up to date.',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const CloudSyncUsersScreen(initialTab: 0)),
                            ),
                            child: const Text('Backup Now'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                if (_updateInfo != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    color: AppTheme.infoBlue.withValues(alpha: 0.14),
                    child: Row(
                      children: [
                        const Icon(Icons.system_update_rounded, size: 16, color: AppTheme.infoBlue),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'New Update Available (${_updateInfo!.latestTag}): ${_updateInfo!.notes}',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                        TextButton(
                          onPressed: () => launchUrl(Uri.parse(_updateInfo!.releaseUrl), mode: LaunchMode.externalApplication),
                          child: const Text('Download'),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      for (int i = 0; i < _pages.length; i++)
                        if (!_visitedTabs.contains(i))
                          const SizedBox.shrink()
                        else
                          TickerMode(
                            enabled: _index == i,
                            child: _FrozenOffstageTab(
                              active: _index == i,
                              child: RepaintBoundary(child: _pages[i]),
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}

/// Keeps a visited tab's [State] alive in the widget tree when offstage while
/// freezing its [BoxConstraints] so macOS full-screen / window-resize animations
/// skip layout work on all hidden tabs in O(1).
class _FrozenOffstageTab extends SingleChildRenderObjectWidget {
  final bool active;

  const _FrozenOffstageTab({required this.active, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFrozenOffstageTab(active: active);

  @override
  void updateRenderObject(BuildContext context, _RenderFrozenOffstageTab renderObject) {
    renderObject.active = active;
  }
}

class _RenderFrozenOffstageTab extends RenderProxyBox {
  _RenderFrozenOffstageTab({required bool active}) : _active = active;

  bool _active;
  BoxConstraints? _frozenConstraints;

  bool get active => _active;
  set active(bool value) {
    if (_active == value) return;
    _active = value;
    markNeedsLayout();
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    size = constraints.biggest;
    final c = child;
    if (c == null) return;
    if (_active) {
      _frozenConstraints = constraints;
      c.layout(constraints, parentUsesSize: false);
    } else {
      c.layout(_frozenConstraints ?? constraints, parentUsesSize: false);
    }
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      _active && super.hitTest(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_active) return;
    super.paint(context, offset);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_active) super.visitChildrenForSemantics(visitor);
  }
}
