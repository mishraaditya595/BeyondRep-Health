import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/info_button.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/features/health/widgets/detail_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pump(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double scale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: BeyondRepTheme.build(brightness),
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: c!,
      ),
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  );
}

void main() {
  testWidgets('DetailHeadline large shows label over value', (tester) async {
    await pump(
      tester,
      const DetailHeadline(
        '52',
        label: 'Today',
        unit: 'bpm',
        metric: NsMetric.heart,
        size: NsMetricSize.large,
      ),
    );
    final label = tester.getTopLeft(find.text('Today')).dy;
    final valueFinder = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.textSpan != null &&
          w.textSpan!.toPlainText().startsWith('52'),
    );
    expect(tester.getTopLeft(valueFinder).dy, greaterThan(label));
    final span =
        (tester.widget<Text>(valueFinder).textSpan! as TextSpan).children!.first
            as TextSpan;
    expect(span.style!.fontSize, 34);
    expect(
      span.style!.color,
      BeyondRepTheme.build(Brightness.light).metricColor(NsMetric.heart),
    );
    expect(find.bySemanticsLabel('52 bpm'), findsOneWidget);
  });

  testWidgets('DetailStat reads as one phrase', (tester) async {
    await pump(
      tester,
      const Column(
        children: [
          DetailStat('Body fat', '21.3', unit: '%', metric: NsMetric.body),
          DetailStat('VO₂', null),
        ],
      ),
    );
    expect(find.bySemanticsLabel('Body fat, 21.3 %'), findsOneWidget);
    expect(find.bySemanticsLabel('VO₂, no data'), findsOneWidget);
    final dash = tester.widget<Text>(find.textContaining('—'));
    final style = (dash.textSpan! as TextSpan).children!.first.style!;
    expect(style.color, BeyondRepTheme.build(Brightness.light).mutedColor);
  });

  testWidgets('DetailStat keeps info as its own node', (tester) async {
    await pump(
      tester,
      DetailStat(
        'HRV',
        '48',
        unit: 'ms',
        info: NsInfoButton(label: 'About HRV', onPressed: () {}),
      ),
    );
    expect(find.bySemanticsLabel('HRV, 48 ms'), findsOneWidget);
    expect(find.bySemanticsLabel('About HRV'), findsOneWidget);
  });

  group('DetailPairs', () {
    Widget pairs() => const DetailPairs([
      DetailStat('A', '1'),
      DetailStat('B', '2'),
      DetailStat('C', '3'),
    ]);

    testWidgets('two columns at 390 dp', (tester) async {
      await pump(tester, pairs());
      expect(
        tester.getTopLeft(find.text('A')).dy,
        tester.getTopLeft(find.text('B')).dy,
      );
    });

    testWidgets('one column at 2x text and 320 dp, no overflow', (
      tester,
    ) async {
      await pump(tester, pairs(), width: 320, scale: 2);
      expect(
        tester.getTopLeft(find.text('B')).dy,
        greaterThan(tester.getTopLeft(find.text('A')).dy),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('DetailRow', () {
    testWidgets('one-line label shares the value baseline', (tester) async {
      await pump(tester, const DetailRow('Since you woke', '62', unit: 'bpm'));
      final label = tester.getRect(find.text('Since you woke'));
      final value = tester.getRect(find.textContaining('62'));
      expect((label.bottom - value.bottom).abs(), lessThan(3));
    });

    testWidgets('with info the value aligns to the first line', (tester) async {
      await pump(
        tester,
        SizedBox(
          width: 220,
          child: DetailRow(
            'A rather long label that wraps over three lines here',
            '62',
            info: NsInfoButton(label: 'About', onPressed: () {}),
          ),
        ),
      );
      final label = tester.getRect(
        find.text('A rather long label that wraps over three lines here'),
      );
      final value = tester.getRect(find.textContaining('62'));
      final lineHeight = label.height / 3;
      expect(value.bottom, lessThan(label.top + lineHeight * 1.6));
    });

    testWidgets('long value goes under the label at 2x and 320 dp', (
      tester,
    ) async {
      await pump(
        tester,
        const DetailRow('Resting heart rate', '1 h 22 min', unit: 'of sleep'),
        width: 320,
        scale: 2,
      );
      final label = tester.getRect(find.text('Resting heart rate'));
      final value = tester.getRect(find.textContaining('1 h 22 min'));
      expect(value.top, greaterThanOrEqualTo(label.bottom - 1));
      expect(tester.takeException(), isNull);
    });
  });
}
