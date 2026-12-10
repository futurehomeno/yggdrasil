import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:yggdrasil/src/components/yg_chart/models/yg_chart_threshold.dart';

/// How one data series of a [YgLiveChart] is drawn.
///
/// The series only describes the look; its readings live in the
/// [YgLiveChartController] under the same [id].
class YgLiveChartSeries {
  const YgLiveChartSeries({
    required this.id,
    required this.unit,
    this.color,
    this.thresholds = const <YgChartThreshold>[],
  });

  /// Unique identifier of the series, the key its readings are stored
  /// under in the [YgLiveChartController].
  final String id;

  /// Unit of the values, for example 'kW', shown above the value axis.
  ///
  /// All series of a chart share the axis, so they must share the unit. A
  /// [YgLiveChart.sparkline] has no axis and does not show it.
  final String unit;

  /// Color of the series: the line takes it as is, the area below the line
  /// a translucent version of it.
  ///
  /// When null a color is automatically assigned from [YgChartColors] based
  /// on the position of the series in [YgLiveChart.series].
  final Color? color;

  /// Values from which the series is drawn in a different color, ordered
  /// by ascending value, see [YgChartThreshold].
  ///
  /// Below the lowest threshold the series keeps its own [color]. The dot
  /// at the end of the line takes the color of the zone its value is in.
  final List<YgChartThreshold> thresholds;

  /// Copy of this series with the given fields replaced.
  YgLiveChartSeries copyWith({
    Color? color,
  }) {
    return YgLiveChartSeries(
      id: id,
      unit: unit,
      color: color ?? this.color,
      thresholds: thresholds,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is YgLiveChartSeries &&
        other.id == id &&
        other.unit == unit &&
        other.color == color &&
        listEquals(other.thresholds, thresholds);
  }

  @override
  int get hashCode => Object.hash(id, unit, color, Object.hashAll(thresholds));
}
