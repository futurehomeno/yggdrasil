import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/models/_models.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/yg_stacked_bar_pings.dart';

/// Paints the bar, the markers and the pings of a [YgStackedBar].
///
/// The bar is a rounded track (like a progress bar) filled from its left
/// end with one stretch per segment, each as wide as its share of [max].
/// The markers are dotted vertical lines drawn over the bar, reaching out
/// above and below it. A ping is drawn around the end of a segment whose
/// value just arrived, see [pings].
class YgStackedBarPainter extends CustomPainter {
  YgStackedBarPainter({
    required this.segments,
    required this.markers,
    required this.max,
    required this.pings,
    required this.borderRadius,
    required this.trackColor,
    required this.markerColor,
  }) : super(repaint: pings);

  /// Height of the bar.
  static const double barHeight = 12.0;

  /// How far a marker reaches above and below the bar.
  static const double markerOvershoot = 8.0;

  /// Thickness of the line of a marker.
  static const double markerStrokeWidth = 2.0;

  /// Radius a ring of a ping starts at: the ring grows out of the bar.
  static const double pingMinRadius = barHeight / 2.0;

  /// Radius a ring of a ping has grown to when it has faded out.
  static const double pingMaxRadius = 13.0;

  /// Width of a ring of a ping.
  static const double pingStrokeWidth = 2.0;

  /// How far a ping reaches above and below the bar: as far as a marker,
  /// so a bar is as high with pings as it is with markers.
  static const double pingOvershoot = pingMaxRadius + pingStrokeWidth / 2.0 - barHeight / 2.0;

  /// Length of the dots of a marker and of the gaps between them. Five
  /// dots with their four gaps span a marker exactly.
  static const List<double> _markerDashArray = <double>[4.0, 2.0];

  // The rings of a ping are as strong as the ones of YgLiveChart.
  static const double _pingOpacity = 0.6;
  static const double _pingEchoOpacity = 0.45;

  final List<YgStackedBarSegment> segments;
  final List<YgStackedBarMarker> markers;

  /// The value the full width of the bar stands for.
  final double max;

  /// The pings currently running, by the index of their segment.
  final YgStackedBarPings pings;

  final BorderRadius borderRadius;

  /// Color of the bar where no segment covers it.
  final Color trackColor;

  /// Color of the markers without a color of their own.
  final Color markerColor;

  /// Whether one of [segments] is marked with a ping when its value
  /// changes, so the bar has to keep room for it.
  static bool hasPings(List<YgStackedBarSegment> segments) {
    return segments.any((YgStackedBarSegment segment) => segment.pingId != null);
  }

  /// Height of the canvas: the bar alone, or with the room its markers
  /// and pings need above and below it.
  static double heightOf({required bool hasMarkers, required bool hasPings}) {
    return barHeight + _overshootOf(hasMarkers: hasMarkers, hasPings: hasPings) * 2.0;
  }

  static double _overshootOf({required bool hasMarkers, required bool hasPings}) {
    return math.max(
      hasMarkers ? markerOvershoot : 0.0,
      hasPings ? pingOvershoot : 0.0,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Rect barRect = Rect.fromLTWH(
      0.0,
      _overshootOf(hasMarkers: markers.isNotEmpty, hasPings: hasPings(segments)),
      size.width,
      barHeight,
    );
    if (barRect.width <= 0.0) {
      return;
    }

    _paintBar(canvas, barRect);
    _paintMarkers(canvas, barRect);
    _paintPings(canvas, barRect, size);
  }

  void _paintBar(Canvas canvas, Rect barRect) {
    canvas.save();
    // scaleRadii keeps the rounded shape valid when the radius exceeds half
    // of the bar height.
    canvas.clipRRect(borderRadius.toRRect(barRect).scaleRadii());

    final Paint paint = Paint()..color = trackColor;
    canvas.drawRect(barRect, paint);

    // Without a positive max there is no scale to place the segments on.
    if (max > 0.0) {
      double start = 0.0;
      for (final YgStackedBarSegment segment in segments) {
        if (start >= max) {
          break;
        }

        // A segment reaching past the end of the bar is cut off there.
        final double end = start + segment.value;
        final double left = _xOf(start, barRect);
        final double right = _xOf(end, barRect);
        if (right > left) {
          paint.color = segment.color;
          canvas.drawRect(Rect.fromLTRB(left, barRect.top, right, barRect.bottom), paint);
        }

        start = end;
      }
    }

    canvas.restore();
  }

  void _paintMarkers(Canvas canvas, Rect barRect) {
    if (markers.isEmpty || max <= 0.0) {
      return;
    }

    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = markerStrokeWidth;

    // The line stays within the bar with its full thickness, also for a
    // marker at one of its ends.
    const double halfStroke = markerStrokeWidth / 2.0;
    final double firstX = barRect.left + halfStroke;
    final double lastX = barRect.right - halfStroke;

    for (final YgStackedBarMarker marker in markers) {
      final double x = (barRect.left + marker.value / max * barRect.width).clamp(
        firstX,
        lastX < firstX ? firstX : lastX,
      );

      paint.color = marker.color ?? markerColor;
      canvas.drawPath(
        dashPath(
          Path()
            ..moveTo(x, barRect.top - markerOvershoot)
            ..lineTo(x, barRect.bottom + markerOvershoot),
          dashArray: CircularIntervalList<double>(_markerDashArray),
        ),
        paint,
      );
    }
  }

  /// Paints the pings above everything else: two rings around the end of
  /// every segment whose value just arrived.
  void _paintPings(Canvas canvas, Rect barRect, Size size) {
    if (!pings.isRunning || max <= 0.0) {
      return;
    }

    canvas.save();
    // A ping near an end of the bar is cut off there, so nothing is
    // painted outside of the canvas.
    canvas.clipRect(Offset.zero & size);

    double end = 0.0;
    for (final (int index, YgStackedBarSegment segment) in segments.indexed) {
      end += segment.value;

      final Duration? elapsed = pings.elapsedOf(index);
      if (elapsed == null) {
        continue;
      }

      final Offset center = Offset(_xOf(end, barRect), barRect.center.dy);
      _paintPingRing(canvas, center, segment.color, elapsed: elapsed, opacity: _pingOpacity);
      _paintPingRing(
        canvas,
        center,
        segment.color,
        elapsed: elapsed - YgStackedBarPings.echoDelay,
        opacity: _pingEchoOpacity,
      );
    }

    canvas.restore();
  }

  /// Paints one expanding, fading ring of a ping.
  void _paintPingRing(
    Canvas canvas,
    Offset center,
    Color color, {
    required Duration elapsed,
    required double opacity,
  }) {
    if (elapsed < Duration.zero || elapsed >= YgStackedBarPings.ringDuration) {
      return;
    }

    final double progress = elapsed.inMicroseconds / YgStackedBarPings.ringDuration.inMicroseconds;
    final double radius = pingMinRadius + (pingMaxRadius - pingMinRadius) * Curves.easeOutCubic.transform(progress);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = color.withValues(alpha: color.a * opacity * (1.0 - progress))
        ..strokeWidth = pingStrokeWidth
        ..style = PaintingStyle.stroke,
    );
  }

  /// Where [value] lies on the bar. A value past [max] lies at the end of
  /// the bar.
  double _xOf(double value, Rect barRect) {
    return barRect.left + (value > max ? max : value) / max * barRect.width;
  }

  @override
  bool shouldRepaint(covariant YgStackedBarPainter oldDelegate) {
    return !listEquals(oldDelegate.segments, segments) ||
        !listEquals(oldDelegate.markers, markers) ||
        oldDelegate.max != max ||
        oldDelegate.pings != pings ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.markerColor != markerColor;
  }
}
