import 'package:flutter/material.dart';
import 'package:yggdrasil/src/components/yg_chart/enums/_enums.dart';
import 'package:yggdrasil/src/components/yg_chart/models/yg_chart_threshold.dart';

/// A single data series rendered in a [YgChart].
class YgChartSeries {
  const YgChartSeries({
    required this.id,
    required this.label,
    required this.values,
    required this.unit,
    this.type = YgChartSeriesType.bar,
    this.axis = YgChartAxis.left,
    this.color,
    this.lowerValues,
    this.upperValues,
    this.thresholds = const <YgChartThreshold>[],
  });

  /// Unique identifier of the series.
  ///
  /// Used to match series between data updates so changes can be animated,
  /// and to toggle series visibility through the legend.
  final String id;

  /// Human readable name of the series, shown in the legend.
  final String label;

  /// One value per x-axis label of the chart.
  ///
  /// Must have the same length as [YgChart.xLabels]. Negative values are
  /// supported and are drawn below the zero line. NaN values are rendered
  /// as gaps, for example the hours of the day in progress that have not
  /// happened yet; they are also excluded from the axis range.
  ///
  /// For [YgChartSeriesType.band] series this is the center line, typically
  /// the average of the values the band was computed from.
  final List<double> values;

  /// Unit of the values, for example 'kWh' or 'kr'.
  ///
  /// Shown above the axis this series is assigned to. All series assigned to
  /// the same axis must share the same unit.
  final String unit;

  /// How the series is rendered, see [YgChartSeriesType].
  final YgChartSeriesType type;

  /// The axis this series is scaled against, see [YgChartAxis].
  final YgChartAxis axis;

  /// Color of the series.
  ///
  /// When null a color is automatically assigned from [YgChartColors] based
  /// on the position of the series in [YgChart.series].
  final Color? color;

  /// Lower bound of the band around [values], one value per x-axis label.
  ///
  /// Required for [YgChartSeriesType.band] series and must be null for other
  /// types. The chart renders the values as given, so the caller is
  /// responsible for computing the bounds (for example the minimum of
  /// multiple sensors) and keeping them below [values].
  final List<double>? lowerValues;

  /// Upper bound of the band around [values], one value per x-axis label.
  ///
  /// See [lowerValues].
  final List<double>? upperValues;

  /// Values from which the series is drawn in a different color, ordered
  /// by ascending value, see [YgChartThreshold].
  ///
  /// Below the lowest threshold the series keeps its own [color], which is
  /// also the color of its legend marker. Only supported for series types
  /// with [YgChartSeriesType.supportsThresholds]. Empty by default.
  final List<YgChartThreshold> thresholds;

  /// Copy of this series with the given fields replaced.
  YgChartSeries copyWith({
    Color? color,
  }) {
    return YgChartSeries(
      id: id,
      label: label,
      values: values,
      unit: unit,
      type: type,
      axis: axis,
      color: color ?? this.color,
      lowerValues: lowerValues,
      upperValues: upperValues,
      thresholds: thresholds,
    );
  }
}
