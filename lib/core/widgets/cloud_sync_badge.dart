import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../cloud/drive_sync_manager.dart';
import '../theme/app_theme.dart';

/// Safely checks whether an item timestamp has been uploaded/synced to Google Drive.
bool isSyncedWithDrive(BuildContext context, DateTime? itemTime) {
  try {
    return context.watch<DriveSyncManager>().isItemSynced(itemTime);
  } catch (_) {
    return false;
  }
}

/// Checks sync status for master items (Khata, Machine, Operator) that may not carry
/// a DB `createdAt` column: synced when a Cloud backup exists and any local edit is older.
bool isMasterSyncedWithDrive(BuildContext context, DateTime? localModifiedAt) {
  try {
    final last = context.watch<DriveSyncManager>().lastSyncAt;
    if (last == null) return false;
    if (localModifiedAt == null) return true;
    return !localModifiedAt.isAfter(last);
  } catch (_) {
    return false;
  }
}

/// Visual indicator showing whether a record/user is verified on Google Drive Cloud
/// or still pending upload.
class CloudSyncBadge extends StatelessWidget {
  final bool synced;
  final double size;
  final bool showLabel;

  const CloudSyncBadge({
    super.key,
    required this.synced,
    this.size = 15,
    this.showLabel = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = synced ? AppTheme.successGreen : AppTheme.warningAmber;
    final icon = synced ? Icons.cloud_done_rounded : Icons.cloud_upload_outlined;
    final tooltip = synced
        ? 'Verified on Google Drive Cloud'
        : 'Pending Cloud Backup (Not uploaded yet)';

    if (!showLabel) {
      return Tooltip(
        message: tooltip,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Icon(icon, size: size, color: color),
        ),
      );
    }

    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: size - 1, color: color),
            const SizedBox(width: 4),
            Text(
              synced ? 'Cloud Verified' : 'Pending Cloud',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
