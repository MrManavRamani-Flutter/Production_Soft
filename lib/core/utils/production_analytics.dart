import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/production_entry.dart';
import '../theme/app_theme.dart';
import 'date_parse_utils.dart';

/// Performance classification for operators and production rows.
enum PerformanceTier {
  top('TOP', 'Top (Green)'),
  average('AVG', 'Avg (Orange)'),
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
    return 'Green >= ${fmt.format(highThreshold(lowThreshold))}  |  Orange ${fmt.format(lowThreshold)}+  |  Red < ${fmt.format(lowThreshold)}';
  }
}

class OperatorAttendanceRank {
  final int rank;
  final int amountRank;
  final int avgRank;
  final int dayAvgRank;
  final int workingDayAvgRank;
  final String operatorName;
  final String khataName;
  final String machineNo;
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
    this.amountRank = 0,
    required this.avgRank,
    required this.dayAvgRank,
    required this.workingDayAvgRank,
    required this.operatorName,
    this.khataName = '',
    this.machineNo = '',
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
  final List<OperatorAttendanceRank> machineOperatorRanks;
  final List<ShiftSummary> shiftRanks;
  final List<KhataRank> khataRanks;
  final List<MachineRank> machineRanks;
  final double overallAvgStitch;

  const ProductionAnalyticsReport({
    required this.periodLabel,
    required this.operatorRanks,
    this.machineOperatorRanks = const [],
    required this.shiftRanks,
    required this.khataRanks,
    required this.machineRanks,
    required this.overallAvgStitch,
  });
}

abstract final class ProductionAnalytics {
  static final RegExp _chunkPattern = RegExp(r'(\d+|\D+)');

  /// Natural ascending comparator for machine numbers (e.g. M-01 < M-02 < M-1-2 < M-1-10).
  static int compareMachineNo(String a, String b) {
    final sa = a.trim().toUpperCase();
    final sb = b.trim().toUpperCase();
    if (sa == sb) return 0;
    final ma = _chunkPattern.allMatches(sa).map((m) => m.group(0)!).toList();
    final mb = _chunkPattern.allMatches(sb).map((m) => m.group(0)!).toList();
    final len = ma.length < mb.length ? ma.length : mb.length;
    for (var i = 0; i < len; i++) {
      final na = int.tryParse(ma[i]);
      final nb = int.tryParse(mb[i]);
      if (na != null && nb != null) {
        if (na != nb) return na.compareTo(nb);
      } else {
        final cmp = ma[i].compareTo(mb[i]);
        if (cmp != 0) return cmp;
      }
    }
    return ma.length.compareTo(mb.length);
  }

  /// Deterministic machine-ascending comparator for production entries (Khata -> M.No -> Day/Night -> Date).
  static int compareEntryMachineAsc(
    ProductionEntry a,
    ProductionEntry b, {
    Map<String, int>? khataOrder,
  }) {
    if (khataOrder != null) {
      final ka = khataOrder[a.khataName.trim().toLowerCase()] ?? 9999;
      final kb = khataOrder[b.khataName.trim().toLowerCase()] ?? 9999;
      if (ka != kb) return ka.compareTo(kb);
    }
    final kCmp = a.khataName.trim().toLowerCase().compareTo(b.khataName.trim().toLowerCase());
    if (kCmp != 0) return kCmp;
    final mCmp = compareMachineNo(a.machineNo, b.machineNo);
    if (mCmp != 0) return mCmp;
    final sa = a.shift.trim().toLowerCase() == 'day' ? 0 : 1;
    final sb = b.shift.trim().toLowerCase() == 'day' ? 0 : 1;
    if (sa != sb) return sa.compareTo(sb);
    final dCmp = a.date.compareTo(b.date);
    if (dCmp != 0) return dCmp;
    return (a.id ?? 0).compareTo(b.id ?? 0);
  }

  static List<OperatorAttendanceRank> _buildOperatorRankList(
    Iterable<_OpAcc> values, {
    required bool includeZeroWork,
  }) {
    final opList = values
        .where((a) => a.totalShifts > 0 || a.offCount > 0 || includeZeroWork)
        .toList();

    final byAmount = [...opList]
      ..sort((a, b) {
        final c = b.totalAmount.compareTo(a.totalAmount);
        return c != 0 ? c : b.totalStitch.compareTo(a.totalStitch);
      });
    final amountRankMap = <String, int>{
      for (var i = 0; i < byAmount.length; i++) byAmount[i].sortKey: i + 1,
    };
    final byAvg = [...opList]..sort((a, b) => b.avgStitch.compareTo(a.avgStitch));
    final avgRankMap = <String, int>{
      for (var i = 0; i < byAvg.length; i++) byAvg[i].sortKey: i + 1,
    };
    final byDayAvg = [...opList]..sort((a, b) => b.dayAvgStitch.compareTo(a.dayAvgStitch));
    final dayAvgRankMap = <String, int>{
      for (var i = 0; i < byDayAvg.length; i++) byDayAvg[i].sortKey: i + 1,
    };
    final byWorkDayAvg = [...opList]..sort((a, b) => b.avgStitchPerDay.compareTo(a.avgStitchPerDay));
    final workDayAvgRankMap = <String, int>{
      for (var i = 0; i < byWorkDayAvg.length; i++) byWorkDayAvg[i].sortKey: i + 1,
    };

    opList.sort((a, b) {
      final c = b.totalStitch.compareTo(a.totalStitch);
      if (c != 0) return c;
      final kCmp = a.khataLabel.compareTo(b.khataLabel);
      if (kCmp != 0) return kCmp;
      final mCmp = compareMachineNo(a.machineLabel, b.machineLabel);
      if (mCmp != 0) return mCmp;
      return a.name.compareTo(b.name);
    });

    return [
      for (var i = 0; i < opList.length; i++)
        OperatorAttendanceRank(
          rank: i + 1,
          amountRank: amountRankMap[opList[i].sortKey] ?? (i + 1),
          avgRank: avgRankMap[opList[i].sortKey] ?? (i + 1),
          dayAvgRank: dayAvgRankMap[opList[i].sortKey] ?? (i + 1),
          workingDayAvgRank: workDayAvgRankMap[opList[i].sortKey] ?? (i + 1),
          operatorName: opList[i].name,
          khataName: opList[i].khataLabel,
          machineNo: opList[i].machineLabel,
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
  }

  static ProductionAnalyticsReport analyze(
    List<ProductionEntry> entries, {
    List<String> knownOperators = const [],
    Map<String, List<String>> knownOperatorMachines = const {},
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

    // 1A. Combined Operator Ranking (with worked / assigned Khata & Machine summary)
    final opMap = <String, _OpAcc>{};
    // 1B. Machine-wise Operator Ranking (split per Khata + Machine + Operator)
    final machineOpMap = <String, _OpAcc>{};

    void recordInto(_OpAcc acc, ProductionEntry e) {
      final k = e.khataName.trim();
      final m = e.machineNo.trim().toUpperCase();
      if (k.isNotEmpty) acc.khatas.add(k);
      if (m.isNotEmpty) acc.machines.add(m);
      if (k.isNotEmpty && m.isNotEmpty) acc.khataMachinePairs.add('$k::$m');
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

    for (final op in knownOperators) {
      final clean = op.trim();
      if (clean.isEmpty || clean.toLowerCase() == 'none') continue;
      final upper = clean.toUpperCase();
      final acc = opMap.putIfAbsent(upper, () => _OpAcc(clean, sortKey: upper));
      final assigned = knownOperatorMachines[upper] ?? const <String>[];
      for (final raw in assigned) {
        final parts = raw.split('::');
        if (parts.length != 2) continue;
        final k = parts[0].trim();
        final m = parts[1].trim().toUpperCase();
        if (k.isEmpty || m.isEmpty) continue;
        acc.assignedKhatas.add(k);
        acc.assignedMachines.add(m);
        final mKey = '${k.toLowerCase()}|$m|$upper';
        machineOpMap.putIfAbsent(
          mKey,
          () => _OpAcc(clean, sortKey: mKey, fixedKhata: k, fixedMachine: m),
        );
      }
    }

    for (final e in real) {
      final name = e.operatorName.trim();
      if (name.isEmpty || name.toLowerCase() == 'none') continue;
      final upper = name.toUpperCase();
      final acc = opMap.putIfAbsent(upper, () => _OpAcc(name, sortKey: upper));
      recordInto(acc, e);

      final k = e.khataName.trim();
      final m = e.machineNo.trim().toUpperCase();
      final mKey = '${k.toLowerCase()}|$m|$upper';
      final mAcc = machineOpMap.putIfAbsent(
        mKey,
        () => _OpAcc(name, sortKey: mKey, fixedKhata: k, fixedMachine: m),
      );
      recordInto(mAcc, e);
    }

    final operatorRanks = _buildOperatorRankList(
      opMap.values,
      includeZeroWork: knownOperators.isNotEmpty,
    );
    final machineOperatorRanks = _buildOperatorRankList(
      machineOpMap.values,
      includeZeroWork: knownOperators.isNotEmpty,
    );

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
      machineOperatorRanks: machineOperatorRanks,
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
  final String sortKey;
  final String? fixedKhata;
  final String? fixedMachine;
  final Set<String> khatas = {};
  final Set<String> machines = {};
  final Set<String> khataMachinePairs = {};
  final Set<String> assignedKhatas = {};
  final Set<String> assignedMachines = {};
  final Set<String> dates = {};
  int dayShifts = 0;
  int nightShifts = 0;
  int offCount = 0;
  int totalStitch = 0;
  int dayStitch = 0;
  int nightStitch = 0;
  double totalAmount = 0.0;

  _OpAcc(
    this.name, {
    required this.sortKey,
    this.fixedKhata,
    this.fixedMachine,
  });

  String get khataLabel {
    if (fixedKhata != null) return fixedKhata!;
    final src = khatas.isNotEmpty ? khatas : assignedKhatas;
    if (src.isEmpty) return '-';
    final list = src.toList()..sort();
    return list.join(', ');
  }

  String get machineLabel {
    if (fixedMachine != null) return fixedMachine!;
    if (machines.isEmpty) {
      if (assignedMachines.isEmpty) return '-';
      final list = assignedMachines.toList()..sort(ProductionAnalytics.compareMachineNo);
      return list.join(', ');
    }
    if (khatas.length <= 1 || khataMachinePairs.length == machines.length) {
      final list = machines.toList()..sort(ProductionAnalytics.compareMachineNo);
      return list.join(', ');
    }
    final list = khataMachinePairs.toList()
      ..sort((a, b) {
        final pa = a.split('::');
        final pb = b.split('::');
        final k = pa.first.toLowerCase().compareTo(pb.first.toLowerCase());
        return k != 0 ? k : ProductionAnalytics.compareMachineNo(pa.last, pb.last);
      });
    return list.map((p) => p.replaceAll('::', ' ')).join(', ');
  }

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

