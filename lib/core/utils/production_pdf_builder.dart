import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/app_preferences.dart';
import '../../models/production_entry.dart';
import '../constants/app_strings.dart';
import 'calculation_engine.dart';
import 'date_parse_utils.dart';

class PdfColumnConfig {
  final bool showFrame;
  final bool showTBreak;
  final bool showTime;
  final bool showMeterSwitch; // Off by default
  final bool showItem;
  final bool showMeter;
  final bool showHeads;
  final bool showRate;
  final bool showOff;
  final bool showSample;
  final bool showNotes;

  const PdfColumnConfig({
    this.showFrame = true,
    this.showTBreak = true,
    this.showTime = true,
    this.showMeterSwitch = false,
    this.showItem = true,
    this.showMeter = true,
    this.showHeads = true,
    this.showRate = true,
    this.showOff = true,
    this.showSample = true,
    this.showNotes = true,
  });

  PdfColumnConfig copyWith({
    bool? showFrame,
    bool? showTBreak,
    bool? showTime,
    bool? showMeterSwitch,
    bool? showItem,
    bool? showMeter,
    bool? showHeads,
    bool? showRate,
    bool? showOff,
    bool? showSample,
    bool? showNotes,
  }) {
    return PdfColumnConfig(
      showFrame: showFrame ?? this.showFrame,
      showTBreak: showTBreak ?? this.showTBreak,
      showTime: showTime ?? this.showTime,
      showMeterSwitch: showMeterSwitch ?? this.showMeterSwitch,
      showItem: showItem ?? this.showItem,
      showMeter: showMeter ?? this.showMeter,
      showHeads: showHeads ?? this.showHeads,
      showRate: showRate ?? this.showRate,
      showOff: showOff ?? this.showOff,
      showSample: showSample ?? this.showSample,
      showNotes: showNotes ?? this.showNotes,
    );
  }
}

class PdfReportConfig {
  final String headerTitle;
  final String headerSubtitle;
  final String footerLeft;
  final String footerRight;
  final String filterSummary;
  final bool khataWiseSeparate;
  final bool highlightLowStitch;
  final bool showSummaryBar;
  final bool autoHideEmptyItemMeter;
  final PdfColumnConfig defaultColumns;
  final Map<String, PdfColumnConfig> khataColumns;

  const PdfReportConfig({
    required this.headerTitle,
    this.headerSubtitle = 'Production Pulse Report',
    this.footerLeft = 'Production Pulse | Precision Embroidery Management',
    this.footerRight = '',
    this.filterSummary = '',
    this.khataWiseSeparate = true,
    this.highlightLowStitch = true,
    this.showSummaryBar = true,
    this.autoHideEmptyItemMeter = true,
    this.defaultColumns = const PdfColumnConfig(),
    this.khataColumns = const {},
  });
}

enum _PdfColId {
  srNo,
  date,
  khata,
  machine,
  shift,
  operatorName,
  frame,
  tBreak,
  stitch,
  designNo,
  time,
  meterSwitch,
  item,
  meter,
  heads,
  rate,
  amount,
  off,
  sample,
  notes,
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

            final colCfg = config.khataColumns[entry.key] ?? config.defaultColumns;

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

            widgets.add(_buildTable(kRows, prefs, config, colCfg, numFmt));
            widgets.add(pw.SizedBox(height: 6));
          }
          return widgets;
        },
      ),
    );

    return doc.save();
  }

  static List<(_PdfColId, String, double)> _resolveColumns(
    List<ProductionEntry> rows,
    PdfReportConfig config,
    PdfColumnConfig colCfg,
  ) {
    final hasAnyItem = rows.any((e) => e.itemType.trim().isNotEmpty && e.itemType.trim().toLowerCase() != 'none');
    final hasAnyMeter = rows.any((e) => e.meter > 0);

    final showItem = colCfg.showItem && (!config.autoHideEmptyItemMeter || hasAnyItem);
    final showMeter = colCfg.showMeter && (!config.autoHideEmptyItemMeter || hasAnyMeter);

    return [
      (_PdfColId.srNo, AppStrings.colIndex, 0.7),
      (_PdfColId.date, AppStrings.colDate, 1.8),
      if (!config.khataWiseSeparate) (_PdfColId.khata, AppStrings.colKhata, 1.6),
      (_PdfColId.machine, AppStrings.colMachine, 1.1),
      (_PdfColId.shift, AppStrings.colShift, 1.0),
      (_PdfColId.operatorName, AppStrings.colOperator, 1.9),
      if (colCfg.showFrame) (_PdfColId.frame, AppStrings.colFrame, 1.0),
      if (colCfg.showTBreak) (_PdfColId.tBreak, AppStrings.colTBreak, 1.0),
      (_PdfColId.stitch, AppStrings.colStitch, 1.7),
      (_PdfColId.designNo, AppStrings.colDesignNo, 1.3),
      if (colCfg.showTime) (_PdfColId.time, AppStrings.colTime, 1.0),
      if (colCfg.showMeterSwitch) (_PdfColId.meterSwitch, AppStrings.colMeterSwitch, 0.9),
      if (showItem) (_PdfColId.item, AppStrings.colItem, 1.2),
      if (showMeter) (_PdfColId.meter, AppStrings.colMeter, 1.1),
      if (colCfg.showHeads) (_PdfColId.heads, AppStrings.colHeads, 0.9),
      if (colCfg.showRate) (_PdfColId.rate, AppStrings.colRate, 1.0),
      (_PdfColId.amount, AppStrings.colAmount, 1.7),
      if (colCfg.showOff) (_PdfColId.off, AppStrings.colOff, 0.8),
      if (colCfg.showSample) (_PdfColId.sample, AppStrings.colSample, 0.8),
      if (colCfg.showNotes) (_PdfColId.notes, AppStrings.colNotes, 2.0),
    ];
  }

  static pw.Widget _buildTable(
    List<ProductionEntry> rows,
    AppPreferences prefs,
    PdfReportConfig config,
    PdfColumnConfig colCfg,
    NumberFormat numFmt,
  ) {
    final cols = _resolveColumns(rows, config, colCfg);

    pw.Widget cellText(String t, {pw.Alignment align = pw.Alignment.centerLeft, PdfColor? color, bool bold = false}) {
      return pw.Container(
        alignment: align,
        padding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 2.2),
        child: pw.Text(
          t,
          style: pw.TextStyle(
            fontSize: 6.2,
            color: color ?? PdfColors.black,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      );
    }

    pw.Widget buildCell(_PdfColId id, ProductionEntry e, int rowIdx, bool isLow) {
      return switch (id) {
        _PdfColId.srNo => cellText('${rowIdx + 1}', align: pw.Alignment.center),
        _PdfColId.date => cellText(DateParseUtils.formatDmy(e.date)),
        _PdfColId.khata => cellText(e.khataName, bold: true),
        _PdfColId.machine => cellText(e.machineNo, align: pw.Alignment.center, bold: true),
        _PdfColId.shift => cellText(e.shift, align: pw.Alignment.center),
        _PdfColId.operatorName => cellText(e.operatorName),
        _PdfColId.frame => cellText(e.frame.isEmpty ? '-' : e.frame, align: pw.Alignment.center),
        _PdfColId.tBreak => cellText('${e.threadBreakCount}', align: pw.Alignment.center),
        _PdfColId.stitch => pw.Container(
            color: isLow ? PdfColors.red100 : null,
            alignment: pw.Alignment.centerRight,
            padding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 2.2),
            child: pw.Text(
              e.totalStitch > 0 ? numFmt.format(e.totalStitch) : '-',
              style: pw.TextStyle(
                fontSize: 6.2,
                fontWeight: isLow ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: isLow ? PdfColors.red900 : PdfColors.black,
              ),
            ),
          ),
        _PdfColId.designNo => cellText(e.designNo.isEmpty ? '-' : e.designNo, align: pw.Alignment.center),
        _PdfColId.time => cellText(e.embTime, align: pw.Alignment.center),
        _PdfColId.meterSwitch => cellText(e.isMeterMode ? 'M' : 'S', align: pw.Alignment.center),
        _PdfColId.item => cellText(e.itemType.isEmpty ? 'None' : e.itemType, align: pw.Alignment.center),
        _PdfColId.meter => cellText(e.meter > 0 ? e.meter.toStringAsFixed(1) : '-', align: pw.Alignment.centerRight),
        _PdfColId.heads => cellText('${e.heads}', align: pw.Alignment.center),
        _PdfColId.rate => cellText(CalculationEngine.formatRate(e.rate), align: pw.Alignment.centerRight),
        _PdfColId.amount => cellText(e.finalAmount.toStringAsFixed(2), align: pw.Alignment.centerRight, bold: true, color: PdfColors.green800),
        _PdfColId.off => cellText(e.isBreakdown ? 'OFF' : '-', align: pw.Alignment.center, color: e.isBreakdown ? PdfColors.red700 : null),
        _PdfColId.sample => cellText(e.isSample ? 'SMP' : '-', align: pw.Alignment.center, color: e.isSample ? PdfColors.purple700 : null),
        _PdfColId.notes => cellText(e.notes.isEmpty ? '-' : e.notes),
      };
    }

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
      columnWidths: {
        for (var i = 0; i < cols.length; i++) i: pw.FlexColumnWidth(cols[i].$3),
      },
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
          repeat: true,
          children: cols
              .map((c) => pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 3),
                    alignment: pw.Alignment.center,
                    child: pw.Text(c.$2, style: pw.TextStyle(fontSize: 6.4, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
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
            final rowBg = isLow ? PdfColors.red50 : (i.isOdd ? PdfColors.grey100 : PdfColors.white);

            return pw.TableRow(
              decoration: pw.BoxDecoration(color: rowBg),
              children: cols.map((c) => buildCell(c.$1, e, i, isLow)).toList(),
            );
          }(),
      ],
    );
  }
}
