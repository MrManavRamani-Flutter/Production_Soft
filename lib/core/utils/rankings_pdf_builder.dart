import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/app_preferences.dart';
import 'pdf_report_models.dart';
import 'production_analytics.dart';

/// Ranking calculation modes selectable by the user on [RankingsScreen].
enum RankingCalcMode {
  totalStitch('Stitch Wise (High -> Low)'),
  totalAmount('Amount Wise (High -> Low)'),
  workDayAvg('Stitch / Working Day'),
  dayAvg('Day Shift Avg'),
  nightAvg('Night Shift Avg'),
  totalShifts('Total Shifts'),
  machineAsc('Machine Ascending (M-01 -> M-16)');

  final String label;
  const RankingCalcMode(this.label);
}

/// Sort order options for Production Sheet PDF rows inside each Khata.
enum PdfEntrySortMode {
  machineAsc('Machine Ascending (M-01 -> M-16)'),
  stitchDesc('Stitch Rank (#1 High -> Low)'),
  stitchAsc('Stitch (Low -> High)'),
  amountDesc('Amount Rank (#1 High -> Low)'),
  amountAsc('Amount (Low -> High)');

  final String label;
  const PdfEntrySortMode(this.label);
}

/// Independent Stitch-wise filter for PDF reports.
enum StitchFilterOption {
  all('All Stitch'),
  topGreen('Top (Green)'),
  avgOrange('Avg (Orange)'),
  lowRed('Low (Red)'),
  top3('Top 3 Stitch'),
  top5('Top 5 Stitch'),
  top8('Top 8 Stitch'),
  top10('Top 10 Stitch'),
  bottom5('Bottom 5 Stitch'),
  nonZero('Stitch > 0 Only');

  final String label;
  const StitchFilterOption(this.label);
}

/// Independent Amount-wise filter for PDF reports.
enum AmountFilterOption {
  all('All Amount'),
  aboveAvg('Above Avg Amount'),
  belowAvg('Below Avg Amount'),
  top3('Top 3 Amount'),
  top5('Top 5 Amount'),
  top8('Top 8 Amount'),
  top10('Top 10 Amount'),
  bottom5('Bottom 5 Amount'),
  nonZero('Amount > 0 Only');

  final String label;
  const AmountFilterOption(this.label);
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
  static pw.Widget _buildSectionTable({
    String? sectionTitle,
    required List<String> headers,
    required List<List<String>> rows,
    required List<bool> rightAligns,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        if (sectionTitle != null) ...[
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            color: PdfColors.blueGrey100,
            child: pw.Text(
              sectionTitle,
              style: pw.TextStyle(fontSize: 9.2, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900),
            ),
          ),
        ],
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
              repeat: true,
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
      ],
    );
  }

  static Future<Uint8List> build({
    required String title,
    required String periodLabel,
    required String filterSummary,
    required RankingCalcMode calcMode,
    required AppPreferences prefs,
    required List<String> headers,
    required List<List<String>> rows,
    required List<bool> rightAligns,
    List<({String title, List<List<String>> rows})>? sections,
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
                  pdfSafeText('${prefs.companyName} - $title'),
                  style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900),
                ),
                pw.Text(
                  pdfSafeText('Ranked by: ${calcMode.label}'),
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.blue700),
                ),
              ],
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              pdfSafeText('Period: $periodLabel   |   $filterSummary'),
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
          if (sections != null) {
            final nonEmpty = sections.where((s) => s.rows.isNotEmpty).toList();
            if (nonEmpty.isEmpty) {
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
              for (final s in nonEmpty) ...[
                _buildSectionTable(
                  sectionTitle: s.title,
                  headers: headers,
                  rows: s.rows,
                  rightAligns: rightAligns,
                ),
                pw.SizedBox(height: 10),
              ],
            ];
          }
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
            _buildSectionTable(
              headers: headers,
              rows: rows,
              rightAligns: rightAligns,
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
      if (mode == RankingCalcMode.machineAsc) {
        final kCmp = a.khataName.trim().toLowerCase().compareTo(b.khataName.trim().toLowerCase());
        if (kCmp != 0) return kCmp;
        final mCmp = ProductionAnalytics.compareMachineNo(a.machineNo, b.machineNo);
        if (mCmp != 0) return mCmp;
        final sCmp = b.totalStitch.compareTo(a.totalStitch);
        if (sCmp != 0) return sCmp;
        return a.operatorName.compareTo(b.operatorName);
      }
      final cmp = switch (mode) {
        RankingCalcMode.totalStitch => b.totalStitch.compareTo(a.totalStitch),
        RankingCalcMode.workDayAvg => b.avgStitchPerDay.compareTo(a.avgStitchPerDay),
        RankingCalcMode.dayAvg => b.dayAvgStitch.compareTo(a.dayAvgStitch),
        RankingCalcMode.nightAvg => b.nightAvgStitch.compareTo(a.nightAvgStitch),
        RankingCalcMode.totalAmount => b.totalAmount.compareTo(a.totalAmount),
        RankingCalcMode.totalShifts => b.totalShifts.compareTo(a.totalShifts),
        RankingCalcMode.machineAsc => 0,
      };
      if (cmp != 0) return cmp;
      return b.totalStitch.compareTo(a.totalStitch);
    });
    return list;
  }

  /// Applies independent [StitchFilterOption] and [AmountFilterOption] to operator ranks.
  static List<OperatorAttendanceRank> filterOperators(
    List<OperatorAttendanceRank> input, {
    required StitchFilterOption stitchFilter,
    required AmountFilterOption amountFilter,
    required int lowStitchThreshold,
  }) {
    if (input.isEmpty) return input;
    final n = input.length;
    final avgAmt = n == 0 ? 0.0 : input.fold<double>(0.0, (s, r) => s + r.totalAmount) / n;
    final maxRankStitch = switch (stitchFilter) {
      StitchFilterOption.top3 => 3,
      StitchFilterOption.top5 => 5,
      StitchFilterOption.top8 => 8,
      StitchFilterOption.top10 => 10,
      _ => 0,
    };
    final maxRankAmt = switch (amountFilter) {
      AmountFilterOption.top3 => 3,
      AmountFilterOption.top5 => 5,
      AmountFilterOption.top8 => 8,
      AmountFilterOption.top10 => 10,
      _ => 0,
    };

    return input.where((r) {
      final tier = PerformanceClassifier.classify(r.avgStitchPerDay, lowStitchThreshold);
      final stitchOk = switch (stitchFilter) {
        StitchFilterOption.all => true,
        StitchFilterOption.topGreen => tier == PerformanceTier.top,
        StitchFilterOption.avgOrange => tier == PerformanceTier.average,
        StitchFilterOption.lowRed => tier == PerformanceTier.low,
        StitchFilterOption.top3 ||
        StitchFilterOption.top5 ||
        StitchFilterOption.top8 ||
        StitchFilterOption.top10 =>
          r.rank <= maxRankStitch,
        StitchFilterOption.bottom5 => r.rank > (n - 5).clamp(0, n),
        StitchFilterOption.nonZero => r.totalStitch > 0,
      };
      if (!stitchOk) return false;

      final amtOk = switch (amountFilter) {
        AmountFilterOption.all => true,
        AmountFilterOption.aboveAvg => r.totalAmount >= avgAmt && r.totalAmount > 0,
        AmountFilterOption.belowAvg => r.totalAmount < avgAmt,
        AmountFilterOption.top3 ||
        AmountFilterOption.top5 ||
        AmountFilterOption.top8 ||
        AmountFilterOption.top10 =>
          r.amountRank <= maxRankAmt,
        AmountFilterOption.bottom5 => r.amountRank > (n - 5).clamp(0, n),
        AmountFilterOption.nonZero => r.totalAmount > 0,
      };
      return amtOk;
    }).toList();
  }
}

