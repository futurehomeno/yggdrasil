import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/animation.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_axis_math.dart';
import 'package:yggdrasil/src/components/yg_live_chart/models/_models.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_controller.dart';

/// The animated view state of a [YgLiveChart]: where the time window, the
/// end of every line and the value axis currently are on their way to the
/// state of the [YgLiveChartController].
///
/// The readings themselves are never animated. What moves when a reading
/// arrives is:
///
/// - the time window, sliding to the new reading;
/// - the head of the series, the end of its line, travelling from the
///   previous reading to the new one. Both run on the same clock, so the
///   head of the newest series stays pinned to the right edge while the
///   line grows out of it;
/// - a ping, expanding rings around the head;
/// - the value axis, when the new reading changes its range.
///
/// All of it is driven by [now], a clock the chart advances every frame
/// while [isAnimating].
class YgLiveChartScene {
  YgLiveChartScene();

  /// How long the window and a head take to move to a new reading.
  static const Duration arrivalDuration = Duration(milliseconds: 360);

  /// How long one ring of the ping takes to expand and fade.
  static const Duration pingRingDuration = Duration(milliseconds: 700);

  /// How long after the first ring of a ping the second one follows.
  static const Duration pingEchoDelay = Duration(milliseconds: 160);

  /// How long the value axis takes to move to a new range, matching the
  /// data animation of [YgChart].
  static const Duration axisDuration = Duration(milliseconds: 700);

  static const Curve _arrivalCurve = Curves.easeOutQuart;
  static const Curve _axisCurve = Curves.easeInOutCubic;

  /// The current time on the animation clock of the chart.
  Duration now = Duration.zero;

  final Map<String, _YgLiveChartSeriesMotion> _motions = <String, _YgLiveChartSeriesMotion>{};

  _YgLiveChartAnimatedValue? _windowEnd;
  double _windowMilliseconds = 0.0;

  // The value axis. Like in YgChart the labels cross-fade between the
  // previous and the new round values instead of morphing through
  // intermediate numbers.
  final _YgLiveChartAnimatedValue _axisMin = _YgLiveChartAnimatedValue(0.0);
  final _YgLiveChartAnimatedValue _axisMax = _YgLiveChartAnimatedValue(1.0);
  bool _axisHasData = false;
  int _axisPrecision = 0;
  double _previousAxisMin = 0.0;
  double _previousAxisMax = 1.0;
  int _previousAxisPrecision = 0;
  int _tickCount = 3;

  /// Number of value steps (gridlines) shown on the axis.
  int get tickCount => _tickCount;

  /// Length of the time window, in milliseconds.
  double get windowMilliseconds => _windowMilliseconds;

  /// The (possibly mid-slide) end of the time window, in milliseconds
  /// since epoch. Null while there are no readings.
  double? get windowEndMilliseconds => _windowEnd?.at(now);

  /// Current (possibly mid-animation) lowest value of the axis.
  double get axisMin => _axisMin.at(now);

  /// Current (possibly mid-animation) highest value of the axis.
  double get axisMax => _axisMax.at(now);

  /// Lowest value of the axis once the running animation completes.
  double get finalAxisMin => _axisMin.target;

  /// Highest value of the axis once the running animation completes.
  double get finalAxisMax => _axisMax.target;

  /// Number of decimals needed to render the labels of the axis.
  int get axisPrecision => _axisPrecision;

  /// The range and precision the axis had before the running animation, so
  /// its labels can be cross-faded to the new ones.
  double get previousAxisMin => _previousAxisMin;
  double get previousAxisMax => _previousAxisMax;
  int get previousAxisPrecision => _previousAxisPrecision;

  /// Eased progress (0..1) of the running axis animation.
  double get axisProgress => _axisMax.progressAt(now);

  /// Whether anything is still moving at [now], so the chart has to keep
  /// painting frames.
  bool get isAnimating {
    if (_windowEnd?.isAnimatingAt(now) ?? false) {
      return true;
    }
    if (_axisMin.isAnimatingAt(now) || _axisMax.isAnimatingAt(now)) {
      return true;
    }

    for (final _YgLiveChartSeriesMotion motion in _motions.values) {
      if (motion.isAnimatingAt(now)) {
        return true;
      }
    }

    return false;
  }

  /// Where the end of the line of the series with [seriesId] currently is.
  ///
  /// Null when the series has no readings or ends in a gap.
  YgLiveChartHead? headOf(String seriesId) {
    final _YgLiveChartSeriesMotion? motion = _motions[seriesId];
    final _YgLiveChartAnimatedValue? time = motion?.time;
    final _YgLiveChartAnimatedValue? value = motion?.value;
    if (time == null || value == null) {
      return null;
    }

    return YgLiveChartHead(
      timeMilliseconds: time.at(now),
      value: value.at(now),
    );
  }

  /// How long ago the ping of the series with [seriesId] started.
  ///
  /// Null when no ping is running.
  Duration? pingElapsedOf(String seriesId) {
    final Duration? pingStart = _motions[seriesId]?.pingStart;
    if (pingStart == null) {
      return null;
    }

    final Duration elapsed = now - pingStart;

    return elapsed < pingRingDuration + pingEchoDelay ? elapsed : null;
  }

  /// Retargets the scene to the current state of [controller].
  ///
  /// A reading that arrived through [YgLiveChartController.add] since the
  /// last sync is animated to and pinged; every other change (history,
  /// window, series) is applied in place. A sync without changes, for
  /// example after a rebuild, leaves what is moving on its way. With
  /// [animate] false, for example for users who disabled animations,
  /// nothing moves or pings, also not what was still running.
  void sync({
    required YgLiveChartController controller,
    required List<YgLiveChartSeries> series,
    required int tickCount,
    required bool animate,
  }) {
    _windowMilliseconds = _millisecondsOf(controller.window);
    _motions.removeWhere((String id, _) => !series.any((YgLiveChartSeries entry) => entry.id == id));

    final DateTime? latestTime = controller.latestTime;
    bool anyArrival = false;
    double? dataMin;
    double? dataMax;

    void fitValue(double value) {
      dataMin = math.min(dataMin ?? value, value);
      dataMax = math.max(dataMax ?? value, value);
    }

    for (final YgLiveChartSeries entry in series) {
      final List<YgLiveChartPoint> points = controller.pointsOf(entry.id);
      final int arrivals = controller.arrivalsOf(entry.id);
      final _YgLiveChartSeriesMotion motion = _motions.putIfAbsent(
        entry.id,
        () => _YgLiveChartSeriesMotion(arrivals: arrivals),
      );
      final bool arrived = animate && arrivals != motion.arrivals;
      motion.arrivals = arrivals;
      anyArrival = anyArrival || arrived;

      // The axis fits what the window shows of the line: the readings
      // inside of it and where the line enters it from the reading kept
      // before it. A series whose readings all slid out of the window
      // shows nothing, so it does not count.
      if (latestTime != null) {
        final DateTime windowStart = latestTime.subtract(controller.window);
        for (final YgLiveChartPoint point in points) {
          if (!point.value.isNaN && !point.time.isBefore(windowStart)) {
            fitValue(point.value);
          }
        }

        final double? valueAtWindowStart = controller.valueAt(entry.id, windowStart);
        if (valueAtWindowStart != null) {
          fitValue(valueAtWindowStart);
        }
      }

      final YgLiveChartPoint? newest = points.lastOrNull;
      if (newest == null || newest.value.isNaN) {
        motion.removeHead();
        continue;
      }

      motion.moveHeadTo(
        timeMilliseconds: newest.time.millisecondsSinceEpoch.toDouble(),
        value: newest.value,
        now: now,
        arrived: arrived,
        animate: animate,
        curve: _arrivalCurve,
      );
    }

    _syncWindowEnd(latestTime, arrived: anyArrival, animate: animate);
    _syncAxis(dataMin: dataMin, dataMax: dataMax, tickCount: tickCount, animate: animate);
  }

  /// Forgets what the scene shows, so the next [sync] shows the readings
  /// of a different controller in place: they did not just arrive.
  void reset() {
    _motions.clear();
    _windowEnd = null;
    _axisHasData = false;

    // Nor is the axis still on its way to the range of the readings
    // before.
    _axisMin.jumpTo(_axisMin.target);
    _axisMax.jumpTo(_axisMax.target);
    _previousAxisMin = _axisMin.target;
    _previousAxisMax = _axisMax.target;
    _previousAxisPrecision = _axisPrecision;
  }

  void _syncWindowEnd(DateTime? latestTime, {required bool arrived, required bool animate}) {
    if (latestTime == null) {
      _windowEnd = null;

      return;
    }

    final double target = latestTime.millisecondsSinceEpoch.toDouble();
    final _YgLiveChartAnimatedValue? windowEnd = _windowEnd;
    if (windowEnd == null) {
      _windowEnd = _YgLiveChartAnimatedValue(target);
    } else if (arrived) {
      windowEnd.animateTo(target, now: now, duration: arrivalDuration, curve: _arrivalCurve);
    } else if (!animate || windowEnd.target != target) {
      windowEnd.jumpTo(target);
    }
    // Otherwise the window is already on its way to the target, and a
    // sync without changes does not cut that short.
  }

  /// Retargets the value axis to a zero-anchored range of round steps that
  /// fits the data, like the axis of bar and stepped area series in
  /// [YgChart].
  void _syncAxis({
    required double? dataMin,
    required double? dataMax,
    required int tickCount,
    required bool animate,
  }) {
    _tickCount = tickCount;

    final double rawMin = math.min(dataMin ?? 0.0, 0.0);
    final double rawMax = math.max(dataMax ?? 0.0, 0.0);
    final int intervals = tickCount - 1;

    int negativeIntervals = YgChartAxisMath.negativeIntervalsFor(rawMin, rawMax, intervals);
    if (rawMax > 0.0) {
      // Keep room for the positive values.
      negativeIntervals = math.min(negativeIntervals, intervals - 1);
    }
    final int positiveIntervals = intervals - negativeIntervals;

    double requiredStep = 0.0;
    if (rawMax > 0.0 && positiveIntervals > 0) {
      requiredStep = math.max(requiredStep, rawMax / positiveIntervals);
    }
    if (rawMin < 0.0 && negativeIntervals > 0) {
      requiredStep = math.max(requiredStep, -rawMin / negativeIntervals);
    }

    final double step = requiredStep > 0.0 ? YgChartAxisMath.niceStepFor(requiredStep) : 1.0;
    final double targetMin = -negativeIntervals * step;
    final double targetMax = positiveIntervals * step;
    final int precision = YgChartAxisMath.precisionFor(step);

    final bool hasData = dataMin != null;
    final bool changed = targetMin != _axisMin.target || targetMax != _axisMax.target || precision != _axisPrecision;
    // The first readings set the range in place, there is nothing
    // meaningful to animate from.
    final bool animateRange = animate && changed && _axisHasData && hasData;
    _axisHasData = hasData;

    // Without animations a range still on its way gets there right away.
    if (!changed && animate) {
      return;
    }

    if (animateRange) {
      _previousAxisMin = _axisMin.target;
      _previousAxisMax = _axisMax.target;
      _previousAxisPrecision = _axisPrecision;
      _axisMin.animateTo(targetMin, now: now, duration: axisDuration, curve: _axisCurve);
      _axisMax.animateTo(targetMax, now: now, duration: axisDuration, curve: _axisCurve);
    } else {
      _previousAxisMin = targetMin;
      _previousAxisMax = targetMax;
      _previousAxisPrecision = precision;
      _axisMin.jumpTo(targetMin);
      _axisMax.jumpTo(targetMax);
    }

    _axisPrecision = precision;
  }

  static double _millisecondsOf(Duration duration) {
    return duration.inMicroseconds / Duration.microsecondsPerMillisecond;
  }
}

/// Where the end of the line of a series is drawn, see
/// [YgLiveChartScene.headOf].
class YgLiveChartHead {
  const YgLiveChartHead({
    required this.timeMilliseconds,
    required this.value,
  });

  /// Position on the time axis, in milliseconds since epoch.
  final double timeMilliseconds;

  /// Position on the value axis.
  final double value;
}

/// The moving parts of one series: its head and its ping.
class _YgLiveChartSeriesMotion {
  _YgLiveChartSeriesMotion({
    required this.arrivals,
  });

  /// The [YgLiveChartController.arrivalsOf] count seen at the last sync.
  int arrivals;

  _YgLiveChartAnimatedValue? time;
  _YgLiveChartAnimatedValue? value;

  /// When the running ping started on the scene clock.
  Duration? pingStart;

  bool isAnimatingAt(Duration now) {
    final Duration? pingStart = this.pingStart;
    if (pingStart != null && now - pingStart < YgLiveChartScene.pingRingDuration + YgLiveChartScene.pingEchoDelay) {
      return true;
    }

    return (time?.isAnimatingAt(now) ?? false) || (value?.isAnimatingAt(now) ?? false);
  }

  void removeHead() {
    time = null;
    value = null;
    pingStart = null;
  }

  /// Moves the head to the newest reading: travelling there when it
  /// [arrived], in place otherwise.
  ///
  /// A head already on its way to the same place keeps going, unless
  /// [animate] is false: then nothing moves or pings any more.
  void moveHeadTo({
    required double timeMilliseconds,
    required double value,
    required Duration now,
    required bool arrived,
    required bool animate,
    required Curve curve,
  }) {
    final _YgLiveChartAnimatedValue? currentTime = time;
    final _YgLiveChartAnimatedValue? currentValue = this.value;

    if (!animate) {
      pingStart = null;
    } else if (arrived) {
      pingStart = now;
    }

    // A reading that did not just arrive is shown in place, and so is the
    // first reading (or the first one after a gap), which has no previous
    // position to travel from. A head already on its way there keeps
    // going.
    if (!arrived || currentTime == null || currentValue == null) {
      final bool onItsWay = currentTime?.target == timeMilliseconds && currentValue?.target == value;
      if (!animate || !onItsWay) {
        time = _YgLiveChartAnimatedValue(timeMilliseconds);
        this.value = _YgLiveChartAnimatedValue(value);
      }

      return;
    }

    currentTime.animateTo(
      timeMilliseconds,
      now: now,
      duration: YgLiveChartScene.arrivalDuration,
      curve: curve,
    );
    currentValue.animateTo(
      value,
      now: now,
      duration: YgLiveChartScene.arrivalDuration,
      curve: curve,
    );
  }
}

/// A number travelling from one value to the next on the scene clock.
///
/// Retargeting mid-way continues from wherever the value currently is, so
/// a reading arriving during the animation of the previous one does not
/// make anything jump.
class _YgLiveChartAnimatedValue {
  _YgLiveChartAnimatedValue(double value) : _from = value, _to = value;

  double _from;
  double _to;
  Duration _start = Duration.zero;
  Duration _duration = Duration.zero;
  Curve _curve = Curves.linear;

  /// The value once the running animation completes.
  double get target => _to;

  /// Eased progress (0..1) of the running animation.
  double progressAt(Duration now) {
    if (_duration == Duration.zero) {
      return 1.0;
    }

    final double linear = (now - _start).inMicroseconds / _duration.inMicroseconds;
    if (linear >= 1.0) {
      return 1.0;
    }

    return _curve.transform(math.max(0.0, linear));
  }

  bool isAnimatingAt(Duration now) {
    return _duration != Duration.zero && now - _start < _duration;
  }

  double at(Duration now) {
    final double progress = progressAt(now);

    return progress >= 1.0 ? _to : lerpDouble(_from, _to, progress)!;
  }

  void animateTo(
    double target, {
    required Duration now,
    required Duration duration,
    required Curve curve,
  }) {
    _from = at(now);
    _to = target;
    _start = now;
    _duration = duration;
    _curve = curve;
  }

  void jumpTo(double target) {
    _from = target;
    _to = target;
    _duration = Duration.zero;
  }
}
