import 'package:flutter/material.dart';

/// A point marked on a [YgStackedBar] with a dotted vertical line, for
/// example a limit the segments are measured against.
class YgStackedBarMarker {
  const YgStackedBarMarker({
    required this.value,
    this.color,
  });

  /// Where on the bar the marker is placed, in the unit of
  /// [YgStackedBar.max].
  ///
  /// A value outside of the bar is marked at the nearest end of it.
  final double value;

  /// Color of the line.
  ///
  /// When null the default color of the theme is used.
  final Color? color;

  @override
  bool operator ==(Object other) {
    return other is YgStackedBarMarker && other.value == value && other.color == color;
  }

  @override
  int get hashCode => Object.hash(value, color);
}
