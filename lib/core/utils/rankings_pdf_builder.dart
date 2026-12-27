import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/app_preferences.dart';
import 'pdf_report_models.dart';
import 'production_analytics.dart';

/// Ranking calculation modes selectable by the user on [RankingsScreen].
enum RankingCalcMode {
  totalStitch('Total Stitch'),
  totalAmount('Total Amount'),
  workDayAvg('WorkDay Avg'),
  dayAvg('Day Avg'),
  nightAvg('Night Avg'),
  totalShifts('Total Shifts'),
  machineAsc('Machine Asc');

  final String label;
  const RankingCalcMode(this.label);
}

/// Sort order options for Production Sheet PDF rows inside each Khata.
enum PdfEntrySortMode {
  machineAsc('Machine Asc'),
  stitchDesc('Stitch High-Low'),
  stitchAsc('Stitch Low-High'),
  amountDesc('Amount High-Low'),
  amountAsc('Amount Low-High');

  final String label;
  const PdfEntrySortMode(this.label);
}

/// Independent Stitch-wise filter for PDF reports.
enum StitchFilterOption {
  all('All'),
  topGreen('Top (Green)'),
  avgOrange('Avg (Orange)'),
  lowRed('Low (Red)'),
  top3('Top 3'),
  top5('Top 5'),
  top8('Top 8'),
  top10('Top 10'),
  bottom5('Bottom 5'),
  nonZero('Stitch > 0');

  final String label;
  const StitchFilterOption(this.label);
}

/// Independent Amount-wise filter for PDF reports.
enum AmountFilterOption {
  all('All'),
  aboveAvg('Above Avg'),
  belowAvg('Below Avg'),
  top3('Top 3'),
  top5('Top 5'),
  top8('Top 8'),
  top10('Top 10'),
  bottom5('Bottom 5'),
  nonZero('Amount > 0');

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
              pdfSafeText(sectionTitle),
              style: pw.TextStyle(fontSize: 9.2, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900),
            ),
          ),
        ],
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          columnWidths: {
            for (int i = 0; i < headers.length; i++)
              i: pw.FlexColumnWidth(
                headers[i] == 'Operator' || headers[i] == 'Khata' || headers[i] == 'Top Operator'
                    ? 2.2
                    : (headers[i].length > 8 ? 1.5 : 1.0),
              ),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
              repeat: true,
              children: List.generate(headers.length, (i) {
                return pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                  child: pw.Text(
                    pdfSafeText(headers[i]),
                    textAlign: rightAligns[i] ? pw.TextAlign.right : pw.TextAlign.left,
                    style: pw.TextStyle(fontSize: 8.0, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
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
                    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: pw.Text(
                      pdfSafeText(rows[r][c]),
                      textAlign: rightAligns[c] ? pw.TextAlign.right : pw.TextAlign.left,
                      style: pw.TextStyle(
                        fontSize: 7.8,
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
                pw.Expanded(
                  child: pw.Text(
                    pdfSafeText('${prefs.companyName} - $title'),
                    style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text(
                  pdfSafeText('Sort: ${calcMode.label}'),
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.blue700),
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
    RankingCalcMode mode, {
    List<String> khataOrder = const [],
  }) {
    final orderMap = khataOrder.isEmpty
        ? null
        : <String, int>{
            for (var i = 0; i < khataOrder.length; i++) khataOrder[i].trim().toLowerCase(): i,
          };
    final list = List<OperatorAttendanceRank>.from(input);
    list.sort((a, b) {
      if (mode == RankingCalcMode.machineAsc) {
        final ka = a.khataName.trim().toLowerCase();
        final kb = b.khataName.trim().toLowerCase();
        if (orderMap != null) {
          final oa = orderMap[ka] ?? 9999;
          final ob = orderMap[kb] ?? 9999;
          if (oa != ob) return oa.compareTo(ob);
        }
        final kCmp = ka.compareTo(kb);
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
    final positiveAmts = input.where((r) => r.totalAmount > 0).toList();
    final avgAmt = positiveAmts.isEmpty
        ? 0.0
        : positiveAmts.fold<double>(0.0, (s, r) => s + r.totalAmount) / positiveAmts.length;
    final activeCount = input.where((r) => r.totalShifts > 0).length;
    final effectiveN = activeCount > 0 ? activeCount : n;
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
          r.rank <= maxRankStitch && (activeCount == 0 || r.totalShifts > 0),
        StitchFilterOption.bottom5 => r.rank > (effectiveN - 5).clamp(0, effectiveN) && (activeCount == 0 || r.totalShifts > 0),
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
          r.amountRank <= maxRankAmt && (activeCount == 0 || r.totalShifts > 0),
        AmountFilterOption.bottom5 => r.amountRank > (effectiveN - 5).clamp(0, effectiveN) && (activeCount == 0 || r.totalShifts > 0),
        AmountFilterOption.nonZero => r.totalAmount > 0,
      };
      return amtOk;
    }).toList();
  }
}

