import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/app_preferences.dart';
import '../../models/production_entry.dart';
import '../constants/app_strings.dart';
import 'calculation_engine.dart';
import 'date_parse_utils.dart';

class PdfReportConfig {
  final String headerTitle;
  final String headerSubtitle;
  final String footerLeft;
  final String footerRight;
  final String filterSummary;
  final bool khataWiseSeparate;
  final bool highlightLowStitch;
  final bool showSummaryBar;

  const PdfReportConfig({
    required this.headerTitle,
    this.headerSubtitle = 'Production Pulse Report',
    this.footerLeft = 'Production Pulse | Precision Embroidery Management',
    this.footerRight = '',
    this.filterSummary = '',
    this.khataWiseSeparate = true,
    this.highlightLowStitch = true,
    this.showSummaryBar = true,
  });
}

abstract final class ProductionPdfBuilder {
  static Future<Uint8List> build({
    required List<ProductionEntry> rows,
    required AppPreferences prefs,
    required PdfReportConfig config,
  }) async {
    final doc = pw.Document();
    final numFmt = NumberFormat.decimalPattern('en_IN');
    final amtFmt = NumberFormat('#,##,##0.00');

    final realRows = rows.where((r) => !r.isSample).toList();
    final totalStitches = realRows.fold<int>(0, (s, r) => s + r.totalStitch);
    final totalAmount = realRows.fold<double>(0.0, (s, r) => s + r.finalAmount);

    final accentPdf = PdfColor.fromInt(
      int.tryParse('FF${prefs.accentColorHex.replaceFirst('#', '')}', radix: 16) ?? 0xFF2563EB,
    );

    // Group by Khata if requested
    final Map<String, List<ProductionEntry>> groups;
    if (config.khataWiseSeparate) {
      groups = {};
      for (final e in rows) {
        groups.putIfAbsent(e.khataName, () => []).add(e);
      }
    } else {
      groups = {'All Entries': rows};
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(18, 16, 18, 18),
        header: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: pw.BoxDecoration(
                color: accentPdf,
                borderRadius: pw.BorderRadius.circular(3),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        config.headerTitle.isEmpty ? prefs.companyName : config.headerTitle,
                        style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                      ),
                      if (config.headerSubtitle.isNotEmpty)
                        pw.Text(
                          config.headerSubtitle,
                          style: const pw.TextStyle(fontSize: 8, color: PdfColors.white),
                        ),
                    ],
                  ),
                  pw.Text(
                    'Generated: ${DateFormat('dd-MM-yyyy HH:mm').format(DateTime.now())}',
                    style: const pw.TextStyle(fontSize: 8, color: PdfColors.white),
                  ),
                ],
              ),
            ),
            if (config.filterSummary.isNotEmpty) ...[
              pw.SizedBox(height: 3),
              pw.Text(
                'Filters: ${config.filterSummary}',
                style: const pw.TextStyle(fontSize: 7.2, color: PdfColors.grey700),
              ),
            ],
            if (config.showSummaryBar) ...[
              pw.SizedBox(height: 4),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
                  borderRadius: pw.BorderRadius.circular(2),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Total Entries: ${rows.length} (Real: ${realRows.length})',
                        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                    pw.Text('Total Stitch: ${numFmt.format(totalStitches)}',
                        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                    pw.Text('Total Amount: Rs. ${amtFmt.format(totalAmount)}',
                        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.green800)),
                    if (config.highlightLowStitch)
                      pw.Text('Low Stitch (< ${numFmt.format(prefs.lowStitchThreshold)}): Highlighted Red',
                          style: const pw.TextStyle(fontSize: 7.2, color: PdfColors.red700)),
                  ],
                ),
              ),
            ],
            pw.SizedBox(height: 6),
          ],
        ),
        footer: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 4),
          decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: PdfColors.grey300, width: 0.5))),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(config.footerLeft, style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
              pw.Text(
                config.footerRight.isEmpty
                    ? 'Page ${ctx.pageNumber} of ${ctx.pagesCount}'
                    : '${config.footerRight}  |  Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
              ),
            ],
          ),
        ),
        build: (ctx) {
          if (rows.isEmpty) {
            return [
              pw.Center(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.all(24),
                  child: pw.Text('No entries match the active filters.', style: const pw.TextStyle(fontSize: 11)),
                ),
              ),
            ];
          }

          final widgets = <pw.Widget>[];
          for (final entry in groups.entries) {
            final kRows = entry.value;
            final kReal = kRows.where((r) => !r.isSample).toList();
            final kStitch = kReal.fold<int>(0, (s, r) => s + r.totalStitch);
            final kAmount = kReal.fold<double>(0.0, (s, r) => s + r.finalAmount);

            if (config.khataWiseSeparate) {
              widgets.add(
                pw.Container(
                  margin: const pw.EdgeInsets.only(top: 6, bottom: 3),
                  padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  color: PdfColors.blueGrey50,
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        '${entry.key} (${kRows.length} entries)',
                        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: accentPdf),
                      ),
                      pw.Text(
                        'Stitch: ${numFmt.format(kStitch)}   |   Amount: Rs. ${amtFmt.format(kAmount)}',
                        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              );
            }

            widgets.add(_buildKhataTable(kRows, prefs, config, numFmt));
            widgets.add(pw.SizedBox(height: 6));
          }
          return widgets;
        },
      ),
    );

    return doc.save();
  }

  static pw.Widget _buildKhataTable(
    List<ProductionEntry> rows,
    AppPreferences prefs,
    PdfReportConfig config,
    NumberFormat numFmt,
  ) {
    const headers = [
      AppStrings.colIndex,
      AppStrings.colDate,
      AppStrings.colMachine,
      AppStrings.colShift,
      AppStrings.colOperator,
      AppStrings.colFrame,
      AppStrings.colTBreak,
      AppStrings.colStitch,
      AppStrings.colDesignNo,
      AppStrings.colTime,
      AppStrings.colMeterSwitch,
      AppStrings.colItem,
      AppStrings.colMeter,
      AppStrings.colHeads,
      AppStrings.colRate,
      AppStrings.colAmount,
      AppStrings.colOff,
      AppStrings.colSample,
      AppStrings.colNotes,
    ];

    pw.Widget cellText(String t, {pw.Alignment align = pw.Alignment.centerLeft, PdfColor? color, bool bold = false}) {
      return pw.Container(
        alignment: align,
        padding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 2.2),
        child: pw.Text(
          t,
          style: pw.TextStyle(
            fontSize: 6.0,
            color: color ?? PdfColors.black,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      );
    }

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
      columnWidths: const {
        0: pw.FlexColumnWidth(0.7), // #
        1: pw.FlexColumnWidth(1.8), // Date
        2: pw.FlexColumnWidth(1.1), // M.No
        3: pw.FlexColumnWidth(1.0), // Shift
        4: pw.FlexColumnWidth(1.8), // Operator
        5: pw.FlexColumnWidth(1.0), // Frame
        6: pw.FlexColumnWidth(1.0), // T.Break
        7: pw.FlexColumnWidth(1.6), // Stitch
        8: pw.FlexColumnWidth(1.3), // D.No
        9: pw.FlexColumnWidth(1.0), // Time
        10: pw.FlexColumnWidth(0.9), // M/S
        11: pw.FlexColumnWidth(1.1), // Item
        12: pw.FlexColumnWidth(1.0), // Meter
        13: pw.FlexColumnWidth(0.9), // Heads
        14: pw.FlexColumnWidth(1.0), // Rate
        15: pw.FlexColumnWidth(1.6), // Amount
        16: pw.FlexColumnWidth(0.8), // Off
        17: pw.FlexColumnWidth(0.8), // Smp
        18: pw.FlexColumnWidth(1.8), // Notes
      },
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
          repeat: true,
          children: headers
              .map((h) => pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 3),
                    alignment: pw.Alignment.center,
                    child: pw.Text(h, style: pw.TextStyle(fontSize: 6.2, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                  ))
              .toList(),
        ),
        for (var i = 0; i < rows.length; i++)
          () {
            final e = rows[i];
            final isLow = config.highlightLowStitch &&
                !e.isBreakdown &&
                !e.isMeterMode &&
                e.totalStitch > 0 &&
                e.totalStitch < prefs.lowStitchThreshold;

            final rowBg = isLow
                ? PdfColors.red50
                : (i.isOdd ? PdfColors.grey100 : PdfColors.white);

            return pw.TableRow(
              decoration: pw.BoxDecoration(color: rowBg),
              children: [
                cellText('${i + 1}', align: pw.Alignment.center),
                cellText(DateParseUtils.formatDmy(e.date)),
                cellText(e.machineNo, align: pw.Alignment.center, bold: true),
                cellText(e.shift, align: pw.Alignment.center),
                cellText(e.operatorName),
                cellText(e.frame.isEmpty ? '-' : e.frame, align: pw.Alignment.center),
                cellText('${e.threadBreakCount}', align: pw.Alignment.center),
                pw.Container(
                  color: isLow ? PdfColors.red100 : null,
                  alignment: pw.Alignment.centerRight,
                  padding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 2.2),
                  child: pw.Text(
                    e.totalStitch > 0 ? numFmt.format(e.totalStitch) : '-',
                    style: pw.TextStyle(
                      fontSize: 6.0,
                      fontWeight: isLow ? pw.FontWeight.bold : pw.FontWeight.normal,
                      color: isLow ? PdfColors.red900 : PdfColors.black,
                    ),
                  ),
                ),
                cellText(e.designNo.isEmpty ? '-' : e.designNo, align: pw.Alignment.center),
                cellText(e.embTime, align: pw.Alignment.center),
                cellText(e.isMeterMode ? 'M' : 'S', align: pw.Alignment.center),
                cellText(e.itemType.isEmpty ? 'None' : e.itemType, align: pw.Alignment.center),
                cellText(e.meter > 0 ? e.meter.toStringAsFixed(1) : '-', align: pw.Alignment.centerRight),
                cellText('${e.heads}', align: pw.Alignment.center),
                cellText(CalculationEngine.formatRate(e.rate), align: pw.Alignment.centerRight),
                cellText(e.finalAmount.toStringAsFixed(2), align: pw.Alignment.centerRight, bold: true, color: PdfColors.green800),
                cellText(e.isBreakdown ? 'OFF' : '-', align: pw.Alignment.center, color: e.isBreakdown ? PdfColors.red700 : null),
                cellText(e.isSample ? 'SMP' : '-', align: pw.Alignment.center, color: e.isSample ? PdfColors.purple700 : null),
                cellText(e.notes.isEmpty ? '-' : e.notes),
              ],
            );
          }(),
      ],
    );
  }
}
