import 'package:flutter/material.dart';

/// One part of a [YgStackedBar]: a value drawn as a stretch of the bar in
/// its own color.
class YgStackedBarSegment {
  const YgStackedBarSegment({
    required this.value,
    required this.color,
    this.pingId,
  });

  /// The size of the segment, in the unit of [YgStackedBar.max].
  ///
  /// This is the value of the segment itself, not where it ends: the bar
  /// places it after the segments before it. Must not be negative.
  final double value;

  /// Color of the segment.
  final Color color;

  /// Tells the values this segment shows one after the other apart, so the
  /// bar can mark the one that just arrived.
  ///
  /// Every time this changes, the bar marks the end of the segment with a
  /// ping: rings in the [color] of the segment that expand from it and
  /// fade, like the ping [YgLiveChart] marks a new reading with. Pass
  /// something that differs for every value received, also when the value
  /// is the same as the one before - for example the time it was received
  /// at, or a count of the values so far.
  ///
  /// The value the segment is first shown with is not marked. With null,
  /// the default, the segment never pings.
  final Object? pingId;

  @override
  bool operator ==(Object other) {
    return other is YgStackedBarSegment && other.value == value && other.color == color && other.pingId == pingId;
  }

  @override
  int get hashCode => Object.hash(value, color, pingId);
}
