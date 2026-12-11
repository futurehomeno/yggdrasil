import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/yg_stacked_bar_layout.dart';
import 'package:yggdrasil/yggdrasil.dart';

void main() {
  const Color color = Color(0xff3f8a5f);

  /// Rounding of the widths the segments share the bar in.
  const double precision = 0.000001;

  List<YgStackedBarSegment> segmentsOf(List<double> values) {
    return <YgStackedBarSegment>[
      for (final double value in values) YgStackedBarSegment(value: value, color: color),
    ];
  }

  List<double> widthsOf(YgStackedBarLayout layout) {
    return <double>[for (final YgStackedBarSpan span in layout.spans) span.width];
  }

  group('YgStackedBarLayout', () {
    test('places every segment at its values without a gap and a minimum width', () {
      final YgStackedBarLayout layout = YgStackedBarLayout(
        segments: segmentsOf(<double>[40.0, 0.0, 35.0]),
        max: 100.0,
        width: 200.0,
      );

      expect(layout.spans, const <YgStackedBarSpan>[
        YgStackedBarSpan(0.0, 80.0),
        YgStackedBarSpan(80.0, 80.0),
        YgStackedBarSpan(80.0, 150.0),
      ]);
      expect(layout.track, const YgStackedBarSpan(0.0, 200.0));
      expect(layout.xOf(-10.0), 0.0);
      expect(layout.xOf(87.5), 175.0);
      expect(layout.xOf(250.0), 200.0);
    });

    test('leaves the segments as they are when none is below the minimum width', () {
      final YgStackedBarLayout layout = YgStackedBarLayout(
        segments: segmentsOf(<double>[40.0, 35.0]),
        max: 100.0,
        width: 200.0,
        minSegmentWidth: 4.0,
      );

      expect(layout.spans, const <YgStackedBarSpan>[
        YgStackedBarSpan(0.0, 80.0),
        YgStackedBarSpan(80.0, 150.0),
      ]);
    });

    test('keeps the segments together as long as their values when one is widened', () {
      final YgStackedBarLayout layout = YgStackedBarLayout(
        segments: segmentsOf(<double>[50.0, 0.5]),
        max: 100.0,
        width: 200.0,
        minSegmentWidth: 4.0,
      );

      // One pixel became four, the three were taken from the other one.
      expect(widthsOf(layout)[0], closeTo(97.0, precision));
      expect(widthsOf(layout)[1], closeTo(4.0, precision));
      expect(layout.spans.last.right, closeTo(101.0, precision));

      // The track still lies below all of the bar.
      expect(layout.track, const YgStackedBarSpan(0.0, 200.0));
    });

    test('lets the segments get longer than their values when the wider ones cannot give enough', () {
      final YgStackedBarLayout layout = YgStackedBarLayout(
        segments: segmentsOf(<double>[1.0, 0.5]),
        max: 100.0,
        width: 200.0,
        minSegmentWidth: 4.0,
      );

      expect(layout.spans[0].left, 0.0);
      expect(widthsOf(layout)[0], closeTo(4.0, precision));
      expect(widthsOf(layout)[1], closeTo(4.0, precision));
    });

    test('shares the bar alike between more segments than fit at the minimum width', () {
      final YgStackedBarLayout layout = YgStackedBarLayout(
        segments: segmentsOf(<double>[96.0, 1.0, 1.0, 1.0, 1.0]),
        max: 100.0,
        width: 10.0,
        minSegmentWidth: 4.0,
      );

      for (final double width in widthsOf(layout)) {
        expect(width, closeTo(2.0, precision));
      }
      expect(layout.spans.last.right, closeTo(10.0, precision));
    });

    test('shrinks the gaps on a bar too narrow for them', () {
      final YgStackedBarLayout layout = YgStackedBarLayout(
        segments: segmentsOf(<double>[50.0, 30.0, 20.0]),
        max: 100.0,
        width: 4.0,
        gap: 2.0,
      );

      // The gaps take half of the bar at most.
      expect(layout.spans[1].left - layout.spans[0].right, closeTo(1.0, precision));
      expect(layout.spans[2].left - layout.spans[1].right, closeTo(1.0, precision));
      expect(layout.spans.last.right, 4.0);
    });

    test('leaves no room for the track when the widened segments fill the bar', () {
      final YgStackedBarLayout layout = YgStackedBarLayout(
        segments: segmentsOf(<double>[1.0, 1.0]),
        max: 100.0,
        width: 10.0,
        gap: 2.0,
        minSegmentWidth: 4.0,
      );

      // Two segments of three pixels, the gap between them and the gap
      // kept before the rest of the track: no room is left for the rest.
      expect(widthsOf(layout), <Matcher>[closeTo(3.0, precision), closeTo(3.0, precision)]);
      expect(layout.track, isNull);
      expect(layout.xOf(50.0), 10.0);
    });

    test('places a value within a moved segment as far into it as into its values', () {
      final YgStackedBarLayout layout = YgStackedBarLayout(
        segments: segmentsOf(<double>[50.0, 30.0]),
        max: 100.0,
        width: 200.0,
        gap: 2.0,
      );
      final YgStackedBarSpan second = layout.spans[1];
      final YgStackedBarSpan track = layout.track!;

      expect(layout.xOf(-10.0), 0.0);
      expect(layout.xOf(25.0), closeTo(layout.spans[0].width / 2.0, precision));
      expect(layout.xOf(50.0), closeTo(layout.spans[0].right, precision));
      expect(layout.xOf(65.0), closeTo(second.left + second.width / 2.0, precision));
      expect(layout.xOf(90.0), closeTo(track.left + track.width / 2.0, precision));
      expect(layout.xOf(100.0), 200.0);
      expect(layout.xOf(180.0), 200.0);
    });

    test('has only the track to show without a scale or a width', () {
      final YgStackedBarLayout withoutScale = YgStackedBarLayout(
        segments: segmentsOf(<double>[40.0]),
        max: 0.0,
        width: 200.0,
        gap: 2.0,
      );
      final YgStackedBarLayout withoutWidth = YgStackedBarLayout(
        segments: segmentsOf(<double>[40.0]),
        max: 100.0,
        width: 0.0,
        gap: 2.0,
      );

      expect(withoutScale.spans.single.isEmpty, isTrue);
      expect(withoutScale.track, const YgStackedBarSpan(0.0, 200.0));
      expect(withoutScale.xOf(40.0), 0.0);
      expect(withoutWidth.spans.single.isEmpty, isTrue);
      expect(withoutWidth.xOf(40.0), 0.0);
    });
  });
}
