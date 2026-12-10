import 'dart:math' as math;
import 'dart:ui' show Paragraph;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasil/src/components/yg_chart/yg_chart_painter.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_painter.dart';
import 'package:yggdrasil/src/components/yg_live_chart/yg_live_chart_scene.dart';
import 'package:yggdrasil/yggdrasil.dart';

void main() {
  const String power = 'power';
  const YgLiveChartSeries powerSeries = YgLiveChartSeries(id: power, unit: 'kW');

  final DateTime start = DateTime(2026, 12, 9, 9);

  YgLiveChartPoint pointAt(int seconds, double value) {
    return YgLiveChartPoint(
      time: start.add(Duration(seconds: seconds)),
      value: value,
    );
  }

  YgLiveChartController buildController() {
    final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 5))
      ..setHistory(power, <YgLiveChartPoint>[
        for (int minute = 0; minute <= 5; minute++) pointAt(minute * 60, 1.0 + minute * 0.2),
      ]);
    addTearDown(controller.dispose);

    return controller;
  }

  /// Builds [chart]. Without [settle] no time passes, so what starts
  /// moving with this build is still moving afterwards.
  Future<void> pumpChart(
    WidgetTester tester,
    Widget chart, {
    bool disableAnimations = false,
    bool settle = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: YgThemeDataHelper.getThemeData(YgTheme.consumerLight),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: Scaffold(body: Center(child: chart)),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    }
  }

  YgLiveChartPainter painterOf(WidgetTester tester) {
    final CustomPaint customPaint = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byType(YgLiveChart),
        matching: find.byType(CustomPaint),
      ),
    );

    return customPaint.painter! as YgLiveChartPainter;
  }

  /// The size of the canvas of the chart, which reaches beyond the chart
  /// itself, see [YgLiveChartPainter.canvasBleed].
  Size canvasSizeOf(WidgetTester tester) {
    return tester.getSize(
      find.descendant(
        of: find.byType(YgLiveChart),
        matching: find.byType(CustomPaint),
      ),
    );
  }

  /// What the chart currently draws on its canvas, in the order drawn.
  List<Invocation> paintCallsOf(WidgetTester tester) {
    final TestRecordingCanvas canvas = TestRecordingCanvas();
    painterOf(tester).paint(canvas, canvasSizeOf(tester));

    return <Invocation>[for (final RecordedInvocation call in canvas.invocations) call.invocation];
  }

  /// The text the chart currently draws, as the area each label takes on
  /// the canvas.
  List<Rect> textAreasOf(WidgetTester tester) {
    return <Rect>[
      for (final Invocation call in paintCallsOf(tester))
        if (call.memberName == #drawParagraph)
          if (call.positionalArguments[0] case final Paragraph paragraph)
            (call.positionalArguments[1] as Offset) & Size(paragraph.longestLine, paragraph.height),
    ];
  }

  /// The labels of the time axis, the text on the bottom row of the chart,
  /// from left to right.
  List<Rect> timeLabelsOf(WidgetTester tester) {
    final List<Rect> texts = textAreasOf(tester);
    final double labelRowTop = texts.map((Rect text) => text.top).reduce(math.max);

    return texts.where((Rect text) => text.top == labelRowTop).toList()
      ..sort((Rect a, Rect b) => a.left.compareTo(b.left));
  }

  void expectNoOverlap(List<Rect> labels) {
    for (int i = 1; i < labels.length; i++) {
      expect(labels[i].left, greaterThanOrEqualTo(labels[i - 1].right), reason: 'label $i runs into the one before');
    }
  }

  testWidgets('renders the history at rest', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();

    await pumpChart(tester, YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]));

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(YgLiveChart)).height, YgChartSize.medium.height);
    expect(tester.binding.hasScheduledFrame, isFalse);

    final YgLiveChartPainter painter = painterOf(tester);
    expect(painter.series.single.color, isNotNull);
    expect(painter.scene.headOf(power)?.value, 2.0);
  });

  testWidgets('an arriving reading animates and then comes to rest', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();
    await pumpChart(tester, YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]));
    final YgLiveChartScene scene = painterOf(tester).scene;

    controller.add(power, pointAt(327, 2.6));

    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(scene.headOf(power)?.value, 2.0);

    await tester.pump();
    await tester.pump(YgLiveChartScene.arrivalDuration);
    expect(scene.headOf(power)?.value, 2.6);
    expect(scene.pingElapsedOf(power), isNotNull);

    await tester.pumpAndSettle();
    expect(scene.pingElapsedOf(power), isNull);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('readings keep animating one after another', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();
    await pumpChart(tester, YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]));
    final YgLiveChartScene scene = painterOf(tester).scene;

    controller.add(power, pointAt(327, 2.6));
    await tester.pumpAndSettle();
    controller.add(power, pointAt(354, 1.4));

    expect(scene.headOf(power)?.value, 2.6);
    expect(scene.pingElapsedOf(power), Duration.zero);

    await tester.pumpAndSettle();
    expect(scene.headOf(power)?.value, 1.4);
  });

  testWidgets('a rebuild does not cut an arriving reading short', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();
    await pumpChart(tester, YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]));
    final YgLiveChartScene scene = painterOf(tester).scene;

    controller.add(power, pointAt(327, 2.6));
    await tester.pump();
    await tester.pump(YgLiveChartScene.arrivalDuration ~/ 2);
    final double valueMidWay = scene.headOf(power)!.value;
    expect(valueMidWay, inExclusiveRange(2.0, 2.6));

    // The parent rebuilds, for example to show the new reading as text.
    await pumpChart(
      tester,
      YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]),
      settle: false,
    );

    expect(scene.headOf(power)?.value, valueMidWay);
    expect(scene.pingElapsedOf(power), isNotNull);

    await tester.pumpAndSettle();
    expect(scene.headOf(power)?.value, 2.6);
  });

  testWidgets('disabling animations ends a running arrival and ping', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();
    await pumpChart(tester, YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]));
    final YgLiveChartScene scene = painterOf(tester).scene;

    controller.add(power, pointAt(327, 2.6));
    await tester.pump();
    await tester.pump(YgLiveChartScene.arrivalDuration ~/ 2);

    await pumpChart(
      tester,
      YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]),
      disableAnimations: true,
      settle: false,
    );

    expect(scene.headOf(power)?.value, 2.6);
    expect(scene.pingElapsedOf(power), isNull);
    expect(scene.isAnimating, isFalse);
  });

  testWidgets('disabled animations show the reading right away without a ping', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();
    await pumpChart(
      tester,
      YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]),
      disableAnimations: true,
    );
    final YgLiveChartScene scene = painterOf(tester).scene;

    controller.add(power, pointAt(327, 2.6));

    expect(scene.headOf(power)?.value, 2.6);
    expect(scene.pingElapsedOf(power), isNull);
    expect(scene.isAnimating, isFalse);
  });

  testWidgets('labels the time axis through the builder with round clock times', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();
    final List<DateTime> labelledTimes = <DateTime>[];

    await pumpChart(
      tester,
      YgLiveChart(
        controller: controller,
        series: const <YgLiveChartSeries>[powerSeries],
        timeLabelBuilder: (DateTime time) {
          labelledTimes.add(time);

          return '${time.hour}:${time.minute}';
        },
      ),
    );

    // The window runs from 09:00 to 09:05; besides the two ends measured
    // to pick a step, every label is a full minute inside of it.
    expect(labelledTimes, isNotEmpty);
    for (final DateTime time in labelledTimes) {
      expect(time.second, 0);
      expect(time.isBefore(start), isFalse);
      expect(time.isAfter(start.add(const Duration(minutes: 5))), isFalse);
    }
  });

  testWidgets('keeps the labels of a window longer than a day apart', (WidgetTester tester) async {
    final YgLiveChartController controller = YgLiveChartController(window: const Duration(days: 30))
      ..setHistory(power, <YgLiveChartPoint>[
        for (int day = 0; day <= 30; day++) pointAt(day * Duration.secondsPerDay, 1.0 + day % 3),
      ]);
    addTearDown(controller.dispose);

    await pumpChart(
      tester,
      YgLiveChart(
        controller: controller,
        series: const <YgLiveChartSeries>[powerSeries],
        timeLabelBuilder: (DateTime time) => '${time.day}.${time.month}',
      ),
    );

    final List<Rect> timeLabels = timeLabelsOf(tester);

    expect(timeLabels.length, greaterThan(1));
    expectNoOverlap(timeLabels);
  });

  testWidgets('leaves out a custom time label wider than the others where it would overlap', (
    WidgetTester tester,
  ) async {
    final YgLiveChartController controller = buildController();

    // The labels at the ends of the window, which pick the step, are
    // narrow; the one of the second minute is far wider.
    await pumpChart(
      tester,
      YgLiveChart(
        controller: controller,
        series: const <YgLiveChartSeries>[powerSeries],
        timeLabelBuilder: (DateTime time) {
          return time.minute == 2 ? 'minute two, labelled at length' : '${time.minute}';
        },
      ),
    );

    final List<Rect> timeLabels = timeLabelsOf(tester);

    expect(timeLabels.length, greaterThan(1));
    expectNoOverlap(timeLabels);
  });

  testWidgets('keeps the time labels under the plot, clear of the value labels', (WidgetTester tester) async {
    // The window starts on a full minute, right at the left edge of the
    // plot, so a label centred on it would reach into the value labels.
    final YgLiveChartController controller = buildController();

    await pumpChart(tester, YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]));

    final List<Rect> timeLabels = timeLabelsOf(tester);
    final double valueLabelsRight = textAreasOf(tester)
        .where((Rect text) => !timeLabels.contains(text))
        .map((Rect text) => text.right)
        .reduce(math.max);

    expect(timeLabels, isNotEmpty);
    expect(timeLabels.first.left, greaterThan(valueLabelsRight));
  });

  testWidgets('follows a replaced controller', (WidgetTester tester) async {
    final YgLiveChartController first = buildController();
    final YgLiveChartController second = buildController()..add(power, pointAt(327, 2.6));

    await pumpChart(tester, YgLiveChart(controller: first, series: const <YgLiveChartSeries>[powerSeries]));
    await pumpChart(
      tester,
      YgLiveChart(controller: second, series: const <YgLiveChartSeries>[powerSeries]),
      settle: false,
    );
    final YgLiveChartScene scene = painterOf(tester).scene;

    // The readings of the new controller did not just arrive, so they are
    // shown in place, without a ping.
    expect(scene.headOf(power)?.value, 2.6);
    expect(scene.pingElapsedOf(power), isNull);
    expect(scene.isAnimating, isFalse);

    // The chart no longer listens to the controller it was given first.
    first.add(power, pointAt(400, 9.0));
    expect(scene.headOf(power)?.value, 2.6);

    second.add(power, pointAt(354, 1.4));
    await tester.pumpAndSettle();
    expect(scene.headOf(power)?.value, 1.4);
  });

  testWidgets('renders without readings', (WidgetTester tester) async {
    final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 5));
    addTearDown(controller.dispose);

    await pumpChart(tester, YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]));

    expect(tester.takeException(), isNull);
    expect(painterOf(tester).scene.headOf(power), isNull);
  });

  testWidgets('series with different units trigger an assertion', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();

    await pumpChart(
      tester,
      YgLiveChart(
        controller: controller,
        series: const <YgLiveChartSeries>[
          powerSeries,
          YgLiveChartSeries(id: 'price', unit: 'kr'),
        ],
      ),
    );

    expect(tester.takeException(), isAssertionError);
  });

  testWidgets('duplicate series ids trigger an assertion', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();

    await pumpChart(
      tester,
      YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries, powerSeries]),
    );

    expect(tester.takeException(), isAssertionError);
  });

  testWidgets('thresholds out of order trigger an assertion', (WidgetTester tester) async {
    final YgLiveChartController controller = buildController();

    await pumpChart(
      tester,
      YgLiveChart(
        controller: controller,
        series: const <YgLiveChartSeries>[
          YgLiveChartSeries(
            id: power,
            unit: 'kW',
            thresholds: <YgChartThreshold>[
              YgChartThreshold(value: 10.0, color: Color(0xffff0000)),
              YgChartThreshold(value: 7.0, color: Color(0xffffff00)),
            ],
          ),
        ],
      ),
    );

    expect(tester.takeException(), isAssertionError);
  });

  group('sparkline', () {
    const Size sparklineSize = Size(160.0, 56.0);

    Widget buildSparkline(YgLiveChartController controller, {double bottomInset = 0.0}) {
      return SizedBox.fromSize(
        size: sparklineSize,
        child: YgLiveChart.sparkline(
          controller: controller,
          series: const <YgLiveChartSeries>[powerSeries],
          bottomInset: bottomInset,
        ),
      );
    }

    List<Symbol> paintMethodsOf(WidgetTester tester) {
      return <Symbol>[for (final Invocation call in paintCallsOf(tester)) call.memberName];
    }

    /// The centre and the outer radius of everything round the chart
    /// currently draws: the dots and the rings of the pings.
    List<(Offset, double)> circlesOf(WidgetTester tester) {
      final List<(Offset, double)> circles = <(Offset, double)>[];
      for (final Invocation call in paintCallsOf(tester)) {
        if (call.memberName != #drawCircle) {
          continue;
        }

        final double radius = call.positionalArguments[1] as double;
        final Paint paint = call.positionalArguments[2] as Paint;
        circles.add((
          call.positionalArguments[0] as Offset,
          radius + (paint.style == PaintingStyle.stroke ? paint.strokeWidth / 2.0 : 0.0),
        ));
      }

      return circles;
    }

    /// The bounds of the paths drawn with the given [style]: the areas
    /// are filled, the lines stroked.
    List<Rect> pathBoundsOf(WidgetTester tester, PaintingStyle style) {
      return <Rect>[
        for (final Invocation call in paintCallsOf(tester))
          if (call.memberName == #drawPath && (call.positionalArguments[1] as Paint).style == style)
            (call.positionalArguments[0] as Path).getBounds(),
      ];
    }

    testWidgets('takes the size of its parent', (WidgetTester tester) async {
      final YgLiveChartController controller = buildController();

      await pumpChart(tester, buildSparkline(controller));

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(YgLiveChart)), sparklineSize);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(painterOf(tester).scene.headOf(power)?.value, 2.0);
    });

    testWidgets('paints the readings without grid and labels', (WidgetTester tester) async {
      final YgLiveChartController controller = buildController();

      // The chart with axes, to tell what the sparkline leaves out.
      await pumpChart(tester, YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]));
      expect(paintMethodsOf(tester), containsAll(<Symbol>[#drawLine, #drawParagraph, #drawPath, #drawCircle]));

      await pumpChart(tester, buildSparkline(controller));
      final List<Symbol> methods = paintMethodsOf(tester);
      expect(methods, containsAll(<Symbol>[#drawPath, #drawCircle]));
      expect(methods, isNot(contains(#drawLine)));
      expect(methods, isNot(contains(#drawParagraph)));
    });

    testWidgets('draws from its left edge and fills down to its bottom edge', (WidgetTester tester) async {
      final YgLiveChartController controller = buildController();
      await pumpChart(tester, buildSparkline(controller));

      final EdgeInsets bleed = YgLiveChartPainter.canvasBleed(showAxes: false);
      final double chartBottom = canvasSizeOf(tester).height - bleed.bottom;

      final Rect area = pathBoundsOf(tester, PaintingStyle.fill).single;
      expect(area.left, closeTo(0.0, 0.001));
      expect(area.bottom, closeTo(chartBottom, 0.001));

      // The line itself stays inside the chart, also at the highest value.
      final Rect line = pathBoundsOf(tester, PaintingStyle.stroke).single;
      expect(line.left, closeTo(0.0, 0.001));
      expect(line.top, greaterThan(bleed.top));
      expect(line.bottom, lessThan(chartBottom));
    });

    testWidgets('keeps the dot and its ping within its width', (WidgetTester tester) async {
      final YgLiveChartController controller = buildController();
      await pumpChart(tester, buildSparkline(controller));

      controller.add(power, pointAt(327, 2.6));

      // How far to the right anything round is drawn during the ping.
      double rightmost = 0.0;
      for (int frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 50));

        for (final (Offset center, double reach) in circlesOf(tester)) {
          rightmost = math.max(rightmost, center.dx + reach);
        }
      }

      // The ping grows up to the right edge, not beyond it.
      expect(rightmost, lessThanOrEqualTo(sparklineSize.width));
      expect(rightmost, greaterThan(sparklineSize.width - 1.0));

      await tester.pumpAndSettle();
      expect(painterOf(tester).scene.headOf(power)?.value, 2.6);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('keeps a dot inside the chart while the range catches up with its reading', (
      WidgetTester tester,
    ) async {
      final YgLiveChartController controller = buildController();
      await pumpChart(tester, buildSparkline(controller));
      final EdgeInsets bleed = YgLiveChartPainter.canvasBleed(showAxes: false);

      // Far above the range the readings so far are scaled to: the dot
      // gets there sooner than the range has grown.
      controller.add(power, pointAt(327, 9.0));

      double highest = double.infinity;
      for (int frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 50));

        for (final (Offset center, _) in circlesOf(tester)) {
          highest = math.min(highest, center.dy);
        }
      }

      expect(highest, greaterThan(bleed.top));

      await tester.pumpAndSettle();
      expect(painterOf(tester).scene.headOf(power)?.value, 9.0);
    });

    testWidgets('keeps the lines and dots out of the bottom inset and fills through it', (
      WidgetTester tester,
    ) async {
      const double bottomInset = 20.0;

      // Ends at zero: the lowest a line and its dot get.
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 5))
        ..setHistory(power, <YgLiveChartPoint>[pointAt(0, 1.0), pointAt(150, 2.0), pointAt(300, 0.0)]);
      addTearDown(controller.dispose);

      await pumpChart(tester, buildSparkline(controller, bottomInset: bottomInset));

      final EdgeInsets bleed = YgLiveChartPainter.canvasBleed(showAxes: false);
      final double chartBottom = canvasSizeOf(tester).height - bleed.bottom;

      expect(pathBoundsOf(tester, PaintingStyle.fill).single.bottom, closeTo(chartBottom, 0.001));
      expect(pathBoundsOf(tester, PaintingStyle.stroke).single.bottom, lessThan(chartBottom - bottomInset));

      final List<(Offset, double)> circles = circlesOf(tester);
      expect(circles, isNotEmpty);
      for (final (Offset center, double reach) in circles) {
        expect(center.dy + reach, lessThanOrEqualTo(chartBottom - bottomInset));
      }
    });
  });

  group('scrub', () {
    const Duration holdDuration = Duration(milliseconds: 600);

    /// The value the history of [buildController] has at [time]: it rises
    /// evenly, so the line is straight.
    double historyValueAt(DateTime time) {
      return 1.0 + 0.2 * time.difference(start).inMicroseconds / Duration.microsecondsPerMinute;
    }

    Widget buildScrubChart(YgLiveChartController controller, List<YgLiveChartScrub?> scrubs) {
      return YgLiveChart(
        controller: controller,
        series: const <YgLiveChartSeries>[powerSeries],
        onScrub: scrubs.add,
      );
    }

    /// The position on screen at [fraction] of the width of the chart,
    /// halfway its height.
    Offset positionAt(WidgetTester tester, double fraction) {
      final Rect chart = tester.getRect(find.byType(YgLiveChart));

      return Offset(chart.left + chart.width * fraction, chart.center.dy);
    }

    /// Presses the chart at [fraction] of its width for as long as a long
    /// press takes, and keeps it pressed.
    Future<TestGesture> holdAt(WidgetTester tester, double fraction) async {
      final TestGesture gesture = await tester.startGesture(positionAt(tester, fraction));
      await tester.pump(holdDuration);

      return gesture;
    }

    /// The scrub handles the chart currently draws: the capsules in the
    /// color of the handle.
    List<RRect> handlesOf(WidgetTester tester) {
      // A paint keeps its color at a lower precision, so the colors are
      // compared as 32 bit values.
      final int color = YgChartScrubHandle.colorOf(tester.element(find.byType(YgLiveChart))).toARGB32();

      return <RRect>[
        for (final Invocation call in paintCallsOf(tester))
          if (call.memberName == #drawRRect && (call.positionalArguments[1] as Paint).color.toARGB32() == color)
            call.positionalArguments[0] as RRect,
      ];
    }

    testWidgets('a long press marks the pressed moment and reports the value of the line there', (
      WidgetTester tester,
    ) async {
      final YgLiveChartController controller = buildController();
      final List<YgLiveChartScrub?> scrubs = <YgLiveChartScrub?>[];
      await pumpChart(tester, buildScrubChart(controller, scrubs));
      expect(handlesOf(tester), isEmpty);

      final TestGesture gesture = await holdAt(tester, 0.6);

      final YgLiveChartScrub scrub = scrubs.single!;
      expect(scrub.time.isAfter(start), isTrue);
      expect(scrub.time.isBefore(start.add(const Duration(minutes: 5))), isTrue);
      expect(scrub.values.keys, <String>[power]);
      expect(scrub.values[power], closeTo(historyValueAt(scrub.time), 0.000001));

      // The handle is under the finger, over the height of the plot.
      final RRect handle = handlesOf(tester).single;
      final Rect chart = tester.getRect(find.byType(YgLiveChart));
      expect(handle.center.dx, closeTo(positionAt(tester, 0.6).dx - chart.left, 0.001));
      expect(handle.height, greaterThan(chart.height / 2.0));

      await gesture.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('follows the finger and ends with the press', (WidgetTester tester) async {
      final YgLiveChartController controller = buildController();
      final List<YgLiveChartScrub?> scrubs = <YgLiveChartScrub?>[];
      await pumpChart(tester, buildScrubChart(controller, scrubs));

      final TestGesture gesture = await holdAt(tester, 0.6);
      final YgLiveChartScrub pressed = scrubs.single!;
      final double pressedHandleX = handlesOf(tester).single.center.dx;

      await gesture.moveTo(positionAt(tester, 0.3));
      await tester.pump();

      final YgLiveChartScrub moved = scrubs.last!;
      expect(moved.time.isBefore(pressed.time), isTrue);
      expect(moved.values[power], closeTo(historyValueAt(moved.time), 0.000001));
      expect(handlesOf(tester).single.center.dx, lessThan(pressedHandleX));

      await gesture.up();
      await tester.pump();

      expect(scrubs.last, isNull);
      expect(handlesOf(tester), isEmpty);
    });

    testWidgets('a press before the first reading points at that reading', (WidgetTester tester) async {
      // The readings only cover the last two of the five minutes.
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 5))
        ..setHistory(power, <YgLiveChartPoint>[pointAt(180, 1.6), pointAt(240, 1.8), pointAt(300, 2.0)]);
      addTearDown(controller.dispose);
      final List<YgLiveChartScrub?> scrubs = <YgLiveChartScrub?>[];
      await pumpChart(tester, buildScrubChart(controller, scrubs));

      final TestGesture gesture = await holdAt(tester, 0.15);

      expect(scrubs.single!.time, start.add(const Duration(seconds: 180)));
      expect(scrubs.single!.values, <String, double>{power: 1.6});
      expect(painterOf(tester).scrubWindowFraction, closeTo(0.6, 0.000001));

      await gesture.up();
    });

    testWidgets('a press before a series that starts with a gap points at its first value', (
      WidgetTester tester,
    ) async {
      // The meter was offline until the third minute.
      final YgLiveChartController controller = YgLiveChartController(window: const Duration(minutes: 5))
        ..setHistory(power, <YgLiveChartPoint>[
          pointAt(0, double.nan),
          pointAt(180, 1.6),
          pointAt(240, 1.8),
          pointAt(300, 2.0),
        ]);
      addTearDown(controller.dispose);
      final List<YgLiveChartScrub?> scrubs = <YgLiveChartScrub?>[];
      await pumpChart(tester, buildScrubChart(controller, scrubs));

      final TestGesture gesture = await holdAt(tester, 0.15);

      expect(scrubs.single!.time, start.add(const Duration(seconds: 180)));
      expect(scrubs.single!.values, <String, double>{power: 1.6});

      await gesture.up();
    });

    testWidgets('a press beside the plot points at the nearest end of the line', (WidgetTester tester) async {
      final YgLiveChartController controller = buildController();
      final List<YgLiveChartScrub?> scrubs = <YgLiveChartScrub?>[];
      await pumpChart(tester, buildScrubChart(controller, scrubs));

      // On the value labels, left of the plot.
      final TestGesture gesture = await holdAt(tester, 0.0);
      expect(scrubs.last!.time, start);
      expect(scrubs.last!.values, <String, double>{power: 1.0});

      // Right of the dot the line ends at.
      await gesture.moveTo(positionAt(tester, 1.0));
      await tester.pump();
      expect(scrubs.last!.time, start.add(const Duration(minutes: 5)));
      expect(scrubs.last!.values, <String, double>{power: 2.0});

      await gesture.up();
    });

    testWidgets('a reading arriving under a held press is reported', (WidgetTester tester) async {
      final YgLiveChartController controller = buildController();
      final List<YgLiveChartScrub?> scrubs = <YgLiveChartScrub?>[];
      await pumpChart(tester, buildScrubChart(controller, scrubs));

      final TestGesture gesture = await holdAt(tester, 0.6);
      final YgLiveChartScrub pressed = scrubs.single!;
      final double pressedHandleX = handlesOf(tester).single.center.dx;

      // The window moves on by half a minute, under a finger that stays.
      controller.add(power, pointAt(330, 2.6));
      await tester.pump();

      expect(scrubs, hasLength(2));
      final YgLiveChartScrub moved = scrubs.last!;
      expect(moved.time, pressed.time.add(const Duration(seconds: 30)));
      expect(moved.values[power], controller.valueAt(power, moved.time));

      await tester.pumpAndSettle();
      expect(scrubs, hasLength(2));
      expect(handlesOf(tester).single.center.dx, closeTo(pressedHandleX, 0.001));

      await gesture.up();
    });

    testWidgets('a reading added while the widgets are built is reported after the frame', (
      WidgetTester tester,
    ) async {
      final YgLiveChartController controller = buildController();
      YgLiveChartScrub? shown;
      late StateSetter rebuildFeeder;
      VoidCallback? duringFeederBuild;

      // A readout above a widget that feeds the chart while it is built:
      // the readout can not be rebuilt during the build of what is below
      // it.
      await pumpChart(
        tester,
        StatefulBuilder(
          builder: (BuildContext context, StateSetter setReadoutState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(shown == null ? 'not scrubbing' : 'scrubbing'),
                StatefulBuilder(
                  builder: (BuildContext context, StateSetter setFeederState) {
                    rebuildFeeder = setFeederState;
                    duringFeederBuild?.call();

                    return YgLiveChart(
                      controller: controller,
                      series: const <YgLiveChartSeries>[powerSeries],
                      onScrub: (YgLiveChartScrub? scrub) => setReadoutState(() => shown = scrub),
                    );
                  },
                ),
              ],
            );
          },
        ),
      );

      final TestGesture gesture = await holdAt(tester, 0.6);
      await tester.pump();
      expect(find.text('scrubbing'), findsOneWidget);
      final DateTime pressedTime = shown!.time;

      duringFeederBuild = () {
        duringFeederBuild = null;
        controller.add(power, pointAt(330, 2.6));
      };
      rebuildFeeder(() {});
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(shown!.time, pressedTime.add(const Duration(seconds: 30)));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('not scrubbing'), findsOneWidget);
    });

    testWidgets('does not react to a long press without a listener', (WidgetTester tester) async {
      final YgLiveChartController controller = buildController();
      await pumpChart(tester, YgLiveChart(controller: controller, series: const <YgLiveChartSeries>[powerSeries]));

      final TestGesture gesture = await holdAt(tester, 0.6);

      expect(painterOf(tester).scrubWindowFraction, isNull);
      expect(handlesOf(tester), isEmpty);

      await gesture.up();
    });
  });
}
