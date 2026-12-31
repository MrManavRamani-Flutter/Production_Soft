import 'dart:async';
import 'package:flutter/foundation.dart';

import 'google_drive_config.dart';

/// Periodic background backup scheduler for Desktop Master (default every 2 hours).
class AutoBackupScheduler {
  final Duration interval;
  final Future<void> Function() onTick;
  Timer? _timer;
  bool _running = false;

  AutoBackupScheduler({
    Duration? interval,
    required this.onTick,
  }) : interval = interval ?? GoogleDriveConfig.autoBackupInterval;

  bool get isActive => _timer != null && _timer!.isActive;

  void start() {
    if (isActive) return;
    _timer = Timer.periodic(interval, (_) => _trigger());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _trigger() async {
    if (_running) return;
    _running = true;
    try {
      await onTick();
    } catch (e) {
      debugPrint('AutoBackupScheduler tick error: $e');
    } finally {
      _running = false;
    }
  }

  void dispose() => stop();
}

