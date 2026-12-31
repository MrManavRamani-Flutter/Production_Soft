import 'package:flutter/material.dart';

/// Reusable brand logo widget rendering the Production Pulse app icon
/// with crisp rounded corners and graceful fallback icon.
class AppLogoBadge extends StatelessWidget {
  final double size;
  final double borderRadius;
  final Color? fallbackColor;
  final bool showBorder;

  const AppLogoBadge({
    super.key,
    this.size = 36,
    this.borderRadius = 10,
    this.fallbackColor,
    this.showBorder = false,
  });

  @override
  Widget build(BuildContext context) {
    final badge = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.asset(
        'assets/icons/app_icon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: size,
          height: size,
          color: (fallbackColor ?? Theme.of(context).colorScheme.primary)
              .withValues(alpha: 0.16),
          child: Icon(
            Icons.show_chart_rounded,
            size: size * 0.62,
            color: fallbackColor ?? Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
    if (!showBorder) return badge;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius + 1),
        border: Border.all(
          color: (fallbackColor ?? Theme.of(context).colorScheme.primary)
              .withValues(alpha: 0.4),
          width: 1,
        ),
      ),
      child: badge,
    );
  }
}

