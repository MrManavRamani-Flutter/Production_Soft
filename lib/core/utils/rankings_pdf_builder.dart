import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/app_preferences.dart';
import 'production_analytics.dart';

/// Ranking calculation modes selectable by the user on [RankingsScreen].
enum RankingCalcMode {
  totalStitch('Total Stitch'),
  workDayAvg('Stitch / Working Day'),
  dayAvg('Day Shift Avg'),
  nightAvg('Night Shift Avg'),
  totalAmount('Total Amount'),
  totalShifts('Total Shifts');

  final String label;
  const RankingCalcMode(this.label);
}

/// Column descriptor for [RankingsScreen] and [RankingsPdfBuilder].
class RankingColumnSpec {
  final String id;
  final String label;
  final int flex;
  final bool rightAlign;
  final bool centerAlign;
  final bool locked;

  const RankingColumnSpec({
    required this.id,
    required this.label,
    required this.flex,
    this.rightAlign = false,
    this.centerAlign = false,
    this.locked = false,
  });
}

/// Generates clean, filter-aware Rankings & Attendance PDFs matching the user's
/// selected ranking calculation mode and chosen columns.
abstract final class RankingsPdfBuilder {
  static Future<Uint8List> build({
    required String title,
    required String periodLabel,
    required String filterSummary,
    required RankingCalcMode calcMode,
    required AppPreferences prefs,
    required List<String> headers,
    required List<List<String>> rows,
    required List<bool> rightAligns,
  }) async {
    final doc = pw.Document();
    final stamp = DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now());

    doc.addPage(
      pw.MultiPage(
        pageFormat: headers.length > 7 ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(22),
        header: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  '${prefs.companyName} — $title',
                  style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900),
                ),
                pw.Text(
                  'Ranked by: ${calcMode.label}',
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.blue700),
                ),
              ],
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              'Period: $periodLabel   •   $filterSummary',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 8),
          ],
        ),
        footer: (ctx) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Generated: $stamp', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
            pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
          ],
        ),
        build: (ctx) {
          if (rows.isEmpty) {
            return [
              pw.Center(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.all(32),
                  child: pw.Text('No ranking records match the selected filters.', style: const pw.TextStyle(fontSize: 12)),
                ),
              ),
            ];
          }
          return [
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
                  children: List.generate(headers.length, (i) {
                    return pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                      child: pw.Text(
                        headers[i],
                        textAlign: rightAligns[i] ? pw.TextAlign.right : pw.TextAlign.left,
                        style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                      ),
                    );
                  }),
                ),
                for (int r = 0; r < rows.length; r++)
                  pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: r == 0
                          ? PdfColors.amber50
                          : (r.isOdd ? PdfColors.grey100 : PdfColors.white),
                    ),
                    children: List.generate(rows[r].length, (c) {
                      return pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4.5),
                        child: pw.Text(
                          rows[r][c],
                          textAlign: rightAligns[c] ? pw.TextAlign.right : pw.TextAlign.left,
                          style: pw.TextStyle(
                            fontSize: 8.2,
                            fontWeight: c == 0 ? pw.FontWeight.bold : pw.FontWeight.normal,
                          ),
                        ),
                      );
                    }),
                  ),
              ],
            ),
          ];
        },
      ),
    );
    return doc.save();
  }

  /// Sorts operator ranks according to the user's chosen [RankingCalcMode].
  static List<OperatorAttendanceRank> sortOperators(
    List<OperatorAttendanceRank> input,
    RankingCalcMode mode,
  ) {
    final list = List<OperatorAttendanceRank>.from(input);
    list.sort((a, b) {
      final cmp = switch (mode) {
        RankingCalcMode.totalStitch => b.totalStitch.compareTo(a.totalStitch),
        RankingCalcMode.workDayAvg => b.avgStitchPerDay.compareTo(a.avgStitchPerDay),
        RankingCalcMode.dayAvg => b.dayAvgStitch.compareTo(a.dayAvgStitch),
        RankingCalcMode.nightAvg => b.nightAvgStitch.compareTo(a.nightAvgStitch),
        RankingCalcMode.totalAmount => b.totalAmount.compareTo(a.totalAmount),
        RankingCalcMode.totalShifts => b.totalShifts.compareTo(a.totalShifts),
      };
      if (cmp != 0) return cmp;
      return b.totalStitch.compareTo(a.totalStitch);
    });
    return list;
  }
}

