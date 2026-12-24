import '../../models/production_entry.dart';

/// Immutable calculation result returned by [CalculationEngine].
class CalculationResult {
  final double finalStitch;
  final double baseAmount;
  final double finalAmount;
  final String formulaBreakdown;

  const CalculationResult({
    required this.finalStitch,
    required this.baseAmount,
    required this.finalAmount,
    required this.formulaBreakdown,
  });
}

/// Pure, stateless production calculation engine supporting Stitch and Rate*Meter modes.
abstract final class CalculationEngine {
  static const String modeDividedHeadsFirst = 'DIVIDE_THEN_MULTIPLY';
  static const String modeDirectTotal = 'MULTIPLY_THEN_DIVIDE';

  static String formatRate(double rate) {
    if (rate == rate.roundToDouble()) {
      return rate.toStringAsFixed(0);
    }
    return rate
        .toStringAsFixed(4)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  static CalculationResult calculate({
    required int totalStitch,
    required double rate,
    required int heads,
    required double stitchDivider,
    required String formulaMode,
    required String calculationMethod,
    required double meter,
    bool isBreakdown = false,
  }) {
    if (isBreakdown) {
      return const CalculationResult(
        finalStitch: 0.0,
        baseAmount: 0.0,
        finalAmount: 0.0,
        formulaBreakdown: 'Machine Off (Breakdown) → ₹0.00',
      );
    }

    final safeDivider = stitchDivider <= 0 ? 1000.0 : stitchDivider;
    if (calculationMethod == ProductionEntry.methodMeter) {
      final total = meter * rate;
      return CalculationResult(
        finalStitch: totalStitch / safeDivider,
        baseAmount: total,
        finalAmount: total,
        formulaBreakdown: '${meter.toStringAsFixed(2)} mtr × ₹${formatRate(rate)} = ₹${total.toStringAsFixed(2)}',
      );
    }

    final finalStitch = totalStitch / safeDivider;
    final safeHeads = heads <= 0 ? 1 : heads;
    final double baseAmount;
    final double finalAmount;
    if (formulaMode == modeDirectTotal) {
      finalAmount = (totalStitch * rate * safeHeads) / safeDivider;
      baseAmount = finalAmount / safeHeads;
    } else {
      baseAmount = finalStitch * rate;
      finalAmount = baseAmount * safeHeads;
    }

    return CalculationResult(
      finalStitch: finalStitch,
      baseAmount: baseAmount,
      finalAmount: finalAmount,
      formulaBreakdown:
          '($totalStitch / ${safeDivider.toStringAsFixed(0)}) × ₹${formatRate(rate)} × $safeHeads heads = ₹${finalAmount.toStringAsFixed(2)}',
    );
  }
}

