import 'dart:math' as math;

/// The math behind the value axes of the charts: round step sizes and the
/// labels rendered for them.
///
/// Shared by [YgChart] and [YgLiveChart], so both end up with the same axis
/// for the same data.
class YgChartAxisMath {
  const YgChartAxisMath._();

  static const int _maxPrecision = 3;

  /// Rounds [roughStep] up to a 1 / 2 / 2.5 / 5 multiple of a power of ten,
  /// so the axis labels end up as round numbers.
  static double niceStepFor(double roughStep) {
    assert(roughStep > 0.0, 'A nice step can only be found for a positive step, got $roughStep.');
    final double magnitude = math.pow(10.0, (math.log(roughStep) / math.ln10).floorToDouble()).toDouble();
    final double normalized = roughStep / magnitude;

    final double niceNormalized;
    if (normalized <= 1.0) {
      niceNormalized = 1.0;
    } else if (normalized <= 2.0) {
      niceNormalized = 2.0;
    } else if (normalized <= 2.5) {
      niceNormalized = 2.5;
    } else if (normalized <= 5.0) {
      niceNormalized = 5.0;
    } else {
      niceNormalized = 10.0;
    }

    return niceNormalized * magnitude;
  }

  /// The next nice step strictly larger than [step].
  ///
  /// Climbs the same 1 / 2 / 2.5 / 5 ladder as [niceStepFor] one rung at a
  /// time, so a range that barely does not fit is not blown up further than
  /// necessary.
  static double nextNiceStep(double step) {
    assert(step > 0.0, 'A next nice step can only be found for a positive step, got $step.');
    final double magnitude = math.pow(10.0, (math.log(step) / math.ln10).floorToDouble()).toDouble();
    final double normalized = step / magnitude;

    if (normalized < 2.0) {
      return 2.0 * magnitude;
    }
    if (normalized < 2.5) {
      return 2.5 * magnitude;
    }
    if (normalized < 5.0) {
      return 5.0 * magnitude;
    }

    return 10.0 * magnitude;
  }

  /// Smallest amount of decimals that renders multiples of [step] exactly.
  static int precisionFor(double step) {
    double scaled = step;
    for (int precision = 0; precision < _maxPrecision; precision++) {
      if ((scaled - scaled.roundToDouble()).abs() < 0.000001) {
        return precision;
      }
      scaled *= 10.0;
    }

    return _maxPrecision;
  }

  /// How many of the [intervals] of a zero-anchored axis lie below the zero
  /// line for the given value extent.
  static int negativeIntervalsFor(double rawMin, double rawMax, int intervals) {
    if (rawMin >= 0.0) {
      return 0;
    }
    if (rawMax <= 0.0) {
      return intervals;
    }

    final double negativeFraction = -rawMin / (rawMax - rawMin);
    final int negativeIntervals = (negativeFraction * intervals).ceil();

    return math.min(intervals, math.max(1, negativeIntervals));
  }

  /// The label of an axis [value] rendered with [precision] decimals.
  static String formatValue(double value, int precision) {
    // Avoid rendering '-0' for negative zero and rounding residue.
    final double safeValue = value.abs() < 0.000000001 ? 0.0 : value;

    return safeValue.toStringAsFixed(precision);
  }
}
