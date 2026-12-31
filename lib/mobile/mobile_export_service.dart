import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/utils/app_formatters.dart';
import '../core/utils/date_parse_utils.dart';
import '../core/utils/production_pdf_builder.dart';
import '../core/utils/rankings_pdf_builder.dart';
import '../models/app_preferences.dart';
import 'mobile_analytics.dart';

/// Generates, previews, and shares read-only PDF, Excel & WhatsApp summary reports from Mobile Viewer.
abstract final class MobileExportService {
  static Future<Uint8List> buildPdfBytes({
    required MobileSnapshot snapshot,
    required AppPreferences prefs,
    required bool includeAmount,
    String reportType = 'production', // production | operator | khata
  }) {
    final subtitle =
        '${DateParseUtils.formatDmy(snapshot.range.start)} to ${DateParseUtils.formatDmy(snapshot.range.end)}';
    if (reportType == 'operator') {
      final headers = <String>[
        '#',
        'Operator',
        'Days',
        'Day',
        'Night',
        'Shifts',
        'Avg Stitch',
        'Total Stitch',
        if (includeAmount) 'Amount',
      ];
      final rightAligns = <bool>[false, false, true, true, true, true, true, true, if (includeAmount) true];
      final rows = <List<String>>[
        for (int i = 0; i < snapshot.operatorStats.length; i++)
          () {
            final o = snapshot.operatorStats[i];
            return [
              '${i + 1}',
              o.operatorName,
              '${o.presentDays}',
              '${o.dayShifts}',
              '${o.nightShifts}',
              '${o.totalShifts}',
              AppFormatters.formatInt(o.avgStitch),
              AppFormatters.formatInt(o.totalStitch),
              if (includeAmount) '${prefs.currencySymbol}${AppFormatters.formatAmount(o.totalAmount)}',
            ];
          }(),
      ];
      return RankingsPdfBuilder.build(
        title: 'Operator Ranking (${snapshot.range.label})',
        periodLabel: subtitle,
        filterSummary: 'Operators: ${snapshot.operatorStats.length}',
        calcMode: RankingCalcMode.totalStitch,
        prefs: prefs,
        headers: headers,
        rows: rows,
        rightAligns: rightAligns,
      );
    }

    if (reportType == 'khata') {
      final headers = <String>[
        '#',
        'Khata',
        'Slots',
        'OFF',
        'Total Stitch',
        if (includeAmount) 'Amount',
      ];
      final rightAligns = <bool>[false, false, true, true, true, if (includeAmount) true];
      final rows = <List<String>>[
        for (int i = 0; i < snapshot.khataStats.length; i++)
          () {
            final k = snapshot.khataStats[i];
            return [
              '${i + 1}',
              k.khataName,
              '${k.entries}/${k.expectedSlots}',
              '${k.offCount}',
              AppFormatters.formatInt(k.totalStitch),
              if (includeAmount) '${prefs.currencySymbol}${AppFormatters.formatAmount(k.totalAmount)}',
            ];
          }(),
      ];
      return RankingsPdfBuilder.build(
        title: 'Khata Summary (${snapshot.range.label})',
        periodLabel: subtitle,
        filterSummary: 'Khatas: ${snapshot.khataStats.length}',
        calcMode: RankingCalcMode.totalStitch,
        prefs: prefs,
        headers: headers,
        rows: rows,
        rightAligns: rightAligns,
      );
    }

    final config = PdfReportConfig(
      includeAmount: includeAmount,
      headerTitle: 'Production Report (${snapshot.range.label})',
      headerSubtitle: subtitle,
    );
    return ProductionPdfBuilder.build(
      rows: snapshot.entries,
      prefs: prefs,
      config: config,
    );
  }

  static String buildWhatsAppSummary(MobileSnapshot snapshot, AppPreferences prefs) {
    final s = snapshot;
    final dateText = s.range.dayCount > 1
        ? '${DateParseUtils.formatDmy(s.range.start)} to ${DateParseUtils.formatDmy(s.range.end)}'
        : DateParseUtils.formatDmy(s.range.start);
    final buf = StringBuffer()
      ..writeln('*${prefs.companyName} — ${s.range.label} Production*')
      ..writeln('Date: $dateText')
      ..writeln('Total Stitch: ${AppFormatters.formatInt(s.totalStitch)}')
      ..writeln('Total Amount: ${prefs.currencySymbol}${AppFormatters.formatAmount(s.totalAmount)}')
      ..writeln('Day (${s.dayCount}): ${AppFormatters.formatInt(s.dayStitch)} | Night (${s.nightCount}): ${AppFormatters.formatInt(s.nightStitch)}')
      ..writeln('Capacity: ${s.entries.length}/${s.expectedSlots} (${(s.capacityRatio * 100).round()}%) | OFF: ${s.offCount}');
    if (s.khataStats.isNotEmpty) {
      buf.writeln('\n*Khata Breakdown:*');
      for (final k in s.khataStats) {
        buf.writeln('• ${k.khataName}: ${AppFormatters.formatInt(k.totalStitch)} (${prefs.currencySymbol}${AppFormatters.formatAmount(k.totalAmount)})');
      }
    }
    if (s.attentionRows.isNotEmpty) {
      buf.writeln('\n*Attention (${s.attentionRows.length}):*');
      for (final r in s.attentionRows.take(10)) {
        buf.writeln('• ${r.statusTag}: ${r.machine.khataName} ${r.machine.machineNo}');
      }
    }
    return buf.toString().trim();
  }

  static Future<void> shareWhatsAppSummary(MobileSnapshot snapshot, AppPreferences prefs) {
    return SharePlus.instance.share(
      ShareParams(
        text: buildWhatsAppSummary(snapshot, prefs),
        subject: 'Production Summary (${snapshot.range.label})',
      ),
    );
  }

  static Future<void> sharePdfReport({
    required MobileSnapshot snapshot,
    required AppPreferences prefs,
    required bool includeAmount,
  }) async {
    final bytes = await buildPdfBytes(
      snapshot: snapshot,
      prefs: prefs,
      includeAmount: includeAmount,
    );
    final dir = await getTemporaryDirectory();
    final tag = includeAmount ? 'with_amount' : 'no_amount';
    final path = p.join(dir.path, 'production_pulse_$tag.pdf');
    await File(path).writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        subject: 'Production Pulse Report (${snapshot.range.label})',
      ),
    );
  }

  static Future<void> shareExcelReport({
    required MobileSnapshot snapshot,
    required bool includeAmount,
  }) async {
    final excel = Excel.createExcel();
    final sheet = excel['Production'];
    final headers = <CellValue>[
      TextCellValue('Date'),
      TextCellValue('Khata'),
      TextCellValue('M.No'),
      TextCellValue('Shift'),
      TextCellValue('Operator'),
      TextCellValue('Design'),
      TextCellValue('Frame'),
      TextCellValue('T.Break'),
      TextCellValue('Stitch'),
      if (includeAmount) TextCellValue('Amount'),
      TextCellValue('Status'),
      TextCellValue('Notes'),
    ];
    sheet.appendRow(headers);

    for (final e in snapshot.entries) {
      sheet.appendRow([
        TextCellValue(DateParseUtils.formatDmy(e.date)),
        TextCellValue(e.khataName),
        TextCellValue(e.machineNo),
        TextCellValue(e.shift),
        TextCellValue(e.operatorName),
        TextCellValue(e.designNo),
        TextCellValue(e.frame),
        IntCellValue(e.threadBreakCount),
        IntCellValue(e.totalStitch),
        if (includeAmount) DoubleCellValue(e.finalAmount),
        TextCellValue(e.isBreakdown ? 'OFF' : (e.isSample ? 'SAMPLE' : 'OK')),
        TextCellValue(e.notes),
      ]);
    }

    final bytes = excel.encode();
    if (bytes == null) throw StateError('Unable to generate Excel workbook.');
    final dir = await getTemporaryDirectory();
    final path = p.join(dir.path, 'production_pulse_report.xlsx');
    await File(path).writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        subject: 'Production Pulse Excel (${snapshot.range.label})',
      ),
    );
  }
}
