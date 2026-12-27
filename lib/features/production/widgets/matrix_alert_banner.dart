import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_parse_utils.dart';
import '../../../models/app_preferences.dart';
import '../../../models/production_entry.dart';
import '../../../providers/production_state.dart';
import 'matrix_slot.dart';

/// Checks [slot] against both indexed saved entries (via [state.findBestFieldMatch])
/// and unsaved sibling rows in [allSlots], prioritizing Same Machine -> Same Khata -> Cross-Khata.
EntryMatchResult? evaluateBatchSlotMatch({
  required MatrixSlot slot,
  required List<MatrixSlot> allSlots,
  required DateTime selectedDate,
  required ProductionState state,
}) {
  if (slot.isLocked || slot.isBreakdown) return null;
  final stitch = slot.isMeter ? 0 : (int.tryParse(slot.stitchCtrl.text.trim()) ?? 0);
  final frame = slot.frameCtrl.text.trim();
  final tBreak = int.tryParse(slot.tBreakCtrl.text.trim()) ?? 0;
  final design = slot.designCtrl.text.trim();
  if (stitch <= 0 && frame.isEmpty && tBreak <= 0 && design.isEmpty) return null;

  var best = state.findBestFieldMatch(
    excludeId: slot.saved?.id,
    khata: slot.khata,
    machineNo: slot.machineNo,
    frame: frame,
    threadBreak: tBreak,
    totalStitch: stitch,
    designNo: design,
    isSample: slot.isSample,
  );

  final fLow = frame.toLowerCase();
  final dLow = design.toLowerCase();
  for (final s in allSlots) {
    if (s == slot || s.isLocked || s.isBreakdown || s.isSample != slot.isSample || !s.hasPendingInput) continue;
    final sStitch = s.isMeter ? 0 : (int.tryParse(s.stitchCtrl.text.trim()) ?? 0);
    final sFrame = s.frameCtrl.text.trim();
    final sTb = int.tryParse(s.tBreakCtrl.text.trim()) ?? 0;
    final sDesign = s.designCtrl.text.trim();
    final stitchHit = stitch > 0 && sStitch == stitch;
    final frameHit = fLow.isNotEmpty && sFrame.toLowerCase() == fLow;
    final tbHit = tBreak > 0 && sTb == tBreak;
    final dHit = dLow.isNotEmpty && sDesign.toLowerCase() == dLow;
    if (!stitchHit && !frameHit && !tbHit && !dHit) continue;
    final fields = <String>[
      if (stitchHit) 'Stitch',
      if (frameHit) 'Frame',
      if (tbHit || (sTb == tBreak && (stitchHit || frameHit || dHit))) 'T.Break',
      if (dHit) 'Design',
    ];
    final sameK = s.khata.toLowerCase() == slot.khata.toLowerCase();
    final sameM = sameK && s.machineNo.toUpperCase() == slot.machineNo.toUpperCase();
    final candidate = EntryMatchResult(
      entry: ProductionEntry(
        date: DateParseUtils.dateOnly(selectedDate),
        createdAt: DateTime.now(),
        khataName: s.khata,
        machineNo: s.machineNo,
        shift: s.shift,
        operatorName: s.operatorCtrl.text.trim().isEmpty ? 'NONE' : s.operatorCtrl.text.trim().toUpperCase(),
        frame: sFrame.toUpperCase(),
        threadBreakCount: sTb,
        totalStitch: sStitch,
        designNo: sDesign.toUpperCase(),
        isSample: s.isSample,
      ),
      matchedFields: fields,
      sameKhata: sameK,
      sameMachine: sameM,
      isHardDuplicate: (stitchHit && (frameHit || tbHit || dHit)) || (frameHit && tbHit && dHit),
      isUnsaved: true,
    );
    if (best == null || fields.length > best.matchedFields.length) best = candidate;
  }
  return best;
}

/// Reusable conflict / live field-match alert banner for Production Entry screens.
/// Displays red styling for hard duplicate blocks and amber styling for live warnings.
class MatrixAlertBanner extends StatelessWidget {
  final AppPreferences prefs;
  final String message;
  final bool isError;
  final String? badgeLabel;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;

  const MatrixAlertBanner({
    super.key,
    required this.prefs,
    required this.message,
    this.isError = false,
    this.badgeLabel,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final color = isError ? AppTheme.dangerRed : AppTheme.warningAmber;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        border: Border(bottom: BorderSide(color: color.withValues(alpha: 0.55))),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 8),
          if (badgeLabel != null && badgeLabel!.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                badgeLabel!,
                style: TextStyle(
                  fontSize: AppTheme.scaled(10.5, prefs),
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: SelectionArea(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: AppTheme.scaled(12, prefs),
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary(context, prefs),
                ),
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.my_location_rounded, size: 15),
              label: Text(actionLabel!),
            ),
          if (onDismiss != null)
            IconButton(
              tooltip: 'Dismiss',
              icon: const Icon(Icons.close_rounded, size: 16),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: onDismiss,
            ),
        ],
      ),
    );
  }
}
