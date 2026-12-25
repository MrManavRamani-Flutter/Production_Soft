import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/constants/app_strings.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/shortcut_badge.dart';
import 'features/backup_restore/backup_restore_screen.dart';
import 'features/masters/masters_screen.dart';
import 'features/pdf_export/pdf_export_screen.dart';
import 'features/production/batch_matrix_screen.dart';
import 'features/production/production_sheet_screen.dart';
import 'features/rankings/rankings_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/splash/splash_screen.dart';
import 'providers/production_state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ChangeNotifierProvider(
      create: (_) => ProductionState(),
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
    final prefs = context.watch<ProductionState>().prefs;
    return MaterialApp(
      title: AppStrings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildTheme(prefs),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(prefs.fontScale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: _booted
          ? const _MainShell()
          : SplashScreen(onReady: () => setState(() => _booted = true)),
    );
  }
}

class _MainShell extends StatefulWidget {
  const _MainShell();

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  int _index = 0;

  void _selectTab(int i) {
    if (i >= 0 && i < 7) setState(() => _index = i);
  }

  void _showShortcutsHelp(BuildContext context, dynamic prefs) {
    showDialog<void>(
      context: context,
      builder: (ctx) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(ctx),
          const SingleActivator(LogicalKeyboardKey.enter): () => Navigator.pop(ctx),
        },
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.keyboard_rounded),
              SizedBox(width: 8),
              Text('Keyboard Shortcuts'),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Global Navigation', style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(13, prefs))),
                  const SizedBox(height: 6),
                  ShortcutHintItem(keys: '${ShortcutLabels.combo('1–7')} / Alt+1–7', label: 'Switch between screens', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'F1 / ${ShortcutLabels.combo('/')}', label: 'Show this shortcuts guide', prefs: prefs),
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
                  ShortcutHintItem(keys: ShortcutLabels.combo('↵'), label: 'Save active row & jump to next', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: ShortcutLabels.combo('S'), label: 'Save All pending rows', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'Alt+M / Alt+O / Alt+P', label: 'Toggle Meter? / Off / Sample', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'Alt+E', label: 'Unlock saved row for Edit', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'Alt+← / Alt+→', label: 'Previous / Next Date', prefs: prefs),
                  const Divider(height: 18),
                  Text('Production Sheet & Dialogs', style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(13, prefs))),
                  const SizedBox(height: 6),
                  ShortcutHintItem(keys: ShortcutLabels.combo('D'), label: 'Open Data Entry', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: ShortcutLabels.combo('N'), label: 'Open Quick Add dialog', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: ShortcutLabels.combo('F'), label: 'Focus Search box', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'Alt+F / Esc', label: 'Toggle / Close Filter drawer', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'PgUp / PgDn', label: 'Previous / Next Page', prefs: prefs),
                  const SizedBox(height: 4),
                  ShortcutHintItem(keys: 'F4 / Alt+↓', label: 'Open Date Calendar', prefs: prefs),
                ],
              ),
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close (Esc)'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _railIcon(IconData icon, int num, dynamic prefs) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        Positioned(
          right: -9,
          bottom: -5,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 0.5),
            decoration: BoxDecoration(
              color: AppTheme.parseColor(prefs.accentColorHex).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(3),
              border: Border.all(
                color: AppTheme.parseColor(prefs.accentColorHex).withValues(alpha: 0.45),
                width: 0.7,
              ),
            ),
            child: Text(
              '$num',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.bold,
                color: AppTheme.parseColor(prefs.accentColorHex),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);

    const pages = [
      ProductionSheetScreen(),
      BatchMatrixScreen(),
      RankingsScreen(),
      PdfExportScreen(),
      MastersScreen(),
      BackupRestoreScreen(),
      SettingsScreen(),
    ];

    final digitKeys = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
    ];

    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.f1): () => _showShortcutsHelp(context, prefs),
      const SingleActivator(LogicalKeyboardKey.slash, meta: true): () => _showShortcutsHelp(context, prefs),
      const SingleActivator(LogicalKeyboardKey.slash, control: true): () => _showShortcutsHelp(context, prefs),
    };
    for (int i = 0; i < digitKeys.length; i++) {
      final idx = i;
      bindings[SingleActivator(digitKeys[i], meta: true)] = () => _selectTab(idx);
      bindings[SingleActivator(digitKeys[i], control: true)] = () => _selectTab(idx);
      bindings[SingleActivator(digitKeys[i], alt: true)] = () => _selectTab(idx);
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
            onDestinationSelected: (i) => setState(() => _index = i),
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Tooltip(
                    message: '${AppStrings.appTitle} (${AppStrings.versionLabel})',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset('assets/icons/app_icon.png', width: 34, height: 34),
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
                  child: Tooltip(
                    message: 'Keyboard Shortcuts (F1 / ${ShortcutLabels.combo('/')})',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _showShortcutsHelp(context, prefs),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.keyboard_rounded, size: 20, color: accent),
                            const SizedBox(height: 2),
                            ShortcutBadge('F1', prefs: prefs),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            selectedIconTheme: IconThemeData(color: accent),
            destinations: [
              NavigationRailDestination(
                icon: Tooltip(message: '${AppStrings.navSheet} (${ShortcutLabels.combo('1')})', child: _railIcon(Icons.table_chart_outlined, 1, prefs)),
                selectedIcon: Tooltip(message: '${AppStrings.navSheet} (${ShortcutLabels.combo('1')})', child: _railIcon(Icons.table_chart_rounded, 1, prefs)),
                label: const Text(AppStrings.navSheet),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: '${AppStrings.navMatrix} (${ShortcutLabels.combo('2')})', child: _railIcon(Icons.grid_on_outlined, 2, prefs)),
                selectedIcon: Tooltip(message: '${AppStrings.navMatrix} (${ShortcutLabels.combo('2')})', child: _railIcon(Icons.grid_on_rounded, 2, prefs)),
                label: const Text(AppStrings.navMatrix),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: 'Rankings & Attendance (${ShortcutLabels.combo('3')})', child: _railIcon(Icons.emoji_events_outlined, 3, prefs)),
                selectedIcon: Tooltip(message: 'Rankings & Attendance (${ShortcutLabels.combo('3')})', child: _railIcon(Icons.emoji_events_rounded, 3, prefs)),
                label: const Text('Rankings'),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: 'PDF Export & Preview (${ShortcutLabels.combo('4')})', child: _railIcon(Icons.picture_as_pdf_outlined, 4, prefs)),
                selectedIcon: Tooltip(message: 'PDF Export & Preview (${ShortcutLabels.combo('4')})', child: _railIcon(Icons.picture_as_pdf_rounded, 4, prefs)),
                label: const Text('PDF Export'),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: '${AppStrings.navMasters} (${ShortcutLabels.combo('5')})', child: _railIcon(Icons.precision_manufacturing_outlined, 5, prefs)),
                selectedIcon: Tooltip(message: '${AppStrings.navMasters} (${ShortcutLabels.combo('5')})', child: _railIcon(Icons.precision_manufacturing_rounded, 5, prefs)),
                label: const Text(AppStrings.navMasters),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: '${AppStrings.navBackup} (${ShortcutLabels.combo('6')})', child: _railIcon(Icons.backup_outlined, 6, prefs)),
                selectedIcon: Tooltip(message: '${AppStrings.navBackup} (${ShortcutLabels.combo('6')})', child: _railIcon(Icons.backup_rounded, 6, prefs)),
                label: const Text(AppStrings.navBackup),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: '${AppStrings.navSettings} (${ShortcutLabels.combo('7')})', child: _railIcon(Icons.tune_outlined, 7, prefs)),
                selectedIcon: Tooltip(message: '${AppStrings.navSettings} (${ShortcutLabels.combo('7')})', child: _railIcon(Icons.tune_rounded, 7, prefs)),
                label: const Text(AppStrings.navSettings),
              ),
            ],
          ),
          VerticalDivider(width: 1, color: AppTheme.border(context, prefs)),
          Expanded(child: pages[_index]),
        ],
      ),
    ),
    );
  }
}
