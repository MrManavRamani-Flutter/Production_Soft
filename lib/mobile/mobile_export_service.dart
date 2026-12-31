import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/utils/date_parse_utils.dart';
import '../core/utils/production_pdf_builder.dart';
import '../models/app_preferences.dart';
import 'mobile_analytics.dart';

/// Generates, previews, and shares read-only PDF & Excel reports from Mobile Viewer.
abstract final class MobileExportService {
  static Future<Uint8List> buildPdfBytes({
    required MobileSnapshot snapshot,
    required AppPreferences prefs,
    required bool includeAmount,
  }) {
    final config = PdfReportConfig(
      includeAmount: includeAmount,
      headerTitle: 'Production Report (${snapshot.range.label})',
      headerSubtitle:
          '${DateParseUtils.formatDmy(snapshot.range.start)} to ${DateParseUtils.formatDmy(snapshot.range.end)}',
    );
    return ProductionPdfBuilder.build(
      rows: snapshot.entries,
      prefs: prefs,
      config: config,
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
