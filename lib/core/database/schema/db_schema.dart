/// Typed SQLite schema constants for Production Pulse.
/// Every table name, column name, and backup key is defined here as a constant
/// so no raw string literals are duplicated across models, DAOs, or backup logic.
abstract final class DbSchema {
  static const int databaseVersion = 5;
  static const String databaseFileName = 'production_pulse.db';

  /// Merges legacy Khata variants (`400 Area` -> `400`, `250 Area` -> `250`, `Beads Khatu` -> `Beads`).
  static String canonicalKhataName(String raw) {
    final n = raw.trim().toLowerCase();
    if (n == 'beads' || n == 'beads khatu') return 'Beads';
    if (n == '400' || n == '400 area' || n == '400 area khatu') return '400';
    if (n == '250' || n == '250 area' || n == '250 area khatu') return '250';
    return raw.trim();
  }
}

abstract final class DbTables {
  static const String khatas = 'khata_accounts';
  static const String machines = 'machines';
  static const String operators = 'operators';
  static const String production = 'production_entries';
  static const String settings = 'app_settings';
  static const String trash = 'deleted_entries';
  static const String auth = 'auth_store';
}

abstract final class KhataCols {
  static const String id = 'id';
  static const String name = 'name';
  static const String area = 'area';
  static const String displayOrder = 'display_order';
  static const String colorHex = 'color_hex';
  static const String isActive = 'is_active';
  static const String notes = 'notes';

  static const Set<String> all = {
    id, name, area, displayOrder, colorHex, isActive, notes,
  };
}

abstract final class MachineCols {
  static const String id = 'id';
  static const String machineNo = 'machine_no';
  static const String name = 'name';
  static const String khataName = 'khata_name';
  static const String headCapacity = 'head_capacity';
  static const String defaultOperator = 'default_operator';
  static const String isActive = 'is_active';
  static const String notes = 'notes';

  static const Set<String> all = {
    id, machineNo, name, khataName, headCapacity, defaultOperator, isActive, notes,
  };
}

abstract final class OperatorCols {
  static const String id = 'id';
  static const String name = 'name';
  static const String phone = 'phone';
  static const String gender = 'gender';
  static const String assignedMachines = 'assigned_machines';
  static const String isActive = 'is_active';
  static const String notes = 'notes';

  static const Set<String> all = {
    id, name, phone, gender, assignedMachines, isActive, notes,
  };
}

abstract final class ProductionCols {
  static const String id = 'id';
  static const String date = 'date';
  static const String createdAt = 'created_at';
  static const String khataName = 'khata_name';
  static const String machineNo = 'machine_no';
  static const String shift = 'shift';
  static const String operatorName = 'operator_name';
  static const String frame = 'frame';
  static const String threadBreak = 'thread_break_count';
  static const String totalStitch = 'total_stitch';
  static const String finalStitch = 'final_stitch';
  static const String designNo = 'design_no';
  static const String embTime = 'emb_design_time';
  static const String calcMethod = 'calculation_method';
  static const String meter = 'meter';
  static const String itemType = 'item_type';
  static const String heads = 'heads';
  static const String rate = 'rate';
  static const String amount = 'amount';
  static const String finalAmount = 'final_amount';
  static const String isBreakdown = 'is_breakdown';
  static const String isSample = 'is_sample';
  static const String notes = 'notes';

  static const Set<String> all = {
    id, date, createdAt, khataName, machineNo, shift, operatorName, frame,
    threadBreak, totalStitch, finalStitch, designNo, embTime, calcMethod,
    meter, itemType, heads, rate, amount, finalAmount, isBreakdown, isSample,
    notes,
  };
}

abstract final class SettingsCols {
  static const String id = 'id';
  static const String companyName = 'company_name';
  static const String currencySymbol = 'currency_symbol';
  static const String stitchDivider = 'stitch_divider';
  static const String stitchFormulaMode = 'stitch_formula_mode';
  static const String defaultRate = 'default_rate';
  static const String defaultHeads = 'default_heads';
  static const String availableRates = 'available_rates';
  static const String availableHeads = 'available_heads';
  static const String designItems = 'design_items';
  static const String lowStitchThreshold = 'low_stitch_threshold';
  static const String themeMode = 'theme_mode';
  static const String accentColorHex = 'accent_color_hex';
  static const String fontScale = 'font_scale';
  static const String uiDensity = 'ui_density';
  static const String borderRadius = 'border_radius';
  static const String dateFormat = 'date_format';
  static const String numberFormat = 'number_format';
  static const String editPin = 'edit_pin';
  static const String rankingFields = 'ranking_fields';
  static const String pdfColumnsJson = 'pdf_columns_json';
  static const String hotkeysJson = 'hotkeys_json';

  static const Set<String> all = {
    id, companyName, currencySymbol, stitchDivider, stitchFormulaMode,
    defaultRate, defaultHeads, availableRates, availableHeads, designItems,
    lowStitchThreshold, themeMode, accentColorHex, fontScale, uiDensity,
    borderRadius, dateFormat, numberFormat, editPin, rankingFields,
    pdfColumnsJson, hotkeysJson,
  };
}

abstract final class TrashCols {
  static const String id = 'id';
  static const String entryType = 'entry_type';
  static const String title = 'title';
  static const String payload = 'payload';
  static const String deletedAt = 'deleted_at';

  static const Set<String> all = {id, entryType, title, payload, deletedAt};
}

abstract final class AuthCols {
  static const String key = 'auth_key';
  static const String value = 'auth_value';
}

abstract final class BackupKeys {
  static const String app = 'app';
  static const String version = 'version';
  static const String exportedAt = 'exported_at';
  static const String khatas = 'khata_accounts';
  static const String machines = 'machines';
  static const String operators = 'operators';
  static const String production = 'production_entries';
  static const String settings = 'app_settings';
  static const String trash = 'deleted_entries';
  static const String auth = 'auth_store';
  // Legacy emb_cal keys for seamless import
  static const String legacyAccounts = 'accounts';
  static const String legacyEmployees = 'employees';
  static const String legacyProduction = 'production_records';
  static const String legacyRecords = 'records';
  static const String legacySettings = 'settings';
}

