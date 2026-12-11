import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/enums/_enums.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/models/_models.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/yg_stacked_bar_painter.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/yg_stacked_bar_pings.dart';
import 'package:yggdrasil/src/theme/_theme.dart';
import 'package:yggdrasil/src/theme/tokens/extensions/_extensions.dart';
import 'package:yggdrasil/src/utils/_utils.dart';

/// A horizontal bar showing how values add up towards a maximum, with
/// points marked on it - for example what was used so far, what is
/// expected on top of it, and the limit both are measured against.
///
/// - Shaped like a progress bar: a rounded track filled from the left with
///   one colored stretch per segment, one after the other, each as wide as
///   its share of [max]. The rest of the track shows through.
/// - [markers] are dotted vertical lines over the bar, at a value on the
///   same scale. They reach out above and below the bar, so a bar with
///   markers is taller than one without.
/// - A segment with a [YgStackedBarSegment.pingId] shows live data: every
///   new value is marked with a ping at the end of the segment, like a new
///   reading on a [YgLiveChart]. The ping reaches out above and below the
///   bar as far as a marker does, and the bar keeps that room free.
/// - The bar gives no meaning to its values: the colors of the segments
///   are the caller's, also when they pass a marker.
/// - With [YgStackedBarVariant.separated] the bar shows the parts of a
///   whole: its segments are set apart by a gap, and a part too small to
///   be seen is drawn a little wider than it is.
/// - It fills the available width.
class YgStackedBar extends StatefulWidget with StatefulWidgetDebugMixin {
  const YgStackedBar({
    super.key,
    required this.segments,
    required this.max,
    this.markers = const <YgStackedBarMarker>[],
    this.variant = YgStackedBarVariant.continuous,
  });

  /// The values shown on the bar, from its left end on.
  ///
  /// Each segment starts where the one before it ends. What reaches past
  /// [max] is not shown.
  ///
  /// Between builds the segments are told apart by their place in the
  /// list, so keep every segment with a [YgStackedBarSegment.pingId] in
  /// its place: moved to the place of another live segment, it is marked
  /// as if it just received a new value.
  final List<YgStackedBarSegment> segments;

  /// The value the full width of the bar stands for, in the unit of the
  /// segments and the markers.
  ///
  /// Must be greater than zero.
  final double max;

  /// The points marked on the bar with a dotted vertical line.
  final List<YgStackedBarMarker> markers;

  /// How the segments are set next to each other.
  ///
  /// [YgStackedBarVariant.continuous], the default, draws every segment
  /// exactly as wide as its share of [max], directly after the one before
  /// it.
  ///
  /// [YgStackedBarVariant.separated] keeps a gap between the segments, and
  /// between the last of them and the rest of the track, through which
  /// whatever lies behind the bar shows. A segment with a value is never
  /// narrower than a few pixels then: the room it needs is taken from the
  /// wider segments. Segments that add up to [max] still fill the bar.
  final YgStackedBarVariant variant;

  @override
  State<YgStackedBar> createState() => _YgStackedBarState();
}

class _YgStackedBarState extends State<YgStackedBar> with SingleTickerProviderStateMixin {
  final YgStackedBarPings _pings = YgStackedBarPings();

  /// Advances the clock of the pings while one is running; stopped in
  /// between, so a bar waiting for its next value costs nothing.
  late final Ticker _ticker;

  /// The clock of the pings at the moment the ticker last stopped; a
  /// ticker counts from zero again every time it starts.
  Duration _clockOffset = Duration.zero;

  bool _animationsDisabled = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsDisabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    // Nothing pings for users who disabled animations, also not what was
    // still running when they did.
    if (_animationsDisabled) {
      _pings.stopWhere((_) => true);
    }
  }

  @override
  void didUpdateWidget(YgStackedBar oldWidget) {
    super.didUpdateWidget(oldWidget);

    final List<YgStackedBarSegment> segments = widget.segments;
    final List<YgStackedBarSegment> oldSegments = oldWidget.segments;

    // A segment that is gone or no longer shows live data takes its ping
    // with it.
    _pings.stopWhere((int index) => index >= segments.length || segments[index].pingId == null);

    // Nothing pings for users who disabled animations.
    if (_animationsDisabled) {
      return;
    }

    for (int index = 0; index < segments.length && index < oldSegments.length; index++) {
      final Object? pingId = segments[index].pingId;
      final Object? oldPingId = oldSegments[index].pingId;

      // The first value of a segment did not just arrive: it is what the
      // segment starts with.
      if (pingId != null && oldPingId != null && pingId != oldPingId) {
        _pings.start(index);
      }
    }

    if (_pings.isRunning && !_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _pings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    assert(_debugValidateValues());

    final YgColor colors = context.tokens.colors;

    final double segmentGap;
    final double minSegmentWidth;
    switch (widget.variant) {
      case YgStackedBarVariant.continuous:
        segmentGap = 0.0;
        minSegmentWidth = 0.0;
        break;

      case YgStackedBarVariant.separated:
        segmentGap = YgStackedBarPainter.separatedSegmentGap;
        minSegmentWidth = YgStackedBarPainter.separatedMinSegmentWidth;
        break;
    }

    return SizedBox(
      height: YgStackedBarPainter.heightOf(
        hasMarkers: widget.markers.isNotEmpty,
        hasPings: YgStackedBarPainter.hasPings(widget.segments),
      ),
      width: double.infinity,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: YgStackedBarPainter(
            segments: widget.segments,
            markers: widget.markers,
            max: widget.max,
            pings: _pings,
            borderRadius: context.tokens.radii.xxl,
            trackColor: colors.backgroundWeak,
            markerColor: colors.iconDefault,
            segmentGap: segmentGap,
            minSegmentWidth: minSegmentWidth,
          ),
        ),
      ),
    );
  }

  void _onTick(Duration elapsed) {
    _pings.advanceTo(_clockOffset + elapsed);

    if (!_pings.isRunning) {
      _clockOffset = _pings.now;
      _ticker.stop();
    }
  }

  bool _debugValidateValues() {
    assert(
      widget.max > 0.0,
      'YgStackedBar max (${widget.max}) must be greater than zero.',
    );

    for (final YgStackedBarSegment segment in widget.segments) {
      assert(
        segment.value >= 0.0,
        'YgStackedBar segments must not be negative, found ${segment.value}.',
      );
    }

    return true;
  }
}
