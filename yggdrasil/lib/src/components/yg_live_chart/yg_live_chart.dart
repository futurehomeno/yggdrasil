import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:yggdrasil/src/components/yg_chart/enums/yg_chart_size.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_colors.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_painter.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_threshold_zones.dart';
import 'package:yggdrasil/src/components/yg_live_chart/models/_models.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_controller.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_painter.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_scene.dart';
import 'package:yggdrasil/src/theme/_theme.dart';
import 'package:yggdrasil/src/theme/tokens/extensions/_extensions.dart';
import 'package:yggdrasil/src/utils/_utils.dart';

/// Chart of readings over time that keeps up with live data.
///
/// Where [YgChart] shows one value per label, this chart places every
/// reading at the moment it was taken, so a history fetched at one
/// resolution and live readings arriving at their own pace share one line.
///
/// - The readings live in a [YgLiveChartController]: pass the history
///   through [YgLiveChartController.setHistory] and every live reading
///   through [YgLiveChartController.add].
/// - The chart shows the [YgLiveChartController.window] ending at the
///   newest reading. It only moves when a reading arrives; the controller
///   drops the readings that slid out of the window.
/// - A newly arrived reading is marked with a ping: the line grows out to
///   it and rings expand around the dot at its end.
/// - Every series is drawn as a line in its color with a translucent area
///   down to the zero line. With [YgLiveChartSeries.thresholds] the series
///   changes color per value zone.
/// - The value axis looks and scales like the one of [YgChart]; the time
///   axis is labelled with round clock times, see [timeLabelBuilder].
/// - Users who disabled animations get the new readings without movement
///   or ping.
/// - Long pressing the chart marks the pressed moment with the scrub
///   handle of [YgChart] and reports the values at it, see [onScrub].
/// - Where there is no room for axes, [YgLiveChart.sparkline] shows the
///   readings alone.
class YgLiveChart extends StatefulWidget with StatefulWidgetDebugMixin {
  const YgLiveChart({
    super.key,
    required this.controller,
    required this.series,
    YgChartSize this.size = YgChartSize.medium,
    this.timeLabelBuilder,
    this.onScrub,
  }) : bottomInset = 0.0;

  /// The readings alone: the lines with their areas and the dots with
  /// their pings, without grid, axes, labels or unit.
  ///
  /// A glance at live data for little space, for example along the bottom
  /// of a card:
  ///
  /// - It takes all the space its parent offers, so it has to be given a
  ///   width and a height.
  /// - The lines start at its left edge and the areas are filled down to
  ///   its bottom edge. The lines end short of its right edge, as far as
  ///   the ping reaches, so a parent that clips does not cut the ping.
  /// - A ping close to the top or bottom edge is painted beyond that
  ///   edge.
  /// - The lines, dots and pings are drawn a size smaller.
  /// - The values are scaled like in the chart with axes: from zero to a
  ///   round value above the highest reading.
  /// - A caption can be shown on top of its bottom edge, see
  ///   [bottomInset].
  const YgLiveChart.sparkline({
    super.key,
    required this.controller,
    required this.series,
    this.bottomInset = 0.0,
  }) : assert(bottomInset >= 0.0, 'The bottom inset of a YgLiveChart sparkline can not be negative.'),
       size = null,
       timeLabelBuilder = null,
       onScrub = null;

  /// Holds the readings of the chart, owned by the caller.
  final YgLiveChartController controller;

  /// The data series shown on the chart, see [YgLiveChartSeries].
  ///
  /// The order determines the paint order: later series are drawn on top.
  final List<YgLiveChartSeries> series;

  /// Size of the chart canvas, see [YgChartSize].
  ///
  /// Null for a [YgLiveChart.sparkline], which takes the size of its
  /// parent.
  final YgChartSize? size;

  /// Height at the bottom of a [YgLiveChart.sparkline] that its lines and
  /// dots stay out of: the lowest value is drawn above it.
  ///
  /// The areas are still filled through it down to the bottom edge, which
  /// makes it the place for a caption shown on top of the chart.
  final double bottomInset;

  /// Builds the labels of the time axis.
  ///
  /// Called with round local clock times. When null the time is shown as
  /// hours and minutes on a 24 hour clock, for example '09:15'.
  final YgLiveChartTimeLabelBuilder? timeLabelBuilder;

  /// Called while the chart is long pressed, with the moment the press
  /// points at and the value of every series at it. Called with null when
  /// the press ends.
  ///
  /// - The pressed moment is marked with the scrub handle of [YgChart],
  ///   which follows the finger.
  /// - A press before the first reading points at that reading: the handle
  ///   only marks moments a line is drawn at.
  /// - The chart keeps moving under a press that is held, so the callback
  ///   is called again when a reading arrives.
  ///
  /// When null the chart does not react to a long press. A
  /// [YgLiveChart.sparkline] never does.
  final ValueChanged<YgLiveChartScrub?>? onScrub;

  @override
  State<YgLiveChart> createState() => _YgLiveChartState();
}

class _YgLiveChartState extends State<YgLiveChart> with SingleTickerProviderStateMixin {
  /// Roughly one axis value step per this many pixels of plot height, like
  /// [YgChart].
  static const double _axisStepHeight = 40.0;

  /// The fewest value steps an axis is divided into.
  static const int _minTickCount = 3;

  final YgLiveChartScene _scene = YgLiveChartScene();
  final YgChartTextLayoutCache _textCache = YgChartTextLayoutCache();
  final _YgLiveChartRepaintNotifier _repaint = _YgLiveChartRepaintNotifier();

  /// Advances the scene clock while something is animating; stopped in
  /// between, so a chart waiting for its next reading costs nothing.
  late final Ticker _ticker = createTicker(_onTick);

  /// The scene clock at the moment the ticker last stopped; a ticker
  /// counts from zero again every time it starts.
  Duration _clockOffset = Duration.zero;

  bool _animationsDisabled = false;

  /// The painter of the last build, which knows where on the canvas the
  /// time window is drawn.
  YgLiveChartPainter? _painter;

  /// How far along the time window (0 at its start, 1 at its end) the
  /// finger of a long press is. Null while the chart is not long pressed.
  double? _pressedWindowFraction;

  /// What the long press points at, as last reported through
  /// [YgLiveChart.onScrub].
  _YgLiveChartScrubTarget? _scrubTarget;

  bool _scrubUpdateScheduled = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncScene);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsDisabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncScene();
  }

  @override
  void didUpdateWidget(YgLiveChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncScene);
      widget.controller.addListener(_syncScene);
      // The readings of the new controller did not just arrive.
      _scene.reset();
    }

    if (widget.onScrub == null) {
      // Nobody is listening for the end of a long press any more.
      _pressedWindowFraction = null;
      _scrubTarget = null;
    }

    _syncScene();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncScene);
    _ticker.dispose();
    _repaint.dispose();
    _textCache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final YgColor colors = context.tokens.colors;
    final YgChartSize? size = widget.size;
    final bool showAxes = size != null;
    final EdgeInsets canvasBleed = YgLiveChartPainter.canvasBleed(showAxes: showAxes);

    final YgLiveChartPainter painter = YgLiveChartPainter(
      controller: widget.controller,
      scene: _scene,
      series: _resolveSeriesColors(),
      showAxes: showAxes,
      bottomInset: widget.bottomInset,
      scrubWindowFraction: _scrubTarget?.windowFraction,
      scrubColor: YgChartScrubHandle.colorOf(context),
      scrubRingColor: YgChartScrubHandle.ringColorOf(context),
      timeLabelBuilder: widget.timeLabelBuilder ?? _defaultTimeLabel,
      axisTextStyle: context.tokens.textStyles.caption1Regular.copyWith(
        color: colors.textWeak,
      ),
      gridColor: colors.borderDefault.withValues(alpha: 0.4),
      baselineColor: colors.borderDefault,
      surfaceColor: colors.backgroundDefault,
      textCache: _textCache,
      repaint: _repaint,
    );
    _painter = painter;

    final Widget chart = Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        // The canvas reaches beyond the chart, so the ping around a head
        // at the edge of the chart is painted inside of it.
        Positioned(
          left: -canvasBleed.left,
          top: -canvasBleed.top,
          right: -canvasBleed.right,
          bottom: -canvasBleed.bottom,
          child: RepaintBoundary(
            child: CustomPaint(painter: painter),
          ),
        ),
      ],
    );

    // Without a size the chart is a sparkline, which takes the size of its
    // parent.
    if (size == null) {
      return SizedBox.expand(child: chart);
    }

    final Widget sizedChart = SizedBox(height: size.height, child: chart);
    if (widget.onScrub == null) {
      return sizedChart;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (LongPressStartDetails details) => _press(details.localPosition),
      onLongPressMoveUpdate: (LongPressMoveUpdateDetails details) => _press(details.localPosition),
      onLongPressEnd: (LongPressEndDetails details) => _release(),
      onLongPressCancel: _release,
      child: sizedChart,
    );
  }

  /// Amount of value steps the axis is divided into, based on the chart
  /// height.
  ///
  /// A sparkline shows no steps; they only round the range its values are
  /// scaled to.
  int get _tickCount {
    final YgChartSize? size = widget.size;
    if (size == null) {
      return _minTickCount;
    }

    final double plotHeight = size.height - YgChartPainter.unitRowHeight - YgChartPainter.xLabelRowHeight;

    return math.max(_minTickCount, plotHeight ~/ _axisStepHeight);
  }

  /// Retargets the scene to the readings of the controller and keeps the
  /// ticker running for as long as that takes to animate.
  void _syncScene() {
    assert(_debugValidateSeries());

    _scene.sync(
      controller: widget.controller,
      series: widget.series,
      tickCount: _tickCount,
      animate: !_animationsDisabled,
    );

    if (_scene.isAnimating && !_ticker.isActive) {
      _ticker.start();
    }

    _repaint.notify();

    if (_pressedWindowFraction != null) {
      _scheduleScrubUpdate();
    }
  }

  /// The long press started at, or moved to, [localPosition] on the chart.
  void _press(Offset localPosition) {
    final Size? chartSize = context.size;
    final YgLiveChartPainter? painter = _painter;
    if (chartSize == null || painter == null) {
      return;
    }

    final EdgeInsets canvasBleed = YgLiveChartPainter.canvasBleed(showAxes: true);
    _pressedWindowFraction = painter.windowFractionAt(
      localPosition.dx + canvasBleed.left,
      canvasBleed.inflateSize(chartSize),
    );

    _updateScrub();
  }

  void _release() {
    _pressedWindowFraction = null;
    _updateScrub();
  }

  /// Brings the scrub in line with the readings after they changed under
  /// a long press that is held.
  ///
  /// Not right away: readings may well be added while widgets are being
  /// built, when the listener of [YgLiveChart.onScrub] can not rebuild.
  void _scheduleScrubUpdate() {
    if (_scrubUpdateScheduled) {
      return;
    }

    _scrubUpdateScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scrubUpdateScheduled = false;
      if (mounted) {
        _updateScrub();
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Moves the scrub handle to what the long press points at now and
  /// reports it when that changed.
  void _updateScrub() {
    final double? pressedWindowFraction = _pressedWindowFraction;
    final _YgLiveChartScrubTarget? target = pressedWindowFraction == null
        ? null
        : _scrubTargetAt(pressedWindowFraction);
    final _YgLiveChartScrubTarget? previousTarget = _scrubTarget;
    if (target?.windowFraction == previousTarget?.windowFraction && target?.scrub == previousTarget?.scrub) {
      return;
    }

    setState(() => _scrubTarget = target);

    if (target?.scrub != previousTarget?.scrub) {
      widget.onScrub?.call(target?.scrub);
    }
  }

  /// What a long press at [pressedWindowFraction] of the time window
  /// points at.
  ///
  /// A press before the first reading points at that reading, so the
  /// handle only marks moments a line is drawn at. Null while there are no
  /// readings.
  _YgLiveChartScrubTarget? _scrubTargetAt(double pressedWindowFraction) {
    final YgLiveChartController controller = widget.controller;
    final DateTime? latest = controller.latestTime;
    DateTime? earliest;
    for (final YgLiveChartSeries series in widget.series) {
      // A series starting with a gap has no line before its first value.
      final DateTime? first = controller
          .pointsOf(series.id)
          .where((YgLiveChartPoint point) => !point.value.isNaN)
          .firstOrNull
          ?.time;
      if (first != null && (earliest == null || first.isBefore(earliest))) {
        earliest = first;
      }
    }

    if (latest == null || earliest == null) {
      return null;
    }

    final int windowMicroseconds = controller.window.inMicroseconds;
    final DateTime windowStart = latest.subtract(controller.window);
    DateTime time = windowStart.add(
      Duration(microseconds: (windowMicroseconds * pressedWindowFraction).round()),
    );
    if (time.isBefore(earliest)) {
      time = earliest;
    }

    return _YgLiveChartScrubTarget(
      windowFraction: time.difference(windowStart).inMicroseconds / windowMicroseconds,
      scrub: YgLiveChartScrub(
        time: time,
        values: <String, double>{
          for (final YgLiveChartSeries series in widget.series)
            if (controller.valueAt(series.id, time) case final double value) series.id: value,
        },
      ),
    );
  }

  void _onTick(Duration elapsed) {
    _scene.now = _clockOffset + elapsed;

    if (!_scene.isAnimating) {
      _clockOffset = _scene.now;
      _ticker.stop();
    }

    _repaint.notify();
  }

  /// The series with their color filled in, assigned like [YgChart] does.
  List<YgLiveChartSeries> _resolveSeriesColors() {
    final List<Color> colors = YgChartColors.resolveAutoColors(
      context,
      <Color?>[for (final YgLiveChartSeries series in widget.series) series.color],
    );

    return <YgLiveChartSeries>[
      for (final (int index, YgLiveChartSeries series) in widget.series.indexed)
        series.color != null ? series : series.copyWith(color: colors[index]),
    ];
  }

  static String _defaultTimeLabel(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  bool _debugValidateSeries() {
    final Set<String> seriesIds = <String>{};
    final String? unit = widget.series.firstOrNull?.unit;

    for (final YgLiveChartSeries series in widget.series) {
      assert(
        seriesIds.add(series.id),
        'YgLiveChart series ids must be unique, found duplicate "${series.id}".',
      );
      assert(
        series.unit == unit,
        'All YgLiveChart series share the value axis and must share the same '
        'unit, found "$unit" and "${series.unit}".',
      );
      assert(
        YgChartThresholdZones.areAscending(series.thresholds),
        'The thresholds of YgLiveChart series "${series.id}" must be ordered '
        'by strictly ascending value.',
      );
    }

    return true;
  }
}

/// What a long press on the chart points at, and where its handle is
/// drawn.
class _YgLiveChartScrubTarget {
  const _YgLiveChartScrubTarget({
    required this.windowFraction,
    required this.scrub,
  });

  /// How far along the time window (0 at its start, 1 at its end) the
  /// pointed at moment is.
  final double windowFraction;

  final YgLiveChartScrub scrub;
}

/// Repaints the chart canvas without rebuilding the widget.
class _YgLiveChartRepaintNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}
