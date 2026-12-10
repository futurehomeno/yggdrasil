import 'package:flutter/foundation.dart';

/// What a long press on a [YgLiveChart] points at: a moment on its time
/// axis and the value of every series at that moment.
class YgLiveChartScrub {
  const YgLiveChartScrub({
    required this.time,
    required this.values,
  });

  /// The moment pointed at.
  final DateTime time;

  /// The value of every series at [time], by [YgLiveChartSeries.id], in
  /// the unit of the series.
  ///
  /// Read off the line of the series: between two readings it is the value
  /// the line passes through. A series without a line at [time], because
  /// of a gap or because its readings start later, is left out.
  final Map<String, double> values;

  @override
  bool operator ==(Object other) {
    return other is YgLiveChartScrub && other.time == time && mapEquals(other.values, values);
  }

  @override
  int get hashCode => Object.hash(time, Object.hashAllUnordered(values.entries.map(_hashOfEntry)));

  static int _hashOfEntry(MapEntry<String, double> entry) => Object.hash(entry.key, entry.value);
}
