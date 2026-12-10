import 'package:flutter/foundation.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_scene.dart';

/// The pings running on a [YgStackedBar]: which of its segments are being
/// marked as showing a value that just arrived, and how far along each
/// mark is.
///
/// A ping is two rings expanding from the end of a segment, the second a
/// moment after the first. The pings run on [now], a clock the bar
/// advances every frame while [isRunning]. Listeners are notified of
/// every change, so the painter of the bar repaints with them.
class YgStackedBarPings extends ChangeNotifier {
  /// How long one ring of a ping takes to expand and fade.
  ///
  /// The timing is the one of the ping of [YgLiveChart], so a bar next to
  /// a live chart marks a new value like the chart does.
  static const Duration ringDuration = YgLiveChartScene.pingRingDuration;

  /// How long after the first ring of a ping the second one follows.
  static const Duration echoDelay = YgLiveChartScene.pingEchoDelay;

  /// When the ping of a segment started on the clock, by the index of the
  /// segment.
  final Map<int, Duration> _starts = <int, Duration>{};

  /// The current time on the clock of the pings.
  Duration get now => _now;
  Duration _now = Duration.zero;

  /// Whether a ping is still running, so the bar has to keep painting
  /// frames.
  bool get isRunning => _starts.isNotEmpty;

  /// How long ago the ping of the segment at [segmentIndex] started.
  ///
  /// Null when the segment has no ping running.
  Duration? elapsedOf(int segmentIndex) {
    final Duration? start = _starts[segmentIndex];

    return start == null ? null : _now - start;
  }

  /// Starts a ping at the end of the segment at [segmentIndex]. A ping
  /// already running there starts over.
  void start(int segmentIndex) {
    _starts[segmentIndex] = _now;
    notifyListeners();
  }

  /// Moves the clock to [now] and ends the pings that have run their
  /// course.
  void advanceTo(Duration now) {
    _now = now;
    _starts.removeWhere((_, Duration start) => now - start >= ringDuration + echoDelay);
    notifyListeners();
  }

  /// Ends the pings of the segments [test] holds for, wherever they are.
  void stopWhere(bool Function(int segmentIndex) test) {
    final int running = _starts.length;
    _starts.removeWhere((int segmentIndex, _) => test(segmentIndex));

    if (_starts.length != running) {
      notifyListeners();
    }
  }
}
