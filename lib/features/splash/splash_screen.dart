import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/production_state.dart';

/// Branded animated splash screen that initializes local SQLite & real seed data.
class SplashScreen extends StatefulWidget {
  final VoidCallback onReady;
  const SplashScreen({super.key, required this.onReady});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  String _status = AppStrings.splashInitializing;
  String? _error;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fade = CurvedAnimation(parent: _anim, curve: Curves.easeOut);
    _scale = Tween<double>(begin: 0.9, end: 1.0)
        .animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutBack));
    _anim.forward();
    _boot();
  }

  Future<void> _boot() async {
    setState(() {
      _error = null;
      _status = AppStrings.splashInitializing;
    });
    try {
      final state = context.read<ProductionState>();
      await state.initialize();
      if (!mounted) return;
      setState(() => _status = AppStrings.splashReady);
      await Future.delayed(const Duration(milliseconds: 450));
      if (mounted) widget.onReady();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Initialization failed: $e';
        _status = 'Error starting Production Pulse';
      });
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<ProductionState>().prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context, prefs),
      body: Center(
        child: FadeTransition(
          opacity: _fade,
          child: ScaleTransition(
            scale: _scale,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Image.asset(
                    'assets/icons/app_icon.png',
                    width: 108,
                    height: 108,
                    errorBuilder: (_, __, ___) => Container(
                      width: 108,
                      height: 108,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Icon(Icons.show_chart_rounded, size: 54, color: accent),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  AppStrings.appTitle,
                  style: TextStyle(
                    fontSize: AppTheme.scaled(26, prefs),
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary(context, prefs),
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  AppStrings.appTagline,
                  style: TextStyle(
                    fontSize: AppTheme.scaled(13, prefs),
                    color: AppTheme.textSecondary(context, prefs),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.dangerRed, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: _boot,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Retry'),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  width: 220,
                  child: LinearProgressIndicator(
                    color: accent,
                    backgroundColor: accent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _status,
                  style: TextStyle(
                    fontSize: AppTheme.scaled(12, prefs),
                    color: AppTheme.textSecondary(context, prefs),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

