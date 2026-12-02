import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/card_title.dart';
import 'package:beyondrep/core/design/info_button.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/health/widgets/health_card_frame.dart';

Future<void> pump(WidgetTester tester, Widget child, Brightness b) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: BeyondRepTheme.build(b),
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  for (final b in Brightness.values) {
    testWidgets(
      'HealthCardFrame icon circle and title follow the metric ($b)',
      (tester) async {
        await pump(
          tester,
          HealthCardFrame(
            title: 'Heart',
            icon: Icons.favorite_border,
            metric: NsMetric.heart,
            onTap: () {},
            children: const [Text('body')],
          ),
          b,
        );
        final theme = BeyondRepTheme.build(b);
        final icon = tester.widget<Icon>(find.byIcon(Icons.favorite_border));
        expect(icon.color, theme.metricColor(NsMetric.heart));
        final circle = tester.widget<Container>(
          find.ancestor(
            of: find.byIcon(Icons.favorite_border),
            matching: find.byType(Container),
          ),
        );
        expect((circle.decoration! as BoxDecoration).shape, BoxShape.circle);
        final title = tester.widget<Text>(find.text('Heart'));
        final style = DefaultTextStyle.of(tester.element(find.text('Heart')))
            .style
            .merge(title.style);
        expect(style.fontSize, 17);
        expect(style.fontWeight, FontWeight.w700);
        expect(find.byType(NsCardChevron), findsOneWidget);
      },
    );
  }

  testWidgets('HealthCardFrame without onTap has no chevron', (tester) async {
    await pump(
      tester,
      const HealthCardFrame(
        title: 'Heart',
        icon: Icons.favorite_border,
        children: [Text('body')],
      ),
      Brightness.light,
    );
    expect(find.byType(NsCardChevron), findsNothing);
  });

  testWidgets('HealthCardFrame info keeps its own node and does not tap the '
      'card', (tester) async {
    var cardTaps = 0;
    var infoTaps = 0;
    await pump(
      tester,
      HealthCardFrame(
        title: 'Heart',
        icon: Icons.favorite_border,
        metric: NsMetric.heart,
        onTap: () => cardTaps++,
        info: NsInfoButton(label: 'About heart', onPressed: () => infoTaps++),
        children: const [Text('body')],
      ),
      Brightness.light,
    );
    final size = tester.getSize(find.byType(NsInfoButton));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    await tester.tap(find.byType(NsInfoButton));
    expect(infoTaps, 1);
    expect(cardTaps, 0);
  });
}
