import 'dart:async';

import 'package:beyondrep/app/beyondrep_app.dart';
import 'package:beyondrep/app/floating_nav_bar.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/core/units/weight_unit_setting.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/charts/bar_series.dart';
import 'package:beyondrep/core/design/charts/line_chart.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/features/health/widgets/health_card_frame.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/health/domain/metric_explanations.dart';
import 'package:beyondrep/features/health/domain/trend.dart';
import 'package:beyondrep/features/health/health_page.dart';
import 'package:beyondrep/features/health/widgets/sleep_card.dart';
import 'package:beyondrep/features/health/widgets/heart_card.dart';
import 'package:beyondrep/features/health/widgets/activity_card.dart';
import 'package:beyondrep/features/health/widgets/body_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fake_health_overview.dart';
import '../support/fake_health_summary.dart';
import '../support/health_overview_fixtures.dart';

final clock = DateTime(2026, 11, 24, 7, 45);

/// A metric value (value and unit are separate spans of one Text).
Finder metricText(String plain) => find.descendant(
  of: find.byType(NsMetricValue),
  matching: find.byWidgetPredicate(
    (w) => w is Text && w.textSpan?.toPlainText() == plain,
  ),
);

Color? valueColor(WidgetTester tester, String plain) {
  final text = tester.widget<Text>(metricText(plain).first);
  return (text.textSpan! as TextSpan).children!.first.style!.color;
}

Color? unitColor(WidgetTester tester, String plain) {
  final text = tester.widget<Text>(metricText(plain).first);
  return (text.textSpan! as TextSpan).children!.last.style!.color;
}

HealthConnected summary(HealthPlatformKind platform) =>
    HealthConnected(readAt: clock, platform: platform);

class _Pounds extends WeightUnitSetting {
  @override
  LoadUnit build() => LoadUnit.lb;
}

Future<FakeHealthOverviewController> pumpHealth(
  WidgetTester tester,
  HealthOverview? value, {
  bool pending = false,
  double width = 390,
  double height = 2400,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  HealthPlatformKind platform = HealthPlatformKind.appleHealth,
  FakeHealthSummaryController? summaryController,
  DateTime? now,
  bool use24h = false,
  bool pounds = false,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final overview = FakeHealthOverviewController(value, pending: pending);
  final router = GoRouter(
    initialLocation: '/health',
    routes: [
      GoRoute(
        path: '/health',
        builder: (_, _) => const Scaffold(body: HealthPage()),
      ),
      for (final name in ['sleep', 'heart', 'activity', 'body'])
        GoRoute(
          path: '/health/$name',
          builder: (_, _) => Scaffold(body: Text('detail $name')),
        ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      // A fresh scope per pump, so a second pump in one test uses its own
      // fakes instead of keeping the first scope's.
      key: UniqueKey(),
      overrides: [
        fakeHealthSummary(
          summaryController ?? FakeHealthSummaryController(summary(platform)),
        ),
        fakeHealthOverview(overview),
        healthClockProvider.overrideWithValue(() => now ?? clock),
        if (pounds) weightUnitProvider.overrideWith(_Pounds.new),
      ],
      child: MaterialApp.router(
        theme: BeyondRepTheme.build(brightness),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            alwaysUse24HourFormat: use24h,
          ),
          child: child!,
        ),
      ),
    ),
  );
  if (pending) {
    await tester.pump();
  } else {
    await tester.pumpAndSettle();
  }
  return overview;
}

void main() {
  testWidgets('connected overview shows sleep score, stages and trend', (
    tester,
  ) async {
    await pumpHealth(tester, overview());
    expect(
      find.text('Tue 24 Nov · Apple Health · updated 7:42 AM'),
      findsOneWidget,
    );
    expect(metricText('74'), findsOneWidget);
    expect(metricText('6h 12m'), findsOneWidget);
    expect(find.text('Deep'), findsOneWidget);
    expect(find.text('Core'), findsOneWidget);
    expect(find.text('REM'), findsOneWidget);
    expect(find.text('Sleep HR'), findsOneWidget);
    expect(metricText('51\u2009bpm'), findsOneWidget);
    expect(find.text('▼ 36m vs 7-day avg'), findsOneWidget);
    expect(find.text('Apple Watch · 11:48 PM – 6:31 AM'), findsOneWidget);
    // Heart, Activity, Body.
    expect(find.text('HRV (SDNN)'), findsOneWidget);
    expect(find.text('▼ 3 bpm this month · better'), findsOneWidget);
    expect(find.text('▲ 6 ms vs normal'), findsOneWidget);
    expect(find.text('VO₂ max'), findsOneWidget);
    expect(metricText('44.1'), findsOneWidget);
    expect(metricText('8,214\u2009steps'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Average 9,480'), findsOneWidget);
    expect(metricText('412\u2009kcal'), findsOneWidget);
    expect(find.text('Active calories'), findsOneWidget);
    expect(find.text('▼ 0.9 kg in 30 days'), findsOneWidget);
    expect(find.text('Body fat'), findsOneWidget);
    expect(metricText('17.2\u2009%'), findsOneWidget);
    expect(find.text('Last night'), findsOneWidget);
  });

  testWidgets('a 24-hour phone sees 24-hour times on the overview', (
    tester,
  ) async {
    await pumpHealth(tester, overview(), use24h: true);
    expect(
      find.text('Tue 24 Nov · Apple Health · updated 07:42'),
      findsOneWidget,
    );
    expect(find.text('Apple Watch · 23:48 – 06:31'), findsOneWidget);
    expect(find.textContaining('AM'), findsNothing);
    expect(find.textContaining('PM'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('card values use their metric colours in ${brightness.name}', (
      tester,
    ) async {
      await pumpHealth(tester, overview(), brightness: brightness);
      final theme = BeyondRepTheme.build(brightness);
      final heart = theme.metricColor(NsMetric.heart);
      final sleep = theme.metricColor(NsMetric.sleep);
      final activity = theme.metricColor(NsMetric.activity);
      final body = theme.metricColor(NsMetric.body);
      expect(valueColor(tester, '74'), sleep);
      expect(valueColor(tester, '6h 12m'), sleep);
      expect(valueColor(tester, '51\u2009bpm'), heart);
      expect(unitColor(tester, '51\u2009bpm'), heart);
      expect(valueColor(tester, '54\u2009bpm'), heart);
      expect(valueColor(tester, '44.1'), heart);
      expect(valueColor(tester, '8,214\u2009steps'), activity);
      expect(valueColor(tester, '412\u2009kcal'), activity);
      expect(valueColor(tester, '78.4\u2009kg'), body);
      expect(valueColor(tester, '17.2\u2009%'), body);
      // The stage values and HRV are metric values too.
      final colours = {
        for (final t in tester.widgetList<NsMetricValue>(
          find.byType(NsMetricValue),
        ))
          t.metric,
      };
      expect(
        colours,
        containsAll([
          NsMetric.sleep,
          NsMetric.heart,
          NsMetric.activity,
          NsMetric.body,
        ]),
      );
    });
  }

  testWidgets('charts use the metric colour', (tester) async {
    await pumpHealth(tester, overview(), brightness: Brightness.dark);
    final theme = BeyondRepTheme.build(Brightness.dark);
    final sparks = tester
        .widgetList<NsSparkline>(find.byType(NsSparkline))
        .toList();
    expect(sparks.length, greaterThanOrEqualTo(3));
    final colours = sparks.map((s) => s.color).toList();
    expect(
      colours.where((c) => c == theme.metricColor(NsMetric.heart)),
      hasLength(2),
    );
    expect(
      colours.where((c) => c == theme.metricColor(NsMetric.body)),
      hasLength(1),
    );
    final bars = tester.widget<NsBarChart>(find.byType(NsBarChart)).bars;
    final activity = theme.metricColor(NsMetric.activity);
    expect(bars.last.segments.single.color, activity);
    for (final bar in bars.take(bars.length - 1)) {
      for (final seg in bar.segments) {
        expect(seg.color, activity.withValues(alpha: 0.25));
      }
    }
  });

  testWidgets('units are split from values', (tester) async {
    await pumpHealth(tester, overview());
    final text = tester.widget<Text>(metricText('8,214\u2009steps'));
    final spans = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans.first.text, '8,214');
    expect(spans.last.text, '\u2009steps');
    expect(find.text('Today'), findsOneWidget);
    expect(find.textContaining('steps · avg'), findsNothing);
    expect(find.textContaining('active kcal'), findsNothing);
    expect(find.textContaining('Body fat 1'), findsNothing);
  });

  testWidgets('card icons and titles follow the metric', (tester) async {
    await pumpHealth(tester, overview(), brightness: Brightness.dark);
    final theme = BeyondRepTheme.build(Brightness.dark);
    for (final (icon, metric) in [
      (Icons.bedtime_outlined, NsMetric.sleep),
      (Icons.favorite_border, NsMetric.heart),
      (Icons.directions_walk, NsMetric.activity),
      (Icons.monitor_weight_outlined, NsMetric.body),
    ]) {
      expect(
        tester.widget<Icon>(find.byIcon(icon)).color,
        theme.metricColor(metric),
        reason: '$metric',
      );
    }
    for (final title in ['Sleep', 'Heart', 'Activity', 'Body']) {
      final style = tester.widget<Text>(find.text(title).first).style;
      expect(style?.color, isNot(theme.colorScheme.primary), reason: title);
    }
  });

  testWidgets('a missing HealthValue stays muted', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.dark),
        home: const Scaffold(body: HealthValue(null, metric: NsMetric.heart)),
      ),
    );
    final rich = tester.widget<RichText>(find.byType(RichText));
    final spans = <TextSpan>[];
    (rich.text as TextSpan).visitChildren((s) {
      if (s is TextSpan && s.text != null) spans.add(s);
      return true;
    });
    expect(spans.single.text, '—');
    expect(
      spans.single.style!.color,
      BeyondRepTheme.build(Brightness.dark).mutedColor,
    );
  });

  testWidgets('phone-only shows explanations not zeros', (tester) async {
    await pumpHealth(tester, phoneOnly());
    expect(
      find.text(
        'No sleep recorded. A watch, ring or sleep app that writes to '
        'Apple Health fills this in.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        "iPhone alone doesn't measure heart rate. Shown when a wearable "
        'provides it.',
      ),
      findsOneWidget,
    );
    expect(find.text('—'), findsNWidgets(2));
    expect(find.textContaining('0 bpm'), findsNothing);
    expect(find.text('0'), findsNothing);
    expect(metricText('6,930\u2009steps'), findsOneWidget);
    expect(find.text('Active calories need a watch'), findsOneWidget);
    expect(find.text('81.0\u2009kg'), findsOneWidget);
  });

  testWidgets('Health Connect phone-only names the platform', (tester) async {
    await pumpHealth(
      tester,
      phoneOnly(platform: HealthPlatformKind.healthConnect),
      platform: HealthPlatformKind.healthConnect,
    );
    expect(
      find.textContaining('writes to Health Connect fills this in.'),
      findsOneWidget,
    );
    expect(
      find.text('Shown when a watch or ring provides it.'),
      findsOneWidget,
    );
  });

  testWidgets('sleep without stages shows time asleep and why', (tester) async {
    await pumpHealth(
      tester,
      overview(
        sleep: SectionData(
          sleepOverview(
            night(deep: 0, light: 0, rem: 0, awake: 0),
            staged: false,
          ),
        ),
      ),
    );
    expect(find.text('6h 12m'), findsOneWidget);
    expect(
      find.text('Stages need a watch or ring that records them.'),
      findsOneWidget,
    );
    expect(find.text('Deep'), findsNothing);
  });

  testWidgets('an older last night is not shown as last night', (tester) async {
    await pumpHealth(
      tester,
      overview(
        sleep: SectionData(sleepOverview(night(date: DateTime(2026, 11, 21)))),
      ),
    );
    expect(find.text('No sleep recorded last night.'), findsOneWidget);
    expect(find.text('Last recorded 21 Nov'), findsOneWidget);
    expect(find.text('6h 12m'), findsNothing);
    expect(find.textContaining('vs 7-day avg'), findsNothing);
  });

  testWidgets("cards use the overview's day, not the clock's", (tester) async {
    // Read at 7:42 AM on 24 Nov, shown just after midnight: last night is
    // still the night of the date line, as on the detail pages.
    await pumpHealth(tester, overview(), now: DateTime(2026, 11, 25, 0, 10));
    expect(find.text('6h 12m'), findsOneWidget);
    expect(find.text('No sleep recorded last night.'), findsNothing);
  });

  testWidgets('needsAccess shows Allow more data and calls requestMoreAccess '
      'once', (tester) async {
    final c = await pumpHealth(
      tester,
      overview(
        needsMoreAccess: true,
        heart: const SectionGap(MetricGap.needsAccess),
      ),
    );
    expect(find.text('Allow more data'), findsOneWidget);
    await tester.tap(find.text('Allow more data'));
    await tester.pumpAndSettle();
    expect(c.requestMoreAccessCalls, 1);
  });

  testWidgets('needsMoreAccess with data on every card prompts once', (
    tester,
  ) async {
    final c = await pumpHealth(tester, overview(needsMoreAccess: true));
    expect(find.text('Allow more data'), findsOneWidget);
    await tester.tap(find.text('Allow more data'));
    await tester.pumpAndSettle();
    expect(c.requestMoreAccessCalls, 1);
  });

  testWidgets('Not allowed taps Manage, failed taps Try again', (tester) async {
    final summaryController = FakeHealthSummaryController(
      summary(HealthPlatformKind.healthConnect),
    );
    final c = await pumpHealth(
      tester,
      overview(
        platform: HealthPlatformKind.healthConnect,
        sleep: const SectionGap(MetricGap.notAllowed),
        body: const SectionGap(MetricGap.failed),
        activity: const SectionGap(MetricGap.unsupported),
      ),
      platform: HealthPlatformKind.healthConnect,
      summaryController: summaryController,
    );
    expect(find.text('Not available on this device'), findsOneWidget);
    await tester.tap(find.text('Not allowed · Manage'));
    await tester.pumpAndSettle();
    expect(summaryController.manageCalls, 1);
    await tester.tap(find.text("Couldn't read · Try again"));
    await tester.pumpAndSettle();
    expect(c.refreshCalls, 1);
  });

  testWidgets('Android Phase 3 upgrade: a declined metric reads Not allowed '
      'on its card', (tester) async {
    // HRV and active calories were declined; resting HR and steps are read.
    await pumpHealth(
      tester,
      overview(
        platform: HealthPlatformKind.healthConnect,
        heart: SectionData(
          HeartOverview(
            restingHr: (day: DateTime(2026, 11, 24), value: 54),
            restingHrDaily: daily(10, (i) => 56),
            hrv: null,
            hrvDaily: const [],
            vo2Max: null,
            vo2MaxDaily: const [],
            restingHrVsMonth: null,
            hrvVsNormal: null,
            hrvIsSdnn: false,
            hrvGap: MetricGap.notAllowed,
          ),
        ),
        activity: SectionData(
          ActivityOverview(
            stepsToday: 8214,
            stepsDaily: daily(7, (i) => 8000),
            activeEnergyToday: null,
            activeEnergyDaily: const [],
            stepsWeekAverage: 8000,
            energyGap: MetricGap.notAllowed,
          ),
        ),
        body: SectionData(
          BodyOverview(
            weight: null,
            weightDaily: const [],
            bodyFat: (day: DateTime(2026, 11, 22), value: 17.2),
            weightVsMonth: null,
            weightGap: MetricGap.failed,
          ),
        ),
        sleep: SectionData(
          SleepOverview(
            lastNight: night(),
            score: null,
            sleepAvgHr: null,
            nights: [night()],
            vsWeek: null,
            sleepHrGap: MetricGap.notAllowed,
          ),
        ),
      ),
      platform: HealthPlatformKind.healthConnect,
    );
    expect(find.text('None in 30 days'), findsNothing);
    expect(find.text('Not allowed · Manage'), findsOneWidget);
    expect(find.text('Active calories need a watch'), findsNothing);
    expect(find.text('Active calories: Not allowed · Manage'), findsOneWidget);
    expect(find.text('No weight in 30 days'), findsNothing);
    expect(find.text("Weight: Couldn't read · Try again"), findsOneWidget);
    expect(find.text('Sleep HR: Not allowed · Manage'), findsOneWidget);
  });

  testWidgets('body fat that could not be read says why on the card', (
    tester,
  ) async {
    await pumpHealth(
      tester,
      overview(
        body: SectionData(
          BodyOverview(
            weight: (day: DateTime(2026, 11, 24), value: 78.4),
            weightDaily: daily(30, (i) => 78),
            bodyFat: null,
            weightVsMonth: null,
            bodyFatGap: MetricGap.needsAccess,
          ),
        ),
      ),
    );
    expect(
      find.text("Body fat: BeyondRep isn't allowed to read this yet."),
      findsOneWidget,
    );
  });

  testWidgets('a weight change over a few days names its start date', (
    tester,
  ) async {
    await pumpHealth(
      tester,
      overview(
        body: SectionData(
          BodyOverview(
            weight: (day: DateTime(2026, 11, 24), value: 78.4),
            weightDaily: [
              (day: DateTime(2026, 11, 22), value: 79.0),
              (day: DateTime(2026, 11, 24), value: 78.4),
            ],
            bodyFat: null,
            weightVsMonth: const TrendResult(
              direction: TrendDirection.down,
              tone: TrendTone.neutral,
              delta: -0.6,
            ),
            weightSince: DateTime(2026, 11, 22),
          ),
        ),
      ),
    );
    expect(find.text('▼ 0.6 kg since 22 Nov'), findsOneWidget);
    expect(find.textContaining('in 30 days'), findsNothing);
  });

  testWidgets('no active calories and no gap still says it needs a watch', (
    tester,
  ) async {
    await pumpHealth(tester, phoneOnly());
    expect(find.text('Active calories need a watch'), findsOneWidget);
    expect(find.textContaining('Not allowed'), findsNothing);
  });

  testWidgets('loading overview shows placeholders, no values', (tester) async {
    await pumpHealth(tester, null, pending: true);
    expect(find.bySemanticsLabel('Sleep loading'), findsOneWidget);
    expect(find.bySemanticsLabel('Body loading'), findsOneWidget);
    expect(find.text('6h 12m'), findsNothing);
    expect(find.text('—'), findsNothing);
  });

  testWidgets('iOS steps of 0 today show no steps, never 0', (tester) async {
    await pumpHealth(
      tester,
      overview(
        activity: SectionData(
          ActivityOverview(
            stepsToday: null,
            stepsDaily: daily(7, (i) => 7000 + i * 100),
            activeEnergyToday: 300,
            activeEnergyDaily: daily(7, (i) => 300),
            stepsWeekAverage: 7300,
          ),
        ),
      ),
    );
    expect(find.text('No steps yet today'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(r'^Activity: no steps yet today')),
      findsOneWidget,
    );
  });

  testWidgets('Allow more data stays visible but disabled while busy', (
    tester,
  ) async {
    final summaryController = FakeHealthSummaryController(
      summary(HealthPlatformKind.appleHealth),
    );
    await pumpHealth(
      tester,
      overview(heart: const SectionGap(MetricGap.needsAccess)),
      summaryController: summaryController,
    );
    final button = find.widgetWithText(TextButton, 'Allow more data');
    expect(tester.widget<TextButton>(button).onPressed, isNotNull);
    summaryController.buildGate = Completer<void>();
    ProviderScope.containerOf(tester.element(find.byType(HealthPage)))
        .invalidate(healthSummaryProvider);
    await tester.pump();
    expect(button, findsOneWidget);
    expect(tester.widget<TextButton>(button).onPressed, isNull);
    summaryController.buildGate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('activity semantics keep the active kcal number', (tester) async {
    await pumpHealth(tester, overview());
    final label = tester.getSemantics(find.byType(ActivityCard)).label;
    expect(label, endsWith(' 412 active kcal'));
  });

  testWidgets('activity semantics never say null without today energy', (
    tester,
  ) async {
    await pumpHealth(
      tester,
      overview(
        activity: SectionData(
          ActivityOverview(
            stepsToday: 8214,
            stepsDaily: fullActivity.stepsDaily,
            activeEnergyToday: null,
            activeEnergyDaily: fullActivity.activeEnergyDaily,
            stepsWeekAverage: 9480,
            stepsSource: 'Apple Watch',
          ),
        ),
      ),
    );
    final label = tester.getSemantics(find.byType(ActivityCard)).label;
    expect(label, startsWith('Activity: 8,214 steps today'));
    expect(label, isNot(contains('null')));
  });

  testWidgets('a null sleep heart rate is a muted dash with no unit', (
    tester,
  ) async {
    await pumpHealth(
      tester,
      overview(
        sleep: SectionData(
          SleepOverview(
            lastNight: night(),
            score: null,
            sleepAvgHr: null,
            nights: [night()],
            vsWeek: null,
          ),
        ),
      ),
      brightness: Brightness.dark,
    );
    final theme = BeyondRepTheme.build(Brightness.dark);
    final dash = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(SleepCard),
            matching: find.byWidgetPredicate(
              (w) => w is Text && w.textSpan?.toPlainText() == '—',
            ),
          ),
        )
        .single;
    final spans = (dash.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans, hasLength(1));
    expect(spans.single.style!.color, theme.mutedColor);
  });

  testWidgets('sleep semantics skip sleep heart rate when unknown', (
    tester,
  ) async {
    await pumpHealth(
      tester,
      overview(
        sleep: SectionData(
          SleepOverview(
            lastNight: night(),
            score: null,
            sleepAvgHr: null,
            nights: [night()],
            vsWeek: null,
          ),
        ),
      ),
    );
    final label = tester.getSemantics(find.byType(SleepCard)).label;
    expect(label, startsWith('Sleep: 6h 12m asleep.'));
    expect(label, isNot(contains('heart rate')));
    expect(label, isNot(contains('—')));
  });

  testWidgets('stage label is Core on Apple Health, Light on Health Connect', (
    tester,
  ) async {
    await pumpHealth(tester, overview());
    expect(find.text('Core'), findsOneWidget);
    expect(find.text('Light'), findsNothing);
    await pumpHealth(
      tester,
      overview(platform: HealthPlatformKind.healthConnect),
      platform: HealthPlatformKind.healthConnect,
    );
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Core'), findsNothing);
  });

  testWidgets('tapping Sleep navigates to /health/sleep', (tester) async {
    await pumpHealth(tester, overview());
    await tester.tap(find.byType(SleepCard));
    await tester.pumpAndSettle();
    expect(find.text('detail sleep'), findsOneWidget);
  });

  testWidgets('each data card opens its detail route', (tester) async {
    for (final (type, name) in [
      (HeartCard, 'heart'),
      (ActivityCard, 'activity'),
      (BodyCard, 'body'),
    ]) {
      await pumpHealth(tester, overview());
      await tester.ensureVisible(find.byType(type));
      await tester.tap(find.byType(type));
      await tester.pumpAndSettle();
      expect(find.text('detail $name'), findsOneWidget);
    }
  });

  testWidgets('a card with no data does not open a detail', (tester) async {
    await pumpHealth(tester, phoneOnly());
    await tester.tap(find.byType(SleepCard));
    await tester.pumpAndSettle();
    expect(find.text('detail sleep'), findsNothing);
  });

  testWidgets('tablet width puts Sleep and Heart side by side', (tester) async {
    await pumpHealth(tester, overview(), width: 800);
    final sleep = tester.getTopLeft(find.byType(SleepCard));
    final heart = tester.getTopLeft(find.byType(HeartCard));
    final activity = tester.getTopLeft(find.byType(ActivityCard));
    final body = tester.getTopLeft(find.byType(BodyCard));
    expect(heart.dy, sleep.dy);
    expect(heart.dx, greaterThan(sleep.dx));
    expect(body.dy, activity.dy);
    expect(activity.dy, greaterThan(sleep.dy));
  });

  testWidgets('phone width stacks Sleep above Heart', (tester) async {
    await pumpHealth(tester, overview());
    final sleep = tester.getTopLeft(find.byType(SleepCard));
    final heart = tester.getTopLeft(find.byType(HeartCard));
    expect(heart.dy, greaterThan(sleep.dy));
    expect(heart.dx, sleep.dx);
  });

  for (final brightness in Brightness.values) {
    testWidgets('text scale 2.0 and $brightness render without overflow', (
      tester,
    ) async {
      for (final value in [overview(), phoneOnly()]) {
        await pumpHealth(tester, value, textScale: 2, brightness: brightness);
        expect(tester.takeException(), isNull);
        await pumpHealth(
          tester,
          value,
          textScale: 2,
          brightness: brightness,
          width: 800,
          height: 5000,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('cards expose a readable semantics label', (tester) async {
    await pumpHealth(tester, overview());
    expect(
      find.bySemanticsLabel(RegExp(r'^Sleep: 6h 12m asleep, score 74')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Heart: resting heart rate 54 bpm')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Activity: 8,214 steps today')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Body: weight 78.4 kg')),
      findsOneWidget,
    );
  });

  testWidgets('Body shows weight in pounds when the setting is pounds', (
    tester,
  ) async {
    await pumpHealth(tester, overview(), pounds: true);
    expect(metricText('172.8\u2009lb'), findsOneWidget);
    expect(find.text('▼ 2.0 lb in 30 days'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^Body: weight 172.8 lb')),
      findsOneWidget,
    );
    expect(metricText('17.2\u2009%'), findsOneWidget);
  });

  testWidgets('every card row has an About button', (tester) async {
    await pumpHealth(tester, overview());
    for (final title in [
      'Sleep score',
      'Deep sleep',
      'REM sleep',
      'Resting heart rate',
      'Heart rate variability (HRV)',
      'VO₂ max',
      'Steps',
      'Active calories',
      'Weight',
      'Body fat',
    ]) {
      expect(
        find.bySemanticsLabel('About $title'),
        findsOneWidget,
        reason: title,
      );
    }
  });

  testWidgets('About buttons keep a 48 dp target and do not open the card', (
    tester,
  ) async {
    await pumpHealth(tester, overview());
    final size = tester.getSize(find.bySemanticsLabel('About Steps'));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    await tester.tap(find.bySemanticsLabel('About Steps'));
    await tester.pumpAndSettle();
    expect(find.text('detail activity'), findsNothing);
    expect(
      find.text(
        explanationFor(MetricKey.steps, HealthPlatformKind.appleHealth).what,
      ),
      findsOneWidget,
    );
  });

  testWidgets('heart card RHR sheet shows Your usual', (tester) async {
    await pumpHealth(tester, overview());
    await tester.tap(find.bySemanticsLabel('About Resting heart rate'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your usual'), findsOneWidget);
    expect(find.text('Today 54'), findsOneWidget);
  });

  testWidgets('stale readings show the usual range but no Today line', (
    tester,
  ) async {
    final stale = DateTime(2026, 11, 22);
    await pumpHealth(
      tester,
      overview(
        heart: SectionData(
          HeartOverview(
            restingHr: (day: stale, value: 54),
            restingHrDaily: fullHeart.restingHrDaily,
            hrv: (day: stale, value: 52),
            hrvDaily: fullHeart.hrvDaily,
            vo2Max: null,
            vo2MaxDaily: const [],
            restingHrVsMonth: null,
            hrvVsNormal: null,
            hrvIsSdnn: true,
          ),
        ),
        body: SectionData(
          BodyOverview(
            weight: (day: stale, value: 78.4),
            weightDaily: fullBody.weightDaily,
            bodyFat: null,
            weightVsMonth: null,
          ),
        ),
      ),
    );
    for (final title in [
      'Resting heart rate',
      'Heart rate variability (HRV)',
      'Weight',
    ]) {
      await tester.tap(find.bySemanticsLabel('About $title'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your usual'), findsOneWidget, reason: title);
      expect(find.textContaining('Today '), findsNothing, reason: title);
      expect(find.byKey(const Key('ns-range-marker')), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('activity card steps sheet shows Your daily average', (
    tester,
  ) async {
    await pumpHealth(tester, overview());
    await tester.tap(find.bySemanticsLabel('About Steps'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your daily average 9,'), findsOneWidget);
  });

  testWidgets('app routes register the four detail pages under Health', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ProviderScope(child: BeyondRepApp()));
    await tester.pumpAndSettle();
    final router = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    ).read(routerProvider);
    for (final (path, title) in [
      ('/health/sleep', 'Sleep'),
      ('/health/heart', 'Heart'),
      ('/health/activity', 'Activity'),
      ('/health/body', 'Body'),
    ]) {
      router.go(path);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, title), findsOneWidget);
      final nav = tester.widget<FloatingNavBar>(find.byType(FloatingNavBar));
      expect(nav.selectedIndex, 0, reason: path);
    }
  });

  group('Log weight button', () {
    testWidgets('Body card shows Log weight with data and does not navigate', (
      tester,
    ) async {
      await pumpHealth(tester, overview());
      expect(find.text('Log weight'), findsOneWidget);
      await tester.tap(find.text('Log weight'));
      await tester.pumpAndSettle();
      expect(find.text('detail body'), findsNothing);
    });

    testWidgets('Body card shows Log weight in a gap state', (tester) async {
      await pumpHealth(
        tester,
        overview(body: const SectionGap(MetricGap.noData)),
      );
      expect(find.text('Log weight'), findsOneWidget);
    });

    testWidgets('Log weight stays reachable for screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpHealth(tester, overview());
      expect(find.bySemanticsLabel('Log weight'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('Log weight fits at text scale 2.0 in dark', (tester) async {
      await pumpHealth(
        tester,
        overview(),
        textScale: 2,
        brightness: Brightness.dark,
      );
      expect(find.text('Log weight'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
