import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/application/training_insights.dart';
import 'package:beyondrep/features/health/application/trend_health.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/health/domain/health_types.dart';
import 'package:beyondrep/features/health/domain/training_insights.dart';
import 'package:beyondrep/features/progress/training_trends_card.dart';

import 'dart:async';

import 'package:beyondrep/core/design/skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_health_summary.dart';
import 'training_trends_test.dart' show session;

// Saturday 24 Oct 2026; weeks start 30 Aug ... 18 Oct.
final _today = DateTime.utc(2026, 10, 24);

/// Four completed weeks: two big (2 sets) with low energy, two small.
final _sessions = [
  session('a', DateTime.utc(2026, 9, 22, 18)), // week of 20 Sep: 500
  session(
    'b',
    DateTime.utc(2026, 9, 29, 18),
    sets: [('bench', 100, 5), ('bench', 100, 5), ('bench', 100, 5)],
  ), // week of 27 Sep: 1500
  session('c', DateTime.utc(2026, 10, 6, 18)), // week of 4 Oct: 500
  session(
    'd',
    DateTime.utc(2026, 10, 13, 18),
    sets: [('bench', 104, 5), ('bench', 100, 5), ('bench', 100, 5)],
  ), // week of 11 Oct: 1520
];

List<DayValue> _energy() => [
  for (final (start, value) in [
    (DateTime(2026, 9, 20), 72.0),
    (DateTime(2026, 9, 27), 58.0),
    (DateTime(2026, 10, 4), 70.0),
    (DateTime(2026, 10, 11), 60.0),
  ])
    for (var d = 0; d < 4; d++)
      (day: DateTime(start.year, start.month, start.day + d), value: value),
];

final _weight = [
  (day: DateTime(2026, 9, 21), value: 80.0),
  (day: DateTime(2026, 10, 19), value: 81.2),
];

Widget _app({
  HealthSummaryState? summary,
  TrendHealth? health,
  bool healthPending = false,
  TrainingInsights? insights,
  Brightness brightness = Brightness.light,
  double scale = 1,
  double padding = 0,
}) => ProviderScope(
  overrides: [
    fakeHealthSummary(
      FakeHealthSummaryController(
        summary ??
            HealthConnected(
              readAt: DateTime(2026, 10, 24, 8),
              platform: HealthPlatformKind.appleHealth,
            ),
      ),
    ),
    trendHealthProvider.overrideWith(
      (ref) => healthPending ? Completer<TrendHealth?>().future : health,
    ),
    trainingInsightsProvider.overrideWith((ref) => insights),
  ],
  child: MaterialApp(
    theme: BeyondRepTheme.build(brightness),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: EdgeInsets.all(padding),
        child: TrainingTrendsCard(
          sessions: _sessions,
          today: _today,
          unit: LoadUnit.kg,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('weekly trends with both insights', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        health: TrendHealth(
          morningEnergy: _energy(),
          weight: _weight,
          energy: TrendEnergyStatus.read,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Trends'), findsOneWidget);
    expect(find.text('Weekly'), findsOneWidget);
    expect(find.text('Last 8 weeks'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Training volume by week: .*27/9: 1500 kg'),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Morning energy by week: .*20/9: 72')),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Morning energy averaged 12 points lower in your bigger training '
        'weeks',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Since 20/9, weight went up 1.2 kg and top loads rose 4%',
      ),
      findsOneWidget,
    );
    // The latest value of each line reads beside its title.
    expect(find.text('Latest 60'), findsOneWidget);
    expect(find.text('Latest 81.2 kg'), findsOneWidget);
    expect(find.text('Latest +4%'), findsOneWidget);
    // No loaded sets yet this week, so volume shows no figure.
    expect(find.textContaining('This week:'), findsNothing);
    semantics.dispose();
  });

  testWidgets('the monthly view shows months', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        health: TrendHealth(
          morningEnergy: _energy(),
          weight: _weight,
          energy: TrendEnergyStatus.read,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    expect(find.text('Last 6 months'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Training volume by month: May: no loaded sets.*Sep: 2000 kg'),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('not connected: volume and strength only, with a pointer', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        summary: const HealthNotConnected(
          availability: HealthAvailability.available,
          platform: HealthPlatformKind.healthConnect,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Training volume')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Strength change')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Morning energy')), findsNothing);
    expect(
      find.textContaining(
        'Connect Health Connect on the Health tab to see morning energy',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('energy that could not be read says so', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        health: const TrendHealth(
          morningEnergy: [],
          weight: [],
          energy: TrendEnergyStatus.failed,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining("Couldn't read the sleep and heart data"),
      findsOneWidget,
    );
    expect(find.textContaining('No weight logged'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('energy not allowed points to Health access, not a retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        health: const TrendHealth(
          morningEnergy: [],
          weight: [],
          energy: TrendEnergyStatus.notAllowed,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Morning energy needs sleep and heart data'),
      findsOneWidget,
    );
    expect(find.textContaining("Couldn't read"), findsNothing);
  });

  testWidgets('a placeholder only until the health values first arrive', (
    tester,
  ) async {
    await tester.pumpWidget(_app(healthPending: true));
    await tester.pump();
    expect(find.byType(NsSkeletonCard), findsOneWidget);
    expect(find.text('Morning energy'), findsNothing);
    // Volume needs no health data and shows straight away.
    expect(find.text('Training volume'), findsOneWidget);
  });

  testWidgets('monthly shows no volume and energy line and says how far '
      'energy goes back', (tester) async {
    await tester.pumpWidget(
      _app(
        health: TrendHealth(
          morningEnergy: _energy(),
          weight: _weight,
          energy: TrendEnergyStatus.read,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    expect(find.textContaining('in your bigger training'), findsNothing);
    expect(
      find.textContaining('Morning energy goes back about 4 months'),
      findsOneWidget,
    );
  });

  testWidgets('narrow and large text: first and last labels only under bars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        scale: 2,
        padding: 16,
        health: TrendHealth(
          morningEnergy: _energy(),
          weight: _weight,
          energy: TrendEnergyStatus.read,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('27/9'), findsNothing);
    expect(find.text('30/8'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the earlier training insights show on Progress too', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        health: const TrendHealth(
          morningEnergy: [],
          weight: [],
          energy: TrendEnergyStatus.read,
        ),
        insights: const TrainingInsights(
          sleep: SleepAfterTraining(
            afterTraining: Duration(hours: 7, minutes: 40),
            otherNights: Duration(hours: 7),
            trainingNights: 6,
            otherNightsCount: 9,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('You slept 40m more on nights after training'),
      findsOneWidget,
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets('no overflow at 320 wide and 200% text, $brightness', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          brightness: brightness,
          scale: 2,
          health: TrendHealth(
            morningEnergy: _energy(),
            weight: _weight,
            energy: TrendEnergyStatus.read,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
