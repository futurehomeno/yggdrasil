import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_threshold_zones.dart';
import 'package:yggdrasil/yggdrasil.dart';

void main() {
  group('YgChartThresholdZones', () {
    const Color green = Color(0xff00ff00);
    const Color amber = Color(0xffffbf00);
    const Color orange = Color(0xffff8000);

    const List<YgChartThreshold> thresholds = <YgChartThreshold>[
      YgChartThreshold(value: 7.0, color: amber),
      YgChartThreshold(value: 10.0, color: orange),
    ];

    // A plot of 100 x 150 showing the values 0..15, ten pixels per unit.
    const Rect bounds = Rect.fromLTWH(20.0, 30.0, 100.0, 150.0);
    double yOf(double value) => bounds.bottom - value * 10.0;

    /// Paints the zones onto a recording canvas and returns the color and
    /// clip of each.
    List<(Color, Rect)> paintedZones(List<YgChartThreshold> thresholds) {
      final Canvas canvas = Canvas(PictureRecorder());
      final List<(Color, Rect)> zones = <(Color, Rect)>[];

      YgChartThresholdZones.paint(
        canvas,
        bounds: bounds,
        thresholds: thresholds,
        baseColor: green,
        yOf: yOf,
        paintZone: (Color color) => zones.add((color, canvas.getLocalClipBounds())),
      );

      return zones;
    }

    group('colorAt', () {
      test('is the base color below the lowest threshold', () {
        expect(YgChartThresholdZones.colorAt(6.9, thresholds: thresholds, baseColor: green), green);
      });

      test('is the color of a threshold from its value upwards', () {
        expect(YgChartThresholdZones.colorAt(7.0, thresholds: thresholds, baseColor: green), amber);
        expect(YgChartThresholdZones.colorAt(9.9, thresholds: thresholds, baseColor: green), amber);
        expect(YgChartThresholdZones.colorAt(10.0, thresholds: thresholds, baseColor: green), orange);
        expect(YgChartThresholdZones.colorAt(99.0, thresholds: thresholds, baseColor: green), orange);
      });

      test('is the base color without thresholds', () {
        expect(
          YgChartThresholdZones.colorAt(99.0, thresholds: const <YgChartThreshold>[], baseColor: green),
          green,
        );
      });
    });

    group('areAscending', () {
      test('accepts none, one and strictly ascending thresholds', () {
        expect(YgChartThresholdZones.areAscending(const <YgChartThreshold>[]), isTrue);
        expect(YgChartThresholdZones.areAscending(thresholds.sublist(0, 1)), isTrue);
        expect(YgChartThresholdZones.areAscending(thresholds), isTrue);
      });

      test('rejects descending and equal thresholds', () {
        expect(YgChartThresholdZones.areAscending(thresholds.reversed.toList()), isFalse);
        expect(
          YgChartThresholdZones.areAscending(const <YgChartThreshold>[
            YgChartThreshold(value: 7.0, color: amber),
            YgChartThreshold(value: 7.0, color: orange),
          ]),
          isFalse,
        );
      });

      test('rejects a NaN threshold, alone or among others', () {
        expect(
          YgChartThresholdZones.areAscending(const <YgChartThreshold>[
            YgChartThreshold(value: double.nan, color: amber),
          ]),
          isFalse,
        );
        expect(
          YgChartThresholdZones.areAscending(const <YgChartThreshold>[
            YgChartThreshold(value: 7.0, color: amber),
            YgChartThreshold(value: double.nan, color: orange),
          ]),
          isFalse,
        );
      });
    });

    group('paint', () {
      test('paints once, unclipped, in the base color without thresholds', () {
        final List<(Color, Rect)> zones = paintedZones(const <YgChartThreshold>[]);

        expect(zones, hasLength(1));
        expect(zones.single.$1, green);
        expect(zones.single.$2.height, greaterThan(bounds.height * 10.0));
      });

      test('paints one zone per color, split at the threshold values', () {
        final List<(Color, Rect)> zones = paintedZones(thresholds);

        expect(zones.map(((Color, Rect) zone) => zone.$1), <Color>[green, amber, orange]);

        // Bottom-up: the zones meet at the positions of 7 and 10.
        expect(zones[0].$2.top, yOf(7.0));
        expect(zones[1].$2.bottom, yOf(7.0));
        expect(zones[1].$2.top, yOf(10.0));
        expect(zones[2].$2.bottom, yOf(10.0));

        // The outermost zones reach beyond the bounds, so a line running
        // along the edge is not cut.
        expect(zones[0].$2.bottom, greaterThan(bounds.bottom));
        expect(zones[2].$2.top, lessThan(bounds.top));
      });

      test('skips the zones a threshold outside of the bounds leaves empty', () {
        final List<(Color, Rect)> zones = paintedZones(const <YgChartThreshold>[
          YgChartThreshold(value: -50.0, color: amber),
          YgChartThreshold(value: 500.0, color: orange),
        ]);

        // Everything visible is at or above -50 and below 500.
        expect(zones.map(((Color, Rect) zone) => zone.$1), <Color>[amber]);
      });
    });
  });
}
