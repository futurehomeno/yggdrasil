import 'dart:math' as math;

import 'package:yggdrasil/src/components/yg_stacked_bar/models/_models.dart';

/// A stretch of a [YgStackedBar], in pixels from the left end of the bar.
class YgStackedBarSpan {
  const YgStackedBarSpan(this.left, this.right);

  /// A stretch without a width at [position]: nothing is drawn for it.
  const YgStackedBarSpan.collapsed(double position) : left = position, right = position;

  final double left;
  final double right;

  double get width => right - left;

  /// Whether there is nothing to draw for this stretch.
  bool get isEmpty => right <= left;

  @override
  bool operator ==(Object other) {
    return other is YgStackedBarSpan && other.left == left && other.right == right;
  }

  @override
  int get hashCode => Object.hash(left, right);

  @override
  String toString() => 'YgStackedBarSpan($left, $right)';
}

/// Where the segments of a [YgStackedBar] and the rest of its track lie
/// on a bar of a given width.
///
/// Without a gap and a minimum width, every segment is exactly as wide as
/// its share of the maximum and starts where the one before it ends. The
/// two change that:
/// - With a gap, what is drawn is set apart by it: the segments from each
///   other, and the last of them from the track showing through after it.
///   The room of the gaps is taken from all of them alike, so segments
///   adding up to the maximum still end at the end of the bar.
/// - With a minimum width, a segment too narrow to be seen is widened to
///   it. The room is taken from the wider segments, in proportion to what
///   they have above the minimum, so the segments together stay as long
///   as their values make them. Only when the others cannot give enough,
///   the segments together get longer than their values.
class YgStackedBarLayout {
  /// Lays out [segments] on a bar [width] pixels wide whose full width
  /// stands for [max].
  ///
  /// [gap] is the space kept between what is drawn, [minSegmentWidth] the
  /// least width a segment with a value is drawn with. Both in pixels,
  /// with zero for none.
  factory YgStackedBarLayout({
    required List<YgStackedBarSegment> segments,
    required double max,
    required double width,
    double gap = 0.0,
    double minSegmentWidth = 0.0,
  }) {
    final bool hasGaps = gap > 0.0;

    // Without a scale or a width there is nothing to place the segments
    // on: only the track is left.
    if (max <= 0.0 || width <= 0.0) {
      return YgStackedBarLayout._(
        spans: List<YgStackedBarSpan>.filled(segments.length, const YgStackedBarSpan.collapsed(0.0)),
        track: YgStackedBarSpan(0.0, math.max(width, 0.0)),
        max: max,
        width: width,
        starts: List<double>.filled(segments.length, 0.0),
        ends: List<double>.filled(segments.length, 0.0),
        restStart: 0.0,
        isLinear: true,
      );
    }

    // Where every segment starts and ends on the scale of the bar. What
    // reaches past the maximum is cut off there.
    final List<double> starts = <double>[];
    final List<double> ends = <double>[];
    double start = 0.0;
    for (final YgStackedBarSegment segment in segments) {
      final double end = start + segment.value;
      starts.add(math.min(start, max));
      ends.add(math.min(end, max));
      start = end;
    }

    final List<int> visible = <int>[
      for (int index = 0; index < segments.length; index++)
        if (ends[index] > starts[index]) index,
    ];
    final double filled = visible.isEmpty ? 0.0 : ends[visible.last];

    // The rest of the track is a piece of its own once there are gaps. A
    // rest too narrow to be seen is left out, so segments that add up to
    // the maximum but for a rounding error still end at the end of the
    // bar.
    final bool hasRest = (max - filled) / max * width >= _minRestWidth;
    final bool isRestSetApart = hasGaps && hasRest && visible.isNotEmpty;

    final int gapCount = hasGaps ? math.max(visible.length - 1 + (isRestSetApart ? 1 : 0), 0) : 0;

    // On a bar too narrow for them, the gaps shrink rather than take the
    // bar from the segments.
    final double effectiveGap = gapCount == 0 ? 0.0 : math.min(gap, width * _maxGapsShare / gapCount);
    final double usableWidth = width - effectiveGap * gapCount;

    // With gaps and no rest to show, the segments share the whole bar.
    final double scaleEnd = hasGaps && !hasRest && visible.isNotEmpty ? filled : max;

    final List<double> widths = <double>[
      for (final int index in visible) (ends[index] - starts[index]) / scaleEnd * usableWidth,
    ];
    final bool isWidened = _widenToMinimum(widths, minSegmentWidth: minSegmentWidth, usableWidth: usableWidth);

    // Without gaps and without a widened segment, every segment lies
    // exactly at its values.
    if (!hasGaps && !isWidened) {
      return YgStackedBarLayout._(
        spans: <YgStackedBarSpan>[
          for (int index = 0; index < segments.length; index++)
            YgStackedBarSpan(starts[index] / max * width, ends[index] / max * width),
        ],
        track: YgStackedBarSpan(0.0, width),
        max: max,
        width: width,
        starts: starts,
        ends: ends,
        restStart: filled / max * width,
        isLinear: true,
      );
    }

    final List<YgStackedBarSpan> spans = <YgStackedBarSpan>[];
    double cursor = 0.0;
    int visibleIndex = 0;
    for (int index = 0; index < segments.length; index++) {
      if (visibleIndex >= visible.length || visible[visibleIndex] != index) {
        spans.add(YgStackedBarSpan.collapsed(cursor));
        continue;
      }

      final double left = visibleIndex == 0 ? 0.0 : cursor + effectiveGap;
      // The last segment of a full bar ends exactly at its end, whatever
      // was lost to rounding on the way there.
      final bool endsTheBar = hasGaps && !hasRest && visibleIndex == visible.length - 1;
      final double right = endsTheBar ? width : math.min(left + widths[visibleIndex], width);

      spans.add(YgStackedBarSpan(left, right));
      cursor = right;
      visibleIndex++;
    }

    final double restStart = math.min(isRestSetApart ? cursor + effectiveGap : cursor, width);

    final YgStackedBarSpan? track;
    if (!hasGaps || visible.isEmpty) {
      // Drawn below the segments, over the whole bar.
      track = YgStackedBarSpan(0.0, width);
    } else if (hasRest && restStart < width) {
      track = YgStackedBarSpan(restStart, width);
    } else {
      track = null;
    }

    return YgStackedBarLayout._(
      spans: spans,
      track: track,
      max: max,
      width: width,
      starts: starts,
      ends: ends,
      restStart: restStart,
      isLinear: false,
    );
  }

  const YgStackedBarLayout._({
    required this.spans,
    required this.track,
    required this._max,
    required this._width,
    required this._starts,
    required this._ends,
    required this._restStart,
    required this._isLinear,
  });

  /// A rest of the track narrower than this is not shown as a piece of
  /// its own.
  static const double _minRestWidth = 1.0;

  /// The most of the bar its gaps may take together.
  static const double _maxGapsShare = 0.5;

  /// Where each segment lies, by its place in the list of segments.
  ///
  /// A segment without a value, or one that starts past the maximum, has
  /// an empty span at the place it would be drawn.
  final List<YgStackedBarSpan> spans;

  /// The stretch of the track to draw.
  ///
  /// Without gaps this is the whole bar, drawn below the segments. With
  /// gaps it is the rest of the bar after the last segment, or null when
  /// the segments leave no room for it.
  final YgStackedBarSpan? track;

  final double _max;
  final double _width;

  /// Where the segments start and end on the scale of the bar, by their
  /// place in the list of segments like [spans].
  final List<double> _starts;
  final List<double> _ends;

  /// Where the part of the scale after the last segment starts.
  final double _restStart;

  /// Whether every value lies at its share of the width.
  final bool _isLinear;

  /// Where [value] lies on the bar, from zero to its width.
  ///
  /// A value within a segment lies as far into the drawn segment as it is
  /// into its values, so a point marked at the end of a segment is at the
  /// end of the segment also when gaps or the minimum width moved it. A
  /// value below zero lies at the left end of the bar, one past the
  /// maximum at its right end.
  double xOf(double value) {
    if (_max <= 0.0 || _width <= 0.0) {
      return 0.0;
    }

    if (_isLinear) {
      return (value / _max * _width).clamp(0.0, _width);
    }

    if (value <= 0.0) {
      return 0.0;
    }

    for (int index = 0; index < spans.length; index++) {
      final YgStackedBarSpan span = spans[index];
      if (span.isEmpty || value > _ends[index]) {
        continue;
      }

      final double share = (value - _starts[index]) / (_ends[index] - _starts[index]);

      return span.left + share.clamp(0.0, 1.0) * span.width;
    }

    // Past the last segment: on the rest of the track.
    final double filled = _ends.isEmpty ? 0.0 : _ends.last;
    if (value >= _max || filled >= _max || _restStart >= _width) {
      return _width;
    }

    return _restStart + (value - filled) / (_max - filled) * (_width - _restStart);
  }

  /// Widens the [widths] below [minSegmentWidth] to it, at the cost of the
  /// wider ones. Returns whether a width was changed.
  static bool _widenToMinimum(
    List<double> widths, {
    required double minSegmentWidth,
    required double usableWidth,
  }) {
    if (minSegmentWidth <= 0.0 || widths.isEmpty) {
      return false;
    }

    // More segments than fit at the minimum share the bar alike.
    final double minimum = math.min(minSegmentWidth, usableWidth / widths.length);
    if (!widths.any((double width) => width < minimum)) {
      return false;
    }

    final double naturalTotal = widths.fold(0.0, (double total, double width) => total + width);

    // The segments together keep their length, unless that is less than
    // all of them need at the minimum.
    final double total = math.min(math.max(naturalTotal, minimum * widths.length), usableWidth);

    double widenedTotal = 0.0;
    for (int index = 0; index < widths.length; index++) {
      widths[index] = math.max(widths[index], minimum);
      widenedTotal += widths[index];
    }

    final double aboveMinimum = widenedTotal - minimum * widths.length;
    final double excess = widenedTotal - total;
    if (excess > 0.0 && aboveMinimum > 0.0) {
      final double kept = 1.0 - math.min(excess / aboveMinimum, 1.0);
      for (int index = 0; index < widths.length; index++) {
        widths[index] = minimum + (widths[index] - minimum) * kept;
      }
    }

    return true;
  }
}
