import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Unified floating notification helper for Success, Warning, Error, and Info messages.
abstract final class AppSnackBar {
  static void showSuccess(BuildContext context, {required String message}) =>
      _show(context, message, AppTheme.successGreenDark, Icons.check_circle_rounded);

  static void showWarning(
    BuildContext context, {
    required String message,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) =>
      _show(
        context,
        message,
        AppTheme.warningAmber,
        Icons.warning_amber_rounded,
        duration: duration ?? const Duration(seconds: 4),
        actionLabel: actionLabel,
        onAction: onAction,
      );

  static void showError(
    BuildContext context, {
    required String message,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) =>
      _show(
        context,
        message,
        AppTheme.dangerRed,
        Icons.error_outline_rounded,
        duration: duration ?? const Duration(seconds: 6),
        actionLabel: actionLabel,
        onAction: onAction,
      );

  static void showInfo(BuildContext context, {required String message}) =>
      _show(context, message, AppTheme.infoBlue, Icons.info_outline_rounded);

  static void _show(
    BuildContext context,
    String message,
    Color bg,
    IconData icon, {
    Duration duration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final fg = AppTheme.contrastText(bg);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: bg,
        duration: duration,
        action: (actionLabel != null && onAction != null)
            ? SnackBarAction(
                label: actionLabel,
                textColor: fg,
                onPressed: onAction,
              )
            : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        content: Row(
          children: [
            Icon(icon, color: fg, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

