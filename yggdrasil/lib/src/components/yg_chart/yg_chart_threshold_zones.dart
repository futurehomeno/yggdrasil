import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:yggdrasil/src/components/yg_chart/models/yg_chart_threshold.dart';

/// Resolves and paints the value zones [YgChartThreshold]s cut a series
/// into.
///
/// Shared by [YgChart] and [YgLiveChart], so both color a series the same
/// way for the same thresholds.
class YgChartThresholdZones {
  const YgChartThresholdZones._();

  /// How far a zone reaches beyond the bounds it is painted in, so the
  /// outermost zones do not cut the stroke of a line running along the
  /// edge.
  static const double _boundsOverflow = 8.0;

  /// Whether [thresholds] are ordered by strictly ascending value, which
  /// both the painting and [colorAt] rely on.
  ///
  /// NaN is never in order: no zone can start at it.
  static bool areAscending(List<YgChartThreshold> thresholds) {
    for (int i = 0; i < thresholds.length; i++) {
      final double value = thresholds[i].value;
      if (value.isNaN || (i > 0 && value <= thresholds[i - 1].value)) {
        return false;
      }
    }

    return true;
  }

  /// The color a series with [baseColor] has at [value].
  static Color colorAt(
    double value, {
    required List<YgChartThreshold> thresholds,
    required Color baseColor,
  }) {
    Color color = baseColor;
    for (final YgChartThreshold threshold in thresholds) {
      if (value < threshold.value) {
        break;
      }

      color = threshold.color;
    }

    return color;
  }

  /// Calls [paintZone] once per value zone with the canvas clipped to that
  /// zone and the color the series has in it.
  ///
  /// [yOf] maps a value to its vertical position inside [bounds], the area
  /// the series is painted in. Without [thresholds] the series is painted
  /// once, unclipped, in [baseColor].
  static void paint(
    Canvas canvas, {
    required Rect bounds,
    required List<YgChartThreshold> thresholds,
    required Color baseColor,
    required double Function(double value) yOf,
    required void Function(Color color) paintZone,
  }) {
    if (thresholds.isEmpty) {
      paintZone(baseColor);

      return;
    }

    final double minY = bounds.top - _boundsOverflow;
    final double maxY = bounds.bottom + _boundsOverflow;

    // Zones are stacked bottom-up: every threshold closes the zone below
    // it and opens the next one.
    double zoneBottom = maxY;
    Color zoneColor = baseColor;
    for (int i = 0; i <= thresholds.length; i++) {
      final bool isTopZone = i == thresholds.length;
      final double zoneTop = isTopZone ? minY : math.min(zoneBottom, math.max(minY, yOf(thresholds[i].value)));

      if (zoneBottom > zoneTop) {
        canvas.save();
        canvas.clipRect(
          Rect.fromLTRB(
            bounds.left - _boundsOverflow,
            zoneTop,
            bounds.right + _boundsOverflow,
            zoneBottom,
          ),
        );
        paintZone(zoneColor);
        canvas.restore();
      }

      if (!isTopZone) {
        zoneBottom = zoneTop;
        zoneColor = thresholds[i].color;
      }
    }
  }
}
