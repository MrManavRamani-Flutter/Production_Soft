import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Reusable viewport auto-scroll helpers so keyboard navigation ALWAYS keeps
/// the focused/selected row or field visible on screen without jitter.
abstract final class ScrollHelper {
  /// Ensures a mounted widget [ctx] inside a scrollable is visible, only scrolling
  /// when the widget is actually outside the comfortable viewport bounds.
  static void ensureContextVisible(BuildContext? ctx, {double padding = 28.0}) {
    if (ctx == null || !ctx.mounted) return;
    final ro = ctx.findRenderObject();
    if (ro == null || !ro.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(ro);
    final scrollable = Scrollable.maybeOf(ctx);
    if (viewport == null || scrollable == null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOut,
        alignment: 0.35,
      );
      return;
    }

    final pos = scrollable.position;
    final topReveal = viewport.getOffsetToReveal(ro, 0.0).offset;
    final bottomReveal = viewport.getOffsetToReveal(ro, 1.0).offset;

    // Widget is comfortably inside the viewport when pixels is between [bottomReveal + pad, topReveal - pad]
    final minAllowed = (bottomReveal + padding).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    final maxAllowed = (topReveal - padding).clamp(pos.minScrollExtent, pos.maxScrollExtent);

    double? target;
    if (pos.pixels < bottomReveal) {
      target = minAllowed;
    } else if (pos.pixels > topReveal) {
      target = maxAllowed;
    }
    if (target != null && (target - pos.pixels).abs() > 1.0) {
      pos.animateTo(
        target,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOut,
      );
    }
  }

  /// Ensures row [index] in a fixed-height [ListView.builder] is visible via [ctrl].
  static void ensureIndexVisible(
    ScrollController ctrl,
    int index,
    double itemExtent,
  ) {
    if (!ctrl.hasClients || index < 0 || itemExtent <= 0) return;
    final pos = ctrl.position;
    final itemTop = index * itemExtent;
    final itemBottom = itemTop + itemExtent;
    final viewTop = pos.pixels;
    final viewBottom = pos.pixels + pos.viewportDimension;

    double? target;
    if (itemTop < viewTop) {
      target = (itemTop - itemExtent * 0.5).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    } else if (itemBottom > viewBottom) {
      target = (itemBottom - pos.viewportDimension + itemExtent * 0.5)
          .clamp(pos.minScrollExtent, pos.maxScrollExtent);
    }
    if (target != null && (target - pos.pixels).abs() > 1.0) {
      ctrl.animateTo(
        target,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOut,
      );
    }
  }
}
