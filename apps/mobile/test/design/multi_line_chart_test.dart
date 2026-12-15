import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/charts/multi_line_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget chart(List<NsLineSeries> series, Brightness b) => MaterialApp(
  theme: BeyondRepTheme.build(b),
  home: Scaffold(
    body: NsMultiLineChart(
      series: series,
      labels: const ['Jul', 'Aug', 'Sep'],
      semanticsLabel: 'Strength change',
    ),
  ),
);

void main() {
  for (final b in Brightness.values) {
    testWidgets('draws gaps, one point and nothing in $b', (tester) async {
      await tester.pumpWidget(
        chart([
          const NsLineSeries(color: Colors.red, values: [0, null, 10]),
          const NsLineSeries(color: Colors.blue, values: [null, 5, null]),
          const NsLineSeries(color: Colors.green, values: [null, null, null]),
        ], b),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Aug'), findsOneWidget);
      expect(find.bySemanticsLabel('Strength change'), findsOneWidget);
      await tester.pumpWidget(chart(const [], b));
      expect(tester.takeException(), isNull);
    });
  }
}
