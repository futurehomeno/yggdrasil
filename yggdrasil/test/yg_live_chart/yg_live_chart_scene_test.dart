import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_scene.dart';
import 'package:yggdrasil/yggdrasil.dart';

void main() {
  group('YgLiveChartScene', () {
    const String power = 'power';
    const List<YgLiveChartSeries> series = <YgLiveChartSeries>[
      YgLiveChartSeries(id: power, unit: 'kW'),
    ];

    final DateTime start = DateTime(2026, 12, 9, 9);

    YgLiveChartPoint pointAt(int seconds, double value) {
      return YgLiveChartPoint(
        time: start.add(Duration(seconds: seconds)),
        value: value,
      );
    }

    double millisecondsAt(int seconds) {
      return start.add(Duration(seconds: seconds)).millisecondsSinceEpoch.toDouble();
    }

    YgLiveChartController buildController() {
      return YgLiveChartController(window: const Duration(minutes: 5))
        ..setHistory(power, <YgLiveChartPoint>[pointAt(0, 1.0), pointAt(60, 2.0)]);
    }

    void sync(YgLiveChartScene scene, YgLiveChartController controller, {bool animate = true}) {
      scene.sync(controller: controller, series: series, tickCount: 4, animate: animate);
    }

    test('the history is shown in place, without animation or ping', () {
      final YgLiveChartScene scene = YgLiveChartScene();

      sync(scene, buildController());

      expect(scene.isAnimating, isFalse);
      expect(scene.windowEndMilliseconds, millisecondsAt(60));
      expect(scene.windowMilliseconds, const Duration(minutes: 5).inMilliseconds);
      expect(scene.headOf(power)?.value, 2.0);
      expect(scene.headOf(power)?.timeMilliseconds, millisecondsAt(60));
      expect(scene.pingElapsedOf(power), isNull);
    });

    test('an arriving reading moves the window and the head together and pings', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);

      controller.add(power, pointAt(87, 4.0));
      sync(scene, controller);

      // Nothing has moved yet: the line grows out of the previous reading.
      expect(scene.isAnimating, isTrue);
      expect(scene.windowEndMilliseconds, millisecondsAt(60));
      expect(scene.headOf(power)?.value, 2.0);
      expect(scene.pingElapsedOf(power), Duration.zero);

      // Mid-way the head is pinned to the end of the window.
      scene.now = YgLiveChartScene.arrivalDuration ~/ 2;
      final double? windowEnd = scene.windowEndMilliseconds;
      expect(windowEnd, greaterThan(millisecondsAt(60)));
      expect(windowEnd, lessThan(millisecondsAt(87)));
      expect(scene.headOf(power)?.timeMilliseconds, windowEnd);
      expect(scene.headOf(power)?.value, inExclusiveRange(2.0, 4.0));

      // The movement is done while the ping still runs.
      scene.now = YgLiveChartScene.arrivalDuration;
      expect(scene.windowEndMilliseconds, millisecondsAt(87));
      expect(scene.headOf(power)?.value, 4.0);
      expect(scene.pingElapsedOf(power), YgLiveChartScene.arrivalDuration);
      expect(scene.isAnimating, isTrue);

      scene.now = YgLiveChartScene.pingRingDuration + YgLiveChartScene.pingEchoDelay;
      expect(scene.pingElapsedOf(power), isNull);
      expect(scene.isAnimating, isFalse);
    });

    test('a reading arriving mid-animation continues from the current position', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);

      controller.add(power, pointAt(87, 4.0));
      sync(scene, controller);
      scene.now = YgLiveChartScene.arrivalDuration ~/ 2;
      final double valueMidWay = scene.headOf(power)!.value;
      final double windowEndMidWay = scene.windowEndMilliseconds!;

      controller.add(power, pointAt(114, 1.0));
      sync(scene, controller);

      expect(scene.headOf(power)?.value, valueMidWay);
      expect(scene.windowEndMilliseconds, windowEndMidWay);
      expect(scene.pingElapsedOf(power), Duration.zero);

      scene.now += YgLiveChartScene.arrivalDuration;
      expect(scene.headOf(power)?.value, 1.0);
      expect(scene.windowEndMilliseconds, millisecondsAt(114));
    });

    test('a history change during an arrival leaves the arrival on its way', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);
      controller.add(power, pointAt(87, 4.0));
      sync(scene, controller);
      scene.now = YgLiveChartScene.arrivalDuration ~/ 2;
      final double valueMidWay = scene.headOf(power)!.value;
      final double windowEndMidWay = scene.windowEndMilliseconds!;

      controller.setHistory(power, <YgLiveChartPoint>[pointAt(0, 1.5), pointAt(60, 2.5)]);
      sync(scene, controller);

      expect(scene.headOf(power)?.value, valueMidWay);
      expect(scene.windowEndMilliseconds, windowEndMidWay);
      expect(scene.pingElapsedOf(power), YgLiveChartScene.arrivalDuration ~/ 2);

      scene.now = YgLiveChartScene.arrivalDuration;
      expect(scene.windowEndMilliseconds, millisecondsAt(87));
      expect(scene.headOf(power)?.value, 4.0);
    });

    test('a history reaching past the arriving reading is applied in place', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);
      controller.add(power, pointAt(87, 4.0));
      sync(scene, controller);
      scene.now = YgLiveChartScene.arrivalDuration ~/ 2;

      controller.setHistory(power, <YgLiveChartPoint>[pointAt(60, 2.0), pointAt(100, 3.0)]);
      sync(scene, controller);

      expect(scene.windowEndMilliseconds, millisecondsAt(100));
      expect(scene.headOf(power)?.value, 3.0);
      expect(scene.headOf(power)?.timeMilliseconds, millisecondsAt(100));
    });

    test('a sync without changes, as after a rebuild, does not cut an arrival short', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);
      controller.add(power, pointAt(87, 7.0));
      sync(scene, controller);
      scene.now = YgLiveChartScene.arrivalDuration ~/ 2;
      final double valueMidWay = scene.headOf(power)!.value;
      final double windowEndMidWay = scene.windowEndMilliseconds!;
      final double axisMaxMidWay = scene.axisMax;

      sync(scene, controller);

      expect(scene.isAnimating, isTrue);
      expect(scene.headOf(power)?.value, valueMidWay);
      expect(scene.windowEndMilliseconds, windowEndMidWay);
      expect(scene.axisMax, axisMaxMidWay);
      expect(scene.pingElapsedOf(power), YgLiveChartScene.arrivalDuration ~/ 2);

      scene.now = YgLiveChartScene.arrivalDuration;
      expect(scene.windowEndMilliseconds, millisecondsAt(87));
      expect(scene.headOf(power)?.value, 7.0);
    });

    test('disabling animations ends everything still moving right away', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);
      controller.add(power, pointAt(87, 7.0));
      sync(scene, controller);
      scene.now = YgLiveChartScene.arrivalDuration ~/ 2;

      sync(scene, controller, animate: false);

      expect(scene.isAnimating, isFalse);
      expect(scene.windowEndMilliseconds, millisecondsAt(87));
      expect(scene.headOf(power)?.value, 7.0);
      expect(scene.pingElapsedOf(power), isNull);
      expect(scene.axisMax, 7.5);
      expect(scene.axisProgress, 1.0);
      // The labels no longer cross-fade from the previous range.
      expect(scene.previousAxisMax, 7.5);
    });

    test('after a reset the readings of another controller are shown in place', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      sync(scene, buildController());

      final YgLiveChartController other = buildController()..add(power, pointAt(87, 7.0));
      scene.reset();
      sync(scene, other);

      expect(scene.isAnimating, isFalse);
      expect(scene.pingElapsedOf(power), isNull);
      expect(scene.windowEndMilliseconds, millisecondsAt(87));
      expect(scene.headOf(power)?.value, 7.0);
      expect(scene.axisMax, 7.5);
    });

    test('after a reset the axis is no longer on its way to the range of the readings before', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);
      controller.add(power, pointAt(87, 7.0));
      sync(scene, controller);
      scene.now = YgLiveChartScene.axisDuration ~/ 2;
      expect(scene.axisProgress, lessThan(1.0));

      // The other controller needs the same range, so the axis target
      // does not change.
      final YgLiveChartController other = buildController()..add(power, pointAt(87, 7.0));
      scene.reset();
      sync(scene, other);

      expect(scene.isAnimating, isFalse);
      expect(scene.axisMax, 7.5);
      expect(scene.axisProgress, 1.0);
      expect(scene.previousAxisMax, 7.5);
    });

    test('nothing moves or pings when animations are disabled', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller, animate: false);

      controller.add(power, pointAt(87, 4.0));
      sync(scene, controller, animate: false);

      expect(scene.isAnimating, isFalse);
      expect(scene.windowEndMilliseconds, millisecondsAt(87));
      expect(scene.headOf(power)?.value, 4.0);
      expect(scene.pingElapsedOf(power), isNull);
    });

    test('a series ending in a gap has no head', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController()..add(power, pointAt(87, double.nan));

      sync(scene, controller);

      expect(scene.headOf(power), isNull);
      expect(scene.windowEndMilliseconds, millisecondsAt(87));
    });

    test('the value axis is anchored at zero with round steps', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 5))
        ..setHistory(power, <YgLiveChartPoint>[pointAt(0, 0.37), pointAt(60, 1.38)]);

      sync(scene, controller);

      // Three intervals have to fit 1.38, so the step is 0.5.
      expect(scene.tickCount, 4);
      expect(scene.finalAxisMin, 0.0);
      expect(scene.finalAxisMax, 1.5);
      expect(scene.axisMax, 1.5);
      expect(scene.axisPrecision, 1);
      expect(scene.axisProgress, 1.0);
    });

    test('the value axis animates to a new range and cross-fades its labels', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);
      expect(scene.finalAxisMax, 3.0);

      controller.add(power, pointAt(87, 7.0));
      sync(scene, controller);

      expect(scene.finalAxisMax, 7.5);
      expect(scene.axisMax, 3.0);
      expect(scene.previousAxisMax, 3.0);
      expect(scene.previousAxisPrecision, 0);
      expect(scene.axisPrecision, 1);
      expect(scene.axisProgress, 0.0);

      // Mid-way the range and the label cross-fade share one eased progress.
      scene.now = YgLiveChartScene.axisDuration ~/ 2;
      final double progress = scene.axisProgress;
      expect(progress, inExclusiveRange(0.0, 1.0));
      expect(scene.axisMax, closeTo(3.0 + (7.5 - 3.0) * progress, 0.0001));
      expect(scene.finalAxisMax, 7.5);

      scene.now = YgLiveChartScene.axisDuration;
      expect(scene.axisMax, 7.5);
      expect(scene.axisProgress, 1.0);
    });

    test('negative values get room below the zero line', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 5))
        ..setHistory(power, <YgLiveChartPoint>[pointAt(0, -1.0), pointAt(60, 3.0)]);

      sync(scene, controller);

      expect(scene.finalAxisMin, -2.0);
      expect(scene.finalAxisMax, 4.0);
    });

    test('the value axis fits where the line enters the window, not the reading before it', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      // The window runs from 100 to 400 seconds; the line enters it on its
      // way from 10 down to 0, at 7.5.
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 5))
        ..setHistory(power, <YgLiveChartPoint>[pointAt(0, 10.0), pointAt(400, 0.0)]);

      sync(scene, controller);

      expect(scene.finalAxisMax, 7.5);
    });

    test('a series whose readings all slid out of the window does not scale the value axis', () {
      const String solar = 'solar';
      final YgLiveChartScene scene = YgLiveChartScene();
      // Solar stopped reporting long before the window, which runs from
      // 160 to 460 seconds; its last reading is kept but not shown.
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 5))
        ..setHistory(solar, <YgLiveChartPoint>[pointAt(0, 100.0)])
        ..setHistory(power, <YgLiveChartPoint>[pointAt(400, 1.0), pointAt(460, 2.0)]);

      scene.sync(
        controller: controller,
        series: const <YgLiveChartSeries>[
          YgLiveChartSeries(id: power, unit: 'kW'),
          YgLiveChartSeries(id: solar, unit: 'kW'),
        ],
        tickCount: 4,
        animate: true,
      );

      expect(scene.finalAxisMax, 3.0);
    });

    test('a removed series stops being tracked', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);

      scene.sync(
        controller: controller,
        series: const <YgLiveChartSeries>[],
        tickCount: 4,
        animate: true,
      );

      expect(scene.headOf(power), isNull);
    });
  });
}
