import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/fact_grid.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/design/stats.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/features/health/domain/outside_workouts.dart';
import 'package:beyondrep/features/health/widgets/outside_workout_ui.dart';
import 'package:beyondrep/core/design/info_button.dart';
import 'package:beyondrep/features/progress/data/objectbox_workout_history_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/outside_workout_detail_page.dart';
import 'package:beyondrep/features/progress/progress_page.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fake_health_overview.dart';
import '../support/fake_health_reader.dart';
import '../support/health_overview_fixtures.dart';

const _owner = 'synthetic-owner';
final _anchor = DateTime.utc(2026, 11, 24, 12);

class _History implements WorkoutHistoryRepository {
  _History(this.sessions);
  final List<WorkoutSessionRecord> sessions;
  @override
  WorkoutHistorySnapshot readCompleted() =>
      WorkoutHistorySnapshot(sessions: sessions);
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() async => readCompleted();
}

WorkoutSessionRecord _session(String name, DateTime startUtc) =>
    WorkoutSessionRecord(
      uuid: name,
      name: name,
      status: WorkoutStatus.completed,
      startedAtUtc: startUtc,
      completedAtUtc: startUtc.add(const Duration(minutes: 60)),
      originalOffsetMinutes: 0,
      revision: 1,
    );

OutsideWorkout _outside(
  String id,
  DateTime startUtc, {
  int minutes = 30,
  OutsideWorkoutKind kind = OutsideWorkoutKind.running,
  double? kcal,
  double? meters,
  String source = 'Synthetic app',
}) => OutsideWorkout(
  id: id,
  kind: kind,
  start: startUtc,
  end: startUtc.add(Duration(minutes: minutes)),
  activeKcal: kcal,
  distanceMeters: meters,
  source: source,
);

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-progress-out-');
    store = Store(getObjectBoxModel(), directory: directory.path);
  });
  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> show(
    WidgetTester tester, {
    List<WorkoutSessionRecord> sessions = const [],
    Section<WorkoutsOverview>? workouts,
    FakeHealthReader? reader,
    bool connected = true,
    double width = 900,
    double textScale = 1,
    String initial = '/progress',
    bool overviewLoading = false,
    bool dark = false,
    HealthPlatformKind platform = HealthPlatformKind.appleHealth,
    bool embedded = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 5200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/progress',
          builder: (_, _) => const Scaffold(body: ProgressPage()),
        ),
        GoRoute(
          path: '/progress/workouts/:id',
          builder: (_, state) =>
              Scaffold(body: Text('session ${state.pathParameters['id']}')),
        ),
        GoRoute(
          path: '/progress/health-workouts/:id',
          builder: (_, state) => OutsideWorkoutDetailPage(
            workoutId: state.pathParameters['id']!,
            embedded: embedded,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _History(sessions),
          ),
          progressNowProvider.overrideWithValue(_anchor),
          fakeHealthOverview(
            FakeHealthOverviewController(
              pending: overviewLoading,
              connected
                  ? overview(
                      platform: platform,
                      workouts:
                          workouts ??
                          const SectionData(WorkoutsOverview(outside: [])),
                    )
                  : null,
            ),
          ),
          healthReaderProvider.overrideWithValue(reader ?? FakeHealthReader()),
          healthOwnerIdProvider.overrideWithValue(_owner),
          healthClockProvider.overrideWithValue(() => overviewReadAt),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(
            dark ? Brightness.dark : Brightness.light,
          ),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    if (overviewLoading) {
      await tester.pump(const Duration(milliseconds: 50));
    } else {
      await tester.pumpAndSettle();
    }
  }

  final a = _session('Session A', DateTime.utc(2026, 11, 20, 10));
  final b = _session('Session B', DateTime.utc(2026, 11, 10, 10));
  final run = _outside(
    'run',
    DateTime(2026, 11, 15, 8).toUtc(),
    kcal: 286,
    meters: 5000,
  );

  testWidgets('outside running row sits between two BeyondRep sessions by '
      'date', (tester) async {
    await show(
      tester,
      sessions: [a, b],
      workouts: SectionData(WorkoutsOverview(outside: [run])),
    );
    final ya = tester.getTopLeft(find.text('Session A')).dy;
    final yr = tester.getTopLeft(find.text('Running')).dy;
    final yb = tester.getTopLeft(find.text('Session B')).dy;
    expect(ya, lessThan(yr));
    expect(yr, lessThan(yb));
    expect(find.text('From Synthetic app'), findsOneWidget);
    expect(find.text('Sun 15 Nov'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is NsMetricValue &&
            w.value == '5.00' &&
            w.metric == NsMetric.distance,
      ),
      findsOneWidget,
    );
  });

  testWidgets('merged session shows From Apple Watch · 131 kcal · avg 112 '
      'bpm', (tester) async {
    final reader = FakeHealthReader()
      ..series[HealthSeriesType.heartRate] = [
        (
          from: DateTime.utc(2026, 11, 20, 10, 10),
          to: DateTime.utc(2026, 11, 20, 10, 10),
          value: 100.0,
          source: 'Synthetic watch',
        ),
        (
          from: DateTime.utc(2026, 11, 20, 10, 20),
          to: DateTime.utc(2026, 11, 20, 10, 20),
          value: 124.0,
          source: 'Synthetic watch',
        ),
      ];
    await show(
      tester,
      sessions: [a],
      reader: reader,
      workouts: SectionData(
        WorkoutsOverview(
          outside: [
            _outside(
              'watch',
              DateTime.utc(2026, 11, 20, 10, 5),
              kcal: 131,
              source: 'Apple Watch',
            ),
          ],
        ),
      ),
    );
    expect(
      find.text('From Apple Watch · 131 kcal · avg 112 bpm'),
      findsOneWidget,
    );
    // Merged into the session, so not listed on its own.
    expect(find.text('Running'), findsNothing);
  });

  testWidgets('merged session with no kcal and no HR shows From Apple Watch '
      'only', (tester) async {
    await show(
      tester,
      sessions: [a],
      workouts: SectionData(
        WorkoutsOverview(
          outside: [
            _outside(
              'watch',
              DateTime.utc(2026, 11, 20, 10, 5),
              source: 'Apple Watch',
            ),
          ],
        ),
      ),
    );
    expect(find.text('From Apple Watch'), findsOneWidget);
  });

  testWidgets('period 30 days hides an outside workout from 40 days ago', (
    tester,
  ) async {
    await show(
      tester,
      sessions: [a],
      workouts: SectionData(
        WorkoutsOverview(
          outside: [
            _outside(
              'old',
              DateTime.utc(2026, 10, 15, 8),
              kind: OutsideWorkoutKind.cycling,
            ),
          ],
        ),
      ),
    );
    expect(find.text('Cycling'), findsNothing);
    await tester.tap(find.text('90 days'));
    await tester.pumpAndSettle();
    expect(find.text('Cycling'), findsOneWidget);
    await tester.tap(find.text('All time'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Workouts from other apps are read from Apple Health and never '
        'saved. They go back 90 days.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('30 days names the platform under the list, without the '
      '90 day note', (tester) async {
    await show(
      tester,
      sessions: [a],
      workouts: SectionData(WorkoutsOverview(outside: [run])),
    );
    expect(
      find.text(
        'Workouts from other apps are read from Apple Health and never saved.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('go back 90 days'), findsNothing);
  });

  testWidgets('30 days names Health Connect on Android', (tester) async {
    await show(
      tester,
      sessions: [a],
      platform: HealthPlatformKind.healthConnect,
      workouts: SectionData(WorkoutsOverview(outside: [run])),
    );
    expect(
      find.text(
        'Workouts from other apps are read from Health Connect and never '
        'saved.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('no BeyondRep sessions: empty state plus From other apps', (
    tester,
  ) async {
    await show(tester, workouts: SectionData(WorkoutsOverview(outside: [run])));
    expect(find.text('Nothing logged yet'), findsOneWidget);
    expect(find.text('From Synthetic app'), findsOneWidget);
    expect(find.text('Running'), findsOneWidget);
  });

  testWidgets('disconnected health shows the page without outside rows', (
    tester,
  ) async {
    await show(tester, sessions: [a], connected: false);
    expect(find.text('Session A'), findsOneWidget);
    expect(find.text('From other apps'), findsNothing);
    expect(find.textContaining('Only finished BeyondRep'), findsNothing);
  });

  testWidgets('workouts not allowed shows no outside rows', (tester) async {
    await show(
      tester,
      sessions: [a],
      workouts: const SectionGap(MetricGap.notAllowed),
    );
    expect(find.text('Session A'), findsOneWidget);
    expect(find.text('Running'), findsNothing);
  });

  testWidgets('the outside workout page at 2x text on 320 dp has no overflow', (
    tester,
  ) async {
    await show(
      tester,
      width: 320,
      textScale: 2,
      initial: '/progress/health-workouts/run',
      workouts: SectionData(WorkoutsOverview(outside: [run])),
    );
    expect(find.byType(OutsideWorkoutDetailPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('text scale 2.0 no overflow at 320 dp', (tester) async {
    // Progress's overview tiles and body map already overflow at this size
    // (stage 1); nothing else may.
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      await show(
        tester,
        sessions: [a, b],
        width: 320,
        textScale: 2,
        workouts: SectionData(
          WorkoutsOverview(
            outside: [
              run,
              _outside(
                'watch',
                DateTime.utc(2026, 11, 20, 10, 5),
                kcal: 131,
                source: 'Apple Watch With A Long Source Name',
              ),
            ],
          ),
        ),
      );
    } finally {
      FlutterError.onError = previous;
    }
    // Only the layout overflows of StatTile (stats.dart) and the body map
    // (muscle_map.dart) are known; any other error fails the test.
    bool known(FlutterErrorDetails e) {
      final text = e.toString();
      return text.contains('A RenderFlex overflowed') &&
          (text.contains('lib/core/design/stats.dart') ||
              text.contains('lib/features/progress/muscle_map.dart'));
    }

    final unexpected = errors.where((e) => !known(e));
    expect(unexpected, isEmpty);
    await tester.scrollUntilVisible(
      find.text('Running'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Running'), findsOneWidget);
  });

  testWidgets('tapping an outside row opens its read-only detail', (
    tester,
  ) async {
    await show(
      tester,
      sessions: [a],
      workouts: SectionData(WorkoutsOverview(outside: [run])),
    );
    await tester.tap(find.text('Running'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Read from Apple Health. Read only and not saved in BeyondRep.',
      ),
      findsOneWidget,
    );
  });

  group('sessions list', () {
    testWidgets('rows read as one node with value and day', (tester) async {
      await show(
        tester,
        sessions: [a, b],
        workouts: SectionData(WorkoutsOverview(outside: [run])),
      );
      expect(
        find.bySemanticsLabel('Session A, 1:00:00, Fri 20 Nov'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Running, 5.00 km, Sun 15 Nov, From Synthetic app',
        ),
        findsOneWidget,
      );
      expect(find.text('View details'), findsNothing);
      expect(find.text('Training summary'), findsNothing);
      expect(find.text('Completed'), findsNothing);
      expect(find.text('Loaded volume'), findsNothing);
      expect(find.textContaining('Only finished BeyondRep'), findsNothing);
      expect(find.text('2 finished'), findsNothing);
    });

    testWidgets('an outside row opens its page', (tester) async {
      await show(
        tester,
        sessions: [a],
        workouts: SectionData(WorkoutsOverview(outside: [run])),
      );
      await tester.tap(
        find.bySemanticsLabel(
          'Running, 5.00 km, Sun 15 Nov, From Synthetic app',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Running'), findsWidgets);
      expect(
        find.text(
          'Read from Apple Health. Read only and not saved in BeyondRep.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('no finished workouts: new empty copy, rows follow', (
      tester,
    ) async {
      await show(
        tester,
        workouts: SectionData(WorkoutsOverview(outside: [run])),
      );
      expect(find.text('Nothing logged yet'), findsOneWidget);
      expect(
        find.text(
          'Finish a workout in Train and it shows here. Only finished '
          'workouts count; paused and discarded ones are left out.',
        ),
        findsOneWidget,
      );
      expect(find.text('From other apps'), findsNothing);
      expect(find.text('From Synthetic app'), findsOneWidget);
    });

    testWidgets('none in period: new empty copy', (tester) async {
      await show(
        tester,
        sessions: [_session('Old one', DateTime.utc(2026, 10, 1, 10))],
      );
      expect(find.text('No sessions in this period'), findsOneWidget);
      expect(
        find.text('Try 90 days or All time to find older workouts.'),
        findsOneWidget,
      );
    });

    testWidgets('35 sessions in All time render 35 rows', (tester) async {
      await show(
        tester,
        sessions: [
          for (var i = 0; i < 35; i++)
            _session(
              'Lift $i',
              DateTime.utc(2026, 11, 20, 10).subtract(Duration(days: i)),
            ),
        ],
      );
      await tester.tap(find.text('All time'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Lift 34'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Lift 34'), findsOneWidget);
    });
  });

  group('outside workout detail', () {
    final detailRun = _outside(
      'run',
      DateTime(2026, 11, 15, 8).toUtc(),
      minutes: 48,
      kcal: 286,
      meters: 5200,
    );
    Future<void> open(
      WidgetTester tester, {
      OutsideWorkout? workout,
      FakeHealthReader? reader,
      HealthPlatformKind platform = HealthPlatformKind.appleHealth,
      bool embedded = false,
    }) => show(
      tester,
      reader: reader,
      platform: platform,
      embedded: embedded,
      initial: '/progress/health-workouts/run',
      workouts: SectionData(WorkoutsOverview(outside: [workout ?? detailRun])),
    );

    NsMetricValue headlineOf(WidgetTester tester) =>
        tester.widget<NsMetricValue>(
          find.byWidgetPredicate(
            (w) => w is NsMetricValue && w.size == NsMetricSize.large,
          ),
        );

    testWidgets('header has the kind icon, name and distance headline', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Running'), findsOneWidget);
      expect(
        find.byIcon(outsideWorkoutIcon(OutsideWorkoutKind.running)),
        findsOneWidget,
      );
      final headline = headlineOf(tester);
      expect(headline.value, '5.20');
      expect(headline.unit, 'km');
      expect(headline.metric, NsMetric.distance);
      expect(find.textContaining('· Synthetic app'), findsOneWidget);
    });

    testWidgets('no distance: time headline', (tester) async {
      await open(
        tester,
        workout: _outside('run', detailRun.start, minutes: 48),
      );
      expect(headlineOf(tester).metric, NsMetric.time);
      expect(find.bySemanticsLabel(RegExp('^Distance')), findsNothing);
    });

    testWidgets('facts read as one phrase each', (tester) async {
      await open(tester);
      expect(find.text('Workout details'), findsOneWidget);
      expect(find.bySemanticsLabel('Workout time, 48:00'), findsOneWidget);
      expect(find.bySemanticsLabel('Distance, 5.20 km'), findsOneWidget);
      expect(find.bySemanticsLabel('Active energy, 286 kcal'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Avg heart rate')), findsNothing);
      expect(find.text('Average heart rate'), findsNothing);
    });

    testWidgets('the name is a header and the icon is not read twice', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      expect(
        tester.getSemantics(find.text('Running').first),
        matchesSemantics(label: 'Running', isHeader: true),
      );
      expect(
        tester
            .widget<Icon>(
              find.byIcon(outsideWorkoutIcon(OutsideWorkoutKind.running)),
            )
            .semanticLabel,
        isNull,
      );
      handle.dispose();
    });

    testWidgets('a workout across a clock change shows no zone suffix', (
      tester,
    ) async {
      // 00:30 to 02:30 local on a clock-change night; both ends use the start
      // offset so no "(UTC±hh:mm)" is added.
      await open(
        tester,
        workout: _outside(
          'run',
          DateTime(2026, 11, 1, 0, 30).toUtc(),
          minutes: 120,
          meters: 5200,
        ),
      );
      expect(find.textContaining('(UTC'), findsNothing);
    });

    testWidgets('Android labels energy Calories', (tester) async {
      await open(tester, platform: HealthPlatformKind.healthConnect);
      expect(find.bySemanticsLabel('Calories, 286 kcal'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Active energy')), findsNothing);
      expect(
        find.text(
          'Read from Health Connect. Read only and not saved in BeyondRep.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('average heart rate shows when samples exist', (tester) async {
      final reader = FakeHealthReader()
        ..series[HealthSeriesType.heartRate] = [
          (
            from: DateTime(2026, 11, 15, 8, 10).toUtc(),
            to: DateTime(2026, 11, 15, 8, 10).toUtc(),
            value: 131.0,
            source: 'Synthetic watch',
          ),
        ];
      await open(tester, reader: reader);
      expect(find.bySemanticsLabel('Avg heart rate, 131 bpm'), findsOneWidget);
    });

    testWidgets('read-only source line, no info button', (tester) async {
      await open(tester);
      expect(
        find.text(
          'Read from Apple Health. Read only and not saved in BeyondRep.',
        ),
        findsOneWidget,
      );
      expect(find.byType(NsInfoButton), findsNothing);
      expect(find.byType(NsBackButton), findsOneWidget);
    });

    testWidgets('embedded pane has no back button', (tester) async {
      await open(tester, embedded: true);
      expect(find.byType(NsBackButton), findsNothing);
    });

    testWidgets('cold load shows a loading state, not no longer available', (
      tester,
    ) async {
      await show(
        tester,
        initial: '/progress/health-workouts/run',
        overviewLoading: true,
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('This workout is no longer available.'), findsNothing);
    });

    testWidgets('unknown id shows This workout is no longer available.', (
      tester,
    ) async {
      await show(tester, initial: '/progress/health-workouts/gone');
      expect(find.text('This workout is no longer available.'), findsOneWidget);
      expect(find.byType(NsBackButton), findsOneWidget);
    });
  });

  group('training calendar', () {
    // 20 Nov: Session A, 60 min (level 3). 15 Nov: run, 30 min (level 2).
    // 12 Nov: short walk, 10 min (level 1, dot).
    final walk = _outside(
      'walk',
      DateTime(2026, 11, 12, 9).toUtc(),
      minutes: 10,
      kind: OutsideWorkoutKind.walking,
    );
    final second = _outside(
      'second',
      DateTime(2026, 11, 20, 18).toUtc(),
      kind: OutsideWorkoutKind.cycling,
    );

    testWidgets('calendar shades from history and outside workouts', (
      tester,
    ) async {
      await show(
        tester,
        sessions: [a],
        workouts: SectionData(WorkoutsOverview(outside: [run, walk])),
      );
      expect(
        find.bySemanticsLabel('20 November, 60 minutes, 1 workout'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          '15 November, 30 minutes, 1 workout, 1 from another app',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          '12 November, 10 minutes, 1 workout, 1 from another app',
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('3 November, no workout'), findsOneWidget);
    });

    testWidgets('outside day shows the dot', (tester) async {
      await show(
        tester,
        sessions: [a],
        workouts: SectionData(WorkoutsOverview(outside: [run])),
      );
      expect(find.byKey(const ValueKey('ns-calendar-dot-15')), findsOneWidget);
      expect(find.byKey(const ValueKey('ns-calendar-dot-20')), findsNothing);
      expect(find.textContaining('from another app'), findsWidgets);
    });

    testWidgets('today keeps its label', (tester) async {
      final now = _session('Today', DateTime.utc(2026, 11, 24, 9));
      await show(tester, sessions: [now]);
      expect(
        find.bySemanticsLabel('24 November, 60 minutes, 1 workout, today'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('23 November, no workout'), findsOneWidget);
    });

    testWidgets('tap a day with one workout opens it', (tester) async {
      await show(
        tester,
        width: 500,
        sessions: [a],
        workouts: SectionData(WorkoutsOverview(outside: [run])),
      );
      await tester.tap(find.bySemanticsLabel(RegExp('^20 November')));
      await tester.pumpAndSettle();
      expect(find.text('session Session A'), findsOneWidget);
    });

    testWidgets('tap an outside day opens the outside detail', (tester) async {
      await show(
        tester,
        width: 500,
        sessions: [a],
        workouts: SectionData(WorkoutsOverview(outside: [run])),
      );
      await tester.tap(find.bySemanticsLabel(RegExp('^15 November')));
      await tester.pumpAndSettle();
      expect(find.byType(OutsideWorkoutDetailPage), findsOneWidget);
    });

    testWidgets('tap a day with several opens the day sheet and a row opens '
        'its page', (tester) async {
      await show(
        tester,
        width: 500,
        sessions: [a],
        workouts: SectionData(WorkoutsOverview(outside: [second])),
      );
      await tester.tap(find.bySemanticsLabel(RegExp('^20 November')));
      await tester.pumpAndSettle();
      expect(find.text('Cycling'), findsWidgets);
      expect(find.text('Session A'), findsWidgets);
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Session A'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('session Session A'), findsOneWidget);
    });

    testWidgets('tablet day tap opens the pane', (tester) async {
      await show(
        tester,
        width: 1000,
        sessions: [a],
        workouts: SectionData(WorkoutsOverview(outside: [run])),
      );
      await tester.tap(find.bySemanticsLabel(RegExp('^15 November')));
      await tester.pumpAndSettle();
      expect(find.byType(OutsideWorkoutDetailPage), findsOneWidget);
      expect(find.byType(ProgressPage), findsOneWidget);
    });

    /// The value of the fact or tile that carries [label].
    String fact(WidgetTester tester, String label) {
      final holder = find
          .ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate(
              (w) => w is NsFact || w is StatTile,
            ),
          )
          .first;
      final value = tester.widget<NsMetricValue>(
        find.descendant(of: holder, matching: find.byType(NsMetricValue)),
      );
      return '${value.value}';
    }

    Future<Map<String, String>> baseline(WidgetTester tester) async {
      await show(tester, sessions: [a, b], connected: false);
      return {
        'Sessions': fact(tester, 'Sessions'),
        'Week streak': fact(tester, 'Week streak'),
        'Time': fact(tester, 'Time'),
      };
    }

    for (final mode in ['not connected', 'loading', 'failed']) {
      testWidgets('progress without health is unchanged ($mode)', (
        tester,
      ) async {
        final base = await baseline(tester);
        await tester.pumpWidget(const SizedBox());
        await show(
          tester,
          sessions: [a, b],
          connected: mode != 'not connected',
          overviewLoading: mode == 'loading',
          workouts: mode == 'failed'
              ? const SectionGap(MetricGap.failed)
              : null,
        );
        for (final e in base.entries) {
          expect(fact(tester, e.key), e.value, reason: e.key);
        }
        expect(
          find.bySemanticsLabel('20 November, 60 minutes, 1 workout'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('10 November, 60 minutes, 1 workout'),
          findsOneWidget,
        );
        expect(find.textContaining('another app'), findsNothing);
        expect(find.textContaining('Could not'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('workout time and sessions include outside', (tester) async {
      // 24 Nov 2026 is a Tuesday; this week starts Sunday 22 Nov.
      final today = _outside(
        'today',
        DateTime.utc(2026, 11, 23, 9),
        minutes: 45,
      );
      await show(
        tester,
        sessions: [a],
        workouts: SectionData(WorkoutsOverview(outside: [today])),
      );
      expect(find.text('Sessions'), findsNWidgets(2)); // fact and heading
      expect(find.text('45m'), findsOneWidget); // this week's workout time
      expect(fact(tester, 'Sessions'), '2');
    });

    testWidgets('volume ignores outside', (tester) async {
      final lifted = WorkoutSessionRecord(
        uuid: 'lift',
        name: 'Lift',
        status: WorkoutStatus.completed,
        startedAtUtc: DateTime.utc(2026, 11, 23, 10),
        completedAtUtc: DateTime.utc(2026, 11, 23, 11),
        originalOffsetMinutes: 0,
        revision: 1,
        exercises: const [
          WorkoutExerciseRecord(
            uuid: 'ex',
            sessionUuid: 'lift',
            nameSnapshot: 'Bench press',
            position: 0,
          ),
        ],
        sets: [
          WorkoutSetRecord(
            uuid: 'set',
            exerciseUuid: 'ex',
            position: 0,
            kind: WorkoutSetKind.working,
            status: WorkoutSetStatus.completed,
            reps: 10,
            loadGrams: 50000,
            completedAtUtc: DateTime.utc(2026, 11, 23, 10, 30),
          ),
        ],
      );
      await show(tester, sessions: [lifted], connected: false);
      final base = fact(tester, 'Volume');
      expect(base, isNot('—'));
      await tester.pumpWidget(const SizedBox());
      await show(
        tester,
        sessions: [lifted],
        workouts: SectionData(WorkoutsOverview(outside: [run, walk, second])),
      );
      expect(fact(tester, 'Volume'), base);
    });

    for (final dark in [false, true]) {
      testWidgets('${dark ? 'dark' : 'light'} at 200% text has no overflow, '
          'sheet included', (tester) async {
        await show(
          tester,
          width: 360,
          textScale: 2,
          dark: dark,
          sessions: [a],
          workouts: SectionData(WorkoutsOverview(outside: [run, second])),
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.bySemanticsLabel(RegExp('^20 November')));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
