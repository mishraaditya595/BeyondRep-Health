import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/charts/trend_label.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/core/design/stats.dart';

void main() {
  testWidgets('StatTile shows value, unit, trend and caption', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StatTile(
            label: 'Volume',
            value: '12,400',
            unit: 'kg',
            trend: NsTrend.up,
            trendLabel: '8%',
            caption: 'This week',
          ),
        ),
      ),
    );
    expect(find.text('Volume'), findsOneWidget);
    expect(find.textContaining('12,400'), findsOneWidget);
    expect(find.text('▲ 8%'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
  });

  testWidgets('StatTile value uses its metric colour', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.dark),
        home: const Scaffold(
          body: StatTile(
            label: 'Volume',
            value: '500',
            unit: 'kg',
            metric: NsMetric.training,
          ),
        ),
      ),
    );
    expect(find.byType(NsMetricValue), findsOneWidget);
    final rich = tester.widget<RichText>(
      find.descendant(
        of: find.byType(NsMetricValue),
        matching: find.byType(RichText),
      ),
    );
    TextSpan? first;
    (rich.text as TextSpan).visitChildren((s) {
      if (s is TextSpan && s.text != null) {
        first = s;
        return false;
      }
      return true;
    });
    expect(first!.text, '500');
    expect(first!.style!.color, const Color(0xFFD6FF60));
  });

  testWidgets('StatTile trend uses NsTrendLabel', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StatTile(
            label: 'Volume',
            value: '1',
            trend: NsTrend.up,
            trendLabel: '8%',
          ),
        ),
      ),
    );
    final label = tester.widget<NsTrendLabel>(find.byType(NsTrendLabel));
    expect(label.tone, NsTrendTone.better);
    expect(label.text, '8%');
    expect(find.text('▲ 8%'), findsOneWidget);
    expect(find.byIcon(Icons.trending_up), findsNothing);
  });

  testWidgets('StatTile is tappable only when given a handler', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatTile(label: 'Time', value: '1h', onTap: () => taps++),
        ),
      ),
    );
    await tester.tap(find.byType(StatTile));
    expect(taps, 1);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
  });

  testWidgets('StatTile info button is separate from the tile tap', (
    tester,
  ) async {
    var taps = 0;
    var infos = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatTile(
            label: 'Steps',
            value: '6,000',
            icon: Icons.directions_walk,
            onTap: () => taps++,
            onInfo: () => infos++,
            infoLabel: 'About Steps',
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.directions_walk), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('About Steps'));
    expect(infos, 1);
    expect(taps, 0);
  });

  testWidgets('StatTile with an info button leaves the chevron out', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatTile(
            label: 'Steps',
            value: '6,000',
            onTap: () {},
            onInfo: () {},
            infoLabel: 'About Steps',
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.chevron_right), findsNothing);
  });

  testWidgets('StatTile minHeight lifts a short tile', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: StatTile(label: 'Steps', value: '1', minHeight: 200),
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(StatTile)).height,
      greaterThanOrEqualTo(200),
    );
  });

  testWidgets('month grid starts on the right weekday and marks days', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NsMonthCalendar(
            month: DateTime.utc(2026, 10),
            levels: const {3: 1, 20: 2},
            today: DateTime.utc(2026, 10, 24),
          ),
        ),
      ),
    );
    expect(find.text('October 2026'), findsOneWidget);
    // 1 Oct 2026 is a Thursday: Sunday-first, so it sits in the fifth column.
    final headers = [
      for (final letter in const ['S', 'M', 'T', 'W', 'T', 'F', 'S']) letter,
    ];
    expect(headers, hasLength(7));
    final one = tester.getCenter(find.text('1'));
    final two = tester.getCenter(find.text('2'));
    final four = tester.getCenter(find.text('4')); // the first Sunday
    final eight = tester.getCenter(find.text('8')); // Thursday again
    expect(two.dx, greaterThan(one.dx));
    expect(eight.dx, closeTo(one.dx, 1));
    expect(one.dx - four.dx, closeTo(4 * (two.dx - one.dx), 1));
    expect(find.bySemanticsLabel('3 October, trained'), findsOneWidget);
    expect(find.bySemanticsLabel('24 October, today'), findsOneWidget);
    expect(find.bySemanticsLabel('4 October'), findsOneWidget);
    expect(find.text('31'), findsOneWidget);
  });

  testWidgets('arrows call back and can be disabled', (tester) async {
    var previous = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NsMonthCalendar(
            month: DateTime.utc(2026, 10),
            levels: const {},
            onPrevious: () => previous++,
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Previous month'));
    expect(previous, 1);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_right),
          )
          .onPressed,
      isNull,
    );
  });

  Future<void> pumpCal(
    WidgetTester tester, {
    Map<int, int> levels = const {},
    Set<int> marked = const {},
    ValueChanged<int>? onDay,
    String Function(int day)? dayLabel,
    ThemeData? theme,
    double width = 400,
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 800),
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: SizedBox(
              width: width,
              child: NsMonthCalendar(
                month: DateTime.utc(2026, 12),
                levels: levels,
                marked: marked,
                onDay: onDay,
                dayLabel: dayLabel,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color? cellColor(WidgetTester tester, int day) {
    final box = tester.widget<Container>(
      find.byKey(ValueKey('ns-calendar-day-$day')),
    );
    return (box.decoration! as BoxDecoration).color;
  }

  testWidgets('levels shade cells differently', (tester) async {
    await pumpCal(tester, levels: const {1: 1, 2: 2, 3: 3});
    final one = cellColor(tester, 1);
    final two = cellColor(tester, 2);
    final three = cellColor(tester, 3);
    expect({one, two, three}, hasLength(3));
    expect(cellColor(tester, 4), isNot(anyOf(one, two, three)));
    double light(Color? c) => HSLColor.fromColor(c!).lightness;
    expect(light(one), isNot(light(two)));
    expect(light(two), isNot(light(three)));
  });

  testWidgets('marked day shows a dot', (tester) async {
    await pumpCal(tester, levels: const {5: 1}, marked: const {5});
    expect(find.byKey(const ValueKey('ns-calendar-dot-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('ns-calendar-dot-6')), findsNothing);
  });

  testWidgets('only trained days are tappable', (tester) async {
    final taps = <int>[];
    await pumpCal(tester, levels: const {5: 2}, onDay: taps.add);
    await tester.tap(find.text('6'));
    expect(taps, isEmpty);
    await tester.tap(find.text('5'));
    expect(taps, [5]);
  });

  testWidgets('cells use dayLabel for semantics', (tester) async {
    await pumpCal(
      tester,
      levels: const {3: 2},
      dayLabel: (d) => d == 3
          ? '3 December, 45 minutes, 2 workouts, 1 from another app'
          : '$d December, no workout',
    );
    expect(
      find.bySemanticsLabel(
        '3 December, 45 minutes, 2 workouts, 1 from another app',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('4 December, no workout'), findsOneWidget);
  });

  testWidgets('legend shows from another app only when marked', (tester) async {
    await pumpCal(tester, levels: const {3: 1});
    expect(find.text('Less'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    expect(find.text('from another app'), findsNothing);
    await pumpCal(tester, levels: const {3: 1}, marked: const {3});
    expect(find.text('from another app'), findsOneWidget);
  });

  testWidgets('legend reads as one sentence for screen readers', (
    tester,
  ) async {
    await pumpCal(tester, levels: const {3: 1});
    expect(
      find.bySemanticsLabel('Shading: less to more training'),
      findsOneWidget,
    );
    await pumpCal(tester, levels: const {3: 1}, marked: const {3});
    expect(
      find.bySemanticsLabel(
        'Shading: less to more training. Dot: from another app',
      ),
      findsOneWidget,
    );
  });

  testWidgets('dark theme at 320 dp and 2x text does not overflow', (
    tester,
  ) async {
    await pumpCal(
      tester,
      levels: const {1: 1, 2: 2, 3: 3},
      marked: const {2},
      theme: ThemeData.dark(),
      width: 320,
      scale: 2,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('distinct tints in dark theme', (tester) async {
    await pumpCal(
      tester,
      levels: const {1: 1, 2: 2, 3: 3},
      theme: ThemeData.dark(),
    );
    final colors = {
      for (final d in [1, 2, 3, 4]) cellColor(tester, d),
    };
    expect(colors, hasLength(4));
  });

  testWidgets('today ring differs from the fill at levels 0 and 3', (
    tester,
  ) async {
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      for (final level in [0, 3]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: NsMonthCalendar(
                month: DateTime.utc(2026, 12),
                levels: level == 0 ? const {} : {5: level},
                today: DateTime.utc(2026, 12, 5),
              ),
            ),
          ),
        );
        final box = tester.widget<Container>(
          find.byKey(const ValueKey('ns-calendar-day-5')),
        );
        final deco = box.decoration! as BoxDecoration;
        expect(deco.border, isNotNull);
        expect(deco.border!.top.color, isNot(deco.color));
        expect(deco.border!.top.width, greaterThanOrEqualTo(2));
      }
    }
  });

  testWidgets('dot stays below the number at 2x text', (tester) async {
    await pumpCal(tester, levels: const {5: 1}, marked: const {5}, scale: 2);
    final dotTop = tester
        .getTopLeft(find.byKey(const ValueKey('ns-calendar-dot-5')))
        .dy;
    final numberBottom = tester.getBottomLeft(find.text('5')).dy;
    expect(dotTop, greaterThanOrEqualTo(numberBottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('day numbers line up on marked and unmarked cells', (
    tester,
  ) async {
    await pumpCal(tester, levels: const {3: 1, 4: 1}, marked: const {3});
    expect(
      tester.getCenter(find.text('3')).dy,
      tester.getCenter(find.text('4')).dy,
    );
  });

  testWidgets('StatTile trendTone neutral draws the trend in mutedColor', (
    tester,
  ) async {
    final theme = BeyondRepTheme.build(Brightness.dark);
    Future<Color?> trendColor(NsTrendTone? tone) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: StatTile(
              label: 'Volume',
              value: '500',
              trend: NsTrend.up,
              trendLabel: '8%',
              trendTone: tone,
            ),
          ),
        ),
      );
      return tester.widget<Text>(find.text('▲ 8%')).style?.color;
    }

    expect(await trendColor(NsTrendTone.neutral), theme.mutedColor);
    expect(await trendColor(null), theme.colorScheme.primary);
  });

  for (final brightness in Brightness.values) {
    testWidgets('NsMonthCalendar trained day fill uses the training colour '
        '(${brightness.name})', (tester) async {
      final theme = BeyondRepTheme.build(brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: NsMonthCalendar(
              month: DateTime(2026, 11),
              levels: const {5: 3},
            ),
          ),
        ),
      );
      final box = tester.widget<Container>(
        find.byKey(const ValueKey('ns-calendar-day-5')),
      );
      expect(
        (box.decoration! as BoxDecoration).color,
        Color.alphaBlend(
          theme.metricColor(NsMetric.training).withValues(alpha: 1.0),
          theme.colorScheme.surface,
        ),
      );
    });
  }
}
