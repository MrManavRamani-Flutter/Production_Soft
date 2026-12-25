import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/app_preferences.dart';
import '../../models/production_entry.dart';
import '../constants/app_strings.dart';
import 'calculation_engine.dart';
import 'date_parse_utils.dart';
import 'production_analytics.dart';
import 'rankings_pdf_builder.dart';

class PdfColumnConfig {
  final bool showFrame;
  final bool showTBreak;
  final bool showTime;
  final bool showMeterSwitch;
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

  Map<String, dynamic> toMap() => {
        'frame': showFrame,
        'tBreak': showTBreak,
        'time': showTime,
        'meterSwitch': showMeterSwitch,
        'item': showItem,
        'meter': showMeter,
        'heads': showHeads,
        'rate': showRate,
        'off': showOff,
        'sample': showSample,
        'notes': showNotes,
      };

  factory PdfColumnConfig.fromMap(Map<String, dynamic> m) => PdfColumnConfig(
        showFrame: m['frame'] as bool? ?? true,
        showTBreak: m['tBreak'] as bool? ?? true,
        showTime: m['time'] as bool? ?? true,
        showMeterSwitch: m['meterSwitch'] as bool? ?? false,
        showItem: m['item'] as bool? ?? true,
        showMeter: m['meter'] as bool? ?? true,
        showHeads: m['heads'] as bool? ?? true,
        showRate: m['rate'] as bool? ?? true,
        showOff: m['off'] as bool? ?? true,
        showSample: m['sample'] as bool? ?? true,
        showNotes: m['notes'] as bool? ?? true,
      );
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
  final bool includeAmount;
  final PdfColumnConfig defaultColumns;
  final Map<String, PdfColumnConfig> khataColumns;
  final RankingCalcMode rankingMode;
  final PerformanceTier? performanceFilter;
  final Set<String> rankingFields;
  final bool machineWiseOperators;
  final String rankingGroupBy; // 'none' | 'khata' | 'machine'
  final String sampleMode;

  static const Set<String> defaultRankingFields = {
    'rank',
    'perf',
    'operator',
    'khata',
    'machine',
    'working_days',
    'day',
    'night',
    'shifts',
    'off',
    'total_stitch',
    'stitch_day',
    'day_avg',
    'night_avg',
  };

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
    this.includeAmount = true,
    this.defaultColumns = const PdfColumnConfig(),
    this.khataColumns = const {},
    this.rankingMode = RankingCalcMode.totalStitch,
    this.performanceFilter,
    this.rankingFields = defaultRankingFields,
    this.machineWiseOperators = false,
    this.rankingGroupBy = '',
    this.sampleMode = 'Real',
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
  static PdfColor _accentColor(AppPreferences prefs) {
    return PdfColor.fromInt(
      int.tryParse('FF${prefs.accentColorHex.replaceFirst('#', '')}', radix: 16) ?? 0xFF2563EB,
    );
  }

  static pw.Widget _buildHeader(PdfReportConfig config, AppPreferences prefs, PdfColor accentPdf, pw.Widget? summaryWidget) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: pw.BoxDecoration(color: accentPdf, borderRadius: pw.BorderRadius.circular(3)),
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
                    pw.Text(config.headerSubtitle, style: const pw.TextStyle(fontSize: 8, color: PdfColors.white)),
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
          pw.Text('Filters: ${config.filterSummary}', style: const pw.TextStyle(fontSize: 7.2, color: PdfColors.grey700)),
        ],
        if (summaryWidget != null) ...[
          pw.SizedBox(height: 4),
          summaryWidget,
        ],
        pw.SizedBox(height: 6),
      ],
    );
  }

  static pw.Widget _buildFooter(PdfReportConfig config, pw.Context ctx) {
    return pw.Container(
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
    );
  }

  static Future<Uint8List> build({
    required List<ProductionEntry> rows,
    required AppPreferences prefs,
    required PdfReportConfig config,
  }) async {
    final doc = pw.Document();
    final numFmt = NumberFormat.decimalPattern('en_IN');
    final amtFmt = NumberFormat('#,##,##0.00');
    final accentPdf = _accentColor(prefs);

    final realRows = rows.where((r) => !r.isSample).toList();
    final totalStitches = realRows.fold<int>(0, (s, r) => s + r.totalStitch);
    final totalAmount = realRows.fold<double>(0.0, (s, r) => s + r.finalAmount);

    final Map<String, List<ProductionEntry>> groups;
    if (config.khataWiseSeparate) {
      groups = {};
      for (final e in rows) {
        groups.putIfAbsent(e.khataName, () => []).add(e);
      }
    } else {
      groups = {'All Entries': rows};
    }

    final summaryBar = config.showSummaryBar
        ? pw.Container(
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
                if (config.includeAmount)
                  pw.Text('Total Amount: Rs. ${amtFmt.format(totalAmount)}',
                      style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.green800)),
                if (config.highlightLowStitch)
                  pw.Text('Low Stitch (< ${numFmt.format(prefs.lowStitchThreshold)}): Highlighted Red',
                      style: const pw.TextStyle(fontSize: 7.2, color: PdfColors.red700)),
              ],
            ),
          )
        : null;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(18, 16, 18, 18),
        header: (ctx) => _buildHeader(config, prefs, accentPdf, summaryBar),
        footer: (ctx) => _buildFooter(config, ctx),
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

            widgets.add(
              _buildTable(
                kRows,
                prefs,
                config,
                colCfg,
                numFmt,
                amtFmt,
                accentPdf,
                khataTitle: config.khataWiseSeparate ? entry.key : null,
                khataStitch: kStitch,
                khataAmount: kAmount,
              ),
            );
            widgets.add(pw.SizedBox(height: 8));
          }
          return widgets;
        },
      ),
    );

    return doc.save();
  }

  /// Generates an Operator Ranking & Attendance PDF matching active filters,
  /// ranking calculation mode, Red/Orange/Green performance tiers, and optional Khata-wise tables.
  static Future<Uint8List> buildOperatorRanking({
    required ProductionAnalyticsReport report,
    required AppPreferences prefs,
    required PdfReportConfig config,
    List<ProductionEntry>? rawEntries,
  }) async {
    final doc = pw.Document();
    final numFmt = NumberFormat.decimalPattern('en_IN');
    final amtFmt = NumberFormat('#,##,##0.00');
    final accentPdf = _accentColor(prefs);

    List<OperatorAttendanceRank> prepareRows(List<OperatorAttendanceRank> input) {
      var sorted = RankingsPdfBuilder.sortOperators(input, config.rankingMode);
      if (config.performanceFilter != null) {
        sorted = sorted
            .where((r) => PerformanceClassifier.classify(r.avgStitchPerDay, prefs.lowStitchThreshold) == config.performanceFilter)
            .toList();
      }
      return sorted;
    }

    final sourceList = config.machineWiseOperators ? report.machineOperatorRanks : report.operatorRanks;
    final allRows = prepareRows(sourceList);
    final totalShifts = allRows.fold<int>(0, (s, r) => s + r.totalShifts);
    final totalStitch = allRows.fold<int>(0, (s, r) => s + r.totalStitch);
    final totalAmount = allRows.fold<double>(0.0, (s, r) => s + r.totalAmount);
    final effectiveGroup = config.rankingGroupBy.isNotEmpty
        ? config.rankingGroupBy
        : (config.khataWiseSeparate ? 'khata' : 'none');

    final summaryBar = config.showSummaryBar
        ? pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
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
                    pw.Text('Period: ${report.periodLabel}', style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
                    pw.Text('Ranked by: ${config.rankingMode.label}${config.machineWiseOperators ? ' (Op + M.No)' : ''}', style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold, color: accentPdf)),
                    pw.Text('${config.machineWiseOperators ? 'Op-Machine' : 'Operators'}: ${allRows.length} | Shifts: $totalShifts', style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
                    pw.Text('Total Stitch: ${numFmt.format(totalStitch)}', style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
                    if (config.includeAmount)
                      pw.Text('Amount: Rs. ${amtFmt.format(totalAmount)}',
                          style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold, color: PdfColors.green800)),
                  ],
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                'Guide: Stitch/Day = Total Stitch / Working Days  |  Day Avg = Day Stitch / Day Shifts  |  '
                'Perf: Green (TOP) >= ${numFmt.format(PerformanceClassifier.highThreshold(prefs.lowStitchThreshold))}, '
                'Orange (AVG) ${numFmt.format(prefs.lowStitchThreshold)}-${numFmt.format(PerformanceClassifier.highThreshold(prefs.lowStitchThreshold) - 1)}, '
                'Red (LOW) < ${numFmt.format(prefs.lowStitchThreshold)}',
                style: const pw.TextStyle(fontSize: 6.6, color: PdfColors.grey700),
              ),
            ],
          )
        : null;

    pw.Widget buildRankingTable(List<OperatorAttendanceRank> rows, {String? sectionTitle}) {
      final f = config.rankingFields;
      final showMachineCol = f.contains('machine') || config.machineWiseOperators;
      final showKhataCol = f.contains('khata') || config.machineWiseOperators;
      final cols = <(String, String, bool)>[
        ('#', '#', false),
        if (f.contains('rank')) ('rank', 'Rank', false),
        if (f.contains('perf')) ('perf', 'Perf', false),
        if (f.contains('day_rank')) ('day_rank', 'Day Rank', false),
        if (f.contains('workday_rank')) ('workday_rank', 'WorkDay Rank', false),
        ('operator', 'Operator', false),
        if (showKhataCol && effectiveGroup != 'khata' && effectiveGroup != 'machine') ('khata', 'Khata', false),
        if (showMachineCol && effectiveGroup != 'machine') ('machine', 'M.No', false),
        if (f.contains('working_days')) ('working_days', 'W.Days', false),
        if (f.contains('day')) ('day', 'Day', false),
        if (f.contains('night')) ('night', 'Night', false),
        if (f.contains('shifts')) ('shifts', 'Shifts', false),
        if (f.contains('off')) ('off', 'Off', false),
        if (f.contains('total_stitch')) ('total_stitch', 'Total Stitch', true),
        if (f.contains('stitch_day')) ('stitch_day', 'Stitch / Day', true),
        if (f.contains('day_avg')) ('day_avg', 'Day Avg', true),
        if (f.contains('night_avg')) ('night_avg', 'Night Avg', true),
        if (config.includeAmount) ('amount', 'Total Amount', true),
      ];

      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (sectionTitle != null) ...[
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              color: PdfColors.blueGrey50,
              child: pw.Text(
                '$sectionTitle (${rows.length} entries)',
                style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: accentPdf),
              ),
            ),
          ],
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
                repeat: true,
                children: cols
                    .map((c) => pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3.5),
                          child: pw.Text(
                            c.$2,
                            textAlign: c.$3 ? pw.TextAlign.right : pw.TextAlign.left,
                            style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                          ),
                        ))
                    .toList(),
              ),
              for (int i = 0; i < rows.length; i++)
                () {
                  final r = rows[i];
                  final tier = PerformanceClassifier.classify(r.avgStitchPerDay, prefs.lowStitchThreshold);
                  final rowBg = config.highlightLowStitch
                      ? switch (tier) {
                          PerformanceTier.top => PdfColors.green50,
                          PerformanceTier.average => PdfColors.orange50,
                          PerformanceTier.low => PdfColors.red50,
                        }
                      : (i.isOdd ? PdfColors.grey100 : PdfColors.white);
                  final tierPdfColor = switch (tier) {
                    PerformanceTier.top => PdfColors.green800,
                    PerformanceTier.average => PdfColors.orange800,
                    PerformanceTier.low => PdfColors.red800,
                  };

                  return pw.TableRow(
                    decoration: pw.BoxDecoration(color: rowBg),
                    children: cols.map((c) {
                      final val = switch (c.$1) {
                        '#' => '${i + 1}',
                        'rank' => '#${i + 1}',
                        'perf' => tier.shortLabel,
                        'day_rank' => '#${r.dayAvgRank}',
                        'workday_rank' => '#${r.workingDayAvgRank}',
                        'operator' => r.operatorName,
                        'khata' => r.khataName.isEmpty ? '-' : r.khataName,
                        'machine' => r.machineNo.isEmpty ? '-' : r.machineNo,
                        'working_days' => '${r.presentDays}',
                        'day' => '${r.dayShifts}',
                        'night' => '${r.nightShifts}',
                        'shifts' => '${r.totalShifts}',
                        'off' => '${r.offCount}',
                        'total_stitch' => numFmt.format(r.totalStitch),
                        'stitch_day' => numFmt.format(r.avgStitchPerDay.round()),
                        'day_avg' => numFmt.format(r.dayAvgStitch.round()),
                        'night_avg' => numFmt.format(r.nightAvgStitch.round()),
                        'amount' => 'Rs. ${amtFmt.format(r.totalAmount)}',
                        _ => '',
                      };
                      return pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2.8),
                        child: pw.Text(
                          val,
                          textAlign: c.$3 ? pw.TextAlign.right : pw.TextAlign.left,
                          style: pw.TextStyle(
                            fontSize: 6.7,
                            color: c.$1 == 'perf' ? tierPdfColor : PdfColors.black,
                            fontWeight: (c.$1 == 'perf' || c.$1 == 'rank' || c.$1 == 'operator' || c.$1 == 'machine')
                                ? pw.FontWeight.bold
                                : pw.FontWeight.normal,
                          ),
                        ),
                      );
                    }).toList(),
                  );
                }(),
            ],
          ),
        ],
      );
    }

    final bodyWidgets = <pw.Widget>[];
    if (effectiveGroup == 'machine' && rawEntries != null && rawEntries.isNotEmpty) {
      final byMachine = <String, List<ProductionEntry>>{};
      for (final e in rawEntries) {
        final key = '${e.khataName.trim()} • ${e.machineNo.trim().toUpperCase()}';
        byMachine.putIfAbsent(key, () => []).add(e);
      }
      final keys = byMachine.keys.toList()..sort();
      for (final k in keys) {
        final mReport = ProductionAnalytics.analyze(byMachine[k]!, sampleMode: config.sampleMode);
        final mRows = prepareRows(config.machineWiseOperators ? mReport.machineOperatorRanks : mReport.operatorRanks);
        if (mRows.isEmpty) continue;
        bodyWidgets.add(buildRankingTable(mRows, sectionTitle: 'MACHINE: $k'));
        bodyWidgets.add(pw.SizedBox(height: 10));
      }
    } else if (effectiveGroup == 'khata' && rawEntries != null && rawEntries.isNotEmpty) {
      final byKhata = <String, List<ProductionEntry>>{};
      for (final e in rawEntries) {
        byKhata.putIfAbsent(e.khataName, () => []).add(e);
      }
      for (final entry in byKhata.entries) {
        final kReport = ProductionAnalytics.analyze(entry.value, sampleMode: config.sampleMode);
        final kRows = prepareRows(config.machineWiseOperators ? kReport.machineOperatorRanks : kReport.operatorRanks);
        if (kRows.isEmpty) continue;
        bodyWidgets.add(buildRankingTable(kRows, sectionTitle: 'KHATA: ${entry.key}'));
        bodyWidgets.add(pw.SizedBox(height: 10));
      }
    } else if (allRows.isNotEmpty) {
      bodyWidgets.add(buildRankingTable(allRows));
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(18, 16, 18, 18),
        header: (ctx) => _buildHeader(config, prefs, accentPdf, summaryBar),
        footer: (ctx) => _buildFooter(config, ctx),
        build: (ctx) => bodyWidgets.isEmpty
            ? [pw.Center(child: pw.Padding(padding: const pw.EdgeInsets.all(24), child: pw.Text('No operator data matches the active filters.')))]
            : bodyWidgets,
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
      if (config.includeAmount) (_PdfColId.amount, AppStrings.colAmount, 1.7),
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
    NumberFormat amtFmt,
    PdfColor accentPdf, {
    String? khataTitle,
    int khataStitch = 0,
    double khataAmount = 0,
  }) {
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

    // Build repeating Khata Banner row inside the table so multi-page Khata tables always show Khata name on every page
    pw.TableRow? khataBannerRow;
    if (khataTitle != null) {
      khataBannerRow = pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.blueGrey50),
        repeat: true,
        children: [
          for (var cIdx = 0; cIdx < cols.length; cIdx++)
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 3),
              alignment: cIdx == cols.length - 1 ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
              child: switch (cIdx) {
                0 => pw.Text('KHATA:', style: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: accentPdf)),
                1 => pw.Text('$khataTitle (${rows.length})', style: pw.TextStyle(fontSize: 7.0, fontWeight: pw.FontWeight.bold, color: accentPdf)),
                var last when last == cols.length - 1 => pw.Text(
                    config.includeAmount
                        ? 'Stitch: ${numFmt.format(khataStitch)} | Rs. ${amtFmt.format(khataAmount)}'
                        : 'Stitch: ${numFmt.format(khataStitch)}',
                    style: pw.TextStyle(fontSize: 6.4, fontWeight: pw.FontWeight.bold),
                  ),
                _ => pw.SizedBox(),
              },
            ),
        ],
      );
    }

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
      columnWidths: {
        for (var i = 0; i < cols.length; i++) i: pw.FlexColumnWidth(cols[i].$3),
      },
      children: [
        if (khataBannerRow != null) khataBannerRow,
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
            final hasStitchPerf = config.highlightLowStitch &&
                !e.isBreakdown &&
                !e.isSample &&
                !e.isMeterMode &&
                e.totalStitch > 0;
            final tier = hasStitchPerf
                ? PerformanceClassifier.classify(e.totalStitch, prefs.lowStitchThreshold)
                : null;
            final isLow = tier == PerformanceTier.low;
            final rowBg = switch (tier) {
              PerformanceTier.low => PdfColors.red50,
              PerformanceTier.average => PdfColors.orange50,
              PerformanceTier.top => PdfColors.green50,
              null => (i.isOdd ? PdfColors.grey100 : PdfColors.white),
            };

            return pw.TableRow(
              decoration: pw.BoxDecoration(color: rowBg),
              children: cols.map((c) => buildCell(c.$1, e, i, isLow)).toList(),
            );
          }(),
      ],
    );
  }
}
