import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/design/session_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) => MaterialApp(
  theme: BeyondRepTheme.build(brightness),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

NsSessionRow _row({
  String title = 'Push day',
  String? warningTag,
  VoidCallback? onTap,
}) => NsSessionRow(
  icon: Icons.fitness_center,
  metric: NsMetric.training,
  title: title,
  trailing: 'Today',
  value: '4,200',
  unit: 'kg',
  subtitle: '5 exercises',
  tags: const ['PR'],
  warningTag: warningTag,
  onTap: onTap ?? () {},
);

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('value uses the metric colour (${brightness.name})', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_row(), brightness: brightness));
      final rich = tester.widget<RichText>(
        find.descendant(
          of: find.byType(NsMetricValue),
          matching: find.byType(RichText),
        ),
      );
      TextSpan? span;
      (rich.text as TextSpan).visitChildren((s) {
        if (s is TextSpan && s.text != null) {
          span = s;
          return false;
        }
        return true;
      });
      expect(
        span!.style!.color,
        BeyondRepTheme.build(brightness).metricColor(NsMetric.training),
      );
    });
  }

  testWidgets('one semantics node with joined label; tap calls onTap once', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      _host(_row(warningTag: 'Backup waiting', onTap: () => taps++)),
    );
    const label = 'Push day, 4,200 kg, Today, 5 exercises, PR, Backup waiting';
    expect(find.bySemanticsLabel(label), findsOneWidget);
    tester.semantics.tap(find.semantics.byLabel(label));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('warningTag renders a warning NsTag', (tester) async {
    await tester.pumpWidget(_host(_row(warningTag: 'Backup waiting')));
    final tags = tester.widgetList<NsTag>(find.byType(NsTag)).toList();
    expect(tags.map((t) => t.label), ['PR', 'Backup waiting']);
    expect(tags.last.warning, isTrue);
    expect(tags.first.warning, isFalse);
  });

  testWidgets('no overflow at 320 dp, 2x text, long title', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        _row(
          title: 'A very long workout name that keeps going and going',
          warningTag: 'Backup waiting',
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
