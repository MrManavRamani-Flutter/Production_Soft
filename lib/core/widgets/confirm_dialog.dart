import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import 'shortcut_badge.dart';

/// Returns `true` when primary focus currently sits inside any Material button.
bool isButtonFocusActive() {
  var hit = false;
  FocusManager.instance.primaryFocus?.context?.visitAncestorElements((el) {
    if (el.widget is ButtonStyleButton || el.widget is IconButton) {
      hit = true;
      return false;
    }
    return true;
  });
  return hit;
}

/// Returns the ancestor [EditableText] holding primary focus, if any.
EditableText? activeEditableText() {
  EditableText? match;
  FocusManager.instance.primaryFocus?.context?.visitAncestorElements((el) {
    if (el.widget is EditableText) {
      match = el.widget as EditableText;
      return false;
    }
    return true;
  });
  return match;
}

/// Returns `true` when primary focus currently sits inside any [EditableText].
bool isEditableFocusActive() => activeEditableText() != null;

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  Color? confirmColor,
}) async {
  final btnBg = confirmColor ?? AppTheme.infoBlue;
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => Focus(
      autofocus: true,
      onKeyEvent: (_, ev) {
        if (ev is! KeyDownEvent) return KeyEventResult.ignored;
        if (ev.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(ctx).pop(false);
          return KeyEventResult.handled;
        }
        if (ev.logicalKey == LogicalKeyboardKey.enter ||
            ev.logicalKey == LogicalKeyboardKey.numpadEnter) {
          if (isButtonFocusActive()) {
            return KeyEventResult.ignored;
          }
          Navigator.of(ctx).pop(true);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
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
              backgroundColor: btnBg,
              foregroundColor: Colors.white,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(confirmLabel),
                const SizedBox(width: 6),
                ShortcutBadge('↵', inverted: true, color: btnBg),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  return res ?? false;
}

