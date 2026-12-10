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

    test('a history change during a ping is applied in place', () {
      final YgLiveChartScene scene = YgLiveChartScene();
      final YgLiveChartController controller = buildController();
      sync(scene, controller);
      controller.add(power, pointAt(87, 4.0));
      sync(scene, controller);

      controller.setHistory(power, <YgLiveChartPoint>[pointAt(0, 1.5), pointAt(60, 2.5)]);
      sync(scene, controller);

      expect(scene.windowEndMilliseconds, millisecondsAt(87));
      expect(scene.headOf(power)?.value, 4.0);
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
