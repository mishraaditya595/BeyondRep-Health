import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/fact_grid.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {double textScale = 1}) => MaterialApp(
  theme: BeyondRepTheme.build(Brightness.light),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  testWidgets('NsFact reads label and value as one phrase', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const NsFact(
          label: 'Workout time',
          value: '47:12',
          metric: NsMetric.time,
        ),
      ),
    );
    expect(find.bySemanticsLabel('Workout time, 47:12'), findsOneWidget);
    await tester.pumpWidget(_host(const NsFact(label: 'Workout time')));
    expect(find.bySemanticsLabel('Workout time, no data'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    handle.dispose();
  });

  NsFactGrid grid() => const NsFactGrid(
    facts: [
      NsFact(label: 'Workout time', value: '47:12', metric: NsMetric.time),
      NsFact(label: 'Distance', value: '5.20', unit: 'km'),
      NsFact(label: 'Heart rate', value: '140', unit: 'bpm'),
    ],
  );

  testWidgets('NsFactGrid is two columns at 390 dp and one at 2x text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(grid()));
    expect(
      tester.getTopLeft(find.byType(NsFact).at(0)).dy,
      tester.getTopLeft(find.byType(NsFact).at(1)).dy,
    );
    await tester.pumpWidget(_host(grid(), textScale: 2));
    expect(
      tester.getTopLeft(find.byType(NsFact).at(1)).dy,
      greaterThan(tester.getTopLeft(find.byType(NsFact).at(0)).dy),
    );
  });

  testWidgets('NsFactGrid does not overflow at 320 dp and 2x', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(grid(), textScale: 2));
    expect(tester.takeException(), isNull);
  });
}
