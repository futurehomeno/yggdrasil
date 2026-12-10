import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasil/yggdrasil.dart';

void main() {
  group('YgLiveChartController', () {
    const String power = 'power';
    const String production = 'production';

    final DateTime start = DateTime(2026, 12, 9, 9);

    YgLiveChartPoint pointAt(int minute, [double value = 1.0]) {
      return YgLiveChartPoint(
        time: start.add(Duration(minutes: minute)),
        value: value,
      );
    }

    List<int> minutesOf(YgLiveChartController controller, String seriesId) {
      return <int>[
        for (final YgLiveChartPoint point in controller.pointsOf(seriesId)) point.time.difference(start).inMinutes,
      ];
    }

    test('starts without readings', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));

      expect(controller.latestTime, isNull);
      expect(controller.pointsOf(power), isEmpty);
      expect(controller.arrivalsOf(power), 0);
    });

    test('add appends the reading, counts the arrival and notifies', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));
      int notifications = 0;
      controller.addListener(() => notifications++);

      controller.add(power, pointAt(0));
      controller.add(power, pointAt(1));

      expect(minutesOf(controller, power), <int>[0, 1]);
      expect(controller.arrivalsOf(power), 2);
      expect(controller.latestTime, start.add(const Duration(minutes: 1)));
      expect(notifications, 2);
    });

    test('add ignores a reading that is not newer than the newest one', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));
      controller.add(power, pointAt(5));
      int notifications = 0;
      controller.addListener(() => notifications++);

      controller.add(power, pointAt(5, 9.0));
      controller.add(power, pointAt(3));

      expect(minutesOf(controller, power), <int>[5]);
      expect(controller.pointsOf(power).single.value, 1.0);
      expect(controller.arrivalsOf(power), 1);
      expect(notifications, 0);
    });

    test('drops readings that slid out of the window, keeping one before its start', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));

      // The window is 3..13: minute 2 stays so the line still reaches the
      // left edge, minute 0 is gone.
      controller.setHistory(power, <YgLiveChartPoint>[
        for (int minute = 0; minute <= 10; minute += 2) pointAt(minute),
        pointAt(13),
      ]);

      expect(minutesOf(controller, power), <int>[2, 4, 6, 8, 10, 13]);
    });

    test('a reading exactly at the start of the window is the one kept', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));

      controller.setHistory(power, <YgLiveChartPoint>[pointAt(0), pointAt(2), pointAt(4), pointAt(12)]);

      expect(minutesOf(controller, power), <int>[2, 4, 12]);
    });

    test('an arriving reading keeps the window the chart slides from until the next one', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));
      controller.setHistory(power, <YgLiveChartPoint>[
        for (int minute = 0; minute <= 10; minute += 2) pointAt(minute),
      ]);

      // The chart slides from 0..10 to 3..13, so minute 0 is still shown
      // on the way.
      controller.add(power, pointAt(13));
      expect(minutesOf(controller, power), <int>[0, 2, 4, 6, 8, 10, 13]);

      // The next reading slides the chart on from 3..13, past minute 0.
      controller.add(power, pointAt(14));
      expect(minutesOf(controller, power), <int>[2, 4, 6, 8, 10, 13, 14]);
    });

    test('shortening the window drops what no longer fits', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 60));
      controller.setHistory(power, <YgLiveChartPoint>[for (int minute = 0; minute <= 60; minute += 5) pointAt(minute)]);
      int notifications = 0;
      controller.addListener(() => notifications++);

      controller.window = const Duration(minutes: 10);

      expect(minutesOf(controller, power), <int>[50, 55, 60]);
      expect(notifications, 1);

      // Setting the same window again is not a change.
      controller.window = const Duration(minutes: 10);
      expect(notifications, 1);
    });

    test('setHistory keeps the live readings newer than the history', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 60));
      controller.add(power, pointAt(20, 7.0));
      controller.add(power, pointAt(21, 8.0));

      // The history was requested before the live readings arrived.
      controller.setHistory(power, <YgLiveChartPoint>[pointAt(18), pointAt(19), pointAt(20)]);

      expect(minutesOf(controller, power), <int>[18, 19, 20, 21]);
      expect(controller.pointsOf(power)[2].value, 1.0);
      expect(controller.pointsOf(power).last.value, 8.0);
    });

    test('setHistory sorts its readings and does not count as an arrival', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 60));

      controller.setHistory(power, <YgLiveChartPoint>[pointAt(3), pointAt(1), pointAt(2)]);

      expect(minutesOf(controller, power), <int>[1, 2, 3]);
      expect(controller.arrivalsOf(power), 0);
    });

    test('an empty history leaves the live readings in place', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 60));
      controller.add(power, pointAt(4));

      controller.setHistory(power, const <YgLiveChartPoint>[]);

      expect(minutesOf(controller, power), <int>[4]);
    });

    test('the window follows the newest reading of all series', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));
      controller.setHistory(power, <YgLiveChartPoint>[pointAt(0), pointAt(5), pointAt(10)]);
      controller.setHistory(production, <YgLiveChartPoint>[pointAt(0), pointAt(5), pointAt(10)]);

      controller.add(production, pointAt(18));
      controller.add(production, pointAt(19));

      expect(controller.latestTime, start.add(const Duration(minutes: 19)));
      // The chart slides on from 8..18, the same window for both series.
      expect(minutesOf(controller, power), <int>[5, 10]);
      expect(minutesOf(controller, production), <int>[5, 10, 18, 19]);
      expect(controller.arrivalsOf(power), 0);
      expect(controller.arrivalsOf(production), 2);
    });

    test('valueAt reads the value off the line between two readings', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));
      controller.setHistory(power, <YgLiveChartPoint>[pointAt(0), pointAt(2, 3.0), pointAt(3, 5.0)]);

      expect(controller.valueAt(power, start), 1.0);
      expect(controller.valueAt(power, start.add(const Duration(seconds: 30))), 1.5);
      expect(controller.valueAt(power, start.add(const Duration(minutes: 2))), 3.0);
      expect(controller.valueAt(power, start.add(const Duration(seconds: 150))), 4.0);
      expect(controller.valueAt(power, start.add(const Duration(minutes: 3))), 5.0);
    });

    test('valueAt is null where the series has no line', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));
      controller.setHistory(power, <YgLiveChartPoint>[
        pointAt(1),
        pointAt(2, double.nan),
        pointAt(3, 3.0),
        pointAt(4, 4.0),
      ]);

      // Before the first reading and after the last one.
      expect(controller.valueAt(power, start), isNull);
      expect(controller.valueAt(power, start.add(const Duration(minutes: 5))), isNull);

      // On both sides of the gap, and in it.
      expect(controller.valueAt(power, start.add(const Duration(seconds: 90))), isNull);
      expect(controller.valueAt(power, start.add(const Duration(minutes: 2))), isNull);
      expect(controller.valueAt(power, start.add(const Duration(seconds: 150))), isNull);

      // The line picks up again after the gap.
      expect(controller.valueAt(power, start.add(const Duration(seconds: 210))), 3.5);

      // A series without readings.
      expect(controller.valueAt(production, start.add(const Duration(minutes: 3))), isNull);
    });

    test('the readings cannot be changed from the outside', () {
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 10));
      controller.add(power, pointAt(0));

      expect(() => controller.pointsOf(power).add(pointAt(1)), throwsUnsupportedError);
    });
  });
}
