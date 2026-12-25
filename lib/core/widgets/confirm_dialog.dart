import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import 'shortcut_badge.dart';

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  Color? confirmColor,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): () => Navigator.of(ctx).pop(true),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): () => Navigator.of(ctx).pop(true),
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(ctx).pop(false),
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Cancel'),
                  SizedBox(width: 6),
                  ShortcutBadge('Esc'),
                ],
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: confirmColor ?? AppTheme.infoBlue,
                foregroundColor: Colors.white,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(confirmLabel),
                  const SizedBox(width: 6),
                  const ShortcutBadge('↵', inverted: true),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return res ?? false;
}

