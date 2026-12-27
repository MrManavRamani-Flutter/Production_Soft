import 'package:flutter/services.dart';

/// Auto-formats time input into `HH:MM` as digits are typed (e.g. `1030` -> `10:30`).
class TimeColonFormatter extends TextInputFormatter {
  const TimeColonFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    final clamped = digits.length > 4 ? digits.substring(0, 4) : digits;

    // Allow clean backspacing across the colon
    if (newValue.text.length < oldValue.text.length &&
        oldValue.text.endsWith(':') &&
        !newValue.text.contains(':')) {
      final trimmed = clamped.isNotEmpty ? clamped.substring(0, clamped.length - 1) : '';
      return TextEditingValue(
        text: trimmed,
        selection: TextSelection.collapsed(offset: trimmed.length),
      );
    }

    final buffer = StringBuffer();
    for (int i = 0; i < clamped.length; i++) {
      if (i == 2) buffer.write(':');
      buffer.write(clamped[i]);
    }
    final formatted = buffer.toString();

    final selEnd = newValue.selection.end.clamp(0, newValue.text.length);
    final digitsBeforeCursor = newValue.text
        .substring(0, selEnd)
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length
        .clamp(0, clamped.length);
    var targetOffset = digitsBeforeCursor;
    if (digitsBeforeCursor > 2 || (digitsBeforeCursor == 2 && formatted.contains(':'))) {
      targetOffset += 1;
    }
    targetOffset = targetOffset.clamp(0, formatted.length);

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: targetOffset),
    );
  }
}

