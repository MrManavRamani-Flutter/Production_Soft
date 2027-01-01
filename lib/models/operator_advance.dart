/// Immutable ledger record for an Operator Advance, Kharch, Bonus, or Payment.
class OperatorAdvanceEntry {
  final String id;
  final DateTime date;
  final String operatorName;
  final String type; // 'Advance' | 'Kharch' | 'Payment' | 'Bonus'
  final double amount;
  final String notes;

  const OperatorAdvanceEntry({
    required this.id,
    required this.date,
    required this.operatorName,
    required this.type,
    required this.amount,
    this.notes = '',
  });

  /// Returns signed deduction from operator payable balance (Bonus adds, Advance/Kharch/Payment deduct).
  double get signedDeduction => type == 'Bonus' ? -amount : amount;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'operatorName': operatorName,
        'type': type,
        'amount': amount,
        'notes': notes,
      };

  factory OperatorAdvanceEntry.fromJson(Map<String, dynamic> json) => OperatorAdvanceEntry(
        id: (json['id'] ?? '').toString(),
        date: DateTime.tryParse((json['date'] ?? '').toString()) ?? DateTime.now(),
        operatorName: (json['operatorName'] ?? '').toString().trim().toUpperCase(),
        type: (json['type'] ?? 'Advance').toString(),
        amount: (json['amount'] as num?)?.toDouble() ?? double.tryParse((json['amount'] ?? '0').toString()) ?? 0.0,
        notes: (json['notes'] ?? '').toString(),
      );
}

