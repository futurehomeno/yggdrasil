import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_axis_math.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_colors.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_painter.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_threshold_zones.dart';
import 'package:yggdrasil/src/components/yg_live_chart/models/_models.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_controller.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_scene.dart';

/// Builds the label of a moment on the time axis of a [YgLiveChart].
typedef YgLiveChartTimeLabelBuilder = String Function(DateTime time);

/// Paints the grid, axis labels, lines, areas and heads of a [YgLiveChart].
///
/// The readings come from [controller], their animated position from
/// [scene]. The grid, the value axis and the label rows deliberately look
/// like the ones of [YgChartPainter], so both charts read as one family.
///
/// Without [showAxes] only the lines, areas and heads are painted, see
/// [YgLiveChart.sparkline].
class YgLiveChartPainter extends CustomPainter {
  YgLiveChartPainter({
    required this.controller,
    required this.scene,
    required this.series,
    required this.showAxes,
    this.bottomInset = 0.0,
    this.scrubWindowFraction,
    this.scrubColor,
    this.scrubRingColor,
    required this.timeLabelBuilder,
    required this.axisTextStyle,
    required this.gridColor,
    required this.baselineColor,
    required this.surfaceColor,
    required this.textCache,
    required Listenable repaint,
  }) : _marks = _YgLiveChartMarks.of(showAxes: showAxes),
       super(repaint: repaint);

  /// Distance between the head of the newest series and the right edge of
  /// the plot of a chart with axes, leaving room for its dot.
  static const double _axesHeadInset = 8.0;

  static const double _axisLabelPadding = 6.0;

  static const double _pingOpacity = 0.6;
  static const double _pingEchoOpacity = 0.45;

  /// Minimum free space between two labels of the time axis.
  static const double _timeLabelSpacing = 16.0;

  /// The distances between two labels of the time axis to pick from, so
  /// the labels always land on round clock times.
  static const List<Duration> _timeLabelSteps = <Duration>[
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 10),
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(hours: 1),
    Duration(hours: 2),
    Duration(hours: 3),
    Duration(hours: 6),
    Duration(hours: 12),
    Duration(days: 1),
  ];

  final YgLiveChartController controller;
  final YgLiveChartScene scene;

  /// The series to draw, with their colors resolved.
  final List<YgLiveChartSeries> series;

  /// Whether the grid, the value axis and the time axis are painted around
  /// the readings. Without them the readings take the whole chart.
  final bool showAxes;

  /// Height at the bottom of a chart without axes that its lines and dots
  /// stay out of, see [YgLiveChart.bottomInset].
  final double bottomInset;

  /// How far along the time window (0 at its start, 1 at its end) the
  /// scrub handle is drawn, see [YgLiveChart.onScrub]. Null draws none.
  final double? scrubWindowFraction;

  /// Color of the scrub handle, see [YgChartScrubHandle.colorOf].
  final Color? scrubColor;

  /// Color of the ring around the scrub handle, see
  /// [YgChartScrubHandle.ringColorOf].
  final Color? scrubRingColor;

  /// The sizes the lines, heads and pings are drawn at.
  final _YgLiveChartMarks _marks;

  final YgLiveChartTimeLabelBuilder timeLabelBuilder;
  final TextStyle axisTextStyle;
  final Color gridColor;
  final Color baselineColor;

  /// The surface behind the chart, used for the ring separating a head
  /// from its line.
  final Color surfaceColor;

  /// Reuses laid out text between the paints of an animation.
  final YgChartTextLayoutCache textCache;

  /// How far the canvas of a chart reaches beyond the chart itself, so the
  /// pings are painted inside of it.
  ///
  /// - With axes the ping of a head at the right edge of the plot reaches
  ///   beyond that edge.
  /// - Without them the ping stays within the width of the chart, but
  ///   reaches beyond its top or bottom when the head is close to those.
  static EdgeInsets canvasBleed({required bool showAxes}) {
    final _YgLiveChartMarks marks = _YgLiveChartMarks.of(showAxes: showAxes);

    return showAxes
        ? EdgeInsets.only(right: marks.pingReach - _axesHeadInset)
        : EdgeInsets.symmetric(vertical: marks.pingReach - marks.headReach);
  }

  /// How far along the time window (0 at its start, 1 at its end) the
  /// horizontal position [x] on a canvas of [size] is.
  ///
  /// A position beside the window counts as its nearest end. Null when the
  /// canvas has no room for the readings.
  double? windowFractionAt(double x, Size size) {
    final Rect chartRect = canvasBleed(showAxes: showAxes).deflateRect(Offset.zero & size);
    final Rect plotRect = _plotRectOf(chartRect);
    if (!_hasRoomForReadings(plotRect)) {
      return null;
    }

    return ((x - plotRect.left) / (plotRect.width - _headInset)).clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    // The chart itself: the canvas without the part only pings reach into.
    final Rect chartRect = canvasBleed(showAxes: showAxes).deflateRect(Offset.zero & size);
    final Rect plotRect = _plotRectOf(chartRect);

    if (!_hasRoomForReadings(plotRect)) {
      return;
    }

    if (showAxes) {
      _paintGridAndAxisLabels(canvas, plotRect);
    }

    final double? windowEnd = scene.windowEndMilliseconds;
    final double windowLength = scene.windowMilliseconds;
    if (windowEnd == null || windowLength <= 0.0) {
      return;
    }

    // The window ends at the head of the newest series, inside the plot so
    // its dot is not cut by the edge.
    final double headX = plotRect.right - _headInset;
    final double pixelsPerMillisecond = (headX - plotRect.left) / windowLength;
    double xOf(double timeMilliseconds) => headX - (windowEnd - timeMilliseconds) * pixelsPerMillisecond;

    if (showAxes) {
      _paintTimeLabels(
        canvas,
        plotRect,
        windowStart: windowEnd - windowLength,
        windowEnd: windowEnd,
        pixelsPerMillisecond: pixelsPerMillisecond,
        xOf: xOf,
      );
    }

    // With axes the areas are filled down to the zero line. Without them
    // there is no such line to stop at: they run down to the bottom edge
    // of the chart.
    final double fillBottom = showAxes ? _yFor(0.0, plotRect) : chartRect.bottom;

    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(
        plotRect.left,
        plotRect.top - _marks.lineWidth,
        plotRect.right,
        showAxes ? plotRect.bottom + _marks.lineWidth : chartRect.bottom,
      ),
    );
    final Map<String, YgLiveChartHead> heads = <String, YgLiveChartHead>{};
    for (final YgLiveChartSeries entry in series) {
      final YgLiveChartHead? head = scene.headOf(entry.id);
      if (head != null) {
        heads[entry.id] = head;
      }

      _paintSeries(canvas, plotRect, entry, head: head, fillBottom: fillBottom, xOf: xOf);
    }
    canvas.restore();

    // Above the data and outside of its clip: the ping reaches beyond the
    // plot.
    for (final YgLiveChartSeries entry in series) {
      final YgLiveChartHead? head = heads[entry.id];
      if (head == null) {
        continue;
      }

      // A reading beyond the range of the axis gets there before the axis
      // has moved to a range that fits it: until then its dot waits at the
      // edge of the plot, where its line is cut too.
      final Offset center = Offset(
        xOf(head.timeMilliseconds),
        _yFor(head.value, plotRect).clamp(plotRect.top, plotRect.bottom),
      );
      if (center.dx < plotRect.left || center.dx > plotRect.right) {
        // The newest reading of this series slid out of the window.
        continue;
      }

      _paintHead(canvas, entry, head: head, center: center);
    }

    // On top of everything, like the handle of [YgChart].
    final double? scrubWindowFraction = this.scrubWindowFraction;
    final Color? scrubColor = this.scrubColor;
    if (scrubWindowFraction != null && scrubColor != null) {
      YgChartScrubHandle.paint(
        canvas,
        x: plotRect.left + scrubWindowFraction * (headX - plotRect.left),
        top: plotRect.top,
        bottom: plotRect.bottom,
        color: scrubColor,
        ringColor: scrubRingColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant YgLiveChartPainter oldDelegate) {
    // Data and animation changes repaint through the repaint listenable,
    // so this only gates repaints caused by widget rebuilds.
    return oldDelegate.controller != controller ||
        oldDelegate.scene != scene ||
        !listEquals(oldDelegate.series, series) ||
        oldDelegate.showAxes != showAxes ||
        oldDelegate.bottomInset != bottomInset ||
        oldDelegate.scrubWindowFraction != scrubWindowFraction ||
        oldDelegate.scrubColor != scrubColor ||
        oldDelegate.scrubRingColor != scrubRingColor ||
        oldDelegate.timeLabelBuilder != timeLabelBuilder ||
        oldDelegate.axisTextStyle != axisTextStyle ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.baselineColor != baselineColor ||
        oldDelegate.surfaceColor != surfaceColor ||
        oldDelegate.textCache != textCache;
  }

  /// Distance between the head of the newest series and the right edge of
  /// the plot.
  ///
  /// With axes it only leaves room for the dot: the ping reaches beyond
  /// the plot, into the space around the chart. Without axes the chart may
  /// well reach to the edge of what surrounds it, so the whole ping is
  /// kept inside.
  double get _headInset => showAxes ? _axesHeadInset : _marks.pingReach;

  /// The area of the chart the readings are drawn in.
  Rect _plotRectOf(Rect chartRect) => showAxes ? _plotRectWithAxes(chartRect) : _plotRectWithoutAxes(chartRect);

  /// Whether [plotRect] is large enough to draw the time window in.
  bool _hasRoomForReadings(Rect plotRect) => plotRect.width > _headInset && plotRect.height > 0.0;

  /// The area the readings are drawn in, between the unit row above, the
  /// value labels to the left and the time labels below.
  Rect _plotRectWithAxes(Rect chartRect) {
    final String? unit = series.firstOrNull?.unit;
    final double leftInset = unit == null ? 0.0 : _measureGutterWidth(unit) + _axisLabelPadding;

    return Rect.fromLTRB(
      chartRect.left + leftInset,
      chartRect.top + YgChartPainter.unitRowHeight,
      chartRect.right,
      chartRect.bottom - YgChartPainter.xLabelRowHeight,
    );
  }

  /// The area the readings are drawn in when they take the whole chart:
  /// all of it, except for the [bottomInset] and the room a head at the
  /// highest or lowest value needs for its dot.
  Rect _plotRectWithoutAxes(Rect chartRect) {
    return Rect.fromLTRB(
      chartRect.left,
      chartRect.top + _marks.headReach,
      chartRect.right,
      chartRect.bottom - bottomInset - _marks.headReach,
    );
  }

  /// Paints the area and the line of one series, cut into the color zones
  /// of its thresholds.
  void _paintSeries(
    Canvas canvas,
    Rect plotRect,
    YgLiveChartSeries entry, {
    required YgLiveChartHead? head,
    required double fillBottom,
    required double Function(double timeMilliseconds) xOf,
  }) {
    final List<List<Offset>> runs = _runsOf(entry, plotRect, head: head, xOf: xOf);
    if (runs.isEmpty) {
      return;
    }

    final double lineWidth = _marks.lineWidth;
    final Paint fillPaint = Paint();
    final Paint linePaint = Paint()
      ..strokeWidth = lineWidth
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    YgChartThresholdZones.paint(
      canvas,
      bounds: plotRect,
      thresholds: entry.thresholds,
      baseColor: entry.color ?? baselineColor,
      yOf: (double value) => _yFor(value, plotRect),
      paintZone: (Color color) {
        fillPaint.color = color.withValues(alpha: color.a * YgChartColors.areaFillOpacity);
        linePaint.color = color;

        for (final List<Offset> run in runs) {
          if (run.length == 1) {
            // A single reading between gaps renders as a dot.
            canvas.drawCircle(run.first, lineWidth / 2.0, linePaint..style = PaintingStyle.fill);
            continue;
          }

          final Path line = Path()..addPolygon(run, false);
          final Path area = Path.from(line)
            ..lineTo(run.last.dx, fillBottom)
            ..lineTo(run.first.dx, fillBottom)
            ..close();

          canvas.drawPath(area, fillPaint);
          canvas.drawPath(line, linePaint..style = PaintingStyle.stroke);
        }
      },
    );
  }

  /// The gap-free runs of points the line of [entry] is drawn through.
  ///
  /// Every reading is drawn at its own position except the newest one,
  /// which is replaced by the animated [head]: the line grows out to a
  /// reading that just arrived instead of jumping to it.
  List<List<Offset>> _runsOf(
    YgLiveChartSeries entry,
    Rect plotRect, {
    required YgLiveChartHead? head,
    required double Function(double timeMilliseconds) xOf,
  }) {
    final List<YgLiveChartPoint> points = controller.pointsOf(entry.id);
    final int settledCount = head == null ? points.length : points.length - 1;

    final List<List<Offset>> runs = <List<Offset>>[];
    List<Offset> run = <Offset>[];
    for (int i = 0; i < settledCount; i++) {
      final YgLiveChartPoint point = points[i];
      if (point.value.isNaN) {
        if (run.isNotEmpty) {
          runs.add(run);
          run = <Offset>[];
        }
        continue;
      }

      run.add(Offset(xOf(point.time.millisecondsSinceEpoch.toDouble()), _yFor(point.value, plotRect)));
    }

    if (head != null) {
      run.add(Offset(xOf(head.timeMilliseconds), _yFor(head.value, plotRect)));
    }
    if (run.isNotEmpty) {
      runs.add(run);
    }

    return runs;
  }

  /// Paints the dot at the end of a line and, while a reading just
  /// arrived, the ping around it.
  void _paintHead(
    Canvas canvas,
    YgLiveChartSeries entry, {
    required YgLiveChartHead head,
    required Offset center,
  }) {
    final Color color = YgChartThresholdZones.colorAt(
      head.value,
      thresholds: entry.thresholds,
      baseColor: entry.color ?? baselineColor,
    );

    double radius = _marks.headRadius;
    final Duration? pingElapsed = scene.pingElapsedOf(entry.id);
    if (pingElapsed != null) {
      _paintPingRing(canvas, center, color, elapsed: pingElapsed, opacity: _pingOpacity);
      _paintPingRing(
        canvas,
        center,
        color,
        elapsed: pingElapsed - YgLiveChartScene.pingEchoDelay,
        opacity: _pingEchoOpacity,
      );

      // The dot swells while the head travels to the new reading.
      final double pulse = math.min(
        1.0,
        pingElapsed.inMicroseconds / YgLiveChartScene.arrivalDuration.inMicroseconds,
      );
      radius += _marks.headPulseRadius * math.sin(math.pi * pulse);
    }

    canvas.drawCircle(center, radius + _marks.headRingWidth / 2.0, Paint()..color = surfaceColor);
    canvas.drawCircle(center, radius - _marks.headRingWidth / 2.0, Paint()..color = color);
  }

  /// Paints one expanding, fading ring of a ping.
  void _paintPingRing(
    Canvas canvas,
    Offset center,
    Color color, {
    required Duration elapsed,
    required double opacity,
  }) {
    if (elapsed < Duration.zero || elapsed >= YgLiveChartScene.pingRingDuration) {
      return;
    }

    final double progress = elapsed.inMicroseconds / YgLiveChartScene.pingRingDuration.inMicroseconds;
    final double radius =
        _marks.pingMinRadius + (_marks.pingMaxRadius - _marks.pingMinRadius) * Curves.easeOutCubic.transform(progress);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = color.withValues(alpha: color.a * opacity * (1.0 - progress))
        ..strokeWidth = _marks.pingStrokeWidth
        ..style = PaintingStyle.stroke,
    );
  }

  /// Paints the gridlines with their value labels and the unit above them.
  void _paintGridAndAxisLabels(Canvas canvas, Rect plotRect) {
    final String? unit = series.firstOrNull?.unit;
    final bool showLabels = unit != null;
    if (unit != null && unit.isNotEmpty) {
      final TextPainter unitPainter = _layoutText(unit);
      unitPainter.paint(
        canvas,
        Offset(plotRect.left - _axisLabelPadding - unitPainter.width, plotRect.top - YgChartPainter.unitRowHeight),
      );
    }

    final Paint gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    final int tickCount = scene.tickCount;
    for (int i = 0; i < tickCount; i++) {
      final double fraction = i / (tickCount - 1);
      final double y = plotRect.bottom - fraction * plotRect.height;

      canvas.drawLine(Offset(plotRect.left, y), Offset(plotRect.right, y), gridPaint);

      if (showLabels) {
        _paintTickLabel(canvas, fraction: fraction, anchorX: plotRect.left - _axisLabelPadding, y: y);
      }
    }

    // The zero line is the baseline the areas are filled down to, so it is
    // slightly stronger than the other gridlines.
    if (scene.axisMin <= 0.0 && scene.axisMax >= 0.0) {
      final double zeroY = _yFor(0.0, plotRect);
      canvas.drawLine(
        Offset(plotRect.left, zeroY),
        Offset(plotRect.right, zeroY),
        Paint()
          ..color = baselineColor
          ..strokeWidth = 1.0,
      );
    }
  }

  /// Paints the labels of the time axis on round clock times.
  ///
  /// The labels move with the readings, so they stay true while the chart
  /// waits for the next one.
  void _paintTimeLabels(
    Canvas canvas,
    Rect plotRect, {
    required double windowStart,
    required double windowEnd,
    required double pixelsPerMillisecond,
    required double Function(double timeMilliseconds) xOf,
  }) {
    final DateTime start = DateTime.fromMillisecondsSinceEpoch(windowStart.ceil());
    final DateTime end = DateTime.fromMillisecondsSinceEpoch(windowEnd.floor());

    // Clock labels are about equally wide, so the two ends of the window
    // are enough to pick a step that keeps them apart.
    final double labelWidth = math.max(
      _layoutText(timeLabelBuilder(start)).width,
      _layoutText(timeLabelBuilder(end)).width,
    );
    final double minStepWidth = labelWidth + _timeLabelSpacing;
    final Duration step = _timeLabelSteps.firstWhere(
      (Duration step) => step.inMilliseconds * pixelsPerMillisecond >= minStepWidth,
      // A window too long for even the longest step is labelled every so
      // many of them, so the labels still keep apart.
      orElse: () {
        final Duration longest = _timeLabelSteps.last;

        return longest * (minStepWidth / (longest.inMilliseconds * pixelsPerMillisecond)).ceil();
      },
    );

    // Steps are counted from local midnight, so the labels land on round
    // clock times.
    final DateTime midnight = DateTime(start.year, start.month, start.day);
    final int stepsSinceMidnight = (start.difference(midnight).inMilliseconds / step.inMilliseconds).ceil();

    double? previousRight;
    for (DateTime tick = midnight.add(step * stepsSinceMidnight); !tick.isAfter(end); tick = tick.add(step)) {
      final TextPainter labelPainter = _layoutText(timeLabelBuilder(tick));
      final double left = xOf(tick.millisecondsSinceEpoch.toDouble()) - labelPainter.width / 2.0;
      if (left < plotRect.left || left + labelPainter.width > plotRect.right) {
        // A label that does not fully fit under the plot is left out
        // instead of clipped.
        continue;
      }

      // The step only keeps labels as wide as the ones at the ends of the
      // window apart. A custom label that is wider, for example the name of
      // a longer weekday, is left out where it would run into the one
      // before it.
      if (previousRight != null && left < previousRight + _timeLabelSpacing / 2.0) {
        continue;
      }

      labelPainter.paint(
        canvas,
        Offset(left, plotRect.bottom + (YgChartPainter.xLabelRowHeight - labelPainter.height) / 2.0),
      );
      previousRight = left + labelPainter.width;
    }
  }

  /// Width needed for the value labels and the unit.
  ///
  /// Measures both the previous and the new labels so the layout stays
  /// stable while they cross-fade.
  double _measureGutterWidth(String unit) {
    double gutterWidth = unit.isEmpty ? 0.0 : _layoutText(unit).width;

    final int tickCount = scene.tickCount;
    for (int i = 0; i < tickCount; i++) {
      final double fraction = i / (tickCount - 1);
      gutterWidth = math.max(gutterWidth, _layoutText(_axisLabelAt(fraction, previous: true)).width);
      gutterWidth = math.max(gutterWidth, _layoutText(_axisLabelAt(fraction, previous: false)).width);
    }

    return gutterWidth;
  }

  /// Paints the value label of one gridline.
  ///
  /// Instead of morphing through intermediate numbers while the axis range
  /// animates, the old label fades out and the new one fades in, both round
  /// values.
  void _paintTickLabel(
    Canvas canvas, {
    required double fraction,
    required double anchorX,
    required double y,
  }) {
    final double progress = scene.axisProgress;
    final String finalText = _axisLabelAt(fraction, previous: false);
    final String previousText = _axisLabelAt(fraction, previous: true);

    if (previousText == finalText || progress >= 1.0) {
      _paintFadedLabel(canvas, finalText, anchorX, y, opacity: 1.0);

      return;
    }

    _paintFadedLabel(canvas, finalText, anchorX, y, opacity: progress);
    _paintFadedLabel(canvas, previousText, anchorX, y, opacity: 1.0 - progress);
  }

  void _paintFadedLabel(
    Canvas canvas,
    String text,
    double anchorX,
    double y, {
    required double opacity,
  }) {
    final TextPainter labelPainter = _layoutText(text, opacity: opacity);
    labelPainter.paint(canvas, Offset(anchorX - labelPainter.width, y - labelPainter.height / 2.0));

    if (opacity < 1.0) {
      // Faded painters are transient (fully visible ones come from the
      // cache and are reused between frames).
      labelPainter.dispose();
    }
  }

  String _axisLabelAt(double fraction, {required bool previous}) {
    final double minValue = previous ? scene.previousAxisMin : scene.finalAxisMin;
    final double maxValue = previous ? scene.previousAxisMax : scene.finalAxisMax;
    final int precision = previous ? scene.previousAxisPrecision : scene.axisPrecision;

    return YgChartAxisMath.formatValue(minValue + fraction * (maxValue - minValue), precision);
  }

  double _yFor(double value, Rect plotRect) {
    final double minValue = scene.axisMin;
    final double range = scene.axisMax - minValue;
    if (range <= 0.0) {
      return plotRect.bottom;
    }

    return plotRect.bottom - ((value - minValue) / range) * plotRect.height;
  }

  TextPainter _layoutText(String text, {double opacity = 1.0}) {
    if (opacity >= 1.0) {
      return textCache.painterFor(text, axisTextStyle);
    }

    final Color color = axisTextStyle.color ?? const Color(0xff000000);

    return TextPainter(
      text: TextSpan(
        text: text,
        style: axisTextStyle.copyWith(color: color.withValues(alpha: color.a * opacity)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }
}

/// The sizes a [YgLiveChart] draws its lines, heads and pings at.
class _YgLiveChartMarks {
  const _YgLiveChartMarks({
    required this.lineWidth,
    required this.headRadius,
    required this.headPulseRadius,
    required this.headRingWidth,
    required this.pingMinRadius,
    required this.pingMaxRadius,
    required this.pingStrokeWidth,
  });

  /// For a chart with axes.
  static const _YgLiveChartMarks _withAxes = _YgLiveChartMarks(
    lineWidth: 3.0,
    headRadius: 5.0,
    headPulseRadius: 1.5,
    headRingWidth: 2.5,
    pingMinRadius: 6.0,
    pingMaxRadius: 21.0,
    pingStrokeWidth: 2.0,
  );

  /// For a chart without axes, which is meant for little space: everything
  /// a size smaller.
  static const _YgLiveChartMarks _withoutAxes = _YgLiveChartMarks(
    lineWidth: 2.0,
    headRadius: 3.5,
    headPulseRadius: 1.0,
    headRingWidth: 2.0,
    pingMinRadius: 4.5,
    pingMaxRadius: 13.0,
    pingStrokeWidth: 1.5,
  );

  /// Width of the line of a series.
  final double lineWidth;

  /// Radius of the dot at the end of a line, measured to the middle of the
  /// ring separating it from the line.
  final double headRadius;

  /// How much the dot swells while its head travels to a new reading.
  final double headPulseRadius;

  /// Width of the ring separating the dot from its line.
  final double headRingWidth;

  /// Radius a ring of the ping starts at.
  final double pingMinRadius;

  /// Radius a ring of the ping has grown to when it has faded out.
  final double pingMaxRadius;

  /// Width of a ring of the ping.
  final double pingStrokeWidth;

  /// How far the dot reaches from the centre of its head, at its largest.
  double get headReach => headRadius + headPulseRadius + headRingWidth / 2.0;

  /// How far the ping reaches from the centre of its head.
  double get pingReach => pingMaxRadius + pingStrokeWidth / 2.0;

  static _YgLiveChartMarks of({required bool showAxes}) => showAxes ? _withAxes : _withoutAxes;
}
