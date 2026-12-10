import 'dart:math';

import 'package:flutter/material.dart';
import 'package:yggdrasil/yggdrasil.dart';
import 'package:yggdrasil_demo/core/_core.dart';
import 'package:yggdrasil_demo/widgets/_widgets.dart';

class LiveChartScreen extends StatefulWidget {
  const LiveChartScreen({super.key});

  static const String routeName = 'LiveChartScreen';

  static PageRouteBuilder<Widget> route() {
    return const YgRouteBuilder().fadeTransition(
      settings: const RouteSettings(name: routeName),
      screen: const LiveChartScreen(),
    );
  }

  @override
  State<LiveChartScreen> createState() => _LiveChartScreenState();
}

class _LiveChartScreenState extends State<LiveChartScreen> {
  static const String _powerId = 'power';
  static const String _consumptionId = 'consumption';
  static const String _productionId = 'production';

  static const Duration _window = Duration(minutes: 60);

  /// Spacing of the seeded history, like the per-minute means of a hub.
  static const Duration _historyInterval = Duration(minutes: 1);

  /// How much later than the newest reading a fake live reading is placed,
  /// like a meter reporting every 27 seconds.
  static const Duration _readingInterval = Duration(seconds: 27);

  /// The values of the power chart the series changes color at, in kW.
  static const double _approachingLimit = 7.0;
  static const double _overLimit = 10.0;

  /// A sparkline takes the size of its parent, so the card gives it one.
  static const double _sparklineHeight = 64.0;

  final Random _random = Random();

  /// The chart only shows what its controller holds: the history is passed
  /// once, every fake live reading is added on a button press. The
  /// controller drops the readings that slid out of the window.
  final YgLiveChartController _powerController = YgLiveChartController(window: _window);
  final YgLiveChartController _energyFlowController = YgLiveChartController(window: _window);

  /// What a long press on the power chart points at, null while it is not
  /// pressed.
  YgLiveChartScrub? _powerScrub;

  @override
  void initState() {
    super.initState();

    _powerController.setHistory(_powerId, _randomHistory(start: 6.0, min: 0.5, max: 12.0, drift: 0.5));
    _energyFlowController.setHistory(_consumptionId, _randomHistory(start: 2.4, min: 0.3, max: 5.0, drift: 0.25));
    _energyFlowController.setHistory(_productionId, _randomHistory(start: 1.2, min: 0.0, max: 3.0, drift: 0.15));
  }

  @override
  void dispose() {
    _powerController.dispose();
    _energyFlowController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final YgColor colors = context.tokens.colors;
    final List<YgLiveChartSeries> powerSeries = <YgLiveChartSeries>[
      YgLiveChartSeries(
        id: _powerId,
        unit: 'kW',
        color: colors.borderSuccessDefault,
        thresholds: <YgChartThreshold>[
          YgChartThreshold(value: _approachingLimit, color: colors.borderWarningDefault),
          YgChartThreshold(value: _overLimit, color: colors.borderCriticalDefault),
        ],
      ),
    ];

    return DemoScreen(
      componentName: 'LiveChart',
      child: YgLayoutBody(
        child: Column(
          children: <Widget>[
            YgSection.column(
              title: 'Live power with threshold zones',
              subtitle:
                  'Green below $_approachingLimit kW, amber up to $_overLimit kW, red above. '
                  'Every reading lands ${_readingInterval.inSeconds} s after the previous one, close to its value.',
              children: <Widget>[
                YgLiveChart(
                  controller: _powerController,
                  series: powerSeries,
                  onScrub: (YgLiveChartScrub? scrub) => setState(() => _powerScrub = scrub),
                ),
                Text(
                  _describePowerScrub(),
                  style: context.tokens.textStyles.paragraph3Regular,
                ),
                YgButton(
                  onPressed: _addPowerReading,
                  child: const Text('Add live reading'),
                ),
              ],
            ),
            YgSection.column(
              title: 'Sparkline',
              subtitle:
                  'The readings of the chart above without grid, axes and labels, in the size of their parent: '
                  'here along the bottom of a card, from edge to edge.',
              children: <Widget>[
                YgCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Padding(
                        padding: EdgeInsets.all(context.tokens.dimensions.sm),
                        child: Text(
                          'Power',
                          style: context.tokens.textStyles.sectionHeading3Medium,
                        ),
                      ),
                      SizedBox(
                        height: _sparklineHeight,
                        child: YgLiveChart.sparkline(
                          controller: _powerController,
                          series: powerSeries,
                        ),
                      ),
                    ],
                  ),
                ),
                YgButton(
                  onPressed: _addPowerReading,
                  child: const Text('Add live reading'),
                ),
              ],
            ),
            YgSection.column(
              title: 'Two series with their own colors',
              subtitle: 'Each series gets its own readings; the chart follows whichever is newest.',
              children: <Widget>[
                YgLiveChart(
                  size: YgChartSize.small,
                  controller: _energyFlowController,
                  series: <YgLiveChartSeries>[
                    YgLiveChartSeries(
                      id: _consumptionId,
                      unit: 'kW',
                      color: colors.interactiveHighlightDefault,
                    ),
                    YgLiveChartSeries(
                      id: _productionId,
                      unit: 'kW',
                      color: colors.backgroundAccentDefault,
                    ),
                  ],
                ),
                YgButton(
                  onPressed: () => _addReading(_energyFlowController, _consumptionId, min: 0.3, max: 5.0, drift: 0.6),
                  child: const Text('Add consumption reading'),
                ),
                YgButton(
                  variant: YgButtonVariant.secondary,
                  onPressed: () => _addReading(_energyFlowController, _productionId, min: 0.0, max: 3.0, drift: 0.4),
                  child: const Text('Add production reading'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The value and time a long press on the power chart points at.
  String _describePowerScrub() {
    final YgLiveChartScrub? scrub = _powerScrub;
    final double? value = scrub?.values[_powerId];
    if (scrub == null || value == null) {
      return 'Long press the chart to read a value off its line.';
    }

    final DateTime time = scrub.time;
    final String clockTime = <int>[
      time.hour,
      time.minute,
      time.second,
    ].map((int part) => part.toString().padLeft(2, '0')).join(':');

    return '${value.toStringAsFixed(2)} kW at $clockTime';
  }

  /// Adds a fake live reading to the power chart and its sparkline, which
  /// share their controller.
  void _addPowerReading() {
    _addReading(_powerController, _powerId, min: 0.5, max: 12.0, drift: 1.2);
  }

  /// Adds a fake live reading: a random value close to the newest known
  /// one of the series, a reporting interval after the newest reading of
  /// the chart.
  void _addReading(
    YgLiveChartController controller,
    String seriesId, {
    required double min,
    required double max,
    required double drift,
  }) {
    final DateTime? latestTime = controller.latestTime;
    final double? latestValue = controller.pointsOf(seriesId).lastOrNull?.value;
    if (latestTime == null || latestValue == null) {
      return;
    }

    controller.add(
      seriesId,
      YgLiveChartPoint(
        time: latestTime.add(_readingInterval),
        value: _valueCloseTo(latestValue, min: min, max: max, drift: drift),
      ),
    );
  }

  /// A random walk over the last [_window], one reading per
  /// [_historyInterval], ending now.
  List<YgLiveChartPoint> _randomHistory({
    required double start,
    required double min,
    required double max,
    required double drift,
  }) {
    final DateTime now = DateTime.now();
    final int count = _window.inMinutes ~/ _historyInterval.inMinutes;

    double value = start;

    return <YgLiveChartPoint>[
      for (int i = count; i >= 0; i--)
        YgLiveChartPoint(
          time: now.subtract(_historyInterval * i),
          value: value = _valueCloseTo(value, min: min, max: max, drift: drift),
        ),
    ];
  }

  /// A random value at most [drift] away from [value], kept within
  /// [min] and [max].
  double _valueCloseTo(
    double value, {
    required double min,
    required double max,
    required double drift,
  }) {
    final double next = value + (_random.nextDouble() * 2.0 - 1.0) * drift;

    return next.clamp(min, max);
  }
}
