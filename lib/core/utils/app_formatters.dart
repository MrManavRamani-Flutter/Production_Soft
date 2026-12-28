import 'package:intl/intl.dart';

/// Shared number & currency formatters to avoid repeated [NumberFormat] allocations.
abstract final class AppFormatters {
  static final NumberFormat intFmt = NumberFormat.decimalPattern('en_IN');
  static final NumberFormat amtFmt = NumberFormat('#,##,##0.00');

  static String formatInt(num value) => intFmt.format(value);
  static String formatAmount(num value) => amtFmt.format(value);
}

