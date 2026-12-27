import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/app_preferences.dart';
import '../../models/production_entry.dart';
import '../constants/app_strings.dart';
import 'calculation_engine.dart';
import 'date_parse_utils.dart';
import 'pdf_report_models.dart';
import 'production_analytics.dart';
import 'rankings_pdf_builder.dart';

export 'pdf_report_models.dart';

enum _PdfColId {
  srNo,
  stitchRank,
  amountRank,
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
                    pdfSafeText(config.headerTitle.isEmpty ? prefs.companyName : config.headerTitle),
                    style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                  ),
                  if (config.headerSubtitle.isNotEmpty)
                    pw.Text(pdfSafeText(config.headerSubtitle), style: const pw.TextStyle(fontSize: 8, color: PdfColors.white)),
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
          pw.Text(pdfSafeText('Filters: ${config.filterSummary}'), style: const pw.TextStyle(fontSize: 7.2, color: PdfColors.grey700)),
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
          pw.Text(pdfSafeText(config.footerLeft), style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
          pw.Text(
            pdfSafeText(
              config.footerRight.isEmpty
                  ? 'Page ${ctx.pageNumber} of ${ctx.pagesCount}'
                  : '${config.footerRight}  |  Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            ),
            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
          ),
        ],
      ),
    );
  }

  static List<RankedProductionRow> _rankAndFilterEntries(
    List<ProductionEntry> rawGroup,
    PdfReportConfig config,
    AppPreferences prefs,
    Map<String, int>? khataOrderMap,
  ) {
    final base = List<ProductionEntry>.from(rawGroup)
      ..sort((a, b) => ProductionAnalytics.compareEntryMachineAsc(a, b, khataOrder: khataOrderMap));
    final n = base.length;
    if (n == 0) return const [];

    final byStitch = List.generate(n, (i) => i)
      ..sort((ia, ib) {
        final a = base[ia];
        final b = base[ib];
        final brkCmp = (a.isBreakdown ? 1 : 0).compareTo(b.isBreakdown ? 1 : 0);
        if (brkCmp != 0) return brkCmp;
        final sCmp = b.totalStitch.compareTo(a.totalStitch);
        if (sCmp != 0) return sCmp;
        final aCmp = b.finalAmount.compareTo(a.finalAmount);
        if (aCmp != 0) return aCmp;
        return ia.compareTo(ib);
      });
    final stitchRanks = List<int>.filled(n, 0);
    for (var r = 0; r < n; r++) {
      stitchRanks[byStitch[r]] = r + 1;
    }

    final byAmount = List.generate(n, (i) => i)
      ..sort((ia, ib) {
        final a = base[ia];
        final b = base[ib];
        final brkCmp = (a.isBreakdown ? 1 : 0).compareTo(b.isBreakdown ? 1 : 0);
        if (brkCmp != 0) return brkCmp;
        final aCmp = b.finalAmount.compareTo(a.finalAmount);
        if (aCmp != 0) return aCmp;
        final sCmp = b.totalStitch.compareTo(a.totalStitch);
        if (sCmp != 0) return sCmp;
        return ia.compareTo(ib);
      });
    final amountRanks = List<int>.filled(n, 0);
    for (var r = 0; r < n; r++) {
      amountRanks[byAmount[r]] = r + 1;
    }

    final activeRows = base.where((e) => !e.isBreakdown).toList();
    final activeN = activeRows.isNotEmpty ? activeRows.length : n;
    final positiveAmts = activeRows.where((e) => e.finalAmount > 0).toList();
    final avgAmount = positiveAmts.isEmpty
        ? 0.0
        : positiveAmts.fold<double>(0.0, (s, e) => s + e.finalAmount) / positiveAmts.length;
    final maxStRank = switch (config.stitchFilter) {
      StitchFilterOption.top3 => 3,
      StitchFilterOption.top5 => 5,
      StitchFilterOption.top8 => 8,
      StitchFilterOption.top10 => 10,
      _ => 0,
    };
    final maxAmtRank = switch (config.amountFilter) {
      AmountFilterOption.top3 => 3,
      AmountFilterOption.top5 => 5,
      AmountFilterOption.top8 => 8,
      AmountFilterOption.top10 => 10,
      _ => 0,
    };

    final kept = <RankedProductionRow>[];
    for (var i = 0; i < n; i++) {
      final e = base[i];
      final stR = stitchRanks[i];
      final amtR = amountRanks[i];

      final tier = (!e.isBreakdown && !e.isSample && !e.isMeterMode && e.totalStitch > 0)
          ? PerformanceClassifier.classify(e.totalStitch, prefs.lowStitchThreshold)
          : null;
      final stitchOk = switch (config.stitchFilter) {
        StitchFilterOption.all => true,
        StitchFilterOption.topGreen => tier == PerformanceTier.top,
        StitchFilterOption.avgOrange => tier == PerformanceTier.average,
        StitchFilterOption.lowRed => tier == PerformanceTier.low,
        StitchFilterOption.top3 ||
        StitchFilterOption.top5 ||
        StitchFilterOption.top8 ||
        StitchFilterOption.top10 =>
          (activeRows.isEmpty || !e.isBreakdown) && stR <= maxStRank,
        StitchFilterOption.bottom5 => (activeRows.isEmpty || !e.isBreakdown) && stR > (activeN - 5).clamp(0, activeN),
        StitchFilterOption.nonZero => e.totalStitch > 0,
      };
      if (!stitchOk) continue;

      final amtOk = switch (config.amountFilter) {
        AmountFilterOption.all => true,
        AmountFilterOption.aboveAvg => !e.isBreakdown && e.finalAmount >= avgAmount && e.finalAmount > 0,
        AmountFilterOption.belowAvg => !e.isBreakdown && e.finalAmount < avgAmount,
        AmountFilterOption.top3 ||
        AmountFilterOption.top5 ||
        AmountFilterOption.top8 ||
        AmountFilterOption.top10 =>
          (activeRows.isEmpty || !e.isBreakdown) && amtR <= maxAmtRank,
        AmountFilterOption.bottom5 => (activeRows.isEmpty || !e.isBreakdown) && amtR > (activeN - 5).clamp(0, activeN),
        AmountFilterOption.nonZero => e.finalAmount > 0,
      };
      if (!amtOk) continue;

      kept.add((entry: e, baseIdx: i, stitchRank: stR, amountRank: amtR));
    }

    kept.sort((a, b) => switch (config.entrySortMode) {
          PdfEntrySortMode.machineAsc => a.baseIdx.compareTo(b.baseIdx),
          PdfEntrySortMode.stitchDesc => a.stitchRank.compareTo(b.stitchRank),
          PdfEntrySortMode.stitchAsc => b.stitchRank.compareTo(a.stitchRank),
          PdfEntrySortMode.amountDesc => a.amountRank.compareTo(b.amountRank),
          PdfEntrySortMode.amountAsc => b.amountRank.compareTo(a.amountRank),
        });
    return kept;
  }

  /// Groups entries by Khata (or single list), assigns per-Khata Stitch Rank (`#1..#N`)
  /// and Amount Rank (`#1..#N`), applies independent Stitch/Amount filters, and sorts
  /// rows according to [config.entrySortMode] (defaulting to Machine Ascending).
  static Map<String, List<RankedProductionRow>> prepareProductionGroups(
    List<ProductionEntry> rows,
    AppPreferences prefs,
    PdfReportConfig config,
  ) {
    final khataOrderMap = config.khataOrder.isEmpty
        ? null
        : <String, int>{
            for (var i = 0; i < config.khataOrder.length; i++) config.khataOrder[i].trim().toLowerCase(): i,
          };

    final rawGroups = <String, List<ProductionEntry>>{};
    if (config.khataWiseSeparate) {
      for (final e in rows) {
        rawGroups.putIfAbsent(e.khataName, () => []).add(e);
      }
      if (khataOrderMap != null && rawGroups.length > 1) {
        final orderedKeys = rawGroups.keys.toList()
          ..sort((a, b) {
            final ka = khataOrderMap[a.trim().toLowerCase()] ?? 9999;
            final kb = khataOrderMap[b.trim().toLowerCase()] ?? 9999;
            return ka != kb ? ka.compareTo(kb) : a.compareTo(b);
          });
        final sortedMap = <String, List<ProductionEntry>>{};
        for (final k in orderedKeys) {
          sortedMap[k] = rawGroups[k]!;
        }
        rawGroups
          ..clear()
          ..addAll(sortedMap);
      }
    } else {
      rawGroups['All Entries'] = rows;
    }

    final processed = <String, List<RankedProductionRow>>{};
    for (final entry in rawGroups.entries) {
      final ranked = _rankAndFilterEntries(entry.value, config, prefs, khataOrderMap);
      if (ranked.isNotEmpty) {
        processed[entry.key] = ranked;
      }
    }
    return processed;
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

    final processedGroups = prepareProductionGroups(rows, prefs, config);
    final rawCounts = <String, int>{};
    if (config.khataWiseSeparate) {
      for (final e in rows) {
        rawCounts[e.khataName] = (rawCounts[e.khataName] ?? 0) + 1;
      }
    } else {
      rawCounts['All Entries'] = rows.length;
    }
    final shownRows = [
      for (final grp in processedGroups.values)
        for (final r in grp) r.entry,
    ];

    final includeSampleTotals = config.sampleMode == 'Sample' || config.sampleMode == 'All';
    final countedRows = includeSampleTotals ? shownRows : shownRows.where((r) => !r.isSample).toList();
    final totalStitches = countedRows.fold<int>(0, (s, r) => s + r.totalStitch);
    final totalAmount = countedRows.fold<double>(0.0, (s, r) => s + r.finalAmount);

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
                pw.Text('Entries: ${shownRows.length} (${config.sampleMode}: ${countedRows.length})',
                    style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
                pw.Text('Order: ${config.entrySortMode.label}',
                    style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: accentPdf)),
                pw.Text('Total Stitch: ${numFmt.format(totalStitches)}',
                    style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold)),
                if (config.includeAmount)
                  pw.Text('Total Amount: Rs. ${amtFmt.format(totalAmount)}',
                      style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold, color: PdfColors.green800)),
                if (config.highlightLowStitch)
                  pw.Text('Low (< ${numFmt.format(prefs.lowStitchThreshold)}): Red',
                      style: const pw.TextStyle(fontSize: 7.0, color: PdfColors.red700)),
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
          if (processedGroups.isEmpty) {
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
          for (final entry in processedGroups.entries) {
            final kRanked = entry.value;
            final kCounted = includeSampleTotals
                ? kRanked
                : kRanked.where((r) => !r.entry.isSample).toList();
            final kStitch = kCounted.fold<int>(0, (s, r) => s + r.entry.totalStitch);
            final kAmount = kCounted.fold<double>(0.0, (s, r) => s + r.entry.finalAmount);
            final colCfg = config.khataColumns[entry.key] ?? config.defaultColumns;

            widgets.add(
              _buildTable(
                kRanked,
                prefs,
                config,
                colCfg,
                numFmt,
                amtFmt,
                accentPdf,
                khataTitle: config.khataWiseSeparate ? entry.key : null,
                khataTotalCount: rawCounts[entry.key] ?? kRanked.length,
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
      var filtered = RankingsPdfBuilder.filterOperators(
        input,
        stitchFilter: config.stitchFilter,
        amountFilter: config.amountFilter,
        lowStitchThreshold: prefs.lowStitchThreshold,
      );
      if (config.performanceFilter != null) {
        filtered = filtered
            .where((r) => PerformanceClassifier.classify(r.avgStitchPerDay, prefs.lowStitchThreshold) == config.performanceFilter)
            .toList();
      }
      return RankingsPdfBuilder.sortOperators(filtered, config.rankingMode, khataOrder: config.khataOrder);
    }

    final sourceList = config.machineWiseOperators ? report.machineOperatorRanks : report.operatorRanks;
    final allRows = prepareRows(sourceList);
    final hasRaw = rawEntries != null && rawEntries.isNotEmpty;
    final requestedGroup = config.rankingGroupBy.isNotEmpty
        ? config.rankingGroupBy
        : (config.khataWiseSeparate ? 'khata' : 'none');
    final effectiveGroup = hasRaw ? requestedGroup : 'none';

    final khataOrderMap = config.khataOrder.isEmpty
        ? null
        : <String, int>{
            for (var i = 0; i < config.khataOrder.length; i++) config.khataOrder[i].trim().toLowerCase(): i,
          };
    final sections = <({String? title, List<OperatorAttendanceRank> rows})>[];
    if (effectiveGroup == 'machine' && hasRaw) {
      final byMachine = <String, ({String khata, String machine, List<ProductionEntry> entries})>{};
      for (final e in rawEntries) {
        final k = e.khataName.trim();
        final m = e.machineNo.trim().toUpperCase();
        byMachine.putIfAbsent('$k::$m', () => (khata: k, machine: m, entries: [])).entries.add(e);
      }
      final keys = byMachine.keys.toList()
        ..sort((a, b) {
          final ma = byMachine[a]!;
          final mb = byMachine[b]!;
          if (khataOrderMap != null) {
            final ka = khataOrderMap[ma.khata.toLowerCase()] ?? 9999;
            final kb = khataOrderMap[mb.khata.toLowerCase()] ?? 9999;
            if (ka != kb) return ka.compareTo(kb);
          }
          final kCmp = ma.khata.toLowerCase().compareTo(mb.khata.toLowerCase());
          return kCmp != 0 ? kCmp : ProductionAnalytics.compareMachineNo(ma.machine, mb.machine);
        });
      for (final k in keys) {
        final grp = byMachine[k]!;
        final mReport = ProductionAnalytics.analyze(grp.entries, sampleMode: config.sampleMode);
        final mRows = prepareRows(config.machineWiseOperators ? mReport.machineOperatorRanks : mReport.operatorRanks);
        if (mRows.isNotEmpty) sections.add((title: 'MACHINE: ${grp.khata} - ${grp.machine}', rows: mRows));
      }
    } else if (effectiveGroup == 'khata' && hasRaw) {
      final byKhata = <String, List<ProductionEntry>>{};
      for (final e in rawEntries) {
        byKhata.putIfAbsent(e.khataName.trim(), () => []).add(e);
      }
      final keys = byKhata.keys.toList()
        ..sort((a, b) {
          if (khataOrderMap != null) {
            final ka = khataOrderMap[a.trim().toLowerCase()] ?? 9999;
            final kb = khataOrderMap[b.trim().toLowerCase()] ?? 9999;
            if (ka != kb) return ka.compareTo(kb);
          }
          return a.toLowerCase().compareTo(b.toLowerCase());
        });
      for (final k in keys) {
        final kReport = ProductionAnalytics.analyze(byKhata[k]!, sampleMode: config.sampleMode);
        final kRows = prepareRows(config.machineWiseOperators ? kReport.machineOperatorRanks : kReport.operatorRanks);
        if (kRows.isNotEmpty) sections.add((title: 'KHATA: $k', rows: kRows));
      }
    } else if (allRows.isNotEmpty) {
      sections.add((title: null, rows: allRows));
    }

    final summaryRows = [for (final s in sections) ...s.rows];
    final totalShifts = summaryRows.fold<int>(0, (s, r) => s + r.totalShifts);
    final totalStitch = summaryRows.fold<int>(0, (s, r) => s + r.totalStitch);
    final totalAmount = summaryRows.fold<double>(0.0, (s, r) => s + r.totalAmount);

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
                    pw.Expanded(
                      child: pw.Text(pdfSafeText('Period: ${report.periodLabel}'), style: pw.TextStyle(fontSize: 7.6, fontWeight: pw.FontWeight.bold)),
                    ),
                    pw.Text(pdfSafeText('Sort: ${config.rankingMode.label}${config.machineWiseOperators ? ' (Op + M.No)' : ''}'), style: pw.TextStyle(fontSize: 7.6, fontWeight: pw.FontWeight.bold, color: accentPdf)),
                    pw.SizedBox(width: 8),
                    pw.Text('${config.machineWiseOperators ? 'Op-Machine' : 'Ops'}: ${summaryRows.length} | Shifts: $totalShifts', style: pw.TextStyle(fontSize: 7.6, fontWeight: pw.FontWeight.bold)),
                    pw.SizedBox(width: 8),
                    pw.Text('Stitch: ${numFmt.format(totalStitch)}', style: pw.TextStyle(fontSize: 7.6, fontWeight: pw.FontWeight.bold)),
                    if (config.includeAmount) ...[
                      pw.SizedBox(width: 8),
                      pw.Text('Amt: Rs. ${amtFmt.format(totalAmount)}',
                          style: pw.TextStyle(fontSize: 7.6, fontWeight: pw.FontWeight.bold, color: PdfColors.green800)),
                    ],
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
        if (f.contains('rank')) ('rank', 'St.#', false),
        if (config.includeAmount && f.contains('amt_rank')) ('amt_rank', 'Amt.#', false),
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
                pdfSafeText('$sectionTitle (${rows.length} entries)'),
                style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: accentPdf),
              ),
            ),
          ],
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
            columnWidths: {
              for (int i = 0; i < cols.length; i++)
                i: pw.FlexColumnWidth(switch (cols[i].$1) {
                  'operator' => 2.1,
                  'khata' || 'machine' => 1.25,
                  'total_stitch' || 'stitch_day' || 'day_avg' || 'night_avg' || 'amount' => 1.45,
                  '#' || 'rank' || 'amt_rank' || 'perf' || 'day' || 'night' || 'off' => 0.75,
                  _ => 0.95,
                }),
            },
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
                        'rank' => '#${r.rank}',
                        'amt_rank' => '#${r.amountRank > 0 ? r.amountRank : (i + 1)}',
                        'perf' => tier.shortLabel,
                        'day_rank' => '#${r.dayAvgRank}',
                        'workday_rank' => '#${r.workingDayAvgRank}',
                        'operator' => pdfSafeText(r.operatorName),
                        'khata' => pdfSafeText(r.khataName.isEmpty ? '-' : r.khataName),
                        'machine' => pdfSafeText(r.machineNo.isEmpty ? '-' : r.machineNo),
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
                            color: c.$1 == 'perf' ? tierPdfColor : (c.$1 == 'amt_rank' ? PdfColors.green800 : PdfColors.black),
                            fontWeight: (c.$1 == 'perf' || c.$1 == 'rank' || c.$1 == 'amt_rank' || c.$1 == 'operator' || c.$1 == 'machine')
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

    final bodyWidgets = <pw.Widget>[
      for (final s in sections) ...[
        buildRankingTable(s.rows, sectionTitle: s.title),
        pw.SizedBox(height: 10),
      ],
    ];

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

  /// Returns the exact ordered column header labels for a Production Sheet table.
  static List<String> resolveProductionHeaders(
    List<ProductionEntry> rows,
    PdfReportConfig config, {
    PdfColumnConfig? colCfg,
  }) {
    return _resolveColumns(rows, config, colCfg ?? config.defaultColumns).map((c) => c.$2).toList();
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
      if (colCfg.showStitchRank) (_PdfColId.stitchRank, 'St.#', 0.9),
      if (config.includeAmount && colCfg.showAmountRank) (_PdfColId.amountRank, 'Amt.#', 0.95),
      (_PdfColId.date, AppStrings.colDate, 1.7),
      if (!config.khataWiseSeparate) (_PdfColId.khata, AppStrings.colKhata, 1.5),
      (_PdfColId.machine, AppStrings.colMachine, 1.05),
      (_PdfColId.shift, AppStrings.colShift, 0.95),
      (_PdfColId.operatorName, AppStrings.colOperator, 1.85),
      if (colCfg.showFrame) (_PdfColId.frame, AppStrings.colFrame, 0.95),
      if (colCfg.showTBreak) (_PdfColId.tBreak, AppStrings.colTBreak, 0.95),
      (_PdfColId.stitch, AppStrings.colStitch, 1.65),
      (_PdfColId.designNo, AppStrings.colDesignNo, 1.25),
      if (colCfg.showTime) (_PdfColId.time, AppStrings.colTime, 0.95),
      if (colCfg.showMeterSwitch) (_PdfColId.meterSwitch, AppStrings.colMeterSwitch, 0.85),
      if (showItem) (_PdfColId.item, AppStrings.colItem, 1.15),
      if (showMeter) (_PdfColId.meter, AppStrings.colMeter, 1.05),
      if (colCfg.showHeads) (_PdfColId.heads, AppStrings.colHeads, 0.85),
      if (colCfg.showRate) (_PdfColId.rate, AppStrings.colRate, 0.95),
      if (config.includeAmount) (_PdfColId.amount, AppStrings.colAmount, 1.6),
      if (colCfg.showOff) (_PdfColId.off, AppStrings.colOff, 0.8),
      if (colCfg.showSample) (_PdfColId.sample, AppStrings.colSample, 0.8),
      if (colCfg.showNotes) (_PdfColId.notes, AppStrings.colNotes, 1.75),
    ];
  }

  static pw.Widget _buildTable(
    List<RankedProductionRow> rankedRows,
    AppPreferences prefs,
    PdfReportConfig config,
    PdfColumnConfig colCfg,
    NumberFormat numFmt,
    NumberFormat amtFmt,
    PdfColor accentPdf, {
    String? khataTitle,
    int? khataTotalCount,
    int khataStitch = 0,
    double khataAmount = 0,
  }) {
    final rows = rankedRows.map((r) => r.entry).toList();
    final cols = _resolveColumns(rows, config, colCfg);

    pw.Widget cellText(String t, {pw.Alignment align = pw.Alignment.centerLeft, PdfColor? color, bool bold = false}) {
      return pw.Container(
        alignment: align,
        padding: const pw.EdgeInsets.symmetric(horizontal: 2.2, vertical: 2.2),
        child: pw.Text(
          pdfSafeText(t),
          style: pw.TextStyle(
            fontSize: 6.1,
            color: color ?? PdfColors.black,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      );
    }

    pw.Widget buildCell(
      _PdfColId id,
      RankedProductionRow item,
      int rowIdx,
      bool isLow,
    ) {
      final e = item.entry;
      return switch (id) {
        _PdfColId.srNo => cellText('${rowIdx + 1}', align: pw.Alignment.center),
        _PdfColId.stitchRank => cellText(
            '#${item.stitchRank}',
            align: pw.Alignment.center,
            bold: true,
            color: item.stitchRank <= 3 ? PdfColors.blue800 : PdfColors.blueGrey800,
          ),
        _PdfColId.amountRank => cellText(
            '#${item.amountRank}',
            align: pw.Alignment.center,
            bold: true,
            color: item.amountRank <= 3 ? PdfColors.green800 : PdfColors.blueGrey800,
          ),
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

    // Full-width Khata summary banner above the table avoids clipping even when columns change.
    final countText = khataTotalCount != null && khataTotalCount != rows.length
        ? '${rows.length}/$khataTotalCount entries'
        : '${rows.length} entries';

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        if (khataTitle != null)
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
            decoration: pw.BoxDecoration(
              color: PdfColors.blueGrey50,
              border: pw.Border.all(color: PdfColors.grey400, width: 0.4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  pdfSafeText('KHATA: $khataTitle ($countText)'),
                  style: pw.TextStyle(fontSize: 7.4, fontWeight: pw.FontWeight.bold, color: accentPdf),
                ),
                pw.Text(
                  config.includeAmount
                      ? 'Total Stitch: ${numFmt.format(khataStitch)}   |   Total Amount: Rs. ${amtFmt.format(khataAmount)}'
                      : 'Total Stitch: ${numFmt.format(khataStitch)}',
                  style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900),
                ),
              ],
            ),
          ),
        pw.Table(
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
                        padding: const pw.EdgeInsets.symmetric(horizontal: 1.8, vertical: 3),
                        alignment: pw.Alignment.center,
                        child: pw.Text(c.$2, style: pw.TextStyle(fontSize: 6.3, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                      ))
                  .toList(),
            ),
            for (var i = 0; i < rankedRows.length; i++)
              () {
                final item = rankedRows[i];
                final e = item.entry;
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
                  children: cols.map((c) => buildCell(c.$1, item, i, isLow)).toList(),
                );
              }(),
          ],
        ),
      ],
    );
  }
}
