import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/yg_stacked_bar_painter.dart';
import 'package:yggdrasil/src/components/yg_stacked_bar/yg_stacked_bar_pings.dart';
import 'package:yggdrasil/yggdrasil.dart';

void main() {
  const Color usedColor = Color(0xff3f8a5f);
  const Color forecastColor = Color(0x663f8a5f);
  const Color markerColor = Color(0xfff9470b);

  /// Width of the bar in the tests, so a value of 1 is 2 pixels wide on a
  /// bar with a max of 100.
  const double barWidth = 200.0;

  const YgStackedBarSegment used = YgStackedBarSegment(value: 40.0, color: usedColor);
  const YgStackedBarSegment forecast = YgStackedBarSegment(value: 35.0, color: forecastColor);

  /// A step in time short enough for the first ring of a ping to still be
  /// on its way.
  const Duration pingStep = Duration(milliseconds: 100);

  /// Builds [bar]. Without [settle] no time passes, so a ping that
  /// starts with this build is still running afterwards.
  Future<void> pumpBar(
    WidgetTester tester,
    YgStackedBar bar, {
    bool settle = true,
    bool disableAnimations = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: YgThemeDataHelper.getThemeData(YgTheme.consumerLight),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(width: barWidth, child: bar),
          ),
        ),
      ),
    );

    if (settle) {
      await tester.pumpAndSettle();
    }
  }

  Finder canvasFinder() {
    return find.descendant(
      of: find.byType(YgStackedBar),
      matching: find.byType(CustomPaint),
    );
  }

  /// The colors of the theme the bar is shown in.
  YgColor colorsOf(WidgetTester tester) => tester.element(find.byType(YgStackedBar)).tokens.colors;

  YgStackedBarPainter painterOf(WidgetTester tester) {
    return tester.widget<CustomPaint>(canvasFinder()).painter! as YgStackedBarPainter;
  }

  /// What the bar draws, in order.
  List<Invocation> paintCallsOf(WidgetTester tester) {
    final TestRecordingCanvas canvas = TestRecordingCanvas();
    painterOf(tester).paint(canvas, tester.getSize(canvasFinder()));

    return <Invocation>[for (final RecordedInvocation call in canvas.invocations) call.invocation];
  }

  /// The rectangles of the bar in the order they are drawn, the track
  /// first, with their colors.
  List<(Rect, Color)> rectsOf(WidgetTester tester) {
    return <(Rect, Color)>[
      for (final Invocation call in paintCallsOf(tester))
        if (call.memberName == #drawRect)
          (
            call.positionalArguments[0] as Rect,
            // The paint is reused, so its color is read while recording.
            Color((call.positionalArguments[1] as Paint).color.toARGB32()),
          ),
    ];
  }

  /// The bounds of the dotted lines of the markers, in the order drawn,
  /// with their colors.
  List<(Rect, Color)> markerLinesOf(WidgetTester tester) {
    return <(Rect, Color)>[
      for (final Invocation call in paintCallsOf(tester))
        if (call.memberName == #drawPath)
          (
            (call.positionalArguments[0] as Path).getBounds(),
            Color((call.positionalArguments[1] as Paint).color.toARGB32()),
          ),
    ];
  }

  /// The rings of the pings as they are drawn right now: their centre,
  /// their radius and their color.
  List<(Offset, double, Color)> ringsOf(WidgetTester tester) {
    return <(Offset, double, Color)>[
      for (final Invocation call in paintCallsOf(tester))
        if (call.memberName == #drawCircle)
          (
            call.positionalArguments[0] as Offset,
            call.positionalArguments[1] as double,
            Color((call.positionalArguments[2] as Paint).color.toARGB32()),
          ),
    ];
  }

  group('YgStackedBar', () {
    testWidgets('fills the width it is given and is as high as its bar', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(max: 100.0, segments: <YgStackedBarSegment>[used]),
      );

      expect(tester.getSize(find.byType(YgStackedBar)), const Size(barWidth, YgStackedBarPainter.barHeight));
      expect(tester.takeException(), isNull);
    });

    testWidgets('makes room above and below the bar for its markers', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[used],
          markers: <YgStackedBarMarker>[YgStackedBarMarker(value: 80.0)],
        ),
      );

      const double height = YgStackedBarPainter.barHeight + YgStackedBarPainter.markerOvershoot * 2.0;
      expect(tester.getSize(find.byType(YgStackedBar)), const Size(barWidth, height));

      // The bar itself sits in the middle of that room.
      final Rect track = rectsOf(tester).first.$1;
      expect(track.top, YgStackedBarPainter.markerOvershoot);
      expect(track.height, YgStackedBarPainter.barHeight);
    });

    testWidgets('draws the segments one after the other, each as wide as its share of max', (
      WidgetTester tester,
    ) async {
      await pumpBar(
        tester,
        const YgStackedBar(max: 100.0, segments: <YgStackedBarSegment>[used, forecast]),
      );

      final List<(Rect, Color)> rects = rectsOf(tester);

      expect(rects, hasLength(3));
      expect(
        rects[0],
        (const Rect.fromLTWH(0.0, 0.0, barWidth, 12.0), Color(colorsOf(tester).backgroundWeak.toARGB32())),
      );
      expect(rects[1], (const Rect.fromLTRB(0.0, 0.0, 80.0, 12.0), usedColor));
      expect(rects[2], (const Rect.fromLTRB(80.0, 0.0, 150.0, 12.0), forecastColor));
    });

    testWidgets('rounds the ends of the bar, not the ends of the segments', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(max: 100.0, segments: <YgStackedBarSegment>[used, forecast]),
      );

      final List<Invocation> calls = paintCallsOf(tester);
      final Invocation clip = calls.firstWhere((Invocation call) => call.memberName == #clipRRect);
      final RRect shape = clip.positionalArguments[0] as RRect;

      // A pill: the corners are half of the height of the bar.
      expect(shape.outerRect, const Rect.fromLTWH(0.0, 0.0, barWidth, 12.0));
      expect(shape.tlRadiusX, 6.0);
      expect(shape.brRadiusY, 6.0);
      expect(calls.where((Invocation call) => call.memberName == #drawRRect), isEmpty);
    });

    testWidgets('cuts off what reaches past max', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[
            YgStackedBarSegment(value: 70.0, color: usedColor),
            YgStackedBarSegment(value: 60.0, color: forecastColor),
            // Starts past the end of the bar.
            YgStackedBarSegment(value: 10.0, color: markerColor),
          ],
        ),
      );

      final List<(Rect, Color)> rects = rectsOf(tester);

      expect(rects, hasLength(3));
      expect(rects[1].$1, const Rect.fromLTRB(0.0, 0.0, 140.0, 12.0));
      expect(rects[2], (const Rect.fromLTRB(140.0, 0.0, barWidth, 12.0), forecastColor));
    });

    testWidgets('draws nothing for a segment without a value', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[
            YgStackedBarSegment(value: 0.0, color: usedColor),
            forecast,
          ],
        ),
      );

      final List<(Rect, Color)> rects = rectsOf(tester);

      expect(rects, hasLength(2));
      expect(rects[1], (const Rect.fromLTRB(0.0, 0.0, 70.0, 12.0), forecastColor));
    });

    testWidgets('shows the track alone without segments', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(max: 100.0, segments: <YgStackedBarSegment>[]),
      );

      expect(rectsOf(tester), hasLength(1));
      expect(markerLinesOf(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('marks a point with a dotted line over the bar, reaching out above and below it', (
      WidgetTester tester,
    ) async {
      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[used, forecast],
          markers: <YgStackedBarMarker>[YgStackedBarMarker(value: 87.5)],
        ),
      );

      final (Rect line, Color color) = markerLinesOf(tester).single;

      // At its value, from the top of the widget to its bottom.
      expect(line.center.dx, 175.0);
      expect(line.top, 0.0);
      expect(line.bottom, 28.0);
      expect(color, Color(colorsOf(tester).iconDefault.toARGB32()));

      // It is drawn after the bar, so on top of it.
      final List<Symbol> order = <Symbol>[for (final Invocation call in paintCallsOf(tester)) call.memberName];
      expect(order.indexOf(#drawPath), greaterThan(order.lastIndexOf(#drawRect)));
    });

    testWidgets('draws the line of a marker as dots', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[used],
          markers: <YgStackedBarMarker>[YgStackedBarMarker(value: 50.0)],
        ),
      );

      final Invocation call = paintCallsOf(tester).singleWhere((Invocation call) => call.memberName == #drawPath);
      final Path line = call.positionalArguments[0] as Path;
      final Paint paint = call.positionalArguments[1] as Paint;

      // Five dots of 4 with four gaps of 2 span the 28 of the marker.
      final List<double> dotLengths = <double>[
        for (final PathMetric dot in line.computeMetrics()) dot.length,
      ];
      expect(dotLengths, <double>[4.0, 4.0, 4.0, 4.0, 4.0]);
      expect(paint.style, PaintingStyle.stroke);
      expect(paint.strokeWidth, YgStackedBarPainter.markerStrokeWidth);
    });

    testWidgets('gives every marker its place and its color', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[used],
          markers: <YgStackedBarMarker>[
            YgStackedBarMarker(value: 25.0),
            YgStackedBarMarker(value: 60.0, color: markerColor),
          ],
        ),
      );

      final List<(Rect, Color)> lines = markerLinesOf(tester);

      expect(lines, hasLength(2));
      expect(lines[0].$1.center.dx, 50.0);
      expect(lines[1].$1.center.dx, 120.0);
      expect(lines[1].$2, markerColor);
    });

    testWidgets('keeps a marker at or past an end of the bar fully on the bar', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[used],
          markers: <YgStackedBarMarker>[
            YgStackedBarMarker(value: 0.0),
            YgStackedBarMarker(value: 100.0),
            YgStackedBarMarker(value: 250.0),
            YgStackedBarMarker(value: -30.0),
          ],
        ),
      );

      const double halfStroke = YgStackedBarPainter.markerStrokeWidth / 2.0;
      final List<double> positions = <double>[for (final (Rect line, _) in markerLinesOf(tester)) line.center.dx];

      expect(positions, <double>[halfStroke, barWidth - halfStroke, barWidth - halfStroke, halfStroke]);
    });

    testWidgets('repaints only when what it shows changes', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[used, forecast],
          markers: <YgStackedBarMarker>[YgStackedBarMarker(value: 80.0)],
        ),
      );
      final YgStackedBarPainter painter = painterOf(tester);

      // The same content in new lists, as a rebuilding caller passes it.
      await pumpBar(
        tester,
        YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[
            YgStackedBarSegment(value: used.value, color: used.color),
            YgStackedBarSegment(value: forecast.value, color: forecast.color),
          ],
          markers: const <YgStackedBarMarker>[YgStackedBarMarker(value: 80.0)],
        ),
      );
      expect(painterOf(tester).shouldRepaint(painter), isFalse);

      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[
            YgStackedBarSegment(value: 41.0, color: usedColor),
            forecast,
          ],
          markers: <YgStackedBarMarker>[YgStackedBarMarker(value: 80.0)],
        ),
      );
      expect(painterOf(tester).shouldRepaint(painter), isTrue);

      final YgStackedBarPainter changedSegment = painterOf(tester);
      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[
            YgStackedBarSegment(value: 41.0, color: usedColor),
            forecast,
          ],
          markers: <YgStackedBarMarker>[YgStackedBarMarker(value: 90.0)],
        ),
      );
      expect(painterOf(tester).shouldRepaint(changedSegment), isTrue);
    });

    testWidgets('asserts that max is positive and that segments are not negative', (WidgetTester tester) async {
      await pumpBar(
        tester,
        const YgStackedBar(max: 0.0, segments: <YgStackedBarSegment>[used]),
      );
      expect(tester.takeException(), isAssertionError);

      await pumpBar(
        tester,
        const YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[YgStackedBarSegment(value: -5.0, color: usedColor)],
        ),
      );
      expect(tester.takeException(), isAssertionError);
    });

    group('ping', () {
      /// A bar whose first segment shows live data: [value], received as
      /// number [pingId].
      YgStackedBar liveBar({required double value, required int pingId, bool hasMarker = false}) {
        return YgStackedBar(
          max: 100.0,
          segments: <YgStackedBarSegment>[
            YgStackedBarSegment(value: value, color: usedColor, pingId: pingId),
            forecast,
          ],
          markers: <YgStackedBarMarker>[if (hasMarker) const YgStackedBarMarker(value: 80.0)],
        );
      }

      testWidgets('makes room above and below the bar for the ping of a live segment', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1));

        const double height = YgStackedBarPainter.barHeight + YgStackedBarPainter.pingOvershoot * 2.0;

        expect(tester.getSize(find.byType(YgStackedBar)), const Size(barWidth, height));
        expect(rectsOf(tester).first.$1, const Rect.fromLTWH(0.0, 8.0, barWidth, 12.0));

        // A ring reaches the edge of that room at its widest, not past it.
        expect(YgStackedBarPainter.pingMaxRadius + YgStackedBarPainter.pingStrokeWidth / 2.0, height / 2.0);
      });

      testWidgets('is as high with a ping as with a marker, and no higher with both', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1, hasMarker: true));

        expect(tester.getSize(find.byType(YgStackedBar)).height, 28.0);
      });

      testWidgets('does not mark the value a segment starts with', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1), settle: false);
        await tester.pump(pingStep);

        expect(ringsOf(tester), isEmpty);
        expect(painterOf(tester).pings.isRunning, isFalse);
      });

      testWidgets('marks a new value with rings around the end of the segment, in its color', (
        WidgetTester tester,
      ) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1));

        await pumpBar(tester, liveBar(value: 45.0, pingId: 2), settle: false);
        await tester.pump();
        await tester.pump(pingStep);

        // The end of the segment after the new value: 45 of 100 on a bar
        // of 200 pixels, in the middle of the height of the bar.
        final List<(Offset, double, Color)> rings = ringsOf(tester);

        expect(rings, hasLength(1));
        expect(rings.single.$1, const Offset(90.0, 14.0));
        expect(rings.single.$2, greaterThan(YgStackedBarPainter.pingMinRadius));
        expect(rings.single.$2, lessThan(YgStackedBarPainter.pingMaxRadius));
        expect(rings.single.$3.withValues(alpha: 1.0), usedColor);
        expect(rings.single.$3.a, lessThan(1.0));
      });

      testWidgets('follows the first ring with a second one, then ends', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1));

        await pumpBar(tester, liveBar(value: 45.0, pingId: 2), settle: false);
        await tester.pump();
        await tester.pump(YgStackedBarPings.echoDelay + pingStep);

        final List<(Offset, double, Color)> rings = ringsOf(tester);

        expect(rings, hasLength(2));
        expect(rings.last.$2, lessThan(rings.first.$2));

        // Both rings have expanded and faded: the bar is as it was, and
        // no longer asks for frames.
        await tester.pump(YgStackedBarPings.ringDuration);
        await tester.pump(pingStep);

        expect(ringsOf(tester), isEmpty);
        expect(painterOf(tester).pings.isRunning, isFalse);
        expect(tester.binding.hasScheduledFrame, isFalse);
      });

      testWidgets('marks a value that arrived again unchanged', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1));

        await pumpBar(tester, liveBar(value: 40.0, pingId: 2), settle: false);
        await tester.pump();
        await tester.pump(pingStep);

        expect(ringsOf(tester), hasLength(1));
      });

      testWidgets('does not mark a rebuild with the value it already shows', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1));

        await pumpBar(tester, liveBar(value: 40.0, pingId: 1, hasMarker: true), settle: false);
        await tester.pump(pingStep);

        expect(ringsOf(tester), isEmpty);
      });

      testWidgets('never marks a segment without a ping id', (WidgetTester tester) async {
        await pumpBar(tester, const YgStackedBar(max: 100.0, segments: <YgStackedBarSegment>[used, forecast]));

        await pumpBar(
          tester,
          const YgStackedBar(
            max: 100.0,
            segments: <YgStackedBarSegment>[
              YgStackedBarSegment(value: 55.0, color: usedColor),
              forecast,
            ],
          ),
          settle: false,
        );
        await tester.pump(pingStep);

        expect(ringsOf(tester), isEmpty);
        expect(tester.getSize(find.byType(YgStackedBar)).height, YgStackedBarPainter.barHeight);
      });

      testWidgets('marks every live segment at its own end', (WidgetTester tester) async {
        YgStackedBar bar({required int firstId, required int secondId}) {
          return YgStackedBar(
            max: 100.0,
            segments: <YgStackedBarSegment>[
              YgStackedBarSegment(value: 20.0, color: usedColor, pingId: firstId),
              YgStackedBarSegment(value: 30.0, color: markerColor, pingId: secondId),
            ],
          );
        }

        await pumpBar(tester, bar(firstId: 1, secondId: 1));

        await pumpBar(tester, bar(firstId: 1, secondId: 2), settle: false);
        await tester.pump();
        await tester.pump(pingStep);

        // Only the second segment got a new value: it ends at 50 of 100.
        expect(
          <(Offset, Color)>[
            for (final (Offset center, _, Color color) in ringsOf(tester)) (center, color.withValues(alpha: 1.0)),
          ],
          <(Offset, Color)>[(const Offset(100.0, 14.0), markerColor)],
        );

        // The first one follows while the ping of the second is running.
        await pumpBar(tester, bar(firstId: 2, secondId: 2), settle: false);
        await tester.pump(pingStep);

        expect(
          <double>{for (final (Offset center, _, _) in ringsOf(tester)) center.dx},
          <double>{40.0, 100.0},
        );
      });

      testWidgets('marks a segment reaching past max at the end of the bar', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 120.0, pingId: 1));

        await pumpBar(tester, liveBar(value: 130.0, pingId: 2), settle: false);
        await tester.pump();
        await tester.pump(pingStep);

        expect(ringsOf(tester).single.$1, const Offset(barWidth, 14.0));
      });

      testWidgets('does not ping for users who disabled animations', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1), disableAnimations: true);

        await pumpBar(tester, liveBar(value: 45.0, pingId: 2), settle: false, disableAnimations: true);
        await tester.pump(pingStep);

        expect(ringsOf(tester), isEmpty);
        expect(painterOf(tester).pings.isRunning, isFalse);

        // The new value is shown all the same.
        expect(rectsOf(tester)[1].$1.right, 90.0);
      });

      testWidgets('ends a running ping when animations get disabled', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1));
        await pumpBar(tester, liveBar(value: 45.0, pingId: 2), settle: false);
        await tester.pump();
        await tester.pump(pingStep);
        expect(ringsOf(tester), isNotEmpty);

        await pumpBar(tester, liveBar(value: 45.0, pingId: 2), settle: false, disableAnimations: true);

        expect(ringsOf(tester), isEmpty);
        expect(painterOf(tester).pings.isRunning, isFalse);
      });

      testWidgets('can be removed while a ping is running', (WidgetTester tester) async {
        await pumpBar(tester, liveBar(value: 40.0, pingId: 1));
        await pumpBar(tester, liveBar(value: 45.0, pingId: 2), settle: false);
        await tester.pump();
        await tester.pump(pingStep);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(YgStackedBarPings.ringDuration);

        expect(tester.takeException(), isNull);
      });
    });

    group('separated', () {
      const double gap = YgStackedBarPainter.separatedSegmentGap;
      const double minWidth = YgStackedBarPainter.separatedMinSegmentWidth;

      /// Rounding of the widths the segments share the bar in.
      const double precision = 0.000001;

      /// The stretches of the bar drawn in [color], from the left.
      List<Rect> rectsIn(WidgetTester tester, Color color) {
        return <Rect>[
          for (final (Rect rect, Color rectColor) in rectsOf(tester))
            if (rectColor == color) rect,
        ];
      }

      Color trackColorOf(WidgetTester tester) => Color(colorsOf(tester).backgroundWeak.toARGB32());

      testWidgets('follows its segments directly unless asked to set them apart', (WidgetTester tester) async {
        await pumpBar(
          tester,
          const YgStackedBar(max: 100.0, segments: <YgStackedBarSegment>[used, forecast]),
        );

        expect(tester.widget<YgStackedBar>(find.byType(YgStackedBar)).variant, YgStackedBarVariant.continuous);
        expect(painterOf(tester).segmentGap, 0.0);
        expect(painterOf(tester).minSegmentWidth, 0.0);
      });

      testWidgets('sets the segments apart and draws nothing in between', (WidgetTester tester) async {
        await pumpBar(
          tester,
          const YgStackedBar(
            max: 100.0,
            variant: YgStackedBarVariant.separated,
            segments: <YgStackedBarSegment>[
              YgStackedBarSegment(value: 50.0, color: usedColor),
              YgStackedBarSegment(value: 30.0, color: forecastColor),
              YgStackedBarSegment(value: 20.0, color: markerColor),
            ],
          ),
        );

        // The two gaps are taken from all segments alike: they share the
        // 196 pixels left of the bar, and still fill it to its end.
        final List<(Rect, Color)> rects = rectsOf(tester);

        expect(rects, hasLength(3));
        expect(rects[0].$2, usedColor);
        expect(rects[0].$1.left, 0.0);
        expect(rects[0].$1.right, closeTo(98.0, precision));
        expect(rects[1].$2, forecastColor);
        expect(rects[1].$1.left, closeTo(98.0 + gap, precision));
        expect(rects[1].$1.right, closeTo(158.8, precision));
        expect(rects[2].$2, markerColor);
        expect(rects[2].$1.left, closeTo(158.8 + gap, precision));
        expect(rects[2].$1.right, barWidth);

        // Nothing of the track is drawn, also not below the gaps.
        expect(rectsIn(tester, trackColorOf(tester)), isEmpty);
      });

      testWidgets('sets the rest of the track apart from the last segment', (WidgetTester tester) async {
        await pumpBar(
          tester,
          const YgStackedBar(
            max: 100.0,
            variant: YgStackedBarVariant.separated,
            segments: <YgStackedBarSegment>[used, forecast],
          ),
        );

        final Rect usedRect = rectsIn(tester, usedColor).single;
        final Rect forecastRect = rectsIn(tester, forecastColor).single;
        final Rect track = rectsIn(tester, trackColorOf(tester)).single;

        expect(usedRect.left, 0.0);
        expect(usedRect.right, closeTo(78.4, precision));
        expect(forecastRect.left, closeTo(78.4 + gap, precision));
        expect(forecastRect.right, closeTo(149.0, precision));
        expect(track.left, closeTo(149.0 + gap, precision));
        expect(track.right, barWidth);
      });

      testWidgets('draws no segment narrower than the minimum, at the cost of the wider ones', (
        WidgetTester tester,
      ) async {
        await pumpBar(
          tester,
          const YgStackedBar(
            max: 100.0,
            variant: YgStackedBarVariant.separated,
            segments: <YgStackedBarSegment>[
              YgStackedBarSegment(value: 96.0, color: usedColor),
              YgStackedBarSegment(value: 3.5, color: forecastColor),
              // Half a percent: less than a pixel of the bar.
              YgStackedBarSegment(value: 0.5, color: markerColor),
            ],
          ),
        );

        final Rect large = rectsIn(tester, usedColor).single;
        final Rect small = rectsIn(tester, forecastColor).single;
        final Rect tiny = rectsIn(tester, markerColor).single;

        expect(tiny.width, closeTo(minWidth, precision));
        expect(tiny.right, barWidth);

        // Both wider segments gave some of their width, the widest most.
        expect(small.width, lessThan(6.86));
        expect(small.width, greaterThan(minWidth));
        expect(188.16 - large.width, greaterThan(6.86 - small.width));

        // The segments together are as long as before, gaps included.
        expect(large.left, 0.0);
        expect(small.left, closeTo(large.right + gap, precision));
        expect(tiny.left, closeTo(small.right + gap, precision));
      });

      testWidgets('keeps no gap for a segment without a value', (WidgetTester tester) async {
        await pumpBar(
          tester,
          const YgStackedBar(
            max: 100.0,
            variant: YgStackedBarVariant.separated,
            segments: <YgStackedBarSegment>[
              YgStackedBarSegment(value: 60.0, color: usedColor),
              YgStackedBarSegment(value: 0.0, color: forecastColor),
              YgStackedBarSegment(value: 40.0, color: markerColor),
            ],
          ),
        );

        expect(rectsIn(tester, forecastColor), isEmpty);
        expect(rectsIn(tester, usedColor).single.right, closeTo(118.8, precision));
        expect(rectsIn(tester, markerColor).single.left, closeTo(118.8 + gap, precision));
        expect(rectsIn(tester, markerColor).single.right, barWidth);
      });

      testWidgets('fills the bar with segments that add up to max but for a rounding error', (
        WidgetTester tester,
      ) async {
        await pumpBar(
          tester,
          const YgStackedBar(
            max: 100.0,
            variant: YgStackedBarVariant.separated,
            segments: <YgStackedBarSegment>[
              YgStackedBarSegment(value: 33.3, color: usedColor),
              YgStackedBarSegment(value: 33.3, color: forecastColor),
              YgStackedBarSegment(value: 33.3, color: markerColor),
            ],
          ),
        );

        // The tenth that is missing would be a fifth of a pixel of track
        // behind a gap of two: it is left out.
        expect(rectsIn(tester, trackColorOf(tester)), isEmpty);
        expect(rectsIn(tester, markerColor).single.right, barWidth);
      });

      testWidgets('shows the track alone without segments', (WidgetTester tester) async {
        await pumpBar(
          tester,
          const YgStackedBar(
            max: 100.0,
            variant: YgStackedBarVariant.separated,
            segments: <YgStackedBarSegment>[YgStackedBarSegment(value: 0.0, color: usedColor)],
          ),
        );

        expect(rectsOf(tester), <(Rect, Color)>[
          (const Rect.fromLTWH(0.0, 0.0, barWidth, 12.0), trackColorOf(tester)),
        ]);
      });

      testWidgets('marks a point at the end of a segment where the segment was moved to', (
        WidgetTester tester,
      ) async {
        await pumpBar(
          tester,
          const YgStackedBar(
            max: 100.0,
            variant: YgStackedBarVariant.separated,
            segments: <YgStackedBarSegment>[
              YgStackedBarSegment(value: 50.0, color: usedColor),
              YgStackedBarSegment(value: 30.0, color: forecastColor),
            ],
            markers: <YgStackedBarMarker>[
              YgStackedBarMarker(value: 50.0),
              YgStackedBarMarker(value: 65.0),
              YgStackedBarMarker(value: 90.0),
            ],
          ),
        );

        final Rect first = rectsIn(tester, usedColor).single;
        final Rect second = rectsIn(tester, forecastColor).single;
        final Rect track = rectsIn(tester, trackColorOf(tester)).single;
        final List<double> positions = <double>[for (final (Rect line, _) in markerLinesOf(tester)) line.center.dx];

        // At the end of the first segment, halfway the second one, and
        // halfway the rest of the track. The path of a line keeps its
        // points less precise than the bar is laid out.
        const double pathPrecision = 0.001;
        expect(positions[0], closeTo(first.right, pathPrecision));
        expect(positions[1], closeTo(second.center.dx, pathPrecision));
        expect(positions[2], closeTo(track.center.dx, pathPrecision));
      });

      testWidgets('marks a new value at the end of the segment as it is drawn', (WidgetTester tester) async {
        YgStackedBar bar({required double value, required int pingId}) {
          return YgStackedBar(
            max: 100.0,
            variant: YgStackedBarVariant.separated,
            segments: <YgStackedBarSegment>[
              YgStackedBarSegment(value: value, color: usedColor, pingId: pingId),
              forecast,
            ],
          );
        }

        await pumpBar(tester, bar(value: 40.0, pingId: 1));

        await pumpBar(tester, bar(value: 45.0, pingId: 2), settle: false);
        await tester.pump();
        await tester.pump(pingStep);

        final Offset center = ringsOf(tester).single.$1;

        expect(center.dx, closeTo(rectsIn(tester, usedColor).single.right, precision));
        expect(center.dy, 14.0);
      });

      testWidgets('repaints when its segments are set apart or joined', (WidgetTester tester) async {
        await pumpBar(
          tester,
          const YgStackedBar(max: 100.0, segments: <YgStackedBarSegment>[used, forecast]),
        );
        final YgStackedBarPainter painter = painterOf(tester);

        await pumpBar(
          tester,
          const YgStackedBar(
            max: 100.0,
            variant: YgStackedBarVariant.separated,
            segments: <YgStackedBarSegment>[used, forecast],
          ),
        );

        expect(painterOf(tester).shouldRepaint(painter), isTrue);
      });
    });
  });
}
