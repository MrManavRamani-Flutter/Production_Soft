import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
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

/// Prompts the user to confirm their login/master password before committing an update.
/// Returns `true` only when the entered password is valid; cancelling or failing leaves data unchanged.
Future<bool> showPasswordConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Update',
  Color? confirmColor,
  bool Function(String password)? verify,
}) async {
  bool Function(String) checker;
  if (verify != null) {
    checker = verify;
  } else {
    AuthProvider? auth;
    try {
      auth = context.read<AuthProvider>();
    } catch (_) {
      auth = null;
    }
    if (auth == null) return false;
    final authRef = auth;
    checker = authRef.verifyPassword;
  }
  final res = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PasswordConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      confirmColor: confirmColor ?? AppTheme.infoBlue,
      verify: checker,
    ),
  );
  return res ?? false;
}

class _PasswordConfirmDialog extends StatefulWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final Color confirmColor;
  final bool Function(String password) verify;

  const _PasswordConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.confirmColor,
    required this.verify,
  });

  @override
  State<_PasswordConfirmDialog> createState() => _PasswordConfirmDialogState();
}

class _PasswordConfirmDialogState extends State<_PasswordConfirmDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final entered = _passCtrl.text.trim();
    if (entered.isEmpty) {
      setState(() => _error = 'Please enter password to confirm.');
      return;
    }
    if (!widget.verify(entered)) {
      setState(() => _error = 'Incorrect password. Update cancelled.');
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(false),
      },
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.lock_outline_rounded, size: 20, color: widget.confirmColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.message),
              const SizedBox(height: 12),
              TextField(
                controller: _passCtrl,
                autofocus: true,
                obscureText: _obscure,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Confirm Password',
                  hintText: 'Enter password',
                  errorText: _error,
                  isDense: true,
                  prefixIcon: const Icon(Icons.key_rounded, size: 18),
                  suffixIcon: IconButton(
                    icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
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
            onPressed: _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.confirmColor,
              foregroundColor: Colors.white,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.confirmLabel),
                const SizedBox(width: 6),
                ShortcutBadge('↵', inverted: true, color: widget.confirmColor),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

