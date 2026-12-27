import '../../models/production_entry.dart';
import '../utils/date_parse_utils.dart';

/// Centralized string repository for Production Pulse.
/// All UI labels, validation errors, snackbar alerts, tooltips, and shortcut hints
/// live in this single file to guarantee consistency across the entire application.
abstract final class AppStrings {
  // App Identity
  static const String appTitle = 'Production Pulse';
  static const String appTagline = 'Precision Embroidery Production Calculation';
  static const String appVersion = '1.2.0';
  static const String versionLabel = 'v1.2.0';

  // Navigation & Tabs
  static const String navSheet = 'Production Sheet';
  static const String navMatrix = 'Data Entry';
  static const String navMasters = 'Khata, Machine & Operator';
  static const String navBackup = 'Backup & Restore';
  static const String navSettings = 'Theme & Settings';

  // Shifts & Calculation Modes
  static const String shiftDay = 'Day';
  static const String shiftNight = 'Night';
  static const String shiftAll = 'All Shifts';
  static const String methodStitch = 'Stitch';
  static const String methodMeter = 'Rate * Meter';
  static const String allKhatas = 'All Khatas';
  static const String allMachines = 'All Machines';
  static const String allOperators = 'All Operators';

  // Production Field Headers
  static const String colIndex = '#';
  static const String colDate = 'Date';
  static const String colKhata = 'Khata';
  static const String colMachine = 'M.No';
  static const String colShift = 'Shift';
  static const String colOperator = 'Operator';
  static const String colFrame = 'Frame';
  static const String colTBreak = 'T.Break';
  static const String colStitch = 'Stitch';
  static const String colDesignNo = 'D.No';
  static const String colTime = 'Time';
  static const String colMeterSwitch = 'Meter?';
  static const String colItem = 'Item';
  static const String colMeter = 'Meter';
  static const String colHeads = 'Heads';
  static const String colRate = 'Rate';
  static const String colAmount = 'Amount';
  static const String colOff = 'Off';
  static const String colSample = 'Smp';
  static const String colNotes = 'Notes';
  static const String colAction = 'Action';

  // Buttons & Actions
  static const String btnAddProduction = 'Data Entry';
  static const String btnQuickAdd = 'Quick Add';
  static const String btnSave = 'Save';
  static const String btnSaveAll = 'Save All';
  static const String btnUpdate = 'Update';
  static const String btnEdit = 'Edit';
  static const String btnDelete = 'Delete';
  static const String btnCancel = 'Cancel';
  static const String btnSwap = 'Swap';
  static const String btnClear = 'Clear';
  static const String btnResetFilters = 'Reset Filters';
  static const String btnFilters = 'Filters';
  static const String btnHideFilters = 'Hide Filters';
  static const String btnExportPdf = 'Export PDF';
  static const String btnCreateBackup = 'Create JSON Backup';
  static const String btnChooseRestore = 'Choose .json or .db File';
  static const String btnRestoreNow = 'Restore Database';
  static const String btnResetDefaults = 'Reset Defaults';

  // Validation & Alerts
  static const String errRequiredStitch = 'Enter Stitch (> 0) or mark Machine Off';
  static const String errRequiredMeter = 'Enter Meter (> 0) for Meter mode';
  static const String errRequiredRate = 'Enter Rate (> 0)';
  static const String errRequiredHeads = 'Enter Heads (> 0)';
  static const String errRequiredOperator = 'Select Operator';
  static const String errRequiredDesign = 'Enter Design No.';
  static const String errDuplicateSlot =
      'An entry for this Date, Khata, Machine and Shift already exists.';
  static const String errDuplicateOpDesign =
      'Duplicate entry: Same Date + Shift + Operator + Design No.';
  static const String errDuplicateWork =
      'Duplicate work: Matching Stitch / Frame / T.Break / Design already exists!';

  /// Formats a human-readable conflict description naming the exact matching entry.
  static String formatDuplicateMatch(
    String headline,
    ProductionEntry match, {
    List<String> matchedFields = const [],
  }) {
    final dateStr = DateParseUtils.formatDmy(match.date);
    final qty = match.isBreakdown
        ? 'OFF'
        : (match.isMeterMode ? 'Mtr: ${match.meter}' : 'Stitch: ${match.totalStitch}');
    final parts = <String>[
      '$dateStr • ${match.khataName} • ${match.machineNo} (${match.shift})',
      if (match.operatorName.trim().isNotEmpty &&
          match.operatorName.trim().toUpperCase() != 'NONE')
        'Op: ${match.operatorName}',
      if (match.designNo.trim().isNotEmpty) 'D.No: ${match.designNo}',
      if (match.frame.trim().isNotEmpty) 'Frm: ${match.frame}',
      if (match.threadBreakCount > 0) 'T.Bk: ${match.threadBreakCount}',
      qty,
      if (match.isSample) '[SAMPLE]',
    ];
    final fieldsPart = matchedFields.isEmpty ? '' : ' [Matched: ${matchedFields.join(', ')}]';
    return '$headline$fieldsPart — Matched in: ${parts.join(' | ')}';
  }

  // Success & Info Messages
  static const String msgSaved = 'Production entry saved.';
  static const String msgUpdated = 'Production entry updated.';
  static const String msgDeleted = 'Entry moved to Trash.';
  static const String msgRestored = 'Database restored successfully.';
  static const String msgSettingsSaved = 'Theme & calculation settings saved.';
  static const String msgNoData = 'No production entries match the active filters.';

  // Splash Status
  static const String splashInitializing = 'Initializing production engine & local database...';
  static const String splashSeeding = 'Loading verified real factory data...';
  static const String splashReady = 'Ready';
}

