import 'package:flutter/material.dart';
import 'package:yggdrasil/yggdrasil.dart';
import 'package:yggdrasil_demo/core/_core.dart';
import 'package:yggdrasil_demo/widgets/_widgets.dart';

class StackedBarScreen extends StatefulWidget {
  const StackedBarScreen({super.key});

  static const String routeName = 'StackedBarScreen';

  static PageRouteBuilder<Widget> route() {
    return const YgRouteBuilder().fadeTransition(
      settings: const RouteSettings(name: routeName),
      screen: const StackedBarScreen(),
    );
  }

  @override
  State<StackedBarScreen> createState() => _StackedBarScreenState();
}

class _StackedBarScreenState extends State<StackedBarScreen> {
  /// The energy the home may use in an hour, in kWh.
  static const double _hourLimit = 5.0;

  /// The bar reaches a little past the limit, so the marker of the limit
  /// does not sit at its very end.
  static const double _hourScaleEnd = 5.75;

  /// The power the home draws, in kW: the energy it uses per hour.
  static const double _power = 4.6;

  static const int _minutesPerHour = 60;
  static const int _minutesPerStep = 5;

  /// Shade of a color for what is only expected.
  static const double _forecastOpacity = 0.4;

  int _minutesPassed = 25;

  @override
  Widget build(BuildContext context) {
    final YgColor colors = context.tokens.colors;
    final double usedSoFar = _power * _minutesPassed / _minutesPerHour;
    final double expectedOnTop = _power * (_minutesPerHour - _minutesPassed) / _minutesPerHour;

    return DemoScreen(
      componentName: 'StackedBar',
      child: YgLayoutBody(
        child: Column(
          children: <Widget>[
            YgSection.column(
              title: 'Energy used this hour, the forecast and the limit',
              subtitle: '${usedSoFar.toStringAsFixed(1)} kWh used, ${_minutesPerHour - _minutesPassed} min left',
              children: <Widget>[
                YgStackedBar(
                  max: _hourScaleEnd,
                  segments: <YgStackedBarSegment>[
                    // Live data: every new value of the used energy is
                    // marked with a ping at the end of its segment.
                    YgStackedBarSegment(
                      value: usedSoFar,
                      color: colors.iconSuccess,
                      pingId: _minutesPassed,
                    ),
                    YgStackedBarSegment(
                      value: expectedOnTop,
                      color: colors.iconSuccess.withValues(alpha: _forecastOpacity),
                    ),
                  ],
                  markers: const <YgStackedBarMarker>[
                    YgStackedBarMarker(value: _hourLimit),
                  ],
                ),
                YgButton(
                  onPressed: () => setState(
                    () => _minutesPassed = (_minutesPassed + _minutesPerStep) % _minutesPerHour,
                  ),
                  child: const Text('5 minutes later'),
                ),
              ],
            ),
            YgSection(
              title: 'Segments alone',
              child: YgStackedBar(
                max: 100.0,
                segments: <YgStackedBarSegment>[
                  YgStackedBarSegment(value: 35.0, color: colors.iconHighlight),
                  YgStackedBarSegment(value: 20.0, color: colors.iconWarning),
                  YgStackedBarSegment(value: 10.0, color: colors.iconCritical),
                ],
              ),
            ),
            YgSection(
              title: 'The parts of a whole, set apart',
              subtitle: 'The last part is 0.4 % of the whole: too small to be seen, so it is drawn wider.',
              child: YgStackedBar(
                max: 100.0,
                variant: YgStackedBarVariant.separated,
                segments: <YgStackedBarSegment>[
                  YgStackedBarSegment(value: 43.8, color: colors.iconHighlight),
                  YgStackedBarSegment(value: 27.3, color: colors.iconWarning),
                  YgStackedBarSegment(value: 15.1, color: colors.iconSuccess),
                  YgStackedBarSegment(value: 13.4, color: colors.iconWeak),
                  YgStackedBarSegment(value: 0.4, color: colors.iconCritical),
                ],
              ),
            ),
            YgSection(
              title: 'Set apart, with the rest of the track',
              child: YgStackedBar(
                max: 100.0,
                variant: YgStackedBarVariant.separated,
                segments: <YgStackedBarSegment>[
                  YgStackedBarSegment(value: 35.0, color: colors.iconHighlight),
                  YgStackedBarSegment(value: 20.0, color: colors.iconWarning),
                  YgStackedBarSegment(value: 10.0, color: colors.iconCritical),
                ],
              ),
            ),
            YgSection(
              title: 'Several markers, with a color of their own',
              child: YgStackedBar(
                max: 100.0,
                segments: <YgStackedBarSegment>[
                  YgStackedBarSegment(value: 45.0, color: colors.iconHighlight),
                ],
                markers: <YgStackedBarMarker>[
                  const YgStackedBarMarker(value: 25.0),
                  YgStackedBarMarker(value: 60.0, color: colors.iconWarning),
                  YgStackedBarMarker(value: 100.0, color: colors.iconCritical),
                ],
              ),
            ),
            YgSection(
              title: 'Values past the end of the bar are cut off',
              child: YgStackedBar(
                max: 100.0,
                segments: <YgStackedBarSegment>[
                  YgStackedBarSegment(value: 70.0, color: colors.iconHighlight),
                  YgStackedBarSegment(
                    value: 60.0,
                    color: colors.iconHighlight.withValues(alpha: _forecastOpacity),
                  ),
                ],
                markers: const <YgStackedBarMarker>[
                  YgStackedBarMarker(value: 80.0),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
