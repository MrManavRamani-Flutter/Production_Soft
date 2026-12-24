import '../core/database/schema/db_schema.dart';
import '../core/utils/date_parse_utils.dart';

/// Immutable OOP domain model representing a single shift production calculation entry.
class ProductionEntry {
  static const String methodStitch = 'Stitch';
  static const String methodMeter = 'Rate * Meter';

  final int? id;
  final DateTime date;
  final DateTime createdAt;
  final String khataName;
  final String machineNo;
  final String shift;
  final String operatorName;
  final String frame;
  final int threadBreakCount;
  final int totalStitch;
  final double finalStitch;
  final String designNo;
  final String embTime;
  final String calculationMethod;
  final double meter;
  final String itemType;
  final int heads;
  final double rate;
  final double amount;
  final double finalAmount;
  final bool isBreakdown;
  final bool isSample;
  final String notes;

  const ProductionEntry({
    this.id,
    required this.date,
    required this.createdAt,
    required this.khataName,
    required this.machineNo,
    required this.shift,
    this.operatorName = '',
    this.frame = '',
    this.threadBreakCount = 0,
    this.totalStitch = 0,
    this.finalStitch = 0.0,
    this.designNo = '',
    this.embTime = '00:00',
    this.calculationMethod = methodStitch,
    this.meter = 0.0,
    this.itemType = '',
    this.heads = 12,
    this.rate = 1.25,
    this.amount = 0.0,
    this.finalAmount = 0.0,
    this.isBreakdown = false,
    this.isSample = false,
    this.notes = '',
  });

  bool get isMeterMode => calculationMethod == methodMeter;
  bool get isRealProduction => !isSample;
  String get slotKey =>
      '${DateParseUtils.formatIso(date)}|${khataName.trim().toLowerCase()}|${machineNo.trim().toUpperCase()}|${shift.trim().toLowerCase()}';

  ProductionEntry copyWith({
    int? id,
    DateTime? date,
    DateTime? createdAt,
    String? khataName,
    String? machineNo,
    String? shift,
    String? operatorName,
    String? frame,
    int? threadBreakCount,
    int? totalStitch,
    double? finalStitch,
    String? designNo,
    String? embTime,
    String? calculationMethod,
    double? meter,
    String? itemType,
    int? heads,
    double? rate,
    double? amount,
    double? finalAmount,
    bool? isBreakdown,
    bool? isSample,
    String? notes,
  }) {
    return ProductionEntry(
      id: id ?? this.id,
      date: date ?? this.date,
      createdAt: createdAt ?? this.createdAt,
      khataName: khataName ?? this.khataName,
      machineNo: machineNo ?? this.machineNo,
      shift: shift ?? this.shift,
      operatorName: operatorName ?? this.operatorName,
      frame: frame ?? this.frame,
      threadBreakCount: threadBreakCount ?? this.threadBreakCount,
      totalStitch: totalStitch ?? this.totalStitch,
      finalStitch: finalStitch ?? this.finalStitch,
      designNo: designNo ?? this.designNo,
      embTime: embTime ?? this.embTime,
      calculationMethod: calculationMethod ?? this.calculationMethod,
      meter: meter ?? this.meter,
      itemType: itemType ?? this.itemType,
      heads: heads ?? this.heads,
      rate: rate ?? this.rate,
      amount: amount ?? this.amount,
      finalAmount: finalAmount ?? this.finalAmount,
      isBreakdown: isBreakdown ?? this.isBreakdown,
      isSample: isSample ?? this.isSample,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) ProductionCols.id: id,
      ProductionCols.date: DateParseUtils.formatIso(date),
      ProductionCols.createdAt: createdAt.toIso8601String(),
      ProductionCols.khataName: khataName.trim(),
      ProductionCols.machineNo: machineNo.trim().toUpperCase(),
      ProductionCols.shift: shift.trim(),
      ProductionCols.operatorName: operatorName.trim().toUpperCase(),
      ProductionCols.frame: frame.trim(),
      ProductionCols.threadBreak: threadBreakCount,
      ProductionCols.totalStitch: isBreakdown || isMeterMode ? 0 : totalStitch,
      ProductionCols.finalStitch: isBreakdown ? 0.0 : finalStitch,
      ProductionCols.designNo: isBreakdown ? '' : designNo.trim(),
      ProductionCols.embTime: embTime.trim().isEmpty ? '00:00' : embTime.trim(),
      ProductionCols.calcMethod: calculationMethod,
      ProductionCols.meter: isMeterMode && !isBreakdown ? meter : 0.0,
      ProductionCols.itemType: itemType.trim(),
      ProductionCols.heads: heads,
      ProductionCols.rate: rate,
      ProductionCols.amount: isBreakdown ? 0.0 : amount,
      ProductionCols.finalAmount: isBreakdown ? 0.0 : finalAmount,
      ProductionCols.isBreakdown: isBreakdown ? 1 : 0,
      ProductionCols.isSample: isSample ? 1 : 0,
      ProductionCols.notes: notes.trim(),
    };
  }

  factory ProductionEntry.fromMap(Map<String, dynamic> map) {
    final parsedDate =
        DateParseUtils.parseFlexible((map[ProductionCols.date] ?? '').toString()) ??
            DateTime.now();
    final parsedCreated =
        DateTime.tryParse((map[ProductionCols.createdAt] ?? '').toString()) ?? parsedDate;
    final rawMethod = (map[ProductionCols.calcMethod] ?? methodStitch).toString().trim();
    final normalizedMethod = rawMethod.toLowerCase().contains('meter')
        ? methodMeter
        : methodStitch;
    return ProductionEntry(
      id: (map[ProductionCols.id] as num?)?.toInt(),
      date: parsedDate,
      createdAt: parsedCreated,
      khataName: (map[ProductionCols.khataName] ?? '').toString().trim(),
      machineNo: (map[ProductionCols.machineNo] ?? '').toString().trim().toUpperCase(),
      shift: (map[ProductionCols.shift] ?? 'Day').toString().trim(),
      operatorName: (map[ProductionCols.operatorName] ?? '').toString().trim().toUpperCase(),
      frame: (map[ProductionCols.frame] ?? '').toString().trim(),
      threadBreakCount: (map[ProductionCols.threadBreak] as num?)?.toInt() ?? 0,
      totalStitch: (map[ProductionCols.totalStitch] as num?)?.toInt() ?? 0,
      finalStitch: (map[ProductionCols.finalStitch] as num?)?.toDouble() ?? 0.0,
      designNo: (map[ProductionCols.designNo] ?? '').toString().trim(),
      embTime: (map[ProductionCols.embTime] ?? '00:00').toString().trim(),
      calculationMethod: normalizedMethod,
      meter: (map[ProductionCols.meter] as num?)?.toDouble() ?? 0.0,
      itemType: (map[ProductionCols.itemType] ?? '').toString().trim(),
      heads: (map[ProductionCols.heads] as num?)?.toInt() ?? 12,
      rate: (map[ProductionCols.rate] as num?)?.toDouble() ?? 1.25,
      amount: (map[ProductionCols.amount] as num?)?.toDouble() ?? 0.0,
      finalAmount: (map[ProductionCols.finalAmount] as num?)?.toDouble() ?? 0.0,
      isBreakdown: ((map[ProductionCols.isBreakdown] as num?)?.toInt() ?? 0) == 1,
      isSample: ((map[ProductionCols.isSample] as num?)?.toInt() ?? 0) == 1,
      notes: (map[ProductionCols.notes] ?? '').toString().trim(),
    );
  }
}

