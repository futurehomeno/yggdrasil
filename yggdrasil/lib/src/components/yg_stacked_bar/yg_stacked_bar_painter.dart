import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/models/_models.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/yg_stacked_bar_layout.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/yg_stacked_bar_pings.dart';

/// Paints the bar, the markers and the pings of a [YgStackedBar].
///
/// The bar is a rounded track (like a progress bar) filled from its left
/// end with one stretch per segment, each as wide as its share of [max].
/// The markers are dotted vertical lines drawn over the bar, reaching out
/// above and below it. A ping is drawn around the end of a segment whose
/// value just arrived, see [pings].
///
/// With a [segmentGap] the segments are set apart, and the bar shows
/// through between them whatever lies behind it. With a
/// [minSegmentWidth] no segment is too narrow to be seen. See
/// [YgStackedBarLayout] for where the segments lie then.
class YgStackedBarPainter extends CustomPainter {
  YgStackedBarPainter({
    required this.segments,
    required this.markers,
    required this.max,
    required this.pings,
    required this.borderRadius,
    required this.trackColor,
    required this.markerColor,
    this.segmentGap = 0.0,
    this.minSegmentWidth = 0.0,
  }) : super(repaint: pings);

  /// Height of the bar.
  static const double barHeight = 12.0;

  /// Space between the segments of a bar that sets them apart, the
  /// separated variant of [YgStackedBar].
  static const double separatedSegmentGap = 2.0;

  /// The least width of a segment of a bar that sets its segments apart.
  static const double separatedMinSegmentWidth = 4.0;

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

  /// Space kept between the segments, and between the last of them and
  /// the rest of the track. Zero for segments that follow each other
  /// directly.
  final double segmentGap;

  /// The least width a segment with a value is drawn with. Zero for
  /// segments exactly as wide as their values.
  final double minSegmentWidth;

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

    final YgStackedBarLayout layout = YgStackedBarLayout(
      segments: segments,
      max: max,
      width: barRect.width,
      gap: segmentGap,
      minSegmentWidth: minSegmentWidth,
    );

    _paintBar(canvas, barRect, layout);
    _paintMarkers(canvas, barRect, layout);
    _paintPings(canvas, barRect, size, layout);
  }

  void _paintBar(Canvas canvas, Rect barRect, YgStackedBarLayout layout) {
    canvas.save();
    // scaleRadii keeps the rounded shape valid when the radius exceeds half
    // of the bar height.
    canvas.clipRRect(borderRadius.toRRect(barRect).scaleRadii());

    final Paint paint = Paint()..color = trackColor;

    // Nothing is drawn where the segments are set apart, so what lies
    // behind the bar shows through the gaps.
    final YgStackedBarSpan? track = layout.track;
    if (track != null) {
      canvas.drawRect(_rectOf(track, barRect), paint);
    }

    // A segment without a value, or one starting past the end of the bar,
    // has nothing to draw.
    for (final (int index, YgStackedBarSegment segment) in segments.indexed) {
      final YgStackedBarSpan span = layout.spans[index];
      if (span.isEmpty) {
        continue;
      }

      paint.color = segment.color;
      canvas.drawRect(_rectOf(span, barRect), paint);
    }

    canvas.restore();
  }

  void _paintMarkers(Canvas canvas, Rect barRect, YgStackedBarLayout layout) {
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
      final double x = (barRect.left + layout.xOf(marker.value)).clamp(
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
  void _paintPings(Canvas canvas, Rect barRect, Size size, YgStackedBarLayout layout) {
    if (!pings.isRunning || max <= 0.0) {
      return;
    }

    canvas.save();
    // A ping near an end of the bar is cut off there, so nothing is
    // painted outside of the canvas.
    canvas.clipRect(Offset.zero & size);

    for (final (int index, YgStackedBarSegment segment) in segments.indexed) {
      final Duration? elapsed = pings.elapsedOf(index);
      if (elapsed == null) {
        continue;
      }

      // A segment reaching past the end of the bar ends there.
      final Offset center = Offset(barRect.left + layout.spans[index].right, barRect.center.dy);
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

  /// The part of the bar [span] covers.
  Rect _rectOf(YgStackedBarSpan span, Rect barRect) {
    return Rect.fromLTRB(barRect.left + span.left, barRect.top, barRect.left + span.right, barRect.bottom);
  }

  @override
  bool shouldRepaint(covariant YgStackedBarPainter oldDelegate) {
    return !listEquals(oldDelegate.segments, segments) ||
        !listEquals(oldDelegate.markers, markers) ||
        oldDelegate.max != max ||
        oldDelegate.pings != pings ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.markerColor != markerColor ||
        oldDelegate.segmentGap != segmentGap ||
        oldDelegate.minSegmentWidth != minSegmentWidth;
  }
}
