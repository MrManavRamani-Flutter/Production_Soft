import 'package:intl/intl.dart';

/// Flexible date parsing and formatting helper supporting DD-MM-YYYY, ISO, and shorthand inputs.
abstract final class DateParseUtils {
  static String formatDmy(DateTime d) => DateFormat('dd-MM-yyyy').format(d);
  static String formatIso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static DateTime? parseFlexible(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    if (s.contains('T')) {
      final iso = DateTime.tryParse(s);
      if (iso != null) return dateOnly(iso);
    }

    final sep = s.contains('-') ? '-' : (s.contains('/') ? '/' : null);
    if (sep != null) {
      final parts = s.split(sep).map((p) => p.trim()).toList();
      if (parts.length == 3) {
        final p0 = int.tryParse(parts[0]);
        final p1 = int.tryParse(parts[1]);
        final p2 = int.tryParse(parts[2]);
        if (p0 != null && p1 != null && p2 != null) {
          final int y;
          final int m;
          final int d;
          if (parts[0].length == 4) {
            y = p0;
            m = p1;
            d = p2;
          } else {
            d = p0;
            m = p1;
            y = p2 < 100 ? (2000 + p2) : p2;
          }
          if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
            final dt = DateTime(y, m, d);
            if (dt.year == y && dt.month == m && dt.day == d) return dt;
          }
        }
      }
    }

    final fallback = DateTime.tryParse(s);
    return fallback != null ? dateOnly(fallback) : null;
  }
}

