import '../../core/utils/date_parse_utils.dart';
import '../../models/auth_user.dart';
import '../../models/machine_unit.dart';
import '../../models/production_entry.dart';

enum MobileDatePreset {
  today,
  yesterday,
  thisMonth,
  prevMonth,
  pickMonth,
  selectDate,
  customRange,
}

class MobileDateRange {
  final DateTime start;
  final DateTime end;
  final String label;

  const MobileDateRange({
    required this.start,
    required this.end,
    required this.label,
  });

  int get dayCount => end.difference(start).inDays + 1;

  MobileDateRange previousPeriod() {
    final days = dayCount;
    final prevEnd = start.subtract(const Duration(days: 1));
    final prevStart = prevEnd.subtract(Duration(days: days - 1));
    return MobileDateRange(start: prevStart, end: prevEnd, label: 'Previous');
  }

  static MobileDateRange resolve(
    MobileDatePreset preset, {
    DateTime? anchorDate,
    DateTime? pickedDate,
    DateTime? pickedMonth,
    DateTime? rangeStart,
    DateTime? rangeEnd,
  }) {
    final now = DateParseUtils.dateOnly(anchorDate ?? DateTime.now());
    return switch (preset) {
      MobileDatePreset.today => MobileDateRange(start: now, end: now, label: 'Today'),
      MobileDatePreset.yesterday => () {
          final y = now.subtract(const Duration(days: 1));
          return MobileDateRange(start: y, end: y, label: 'Yesterday');
        }(),
      MobileDatePreset.thisMonth => () {
          final s = DateTime(now.year, now.month, 1);
          final e = DateTime(now.year, now.month + 1, 0);
          return MobileDateRange(start: s, end: e, label: 'This Month');
        }(),
      MobileDatePreset.prevMonth => () {
          final s = DateTime(now.year, now.month - 1, 1);
          final e = DateTime(now.year, now.month, 0);
          return MobileDateRange(start: s, end: e, label: 'Prev Month');
        }(),
      MobileDatePreset.pickMonth => () {
          final m = pickedMonth ?? now;
          final s = DateTime(m.year, m.month, 1);
          final e = DateTime(m.year, m.month + 1, 0);
          return MobileDateRange(start: s, end: e, label: '${m.month.toString().padLeft(2, '0')}/${m.year}');
        }(),
      MobileDatePreset.selectDate => () {
          final d = DateParseUtils.dateOnly(pickedDate ?? now);
          return MobileDateRange(start: d, end: d, label: DateParseUtils.formatDmy(d));
        }(),
      MobileDatePreset.customRange => () {
          final s = DateParseUtils.dateOnly(rangeStart ?? now);
          final e = DateParseUtils.dateOnly(rangeEnd ?? s);
          return MobileDateRange(
            start: s.isAfter(e) ? e : s,
            end: s.isAfter(e) ? s : e,
            label: 'Custom',
          );
        }(),
    };
  }
}

class MobileKhataStat {
  final String khataName;
  final int entries;
  final int totalStitch;
  final double totalAmount;
  final int expectedSlots;
  final int offCount;

  const MobileKhataStat({
    required this.khataName,
    required this.entries,
    required this.totalStitch,
    required this.totalAmount,
    required this.expectedSlots,
    required this.offCount,
  });

  double get capacityRatio => expectedSlots <= 0 ? 0.0 : (entries / expectedSlots).clamp(0.0, 1.0);
}

class MobileMachineRow {
  final MachineUnit machine;
  final int totalStitch;
  final double totalAmount;
  final int dayCount;
  final int nightCount;
  final int offCount;
  final bool isIdle;
  final bool isLow;
  final String statusTag;
  final List<ProductionEntry> entries;

  const MobileMachineRow({
    required this.machine,
    required this.totalStitch,
    required this.totalAmount,
    required this.dayCount,
    required this.nightCount,
    required this.offCount,
    required this.isIdle,
    required this.isLow,
    required this.statusTag,
    required this.entries,
  });
}

class MobileDesignStat {
  final String designNo;
  final int shifts;
  final int totalStitch;
  final double totalAmount;
  final int totalTBreak;
  final List<String> machines;

  const MobileDesignStat({
    required this.designNo,
    required this.shifts,
    required this.totalStitch,
    required this.totalAmount,
    required this.totalTBreak,
    required this.machines,
  });

  int get avgStitch => shifts == 0 ? 0 : (totalStitch / shifts).round();
}

class MobileOperatorStat {
  final String operatorName;
  final int presentDays;
  final int dayShifts;
  final int nightShifts;
  final int totalShifts;
  final int totalStitch;
  final double totalAmount;
  final List<String> machines;
  final List<ProductionEntry> entries;

  const MobileOperatorStat({
    required this.operatorName,
    required this.presentDays,
    required this.dayShifts,
    required this.nightShifts,
    required this.totalShifts,
    required this.totalStitch,
    required this.totalAmount,
    required this.machines,
    required this.entries,
  });

  int get avgStitch => totalShifts == 0 ? 0 : (totalStitch / totalShifts).round();
}

class MobileSnapshot {
  final MobileDateRange range;
  final List<ProductionEntry> entries;
  final int totalStitch;
  final double totalAmount;
  final int dayStitch;
  final int nightStitch;
  final int dayCount;
  final int nightCount;
  final int offCount;
  final int sampleCount;
  final int expectedSlots;
  final int prevStitch;
  final double prevAmount;
  final int prevMonthStitch;
  final double prevMonthAmount;
  final int prevYearStitch;
  final double prevYearAmount;
  final Map<DateTime, int> dailyStitch;
  final Map<DateTime, double> dailyAmount;
  final Map<DateTime, int> dailyActiveMachines;
  final List<MobileKhataStat> khataStats;
  final List<MobileMachineRow> machineRows;
  final List<MobileMachineRow> attentionRows;
  final List<MobileDesignStat> designStats;
  final List<MobileOperatorStat> operatorStats;

  const MobileSnapshot({
    required this.range,
    required this.entries,
    required this.totalStitch,
    required this.totalAmount,
    required this.dayStitch,
    required this.nightStitch,
    required this.dayCount,
    required this.nightCount,
    required this.offCount,
    required this.sampleCount,
    required this.expectedSlots,
    required this.prevStitch,
    required this.prevAmount,
    this.prevMonthStitch = 0,
    this.prevMonthAmount = 0.0,
    this.prevYearStitch = 0,
    this.prevYearAmount = 0.0,
    required this.dailyStitch,
    this.dailyAmount = const {},
    this.dailyActiveMachines = const {},
    required this.khataStats,
    required this.machineRows,
    required this.attentionRows,
    this.designStats = const [],
    this.operatorStats = const [],
  });

  double get capacityRatio => expectedSlots <= 0 ? 0.0 : (entries.length / expectedSlots).clamp(0.0, 1.0);
  int get stitchDelta => totalStitch - prevStitch;
  double get amountDelta => totalAmount - prevAmount;
  int get missingSlots => (expectedSlots - entries.length).clamp(0, expectedSlots);

  static MobileSnapshot build({
    required List<ProductionEntry> allEntries,
    required List<MachineUnit> activeMachines,
    required MobileDateRange range,
    required String khataFilter,
    required int lowStitchThreshold,
    AuthUser? user,
  }) {
    bool inRange(DateTime dt, MobileDateRange r) {
      final d = DateParseUtils.dateOnly(dt);
      return !d.isBefore(r.start) && !d.isAfter(r.end);
    }

    bool allowed(String khata) {
      if (user != null && !user.canAccessKhata(khata)) return false;
      if (khataFilter != 'All' && khata.trim().toLowerCase() != khataFilter.trim().toLowerCase()) {
        return false;
      }
      return true;
    }

    final scopedMachines = activeMachines.where((m) => allowed(m.khataName)).toList();
    final cur = <ProductionEntry>[];
    final prev = <ProductionEntry>[];
    final prevRange = range.previousPeriod();
    final prevMonthStart = DateTime(range.start.year, range.start.month - 1, 1);
    final prevMonthEnd = DateTime(range.start.year, range.start.month, 0);
    final prevMonthRange = MobileDateRange(start: prevMonthStart, end: prevMonthEnd, label: 'Prev Month');
    DateTime shiftYear(DateTime d, int deltaYears) {
      final targetYear = d.year + deltaYears;
      final maxDay = DateTime(targetYear, d.month + 1, 0).day;
      return DateTime(targetYear, d.month, d.day > maxDay ? maxDay : d.day);
    }

    final prevYearRange = MobileDateRange(
      start: shiftYear(range.start, -1),
      end: shiftYear(range.end, -1),
      label: 'Last Year',
    );
    var sampleCount = 0;
    var prevMonthStitch = 0;
    var prevMonthAmount = 0.0;
    var prevYearStitch = 0;
    var prevYearAmount = 0.0;

    for (final e in allEntries) {
      if (!allowed(e.khataName)) continue;
      if (inRange(e.date, range)) {
        if (e.isSample) {
          sampleCount++;
        } else {
          cur.add(e);
        }
      } else if (!e.isSample) {
        if (inRange(e.date, prevRange)) {
          prev.add(e);
        }
        if (inRange(e.date, prevMonthRange)) {
          prevMonthStitch += e.totalStitch;
          prevMonthAmount += e.finalAmount;
        }
        if (inRange(e.date, prevYearRange)) {
          prevYearStitch += e.totalStitch;
          prevYearAmount += e.finalAmount;
        }
      }
    }

    var totalStitch = 0, dayStitch = 0, nightStitch = 0, dayCount = 0, nightCount = 0, offCount = 0;
    var totalAmount = 0.0;
    final dailyStitch = <DateTime, int>{};
    final dailyAmount = <DateTime, double>{};
    final dailyMachines = <DateTime, Set<String>>{};
    for (final e in cur) {
      totalStitch += e.totalStitch;
      totalAmount += e.finalAmount;
      if (e.isBreakdown) offCount++;
      if (e.shift.toLowerCase() == 'night') {
        nightStitch += e.totalStitch;
        nightCount++;
      } else {
        dayStitch += e.totalStitch;
        dayCount++;
      }
      final d = DateParseUtils.dateOnly(e.date);
      dailyStitch[d] = (dailyStitch[d] ?? 0) + e.totalStitch;
      dailyAmount[d] = (dailyAmount[d] ?? 0.0) + e.finalAmount;
      if (!e.isBreakdown) {
        dailyMachines.putIfAbsent(d, () => <String>{}).add('${e.khataName}|${e.machineNo}');
      }
    }
    final dailyActiveMachines = {
      for (final entry in dailyMachines.entries) entry.key: entry.value.length,
    };

    var prevStitch = 0;
    var prevAmount = 0.0;
    for (final e in prev) {
      prevStitch += e.totalStitch;
      prevAmount += e.finalAmount;
    }

    final expectedSlots = scopedMachines.length * 2 * range.dayCount;
    final khataMap = <String, String>{};
    for (final m in scopedMachines) {
      final k = m.khataName.trim();
      if (k.isNotEmpty) khataMap.putIfAbsent(k.toLowerCase(), () => k);
    }
    for (final e in cur) {
      final k = e.khataName.trim();
      if (k.isNotEmpty) khataMap.putIfAbsent(k.toLowerCase(), () => k);
    }
    final khataNames = khataMap.values.toList()..sort();

    final khataStats = khataNames.map((kName) {
      final kLower = kName.trim().toLowerCase();
      final kMachines = scopedMachines.where((m) => m.khataName.trim().toLowerCase() == kLower).length;
      final kEntries = cur.where((e) => e.khataName.trim().toLowerCase() == kLower).toList();
      return MobileKhataStat(
        khataName: kName,
        entries: kEntries.length,
        totalStitch: kEntries.fold(0, (s, e) => s + e.totalStitch),
        totalAmount: kEntries.fold(0.0, (s, e) => s + e.finalAmount),
        expectedSlots: kMachines * 2 * range.dayCount,
        offCount: kEntries.where((e) => e.isBreakdown).length,
      );
    }).toList();

    final machineRows = scopedMachines.map((m) {
      final kLower = m.khataName.trim().toLowerCase();
      final mUpper = m.machineNo.trim().toUpperCase();
      final mEntries = cur
          .where((e) => e.khataName.trim().toLowerCase() == kLower && e.machineNo.trim().toUpperCase() == mUpper)
          .toList();
      final st = mEntries.fold(0, (s, e) => s + e.totalStitch);
      final amt = mEntries.fold(0.0, (s, e) => s + e.finalAmount);
      final dC = mEntries.where((e) => e.shift.toLowerCase() != 'night').length;
      final nC = mEntries.where((e) => e.shift.toLowerCase() == 'night').length;
      final oC = mEntries.where((e) => e.isBreakdown).length;
      final noOp = mEntries.isNotEmpty && mEntries.every((e) => e.operatorName.trim().isEmpty || e.operatorName.toUpperCase() == 'NONE');
      final isIdle = mEntries.isEmpty || oC == mEntries.length;
      final isLow = !isIdle && mEntries.any((e) => !e.isBreakdown && !e.isMeterMode && e.totalStitch < lowStitchThreshold);
      final tag = mEntries.isEmpty
          ? 'NO WORK'
          : noOp
              ? 'NO OPERATOR'
              : oC == mEntries.length
                  ? 'OFF'
                  : isLow
                      ? 'LOW'
                      : 'OK';
      return MobileMachineRow(
        machine: m,
        totalStitch: st,
        totalAmount: amt,
        dayCount: dC,
        nightCount: nC,
        offCount: oC,
        isIdle: isIdle,
        isLow: isLow,
        statusTag: tag,
        entries: mEntries,
      );
    }).toList();

    final attentionRows = machineRows.where((r) => r.statusTag != 'OK').toList();

    final designBuckets = <String, List<ProductionEntry>>{};
    final opBuckets = <String, List<ProductionEntry>>{};
    for (final e in cur) {
      final dno = e.designNo.trim();
      if (dno.isNotEmpty && !e.isBreakdown) {
        designBuckets.putIfAbsent(dno, () => []).add(e);
      }
      final op = e.operatorName.trim();
      if (op.isNotEmpty && op.toUpperCase() != 'NONE' && !e.isBreakdown) {
        opBuckets.putIfAbsent(op, () => []).add(e);
      }
    }

    final designStats = designBuckets.entries.map((kv) {
      final list = kv.value;
      return MobileDesignStat(
        designNo: kv.key,
        shifts: list.length,
        totalStitch: list.fold(0, (s, e) => s + e.totalStitch),
        totalAmount: list.fold(0.0, (s, e) => s + e.finalAmount),
        totalTBreak: list.fold(0, (s, e) => s + e.threadBreakCount),
        machines: list.map((e) => '${e.khataName} ${e.machineNo}').toSet().toList()..sort(),
      );
    }).toList()
      ..sort((a, b) => b.totalStitch.compareTo(a.totalStitch));

    final operatorStats = opBuckets.entries.map((kv) {
      final list = kv.value..sort((a, b) => b.date.compareTo(a.date));
      final days = list.map((e) => DateParseUtils.dateOnly(e.date)).toSet().length;
      final dShifts = list.where((e) => e.shift.toLowerCase() != 'night').length;
      final nShifts = list.where((e) => e.shift.toLowerCase() == 'night').length;
      return MobileOperatorStat(
        operatorName: kv.key,
        presentDays: days,
        dayShifts: dShifts,
        nightShifts: nShifts,
        totalShifts: list.length,
        totalStitch: list.fold(0, (s, e) => s + e.totalStitch),
        totalAmount: list.fold(0.0, (s, e) => s + e.finalAmount),
        machines: list.map((e) => '${e.khataName} ${e.machineNo}').toSet().toList()..sort(),
        entries: list,
      );
    }).toList()
      ..sort((a, b) => b.totalStitch.compareTo(a.totalStitch));

    return MobileSnapshot(
      range: range,
      entries: cur,
      totalStitch: totalStitch,
      totalAmount: totalAmount,
      dayStitch: dayStitch,
      nightStitch: nightStitch,
      dayCount: dayCount,
      nightCount: nightCount,
      offCount: offCount,
      sampleCount: sampleCount,
      expectedSlots: expectedSlots,
      prevStitch: prevStitch,
      prevAmount: prevAmount,
      prevMonthStitch: prevMonthStitch,
      prevMonthAmount: prevMonthAmount,
      prevYearStitch: prevYearStitch,
      prevYearAmount: prevYearAmount,
      dailyStitch: dailyStitch,
      dailyAmount: dailyAmount,
      dailyActiveMachines: dailyActiveMachines,
      khataStats: khataStats,
      machineRows: machineRows,
      attentionRows: attentionRows,
      designStats: designStats,
      operatorStats: operatorStats,
    );
  }
}

