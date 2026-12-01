import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.dark,
  double? width,
  double textScale = 1,
}) {
  return MaterialApp(
    theme: BeyondRepTheme.build(brightness),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

List<TextSpan> _spans(WidgetTester tester) {
  final text = tester.widget<RichText>(
    find.descendant(
      of: find.byType(NsMetricValue),
      matching: find.byType(RichText),
    ),
  );
  final root = (text.text as TextSpan).children!.single as TextSpan;
  return root.children!.cast<TextSpan>();
}

void main() {
  testWidgets('value and unit in the metric colour', (tester) async {
    await tester.pumpWidget(
      _host(const NsMetricValue('54', unit: 'bpm', metric: NsMetric.heart)),
    );
    final spans = _spans(tester);
    final value = spans.first.style!;
    final unit = spans.last.style!;
    expect(value.color, const Color(0xFFFF6B6B));
    expect(unit.color, const Color(0xFFFF6B6B));
    expect(value.fontSize, 24);
    expect(unit.fontSize, 24 * 0.55);
    expect(value.fontWeight, FontWeight.w700);
    expect(unit.fontWeight, FontWeight.w700);
    expect(value.fontFeatures, contains(const FontFeature.tabularFigures()));
  });

  testWidgets('sizes', (tester) async {
    await tester.pumpWidget(
      _host(const NsMetricValue('1', size: NsMetricSize.large)),
    );
    expect(_spans(tester).first.style!.fontSize, 34);
    await tester.pumpWidget(
      _host(const NsMetricValue('1', size: NsMetricSize.small)),
    );
    expect(_spans(tester).first.style!.fontSize, 17);
  });

  testWidgets('no metric is ink', (tester) async {
    await tester.pumpWidget(_host(const NsMetricValue('7', unit: 'kg')));
    final theme = Theme.of(tester.element(find.byType(NsMetricValue)));
    expect(_spans(tester).first.style!.color, theme.colorScheme.onSurface);
  });

  testWidgets('missing value', (tester) async {
    await tester.pumpWidget(
      _host(const NsMetricValue(null, unit: 'kg', metric: NsMetric.training)),
    );
    final theme = Theme.of(tester.element(find.byType(NsMetricValue)));
    expect(find.text('—', findRichText: true), findsOneWidget);
    expect(find.textContaining('kg', findRichText: true), findsNothing);
    expect(_spans(tester).first.style!.color, theme.mutedColor);
    expect(find.bySemanticsLabel('No data'), findsOneWidget);
  });

  testWidgets('reads as one phrase', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(const NsMetricValue('54', unit: 'bpm', metric: NsMetric.heart)),
    );
    expect(find.bySemanticsLabel('54 bpm'), findsOneWidget);
    await tester.pumpWidget(
      _host(
        const NsMetricValue(
          '54',
          unit: 'bpm',
          metric: NsMetric.heart,
          semanticsLabel: '54 beats per minute',
        ),
      ),
    );
    expect(find.bySemanticsLabel('54 beats per minute'), findsOneWidget);
    expect(find.bySemanticsLabel('54 bpm'), findsNothing);
    handle.dispose();
  });

  testWidgets('wraps at 2x text in a narrow box', (tester) async {
    await tester.pumpWidget(
      _host(
        const NsMetricValue(
          '12,400',
          unit: 'kg',
          metric: NsMetric.training,
          size: NsMetricSize.large,
        ),
        width: 150,
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
