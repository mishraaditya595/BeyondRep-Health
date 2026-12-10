import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/charts/line_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
  theme: BeyondRepTheme.build(Brightness.dark),
  builder: (context, c) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: c!,
  ),
  home: Scaffold(
    body: Center(child: SizedBox(width: 320, child: child)),
  ),
);

void main() {
  testWidgets('NsLineChart draws line and band in the given colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const NsLineChart(
          values: [50, 52, 54],
          semanticsLabel: 'Heart',
          color: Colors.red,
          band: (low: 48, high: 58, label: 'Normal'),
        ),
      ),
    );
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<CustomPainter>()
        .first;
    final dynamic p = painter;
    expect(p.color, Colors.red);
    expect(p.bandColor, Colors.red.withValues(alpha: 0.12));
  });

  Future<int> alphaAtMidpoint(
    WidgetTester tester, {
    required bool connectGaps,
  }) async {
    await tester.pumpWidget(
      _host(
        NsLineChart(
          values: const [80, null, null, 79, null, 78],
          semanticsLabel: 'Weight',
          color: Colors.pink,
          connectGaps: connectGaps,
          height: 40,
        ),
      ),
    );
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((customPaint) => customPaint.painter)
        .whereType<CustomPainter>()
        .first;
    final alpha = await tester.runAsync<int>(() async {
      final recorder = PictureRecorder();
      painter.paint(Canvas(recorder), const Size(100, 40));
      final picture = recorder.endRecording();
      final image = await picture.toImage(100, 40);
      final bytes = await image.toByteData(format: ImageByteFormat.rawRgba);
      image.dispose();
      picture.dispose();
      // Midpoint of the first-to-second recorded segment, between null slots.
      if (bytes == null) {
        throw StateError('Unable to read rendered chart pixels.');
      }
      return bytes.getUint8((13 * 100 + 32) * 4 + 3);
    });
    if (alpha == null) {
      throw StateError('Unable to rasterize the chart in the test.');
    }
    return alpha;
  }

  testWidgets('connectGaps draws across null slots', (tester) async {
    expect(await alphaAtMidpoint(tester, connectGaps: true), greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('line chart keeps gaps by default', (tester) async {
    expect(await alphaAtMidpoint(tester, connectGaps: false), 0);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('NsLineChart handles null gaps and a single value (x$scale)', (
      tester,
    ) async {
      for (final values in <List<double?>>[
        [null, 54, null],
        [54],
        [50, null, 52, 56],
        [null, null],
      ]) {
        await tester.pumpWidget(
          _host(
            NsLineChart(
              color: Colors.red,
              values: values,
              semanticsLabel: 'Resting heart rate',
              dots: true,
              rollingAverage: values.map((v) => v).toList(),
              band: (low: 48, high: 58, label: 'Normal range'),
              startLabel: 'Nov 1',
              endLabel: 'Nov 7',
            ),
            scale: scale,
          ),
        );
        expect(tester.takeException(), isNull);
      }
      expect(find.bySemanticsLabel('Resting heart rate'), findsOneWidget);
    });

    testWidgets('NsSparkline exposes semantics (x$scale)', (tester) async {
      await tester.pumpWidget(
        _host(
          const NsSparkline(
            values: [null, 52, 54, null, 53],
            color: Colors.teal,
            semanticsLabel: 'Steps trend',
          ),
          scale: scale,
        ),
      );
      expect(find.bySemanticsLabel('Steps trend'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
