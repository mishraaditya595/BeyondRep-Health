import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/features/health/domain/energy.dart';
import 'package:beyondrep/features/health/domain/readiness.dart';
import 'package:beyondrep/features/health/widgets/today_energy_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Energy _energy(int value) => Energy(
  value: value,
  band: readinessBandOf(value),
  start: value,
  items: const [],
);

Future<void> _pump(
  WidgetTester tester,
  int value, {
  Brightness brightness = Brightness.light,
  VoidCallback? onTap,
}) => tester.pumpWidget(
  MaterialApp(
    theme: BeyondRepTheme.build(brightness),
    home: Scaffold(
      body: TodayEnergyCard(energy: _energy(value), onTap: onTap ?? () {}),
    ),
  ),
);

void main() {
  for (final brightness in Brightness.values) {
    for (final value in [82, 55, 41]) {
      testWidgets('score $value is in the energy colour ($brightness)', (
        tester,
      ) async {
        await _pump(tester, value, brightness: brightness);
        final expected = Theme.of(tester.element(find.byType(TodayEnergyCard)))
            .metricColor(NsMetric.energy);
        TextSpan? span;
        for (final r in tester.widgetList<RichText>(find.byType(RichText))) {
          r.text.visitChildren((s) {
            if (s is TextSpan && s.text == '$value') span = s;
            return true;
          });
        }
        expect(span?.style?.color, expected);
      });
    }
  }

  testWidgets('Low shows a Low tag, Good and Fair do not', (tester) async {
    await _pump(tester, 41);
    expect(find.widgetWithText(NsTag, 'Low'), findsOneWidget);
    await _pump(tester, 82);
    expect(find.byType(NsTag), findsNothing);
    expect(find.text('Good'), findsOneWidget);
    await _pump(tester, 55);
    expect(find.byType(NsTag), findsNothing);
    expect(find.text('Fair'), findsOneWidget);
  });

  testWidgets('one merged button node with the spoken label', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, 82);
    expect(
      tester.getSemantics(find.byType(TodayEnergyCard)),
      matchesSemantics(
        label: 'Energy 82 of 100, Good to train',
        isButton: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('tapping calls onTap', (tester) async {
    var taps = 0;
    await _pump(tester, 55, onTap: () => taps++);
    await tester.tap(find.byType(TodayEnergyCard));
    expect(taps, 1);
  });

  for (final size in [const Size(320, 640), const Size(390, 844)]) {
    testWidgets('Low tag at 2x text has no overflow at ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(2),
            ),
            child: Scaffold(
              body: TodayEnergyCard(energy: _energy(41), onTap: () {}),
            ),
          ),
        ),
      );
      expect(find.widgetWithText(NsTag, 'Low'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
