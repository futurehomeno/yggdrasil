/// One reading of a [YgLiveChartSeries]: a value at a moment in time.
class YgLiveChartPoint {
  const YgLiveChartPoint({
    required this.time,
    required this.value,
  });

  /// The moment the value was read.
  final DateTime time;

  /// The value, in the unit of its series.
  ///
  /// NaN marks a gap: the line is not drawn through it, for example while a
  /// meter was offline.
  final double value;

  @override
  bool operator ==(Object other) {
    return other is YgLiveChartPoint &&
        other.time == time &&
        // A gap never equals itself as a number.
        (other.value == value || (other.value.isNaN && value.isNaN));
  }

  @override
  int get hashCode => Object.hash(time, value.isNaN ? null : value);
}
