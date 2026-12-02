import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/info_button.dart';
import 'package:beyondrep/core/design/charts/bar_series.dart';
import 'package:beyondrep/core/design/charts/line_chart.dart';
import 'package:beyondrep/core/design/charts/score_ring.dart';
import 'package:beyondrep/core/design/charts/sleep_stages.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/health/domain/energy.dart';
import 'package:beyondrep/features/health/domain/readiness.dart';
import 'package:beyondrep/features/health/widgets/today_energy_card.dart';
import 'package:beyondrep/features/health/widgets/today_health_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fake_health_overview.dart';
import '../support/fake_health_reader.dart';
import '../support/fake_health_summary.dart';
import '../support/health_overview_fixtures.dart';

final now = DateTime(2026, 11, 24, 18, 20);

Future<void> pumpRow(
  WidgetTester tester,
  FakeHealthSummaryController controller, {
  double textScale = 1,
  FakeHealthReader? reader,
  FakeHealthOverviewController? overviewController,
  List<String>? pushed,
  double width = 390,
  Brightness brightness = Brightness.dark,
  String? owner,
  DateTime? clock,
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(
          body: SingleChildScrollView(child: TodayHealthRow()),
        ),
      ),
      for (final path in [
        '/health',
        '/health/sleep',
        '/health/activity',
        '/health/heart',
        '/health/body',
      ])
        GoRoute(
          path: path,
          builder: (_, state) {
            pushed?.add(state.uri.path);
            return Scaffold(body: Text('route $path'));
          },
        ),
    ],
  );
  addTearDown(router.dispose);
  tester.view.physicalSize = Size(width, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fakeHealthSummary(controller),
        fakeHealthOverview(
          overviewController ?? FakeHealthOverviewController(overview()),
        ),
        healthReaderProvider.overrideWithValue(reader ?? FakeHealthReader()),
        if (owner != null) healthOwnerIdProvider.overrideWithValue(owner),
        healthClockProvider.overrideWithValue(() => clock ?? now),
        localNowProvider.overrideWithValue(clock ?? now),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: BeyondRepTheme.build(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

HealthConnected connectedAt(DateTime at) =>
    HealthConnected(readAt: at, platform: HealthPlatformKind.appleHealth);

Section<ReadinessOverview> _ready(int value) => SectionData(
  ReadinessOverview(
    result: ReadinessReady(
      Readiness(
        value: value,
        band: readinessBandOf(value),
        parts: const [
          ReadinessPart(input: ReadinessInput.sleep, score: 50, weight: 1),
        ],
      ),
    ),
    hasHrv: false,
    hasRestingHr: false,
    hasSleep: true,
    hrvVsNormal: null,
    restingHrVsNormal: null,
    hrvBaseline: null,
    restingHrBaseline: null,
    hrvIsSdnn: true,
  ),
);

void main() {
  group('tile screen reader node', () {
    testWidgets('a data tile is one node with the tap and the spoken text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final pushed = <String>[];
      await pumpRow(
        tester,
        FakeHealthSummaryController(connectedAt(now)),
        pushed: pushed,
      );
      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^Weight, Today, 78\.4 kg')),
      );
      expect(node.label, contains('78.4 kg'));
      expect(node.label, contains('Down 0.9 kg in 30 days'));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      tester.semantics.tap(
        find.semantics.byLabel(RegExp(r'^Weight, Today, 78\.4 kg')),
      );
      await tester.pumpAndSettle();
      expect(pushed, contains('/health/body'));
      handle.dispose();
    });

    testWidgets('a gap tile is one node with the tap and its caption', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final summary = FakeHealthSummaryController(connectedAt(now));
      await pumpRow(
        tester,
        summary,
        overviewController: FakeHealthOverviewController(
          overview(heart: const SectionGap(MetricGap.notAllowed)),
        ),
      );
      final label = RegExp(r'^Resting HR.*Not allowed · Manage');
      final node = tester.getSemantics(find.bySemanticsLabel(label));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      tester.semantics.tap(find.semantics.byLabel(label));
      await tester.pumpAndSettle();
      expect(summary.manageCalls, 1);
      handle.dispose();
    });
  });

  testWidgets('a stale reading is re-read when the row is shown', (
    tester,
  ) async {
    final c = FakeHealthSummaryController(
      connectedAt(now.subtract(const Duration(minutes: 6))),
    );
    await pumpRow(tester, c);
    expect(c.buildCalls, 2);
  });

  testWidgets('a fresh reading is not re-read when the row is shown', (
    tester,
  ) async {
    final c = FakeHealthSummaryController(
      connectedAt(now.subtract(const Duration(minutes: 4))),
    );
    await pumpRow(tester, c);
    expect(c.buildCalls, 1);
  });

  testWidgets('not connected shows a compact Connect card', (tester) async {
    final c = FakeHealthSummaryController(
      const HealthNotConnected(
        availability: HealthAvailability.available,
        platform: HealthPlatformKind.appleHealth,
      ),
    );
    await pumpRow(tester, c);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('Sleep'), findsNothing);
    await tester.tap(find.text('Connect'));
    expect(c.connectCalls, 1);
  });

  testWidgets('grid shows Sleep, Steps, Resting HR and Weight from the '
      'overview without its own reads', (tester) async {
    final reader = FakeHealthReader();
    final overviewController = FakeHealthOverviewController(overview());
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      reader: reader,
      overviewController: overviewController,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('Steps'), findsOneWidget);
    expect(find.text('Resting HR'), findsOneWidget);
    expect(find.text('Weight'), findsOneWidget);
    expect(find.text('Workouts'), findsNothing);
    expect(find.textContaining('6h 12m'), findsOneWidget);
    expect(find.textContaining('8,214'), findsOneWidget);
    expect(find.textContaining('54'), findsWidgets);
    expect(find.textContaining('78.4'), findsOneWidget);
    expect(find.text('Ended 6:31 AM'), findsOneWidget);
    expect(find.text('As of 7:42 AM'), findsOneWidget);
    expect(find.text('From Apple Health · Apple Watch'), findsOneWidget);
    expect(reader.seriesCalls, isEmpty);
    expect(reader.sleepCalls, isEmpty);
    expect(reader.totalsCalls, isEmpty);
    expect(overviewController.refreshIfStaleCalls, 1);
  });

  testWidgets('the footer names no device when sleep and steps differ', (
    tester,
  ) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(
          activity: SectionData(
            ActivityOverview(
              stepsToday: 8214,
              stepsDaily: fullActivity.stepsDaily,
              activeEnergyToday: null,
              activeEnergyDaily: const [],
              stepsWeekAverage: 9480,
              stepsSource: 'Synthetic phone',
            ),
          ),
        ),
      ),
    );
    expect(find.text('From Apple Health'), findsOneWidget);
  });

  testWidgets('the footer names no device that is the platform name', (
    tester,
  ) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(
          platform: HealthPlatformKind.healthConnect,
          sleep: SectionData(sleepOverview(night(source: 'Health Connect'))),
          activity: SectionData(
            ActivityOverview(
              stepsToday: 8214,
              stepsDaily: fullActivity.stepsDaily,
              activeEnergyToday: null,
              activeEnergyDaily: const [],
              stepsWeekAverage: 9480,
              stepsSource: 'Health Connect',
            ),
          ),
        ),
      ),
    );
    expect(find.text('From Health Connect'), findsOneWidget);
  });

  testWidgets('the footer names Health Connect on Android', (tester) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(platform: HealthPlatformKind.healthConnect),
      ),
    );
    expect(find.textContaining('From Health Connect'), findsOneWidget);
  });

  testWidgets('gaps show a dash and a reason, never 0', (tester) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(
          platform: HealthPlatformKind.healthConnect,
          sleep: const SectionGap(MetricGap.noData),
          heart: const SectionGap(MetricGap.notAllowed),
          activity: const SectionGap(MetricGap.failed),
        ),
      ),
    );
    // Three gaps; weight has data.
    expect(find.text('—'), findsNWidgets(3));
    expect(find.text('No sleep recorded last night'), findsOneWidget);
    expect(find.text('Not allowed · Manage'), findsOneWidget);
    expect(find.text("Couldn't read · Try again"), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('an older night or resting HR is not shown as today', (
    tester,
  ) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(
          sleep: SectionData(
            sleepOverview(night(date: DateTime(2026, 11, 22))),
          ),
          heart: SectionData(
            HeartOverview(
              restingHr: (day: DateTime(2026, 11, 21), value: 58),
              restingHrDaily: [(day: DateTime(2026, 11, 21), value: 58)],
              hrv: null,
              hrvDaily: const [],
              vo2Max: null,
              vo2MaxDaily: const [],
              restingHrVsMonth: null,
              hrvVsNormal: null,
              hrvIsSdnn: true,
            ),
          ),
          activity: const SectionGap(MetricGap.unsupported),
        ),
      ),
    );
    expect(find.text('No sleep recorded last night'), findsOneWidget);
    expect(find.textContaining('58'), findsWidgets);
    expect(find.text('21 Nov'), findsOneWidget);
    expect(find.text('Not available on this device'), findsOneWidget);
  });

  testWidgets('Android steps or resting HR not allowed beside other data '
      'reads Not allowed', (tester) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(
          platform: HealthPlatformKind.healthConnect,
          heart: SectionData(
            HeartOverview(
              restingHr: null,
              restingHrDaily: const [],
              hrv: (day: DateTime(2026, 11, 24), value: 52),
              hrvDaily: [(day: DateTime(2026, 11, 24), value: 52)],
              vo2Max: null,
              vo2MaxDaily: const [],
              restingHrVsMonth: null,
              hrvVsNormal: null,
              hrvIsSdnn: false,
              restingHrGap: MetricGap.notAllowed,
            ),
          ),
          activity: SectionData(
            ActivityOverview(
              stepsToday: null,
              stepsDaily: const [],
              activeEnergyToday: 120,
              activeEnergyDaily: [(day: DateTime(2026, 11, 24), value: 120)],
              stepsWeekAverage: null,
              stepsGap: MetricGap.notAllowed,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Not allowed · Manage'), findsNWidgets(2));
    expect(find.text('No steps yet today'), findsNothing);
    expect(find.text('None in the last 30 days'), findsNothing);
  });

  testWidgets('Not allowed opens Manage; Couldn\'t read re-reads', (
    tester,
  ) async {
    final summary = FakeHealthSummaryController(connectedAt(now));
    final overviewController = FakeHealthOverviewController(
      overview(
        platform: HealthPlatformKind.healthConnect,
        heart: const SectionGap(MetricGap.notAllowed),
        activity: const SectionGap(MetricGap.failed),
      ),
    );
    await pumpRow(tester, summary, overviewController: overviewController);
    await tester.tap(find.text('Not allowed · Manage'));
    await tester.pumpAndSettle();
    expect(summary.manageCalls, 1);
    await tester.tap(find.text("Couldn't read · Try again"));
    await tester.pumpAndSettle();
    expect(overviewController.refreshCalls, 1);
  });

  testWidgets('app resume rebuilds the summary', (tester) async {
    final c = FakeHealthSummaryController(
      const HealthNotConnected(
        availability: HealthAvailability.available,
        platform: HealthPlatformKind.appleHealth,
      ),
    );
    await pumpRow(tester, c);
    final before = c.buildCalls;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(c.buildCalls, before + 1);
  });

  testWidgets('ready energy shows one line and keeps the four tiles', (
    tester,
  ) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(readiness: _ready(55)),
      ),
    );
    expect(find.text('ENERGY NOW · FAIR'), findsNothing);
    expect(find.byType(TodayEnergyCard), findsOneWidget);
    expect(find.text('Train as planned, watch effort'), findsOneWidget);
    expect(find.bySemanticsLabel('About Energy'), findsNothing);
    // The grid keeps all four tiles under the line.
    expect(find.text('Resting HR'), findsOneWidget);
    expect(find.text('Weight'), findsOneWidget);
  });

  group('energy card', () {
    Energy energyOf(int value, int start) => Energy(
      value: value,
      band: readinessBandOf(value),
      start: start,
      items: const [],
    );

    HealthOverview withEnergy(
      int value,
      int start, {
      EnergyLearning learning = const EnergyLearning(),
      DateTime? wake,
      DateTime? readAt,
    }) {
      final startSection = _ready(start);
      return overview(
        readiness: startSection,
        readAt: readAt,
        energy: energySection(
          startSection,
          energy: energyOf(value, start),
          learning: learning,
          wake: wake ?? DateTime(2026, 11, 24, 6, 31),
        ),
      );
    }

    Future<void> pumpWith(
      WidgetTester tester,
      HealthOverview o, {
      double textScale = 1,
      double width = 390,
    }) => pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(o),
      textScale: textScale,
      width: width,
    );

    testWidgets('one line reads Energy, the score and the label', (
      tester,
    ) async {
      await pumpWith(tester, withEnergy(62, 78));
      expect(find.text('Train as planned, watch effort'), findsOneWidget);
      expect(find.byType(TodayEnergyCard), findsOneWidget);
      expect(find.textContaining('Started today at'), findsNothing);
      expect(find.byType(NsScoreRing), findsOneWidget);
    });

    testWidgets('Today shows no full energy hero and no learning line', (
      tester,
    ) async {
      await pumpWith(
        tester,
        withEnergy(62, 78, learning: const EnergyLearning(workoutsNeeded: 12)),
      );
      expect(find.textContaining('Gets more accurate'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Gets more accurate')), findsNothing);
    });

    testWidgets('a building start shows no energy card', (tester) async {
      await pumpWith(
        tester,
        overview(
          readiness: const SectionData(
            ReadinessOverview(
              result: ReadinessNotReady(daysUntilBaseline: 2),
              hasHrv: true,
              hasRestingHr: false,
              hasSleep: true,
              hrvVsNormal: null,
              restingHrVsNormal: null,
              hrvBaseline: null,
              restingHrBaseline: null,
              hrvIsSdnn: true,
            ),
          ),
        ),
      );
      expect(find.byType(TodayEnergyCard), findsNothing);
      expect(find.textContaining('Energy starts'), findsNothing);
      expect(find.byType(NsScoreRing), findsNothing);
    });

    testWidgets('a ready start without a waking day shows no hero', (
      tester,
    ) async {
      final start = _ready(80);
      await pumpWith(
        tester,
        overview(
          readiness: start,
          energy: SectionData(
            EnergyOverview(
              day: DateTime(2026, 11, 24),
              wake: null,
              start: (start as SectionData<ReadinessOverview>).value,
              energy: null,
              learning: const EnergyLearning(),
            ),
          ),
        ),
      );
      expect(find.byType(NsScoreRing), findsNothing);
      expect(find.textContaining('ENERGY NOW'), findsNothing);
      expect(find.text('80'), findsNothing);
    });

    testWidgets('after midnight the waking day still shows its energy', (
      tester,
    ) async {
      final late = DateTime(2026, 11, 25, 0, 30);
      await pumpRow(
        tester,
        FakeHealthSummaryController(connectedAt(late)),
        clock: late,
        overviewController: FakeHealthOverviewController(
          withEnergy(
            62,
            78,
            wake: DateTime(2026, 11, 24, 7),
            readAt: DateTime(2026, 11, 25, 0, 28),
          ),
        ),
      );
      expect(find.byType(TodayEnergyCard), findsOneWidget);
      expect(find.text('Train as planned, watch effort'), findsOneWidget);
    });

    testWidgets('text scale 2.0 at 320 dp with the learning line', (
      tester,
    ) async {
      await pumpWith(
        tester,
        withEnergy(62, 78, learning: const EnergyLearning(workoutsNeeded: 12)),
        textScale: 2,
        width: 320,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('no text mentions readiness', (tester) async {
      await pumpWith(
        tester,
        withEnergy(62, 78, learning: const EnergyLearning(workoutsNeeded: 3)),
      );
      expect(find.textContaining('Readiness'), findsNothing);
      expect(find.textContaining('READINESS'), findsNothing);
    });
  });

  testWidgets('the energy card opens /health', (tester) async {
    final pushed = <String>[];
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      pushed: pushed,
      overviewController: FakeHealthOverviewController(
        overview(readiness: _ready(82)),
      ),
    );
    await tester.tap(find.byType(TodayEnergyCard));
    await tester.pumpAndSettle();
    expect(pushed, ['/health']);
  });

  testWidgets('the energy card at 2x text has no overflow and is 48 dp', (
    tester,
  ) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      textScale: 2,
      overviewController: FakeHealthOverviewController(
        overview(readiness: _ready(55)),
      ),
    );
    expect(tester.takeException(), isNull);
    final line = tester.getRect(find.byType(InkWell).first);
    expect(line.height, greaterThanOrEqualTo(48));
  });

  testWidgets('a low score reads Take it easier', (tester) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(readiness: _ready(41)),
      ),
    );
    expect(find.text('Take it easier'), findsOneWidget);
  });

  testWidgets('building baseline shows no line and no number', (tester) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(
          readiness: const SectionData(
            ReadinessOverview(
              result: ReadinessNotReady(daysUntilBaseline: 4),
              hasHrv: true,
              hasRestingHr: false,
              hasSleep: true,
              hrvVsNormal: null,
              restingHrVsNormal: null,
              hrvBaseline: null,
              restingHrBaseline: null,
              hrvIsSdnn: true,
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('Energy'), findsNothing);
    expect(find.byType(NsScoreRing), findsNothing);
  });

  testWidgets('not enough data and gaps show no hero and no row', (
    tester,
  ) async {
    for (final r in <Section<ReadinessOverview>>[
      const SectionGap(MetricGap.noData),
      const SectionData(
        ReadinessOverview(
          result: ReadinessNotReady(noSleep: true),
          hasHrv: false,
          hasRestingHr: false,
          hasSleep: false,
          hrvVsNormal: null,
          restingHrVsNormal: null,
          hrvBaseline: null,
          restingHrBaseline: null,
          hrvIsSdnn: true,
        ),
      ),
    ]) {
      await pumpRow(
        tester,
        FakeHealthSummaryController(connectedAt(now)),
        overviewController: FakeHealthOverviewController(
          overview(readiness: r),
        ),
      );
      expect(find.byType(NsScoreRing), findsNothing);
      expect(find.textContaining('Energy starts'), findsNothing);
      expect(find.text('Sleep'), findsOneWidget);
      expect(find.text('Resting HR'), findsOneWidget);
    }
  });

  testWidgets('a readiness read yesterday shows no hero', (tester) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(readiness: _ready(82), readAt: DateTime(2026, 11, 23, 22)),
      ),
    );
    expect(find.byType(NsScoreRing), findsNothing);
  });

  testWidgets('data tiles open their Health detail', (tester) async {
    final pushed = <String>[];
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      pushed: pushed,
    );
    await tester.tap(find.text('Steps'));
    await tester.pumpAndSettle();
    expect(pushed, ['/health/activity']);
  });

  testWidgets('Today health tiles have no info buttons', (tester) async {
    await pumpRow(tester, FakeHealthSummaryController(connectedAt(now)));
    expect(find.text('Steps'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TodayHealthRow),
        matching: find.byType(NsInfoButton),
      ),
      findsNothing,
    );
    expect(find.bySemanticsLabel('About Steps'), findsNothing);
  });

  testWidgets('text scale 2.0 uses one column and has no overflow', (
    tester,
  ) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      textScale: 2,
      overviewController: FakeHealthOverviewController(
        overview(readiness: _ready(55)),
      ),
    );
    expect(tester.takeException(), isNull);
    final sleep = tester.getTopLeft(find.text('Sleep'));
    final steps = tester.getTopLeft(find.text('Steps'));
    expect(steps.dx, sleep.dx);
    expect(steps.dy, greaterThan(sleep.dy));
  });

  testWidgets('320 dp width uses one column and has no overflow', (
    tester,
  ) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      width: 320,
      overviewController: FakeHealthOverviewController(
        overview(readiness: _ready(55)),
      ),
    );
    expect(tester.takeException(), isNull);
    final sleep = tester.getTopLeft(find.text('Sleep'));
    final steps = tester.getTopLeft(find.text('Steps'));
    expect(steps.dx, sleep.dx);
  });

  testWidgets('390 dp at normal text shows two columns', (tester) async {
    await pumpRow(tester, FakeHealthSummaryController(connectedAt(now)));
    final sleep = tester.getTopLeft(find.text('Sleep'));
    final steps = tester.getTopLeft(find.text('Steps'));
    expect(steps.dx, greaterThan(sleep.dx));
    expect(steps.dy, sleep.dy);
    final resting = tester.getTopLeft(find.text('Resting HR'));
    expect(resting.dy, greaterThan(sleep.dy));
  });

  testWidgets('the light theme renders without overflow', (tester) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      brightness: Brightness.light,
      textScale: 1.3,
      overviewController: FakeHealthOverviewController(
        overview(readiness: _ready(41)),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tiles are in order and Workouts is gone', (tester) async {
    await pumpRow(tester, FakeHealthSummaryController(connectedAt(now)));
    final ys = [
      for (final l in ['Sleep', 'Steps', 'Resting HR', 'Weight'])
        tester.getTopLeft(find.text(l)),
    ];
    expect(ys[1].dx, greaterThan(ys[0].dx));
    expect(ys[1].dy, ys[0].dy);
    expect(ys[2].dy, greaterThan(ys[0].dy));
    expect(ys[3].dx, greaterThan(ys[2].dx));
    expect(ys[3].dy, ys[2].dy);
    expect(find.text('Workouts'), findsNothing);
  });

  testWidgets('data tiles show their small pictures', (tester) async {
    await pumpRow(tester, FakeHealthSummaryController(connectedAt(now)));
    expect(find.byType(NsStageBar), findsOneWidget);
    expect(find.byType(NsBarChart), findsOneWidget);
    expect(find.byType(NsSparkline), findsOneWidget);
    expect(find.text('Last night'), findsOneWidget);
  });

  testWidgets('a no-data tile shows words and no picture', (tester) async {
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      overviewController: FakeHealthOverviewController(
        overview(
          sleep: const SectionGap(MetricGap.noData),
          activity: const SectionGap(MetricGap.noData),
          heart: const SectionGap(MetricGap.noData),
          body: const SectionGap(MetricGap.noData),
        ),
      ),
    );
    expect(find.byType(NsBarChart), findsNothing);
    expect(find.byType(NsSparkline), findsNothing);
    expect(find.byType(NsStageBar), findsNothing);
    expect(find.text('No weight in 30 days'), findsOneWidget);
    expect(find.text('No sleep recorded last night'), findsOneWidget);
  });

  testWidgets('steps bars fade except today', (tester) async {
    await pumpRow(tester, FakeHealthSummaryController(connectedAt(now)));
    final theme = Theme.of(tester.element(find.byType(TodayHealthRow)));
    final full = theme.metricColor(NsMetric.activity);
    final bars = tester.widget<NsBarChart>(find.byType(NsBarChart)).bars;
    expect(bars, hasLength(7));
    for (final b in bars.take(6)) {
      expect(b.segments.single.color.a, closeTo(0.25 * full.a, 0.01));
    }
    expect(bars.last.segments.single.color, full);
  });

  testWidgets('weight opens Body', (tester) async {
    final pushed = <String>[];
    await pumpRow(
      tester,
      FakeHealthSummaryController(connectedAt(now)),
      pushed: pushed,
    );
    await tester.tap(find.text('Weight'));
    await tester.pumpAndSettle();
    expect(pushed, ['/health/body']);
  });

  testWidgets('values use their metric colour', (tester) async {
    await pumpRow(tester, FakeHealthSummaryController(connectedAt(now)));
    final theme = Theme.of(tester.element(find.byType(TodayHealthRow)));
    Color? colorOf(String text) {
      final w = tester.widget<Text>(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              (w.textSpan?.toPlainText() ?? '').startsWith(text) &&
              w.textSpan is TextSpan &&
              (w.textSpan! as TextSpan).children != null,
        ),
      );
      return (w.textSpan! as TextSpan).children!.first.style?.color;
    }

    expect(colorOf('6h 12m'), theme.metricColor(NsMetric.sleep));
    expect(colorOf('8,214'), theme.metricColor(NsMetric.activity));
    expect(colorOf('54'), theme.metricColor(NsMetric.heart));
    expect(colorOf('78.4'), theme.metricColor(NsMetric.body));
  });
}
