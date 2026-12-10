import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:yggdrasil/src/components/yg_live_chart/models/_models.dart';

/// Holds the readings shown on a [YgLiveChart] and keeps them within the
/// time window of the chart.
///
/// The caller only feeds readings in: the history once through
/// [setHistory], every live reading as it arrives through [add]. The
/// controller owns the rest:
///
/// - The chart shows the [window] ending at the newest reading, so it only
///   moves when a reading arrives.
/// - Readings that slid out of the window are dropped, so the caller never
///   has to remove the oldest one. One reading at or before the start of
///   the window is kept per series, so the line still reaches the left edge
///   of the chart. A reading arriving through [add] drops nothing the chart
///   still shows on its way to it: the readings of the window it slides
///   from are dropped with the next reading.
/// - A reading added through [add] is announced to the chart, which marks
///   it with a ping at the end of the line.
class YgLiveChartController extends ChangeNotifier {
  YgLiveChartController({
    required Duration window,
  }) : assert(window > Duration.zero, 'The window of a YgLiveChartController must be positive.'),
       _window = window;

  final Map<String, List<YgLiveChartPoint>> _pointsPerSeries = <String, List<YgLiveChartPoint>>{};
  final Map<String, int> _arrivalsPerSeries = <String, int>{};

  /// The time span shown on the chart, ending at [latestTime].
  ///
  /// Shortening the window drops the readings that no longer fit right
  /// away. Extending it does not bring dropped readings back: pass the
  /// longer history through [setHistory].
  Duration get window => _window;
  Duration _window;
  set window(Duration value) {
    assert(value > Duration.zero, 'The window of a YgLiveChartController must be positive.');
    if (value == _window) {
      return;
    }

    _window = value;
    _trimToWindow();
    notifyListeners();
  }

  /// The time of the newest reading of all series, which the right edge of
  /// the chart is anchored to. Null while there are no readings.
  DateTime? get latestTime {
    DateTime? latest;
    for (final List<YgLiveChartPoint> points in _pointsPerSeries.values) {
      final DateTime? time = points.lastOrNull?.time;
      if (time != null && (latest == null || time.isAfter(latest))) {
        latest = time;
      }
    }

    return latest;
  }

  /// The readings currently held for the series with [seriesId], oldest
  /// first.
  List<YgLiveChartPoint> pointsOf(String seriesId) {
    return UnmodifiableListView<YgLiveChartPoint>(_pointsPerSeries[seriesId] ?? const <YgLiveChartPoint>[]);
  }

  /// The value of the series with [seriesId] at [time], read off its line:
  /// between two readings it is the value the line passes through on its
  /// way from one to the other.
  ///
  /// Null where the series has no line: before its first reading, after
  /// its last one and in a gap.
  double? valueAt(String seriesId, DateTime time) {
    final List<YgLiveChartPoint> points = _pointsPerSeries[seriesId] ?? const <YgLiveChartPoint>[];

    // Binary search for the first reading after the given time.
    int low = 0;
    int high = points.length;
    while (low < high) {
      final int middle = (low + high) ~/ 2;
      if (points[middle].time.isAfter(time)) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }

    if (low == 0) {
      return null;
    }

    final YgLiveChartPoint before = points[low - 1];
    if (before.value.isNaN) {
      return null;
    }
    if (before.time.isAtSameMomentAs(time)) {
      return before.value;
    }
    if (low == points.length) {
      return null;
    }

    final YgLiveChartPoint after = points[low];
    if (after.value.isNaN) {
      return null;
    }

    final double progress =
        time.difference(before.time).inMicroseconds / after.time.difference(before.time).inMicroseconds;

    return before.value + (after.value - before.value) * progress;
  }

  /// How many readings were added to the series with [seriesId] through
  /// [add].
  ///
  /// The chart compares this between notifications to tell a newly arrived
  /// reading, which gets a ping, from a change of the history.
  int arrivalsOf(String seriesId) => _arrivalsPerSeries[seriesId] ?? 0;

  /// Replaces the readings of the series with [seriesId] up to the newest
  /// one of [points].
  ///
  /// Readings already held that are newer than the newest of [points] are
  /// kept, so live readings that arrived while the history was being
  /// fetched are not lost. Does not ping. [points] may be passed in any
  /// order.
  void setHistory(String seriesId, List<YgLiveChartPoint> points) {
    final List<YgLiveChartPoint> history = List<YgLiveChartPoint>.of(points)
      ..sort((YgLiveChartPoint a, YgLiveChartPoint b) => a.time.compareTo(b.time));
    final DateTime? historyEnd = history.lastOrNull?.time;
    final List<YgLiveChartPoint> current = _pointsPerSeries[seriesId] ?? const <YgLiveChartPoint>[];

    _pointsPerSeries[seriesId] = <YgLiveChartPoint>[
      ...history,
      ...current.where((YgLiveChartPoint point) => historyEnd == null || point.time.isAfter(historyEnd)),
    ];

    _trimToWindow();
    notifyListeners();
  }

  /// Appends a newly arrived reading to the series with [seriesId].
  ///
  /// The chart moves to the reading and marks it with a ping. A reading
  /// that is not newer than the newest one of the series is ignored.
  void add(String seriesId, YgLiveChartPoint point) {
    final List<YgLiveChartPoint> points = _pointsPerSeries.putIfAbsent(seriesId, () => <YgLiveChartPoint>[]);
    final YgLiveChartPoint? newest = points.lastOrNull;
    if (newest != null && !point.time.isAfter(newest.time)) {
      return;
    }

    // The chart slides to the new reading from the window it shows now,
    // so what that window shows stays until the next reading.
    final DateTime? previousLatestTime = latestTime;

    points.add(point);
    _arrivalsPerSeries[seriesId] = arrivalsOf(seriesId) + 1;

    _trimToWindow(endingAt: previousLatestTime);
    notifyListeners();
  }

  /// Drops the readings that slid out of the window ending at [endingAt],
  /// by default the window the chart shows.
  ///
  /// Per series one reading at or before the start of the window stays, so
  /// the line is still drawn up to the left edge of the chart.
  void _trimToWindow({DateTime? endingAt}) {
    final DateTime? windowEnd = endingAt ?? latestTime;
    if (windowEnd == null) {
      return;
    }

    final DateTime windowStart = windowEnd.subtract(_window);
    for (final List<YgLiveChartPoint> points in _pointsPerSeries.values) {
      int firstKept = 0;
      while (firstKept + 1 < points.length && !points[firstKept + 1].time.isAfter(windowStart)) {
        firstKept++;
      }

      if (firstKept > 0) {
        points.removeRange(0, firstKept);
      }
    }
  }
}
