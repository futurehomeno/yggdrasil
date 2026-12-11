import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:yggdrasil/yggdrasil.dart';
import 'package:yggdrasil_demo/core/_core.dart';
import 'package:yggdrasil_demo/screens/_screens.dart';

void main() {
  setUpAll(() {
    if (!sl.isRegistered<YgRouter>()) {
      sl.registerSingleton(const YgRouter());
    }
  });

  testWidgets('stacked bar demo screen renders and moves on in time', (WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<YgAppState>(
        create: (BuildContext context) => YgAppState(),
        child: MaterialApp(
          theme: YgThemeDataHelper.getThemeData(YgTheme.consumerLight),
          home: const StackedBarScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(YgStackedBar), findsNWidgets(6));
    expect(find.text('1.9 kWh used, 35 min left'), findsOneWidget);

    final YgStackedBar hourBar = tester.widget<YgStackedBar>(find.byType(YgStackedBar).first);
    final double usedSoFar = hourBar.segments.first.value;

    await tester.tap(find.text('5 minutes later'));
    await tester.pumpAndSettle();

    expect(find.text('2.3 kWh used, 30 min left'), findsOneWidget);
    expect(
      tester.widget<YgStackedBar>(find.byType(YgStackedBar).first).segments.first.value,
      greaterThan(usedSoFar),
    );
    expect(tester.takeException(), isNull);
  });
}
