import '../../models/production_entry.dart';
import 'production_analytics.dart';
import 'rankings_pdf_builder.dart';

/// Which ranking columns appear right after Index (`#`) in PDF exports.
enum PdfRankingDisplay {
  both('Both Ranks (St.# & Amt.#)'),
  stitchOnly('Stitch Rank Only (St.#)'),
  amountOnly('Amount Rank Only (Amt.#)'),
  none('No Ranking (Hide)');

  final String label;
  const PdfRankingDisplay(this.label);

  bool get showStitch => this == both || this == stitchOnly;
  bool get showAmount => this == both || this == amountOnly;

  static PdfRankingDisplay fromFlags({required bool stitch, required bool amount}) {
    if (stitch && amount) return PdfRankingDisplay.both;
    if (stitch) return PdfRankingDisplay.stitchOnly;
    if (amount) return PdfRankingDisplay.amountOnly;
    return PdfRankingDisplay.none;
  }
}

/// Replaces Unicode punctuation unsupported by built-in PDF Helvetica fonts.
String pdfSafeText(String input) {
  return input
      .replaceAll('•', '|')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll('→', '->')
      .replaceAll('≥', '>=')
      .replaceAll('₹', 'Rs.');
}

/// Per-table column visibility configuration for Production Sheet PDFs.
class PdfColumnConfig {
  final bool showStitchRank;
  final bool showAmountRank;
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
    this.showStitchRank = true,
    this.showAmountRank = true,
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
    bool? showStitchRank,
    bool? showAmountRank,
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
      showStitchRank: showStitchRank ?? this.showStitchRank,
      showAmountRank: showAmountRank ?? this.showAmountRank,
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
        'stitchRank': showStitchRank,
        'amountRank': showAmountRank,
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
        showStitchRank: m['stitchRank'] as bool? ?? true,
        showAmountRank: m['amountRank'] as bool? ?? true,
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

/// Complete report, filter, ranking, and styling configuration for PDF generation.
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
  final PdfEntrySortMode entrySortMode;
  final StitchFilterOption stitchFilter;
  final AmountFilterOption amountFilter;
  final List<String> khataOrder;

  static const Set<String> defaultRankingFields = {
    'rank',
    'amt_rank',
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
    this.entrySortMode = PdfEntrySortMode.machineAsc,
    this.stitchFilter = StitchFilterOption.all,
    this.amountFilter = AmountFilterOption.all,
    this.khataOrder = const [],
  });
}

/// Entry paired with its deterministic Khata-level Stitch and Amount ranks.
typedef RankedProductionRow = ({
  ProductionEntry entry,
  int baseIdx,
  int stitchRank,
  int amountRank,
});

