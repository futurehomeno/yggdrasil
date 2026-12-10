import 'package:flutter/painting.dart';

/// A value from which a chart series is drawn in a different color.
///
/// Thresholds cut a series horizontally into value zones: below the lowest
/// threshold the series keeps its own color, from the [value] of a threshold
/// up to the next one it is drawn in the [color] of that threshold. The line
/// of the series takes the color as is, its area fill a translucent version
/// of it, see [YgChartColors.areaFillOpacity].
///
/// For example power drawn in green, turning amber from 7 kW and orange from
/// 10 kW:
///
/// ```dart
/// thresholds: <YgChartThreshold>[
///   YgChartThreshold(value: 7.0, color: amber),
///   YgChartThreshold(value: 10.0, color: orange),
/// ],
/// ```
class YgChartThreshold {
  const YgChartThreshold({
    required this.value,
    required this.color,
  });

  /// The value the zone starts at, in the unit of the series.
  final double value;

  /// Color of the series from [value] up to the next threshold.
  final Color color;

  @override
  bool operator ==(Object other) {
    return other is YgChartThreshold && other.value == value && other.color == color;
  }

  @override
  int get hashCode => Object.hash(value, color);
}
