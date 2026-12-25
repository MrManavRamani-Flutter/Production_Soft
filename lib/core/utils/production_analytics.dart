import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/production_entry.dart';
import '../theme/app_theme.dart';
import 'date_parse_utils.dart';

/// Performance classification for operators and production rows.
enum PerformanceTier {
  top('TOP', 'Top (Green)'),
  average('AVG', 'Average (Orange)'),
  low('LOW', 'Low (Red)');

  final String shortLabel;
  final String filterLabel;
  const PerformanceTier(this.shortLabel, this.filterLabel);

  Color get color => switch (this) {
        PerformanceTier.top => AppTheme.successGreen,
        PerformanceTier.average => AppTheme.warningAmber,
        PerformanceTier.low => AppTheme.dangerRed,
      };
}

abstract final class PerformanceClassifier {
  static int highThreshold(int lowThreshold) => (lowThreshold * 1.5).round();

  static PerformanceTier classify(num stitch, int lowThreshold) {
    if (stitch < lowThreshold) return PerformanceTier.low;
    if (stitch < highThreshold(lowThreshold)) return PerformanceTier.average;
    return PerformanceTier.top;
  }

  static String legendText(int lowThreshold) {
    final fmt = NumberFormat.decimalPattern('en_IN');
    return 'Performance: Green (Top) ≥ ${fmt.format(highThreshold(lowThreshold))}  •  Orange (Avg) ${fmt.format(lowThreshold)}–${fmt.format(highThreshold(lowThreshold) - 1)}  •  Red (Low) < ${fmt.format(lowThreshold)}';
  }
}

class OperatorAttendanceRank {
  final int rank;
  final int avgRank;
  final int dayAvgRank;
  final int workingDayAvgRank;
  final String operatorName;
  final int presentDays;
  final int dayShifts;
  final int nightShifts;
  final int totalShifts;
  final int offCount;
  final int totalStitch;
  final int dayStitch;
  final int nightStitch;
  final double avgStitch;
  final double avgStitchPerDay;
  final double dayAvgStitch;
  final double nightAvgStitch;
  final double totalAmount;

  const OperatorAttendanceRank({
    required this.rank,
    required this.avgRank,
    required this.dayAvgRank,
    required this.workingDayAvgRank,
    required this.operatorName,
    required this.presentDays,
    required this.dayShifts,
    required this.nightShifts,
    required this.totalShifts,
    required this.offCount,
    required this.totalStitch,
    required this.dayStitch,
    required this.nightStitch,
    required this.avgStitch,
    required this.avgStitchPerDay,
    required this.dayAvgStitch,
    required this.nightAvgStitch,
    required this.totalAmount,
  });
}

class ShiftSummary {
  final int rank;
  final String shift;
  final int entries;
  final int offCount;
  final int totalStitch;
  final double avgStitch;
  final double totalAmount;
  final String topOperator;

  const ShiftSummary({
    required this.rank,
    required this.shift,
    required this.entries,
    required this.offCount,
    required this.totalStitch,
    required this.avgStitch,
    required this.totalAmount,
    required this.topOperator,
  });
}

class KhataRank {
  final int rank;
  final int avgRank;
  final String khataName;
  final int entries;
  final int offCount;
  final int totalStitch;
  final double avgStitch;
  final double totalAmount;

  const KhataRank({
    required this.rank,
    required this.avgRank,
    required this.khataName,
    required this.entries,
    required this.offCount,
    required this.totalStitch,
    required this.avgStitch,
    required this.totalAmount,
  });
}

class MachineRank {
  final int rank;
  final int avgRank;
  final String khataName;
  final String machineNo;
  final int entries;
  final int totalStitch;
  final double avgStitch;
  final double totalAmount;

  const MachineRank({
    required this.rank,
    required this.avgRank,
    required this.khataName,
    required this.machineNo,
    required this.entries,
    required this.totalStitch,
    required this.avgStitch,
    required this.totalAmount,
  });
}

class ProductionAnalyticsReport {
  final String periodLabel;
  final List<OperatorAttendanceRank> operatorRanks;
  final List<ShiftSummary> shiftRanks;
  final List<KhataRank> khataRanks;
  final List<MachineRank> machineRanks;
  final double overallAvgStitch;

  const ProductionAnalyticsReport({
    required this.periodLabel,
    required this.operatorRanks,
    required this.shiftRanks,
    required this.khataRanks,
    required this.machineRanks,
    required this.overallAvgStitch,
  });
}

abstract final class ProductionAnalytics {
  static ProductionAnalyticsReport analyze(
    List<ProductionEntry> entries, {
    List<String> knownOperators = const [],
    String sampleMode = 'Real',
  }) {
    final real = switch (sampleMode) {
      'Sample' => entries.where((e) => e.isSample).toList(),
      'All' => entries.toList(),
      _ => entries.where((e) => !e.isSample).toList(),
    };
    final periodLabel = _detectPeriod(real);

    // Overall average stitch (non-breakdown)
    final activeEntries = real.where((e) => !e.isBreakdown && e.totalStitch > 0).toList();
    final overallTotalStitch = activeEntries.fold<int>(0, (s, e) => s + e.totalStitch);
    final overallAvgStitch = activeEntries.isEmpty ? 0.0 : overallTotalStitch / activeEntries.length;

    // 1. Operator Attendance & Ranking
    final opMap = <String, _OpAcc>{};
    for (final op in knownOperators) {
      final clean = op.trim();
      if (clean.isNotEmpty && clean.toLowerCase() != 'none') {
        opMap.putIfAbsent(clean.toUpperCase(), () => _OpAcc(clean));
      }
    }
    for (final e in real) {
      final name = e.operatorName.trim();
      if (name.isEmpty || name.toLowerCase() == 'none') continue;
      final acc = opMap.putIfAbsent(name.toUpperCase(), () => _OpAcc(name));
      if (e.isBreakdown) {
        acc.offCount++;
      } else {
        acc.dates.add(DateParseUtils.formatIso(e.date));
        if (e.shift.toLowerCase() == 'day') {
          acc.dayShifts++;
          acc.dayStitch += e.totalStitch;
        } else {
          acc.nightShifts++;
          acc.nightStitch += e.totalStitch;
        }
        acc.totalStitch += e.totalStitch;
        acc.totalAmount += e.finalAmount;
      }
    }

    final opList = opMap.values
        .where((a) => a.totalShifts > 0 || a.offCount > 0 || knownOperators.isNotEmpty)
        .toList();

    // Compute avgRank, dayAvgRank, workingDayAvgRank
    final byAvg = [...opList]..sort((a, b) => b.avgStitch.compareTo(a.avgStitch));
    final avgRankMap = <String, int>{
      for (var i = 0; i < byAvg.length; i++) byAvg[i].name.toUpperCase(): i + 1,
    };
    final byDayAvg = [...opList]..sort((a, b) => b.dayAvgStitch.compareTo(a.dayAvgStitch));
    final dayAvgRankMap = <String, int>{
      for (var i = 0; i < byDayAvg.length; i++) byDayAvg[i].name.toUpperCase(): i + 1,
    };
    final byWorkDayAvg = [...opList]..sort((a, b) => b.avgStitchPerDay.compareTo(a.avgStitchPerDay));
    final workDayAvgRankMap = <String, int>{
      for (var i = 0; i < byWorkDayAvg.length; i++) byWorkDayAvg[i].name.toUpperCase(): i + 1,
    };

    // Sort by totalStitch desc for main rank
    opList.sort((a, b) => b.totalStitch.compareTo(a.totalStitch));
    final operatorRanks = <OperatorAttendanceRank>[
      for (var i = 0; i < opList.length; i++)
        OperatorAttendanceRank(
          rank: i + 1,
          avgRank: avgRankMap[opList[i].name.toUpperCase()] ?? (i + 1),
          dayAvgRank: dayAvgRankMap[opList[i].name.toUpperCase()] ?? (i + 1),
          workingDayAvgRank: workDayAvgRankMap[opList[i].name.toUpperCase()] ?? (i + 1),
          operatorName: opList[i].name,
          presentDays: opList[i].dates.length,
          dayShifts: opList[i].dayShifts,
          nightShifts: opList[i].nightShifts,
          totalShifts: opList[i].totalShifts,
          offCount: opList[i].offCount,
          totalStitch: opList[i].totalStitch,
          dayStitch: opList[i].dayStitch,
          nightStitch: opList[i].nightStitch,
          avgStitch: opList[i].avgStitch,
          avgStitchPerDay: opList[i].avgStitchPerDay,
          dayAvgStitch: opList[i].dayAvgStitch,
          nightAvgStitch: opList[i].nightAvgStitch,
          totalAmount: opList[i].totalAmount,
        ),
    ];

    // 2. Day vs Night Shift Ranking
    final shiftAccs = <String, _ShiftAcc>{
      'Day': _ShiftAcc('Day'),
      'Night': _ShiftAcc('Night'),
    };
    for (final e in real) {
      final sh = e.shift.toLowerCase() == 'night' ? 'Night' : 'Day';
      final acc = shiftAccs[sh]!;
      if (e.isBreakdown) {
        acc.offCount++;
      } else {
        acc.entries++;
        acc.totalStitch += e.totalStitch;
        acc.totalAmount += e.finalAmount;
        final op = e.operatorName.trim();
        if (op.isNotEmpty && op.toLowerCase() != 'none') {
          acc.opStitch[op] = (acc.opStitch[op] ?? 0) + e.totalStitch;
        }
      }
    }
    final shiftSorted = shiftAccs.values.toList()..sort((a, b) => b.totalStitch.compareTo(a.totalStitch));
    final shiftRanks = <ShiftSummary>[
      for (var i = 0; i < shiftSorted.length; i++)
        ShiftSummary(
          rank: i + 1,
          shift: shiftSorted[i].shift,
          entries: shiftSorted[i].entries,
          offCount: shiftSorted[i].offCount,
          totalStitch: shiftSorted[i].totalStitch,
          avgStitch: shiftSorted[i].entries == 0 ? 0.0 : shiftSorted[i].totalStitch / shiftSorted[i].entries,
          totalAmount: shiftSorted[i].totalAmount,
          topOperator: shiftSorted[i].topOperator,
        ),
    ];

    // 3. Khata-wise Ranking
    final khataMap = <String, _KhataAcc>{};
    for (final e in real) {
      final k = e.khataName.trim();
      final acc = khataMap.putIfAbsent(k, () => _KhataAcc(k));
      if (e.isBreakdown) {
        acc.offCount++;
      } else {
        acc.entries++;
        acc.totalStitch += e.totalStitch;
        acc.totalAmount += e.finalAmount;
      }
    }
    final khataByAvg = khataMap.values.toList()..sort((a, b) => b.avgStitch.compareTo(a.avgStitch));
    final kAvgMap = <String, int>{
      for (var i = 0; i < khataByAvg.length; i++) khataByAvg[i].name: i + 1,
    };
    final khataSorted = khataMap.values.toList()..sort((a, b) => b.totalStitch.compareTo(a.totalStitch));
    final khataRanks = <KhataRank>[
      for (var i = 0; i < khataSorted.length; i++)
        KhataRank(
          rank: i + 1,
          avgRank: kAvgMap[khataSorted[i].name] ?? (i + 1),
          khataName: khataSorted[i].name,
          entries: khataSorted[i].entries,
          offCount: khataSorted[i].offCount,
          totalStitch: khataSorted[i].totalStitch,
          avgStitch: khataSorted[i].avgStitch,
          totalAmount: khataSorted[i].totalAmount,
        ),
    ];

    // 4. Machine-wise Ranking
    final mMap = <String, _MachineAcc>{};
    for (final e in real) {
      if (e.isBreakdown) continue;
      final key = '${e.khataName}|${e.machineNo}';
      final acc = mMap.putIfAbsent(key, () => _MachineAcc(e.khataName, e.machineNo));
      acc.entries++;
      acc.totalStitch += e.totalStitch;
      acc.totalAmount += e.finalAmount;
    }
    final mByAvg = mMap.values.toList()..sort((a, b) => b.avgStitch.compareTo(a.avgStitch));
    final mAvgMap = <String, int>{
      for (var i = 0; i < mByAvg.length; i++) '${mByAvg[i].khata}|${mByAvg[i].machine}': i + 1,
    };
    final mSorted = mMap.values.toList()..sort((a, b) => b.totalStitch.compareTo(a.totalStitch));
    final machineRanks = <MachineRank>[
      for (var i = 0; i < mSorted.length; i++)
        MachineRank(
          rank: i + 1,
          avgRank: mAvgMap['${mSorted[i].khata}|${mSorted[i].machine}'] ?? (i + 1),
          khataName: mSorted[i].khata,
          machineNo: mSorted[i].machine,
          entries: mSorted[i].entries,
          totalStitch: mSorted[i].totalStitch,
          avgStitch: mSorted[i].avgStitch,
          totalAmount: mSorted[i].totalAmount,
        ),
    ];

    return ProductionAnalyticsReport(
      periodLabel: periodLabel,
      operatorRanks: operatorRanks,
      shiftRanks: shiftRanks,
      khataRanks: khataRanks,
      machineRanks: machineRanks,
      overallAvgStitch: overallAvgStitch,
    );
  }

  static String _detectPeriod(List<ProductionEntry> entries) {
    if (entries.isEmpty) return 'No Data';
    final dates = entries.map((e) => DateParseUtils.dateOnly(e.date)).toSet().toList()..sort();
    if (dates.length == 1) {
      return 'Date-wise: ${DateParseUtils.formatDmy(dates.first)}';
    }
    final months = dates.map((d) => '${d.year}-${d.month}').toSet();
    if (months.length == 1) {
      return 'Month-wise: ${DateFormat('MMM yyyy').format(dates.first)} (${dates.length} days)';
    }
    return '${DateParseUtils.formatDmy(dates.first)} → ${DateParseUtils.formatDmy(dates.last)} (${dates.length} days)';
  }
}

class _OpAcc {
  final String name;
  final Set<String> dates = {};
  int dayShifts = 0;
  int nightShifts = 0;
  int offCount = 0;
  int totalStitch = 0;
  int dayStitch = 0;
  int nightStitch = 0;
  double totalAmount = 0.0;

  _OpAcc(this.name);
  int get totalShifts => dayShifts + nightShifts;
  double get avgStitch => totalShifts == 0 ? 0.0 : totalStitch / totalShifts;
  double get avgStitchPerDay => dates.isEmpty ? 0.0 : totalStitch / dates.length;
  double get dayAvgStitch => dayShifts == 0 ? 0.0 : dayStitch / dayShifts;
  double get nightAvgStitch => nightShifts == 0 ? 0.0 : nightStitch / nightShifts;
}

class _ShiftAcc {
  final String shift;
  int entries = 0;
  int offCount = 0;
  int totalStitch = 0;
  double totalAmount = 0.0;
  final Map<String, int> opStitch = {};

  _ShiftAcc(this.shift);

  String get topOperator {
    if (opStitch.isEmpty) return '-';
    final sorted = opStitch.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return sorted.first.key;
  }
}

class _KhataAcc {
  final String name;
  int entries = 0;
  int offCount = 0;
  int totalStitch = 0;
  double totalAmount = 0.0;

  _KhataAcc(this.name);
  double get avgStitch => entries == 0 ? 0.0 : totalStitch / entries;
}

class _MachineAcc {
  final String khata;
  final String machine;
  int entries = 0;
  int totalStitch = 0;
  double totalAmount = 0.0;

  _MachineAcc(this.khata, this.machine);
  double get avgStitch => entries == 0 ? 0.0 : totalStitch / entries;
}

