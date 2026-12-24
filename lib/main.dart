import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/constants/app_strings.dart';
import 'core/theme/app_theme.dart';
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

    return Scaffold(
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
            selectedIconTheme: IconThemeData(color: accent),
            destinations: const [
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navSheet, child: Icon(Icons.table_chart_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navSheet, child: Icon(Icons.table_chart_rounded)),
                label: Text(AppStrings.navSheet),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navMatrix, child: Icon(Icons.grid_on_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navMatrix, child: Icon(Icons.grid_on_rounded)),
                label: Text(AppStrings.navMatrix),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: 'Rankings & Attendance', child: Icon(Icons.emoji_events_outlined)),
                selectedIcon: Tooltip(message: 'Rankings & Attendance', child: Icon(Icons.emoji_events_rounded)),
                label: Text('Rankings'),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: 'PDF Export & Preview', child: Icon(Icons.picture_as_pdf_outlined)),
                selectedIcon: Tooltip(message: 'PDF Export & Preview', child: Icon(Icons.picture_as_pdf_rounded)),
                label: Text('PDF Export'),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navMasters, child: Icon(Icons.precision_manufacturing_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navMasters, child: Icon(Icons.precision_manufacturing_rounded)),
                label: Text(AppStrings.navMasters),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navBackup, child: Icon(Icons.backup_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navBackup, child: Icon(Icons.backup_rounded)),
                label: Text(AppStrings.navBackup),
              ),
              NavigationRailDestination(
                icon: Tooltip(message: AppStrings.navSettings, child: Icon(Icons.tune_outlined)),
                selectedIcon: Tooltip(message: AppStrings.navSettings, child: Icon(Icons.tune_rounded)),
                label: Text(AppStrings.navSettings),
              ),
            ],
          ),
          VerticalDivider(width: 1, color: AppTheme.border(context, prefs)),
          Expanded(child: pages[_index]),
        ],
      ),
    );
  }
}
