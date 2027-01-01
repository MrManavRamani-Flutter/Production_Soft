import 'dart:convert';

import '../../models/operator_advance.dart';
import 'app_database.dart';

/// Persists Operator Advance / Kharch / Payment ledger in `auth_store` so it
/// automatically travels with JSON Backups & Google Drive Sync without schema changes.
abstract final class OperatorLedgerService {
  static const String storageKey = 'operator_advances_v1';

  static Future<List<OperatorAdvanceEntry>> loadAll() async {
    try {
      final raw = await AppDatabase.instance.getAuthValue(storageKey);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => OperatorAdvanceEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
    } catch (_) {
      return const [];
    }
  }

  static Future<List<OperatorAdvanceEntry>> loadForOperator(String operatorName) async {
    final target = operatorName.trim().toUpperCase();
    final all = await loadAll();
    return all.where((e) => e.operatorName.trim().toUpperCase() == target).toList();
  }

  static Future<void> addEntry(OperatorAdvanceEntry entry) async {
    final all = await loadAll();
    final next = [entry, ...all];
    await AppDatabase.instance.setAuthValue(
      storageKey,
      jsonEncode(next.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> deleteEntry(String id) async {
    final all = await loadAll();
    final next = all.where((e) => e.id != id).toList();
    await AppDatabase.instance.setAuthValue(
      storageKey,
      jsonEncode(next.map((e) => e.toJson()).toList()),
    );
  }

  static double totalPaidOrAdvance(List<OperatorAdvanceEntry> entries) =>
      entries.fold(0.0, (s, e) => s + e.signedDeduction);
}

