import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/hero_frame.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/account/account_auth_controller.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/today/today_page.dart';
import 'package:beyondrep/features/today/today_program_card.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/train_library_state.dart';
import 'package:beyondrep/features/workouts/domain/live_workout_engine.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';

import '../support/fake_account_auth.dart';
import '../support/fake_health_summary.dart';
import 'today_program_test_support.dart'
    show programRoutineFixture, programWednesday, squatOnlyLibraryOverride;

WorkoutPlanRecord _plan(String id, String name, int exercises) =>
    WorkoutPlanRecord(
      uuid: id,
      name: name,
      description: '',
      updatedAtMs: 1,
      exercises: [
        for (var i = 0; i < exercises; i++)
          PlanExerciseRecord(
            uuid: '$id-$i',
            exerciseUuid: 'squat',
            position: i,
            targetSets: 3,
          ),
      ],
    );

class _Call {
  _Call(this.programUuid, this.planUuid);
  final String programUuid;
  final String planUuid;
}

class _FakeActions implements WorkoutActions {
  final calls = <_Call>[];
  Object? failWith;

  @override
  WorkoutSessionRecord startProgramWorkout({
    required String programUuid,
    required String planUuid,
    DateTime? now,
  }) {
    if (failWith != null) throw failWith!;
    calls.add(_Call(programUuid, planUuid));
    return WorkoutSessionRecord(
      uuid: 'new',
      name: 'New',
      status: WorkoutStatus.inProgress,
      startedAtUtc: DateTime.utc(2026, 11, 25),
      originalOffsetMinutes: 0,
      revision: 1,
    );
  }

  @override
  WorkoutSessionRecord startPlan(String planUuid) =>
      throw StateError('not expected');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProgramRoutineView _routine({
  List<String> routine = const ['push', 'pull', 'legs'],
  String? next = 'pull',
}) => programRoutineFixture(routine: routine, next: next);

void main() {
  late List<String> pushed;
  late _FakeActions actions;

  Future<void> show(
    WidgetTester tester, {
    ProgramRoutineView? routine,
    AsyncValue<ActiveWorkoutView?> unfinished = const AsyncData(null),
    double textScale = 1,
    Brightness brightness = Brightness.dark,
    List<WorkoutPlanRecord> libraryPlans = const [],
    void Function()? onRoutineBuilt,
  }) async {
    actions = _FakeActions();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    pushed = [];
    final router = GoRouter(
      initialLocation: '/today',
      routes: [
        GoRoute(
          path: '/today',
          builder: (_, _) => const Scaffold(body: TodayPage()),
        ),
        for (final path in [
          '/train',
          '/train/workout',
          '/train/programs/:uuid/edit',
        ])
          GoRoute(
            path: path,
            builder: (_, state) {
              pushed.add(state.uri.path);
              return const Scaffold(body: Text('Route'));
            },
          ),
      ],
    );
    addTearDown(router.dispose);
    final auth = AccountAuthController(
      FakeAuthApi(),
      FakeBoundAccountStore(),
      FakeDeletionRecoveryStore(),
      cleanupStore: FakeConfirmedDeletionCleanupStore(),
      localCleaner: FakeLocalAccountDataCleaner(),
    );
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localNowProvider.overrideWithValue(programWednesday),
          activeWorkoutProvider.overrideWithValue(unfinished),
          workoutActionsProvider.overrideWithValue(actions),
          programsLoadFailedProvider.overrideWithValue(false),
          squatOnlyLibraryOverride,
          programRoutineProvider.overrideWith((ref) {
            onRoutineBuilt?.call();
            return routine;
          }),
          trainLibraryProvider.overrideWith(
            (ref) async => WorkoutLibrarySnapshot(
              exercises: const [],
              plans: libraryPlans,
            ),
          ),
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => const WorkoutHistorySnapshot(sessions: []),
          ),
          fakeHealthSummary(
            FakeHealthSummaryController(
              const HealthNotConnected(
                availability: HealthAvailability.available,
                platform: HealthPlatformKind.appleHealth,
              ),
            ),
          ),
          accountAuthControllerProvider.overrideWithValue(auth),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(brightness),
          routerConfig: router,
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

  group('estimatedPlanMinutes', () {
    test('rounds to five minutes with a floor of five', () {
      expect(estimatedPlanMinutes(_plan('a', 'A', 1)), 5);
      expect(estimatedPlanMinutes(_plan('a', 'A', 2)), 15);
      expect(estimatedPlanMinutes(_plan('a', 'A', 4)), 25);
    });
  });

  testWidgets(
    'the hero shows Next with the program and Start opens the logger',
    (tester) async {
      await show(tester, routine: _routine());
      expect(find.byType(NsHeroFrame), findsNothing);
      expect(find.text('Next'), findsOneWidget);
      expect(find.text('Pull day'), findsOneWidget);
      expect(find.text('Next: Pull day'), findsNothing);
      expect(find.text('Synthetic program · 2 exercises'), findsOneWidget);
      expect(find.text('Start workout'), findsNothing); // the old hero
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel('Start Pull day'), findsOneWidget);
      semantics.dispose();
      await tester.tap(find.byTooltip('Start Pull day'));
      await tester.pumpAndSettle();
      expect(actions.calls, hasLength(1));
      expect(actions.calls.single.planUuid, 'pull');
      expect(actions.calls.single.programUuid, 'prog');
      expect(pushed, ['/train/workout']);
    },
  );

  testWidgets('Today counts exercises like Train, skipping unknown ones', (
    tester,
  ) async {
    final base = _routine();
    final pull = WorkoutPlanRecord(
      uuid: 'pull',
      name: 'Pull day',
      description: '',
      updatedAtMs: 1,
      exercises: [
        PlanExerciseRecord(
          uuid: 'p0',
          exerciseUuid: 'squat',
          position: 0,
          targetSets: 3,
        ),
        PlanExerciseRecord(
          uuid: 'p1',
          exerciseUuid: 'removed-exercise',
          position: 1,
          targetSets: 3,
        ),
      ],
    );
    await show(
      tester,
      routine: ProgramRoutineView(
        program: base.program,
        plans: [pull],
        nextPlanUuid: 'pull',
      ),
    );
    expect(find.text('Synthetic program · 1 exercise'), findsOneWidget);
  });

  testWidgets('Start is the only filled button of the hero', (tester) async {
    await show(tester, routine: _routine());
    final filled = find.byType(FilledButton);
    expect(
      find.ancestor(of: filled, matching: find.byTooltip('Start Pull day')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: filled, matching: find.text('Open program')),
      findsNothing,
    );
  });

  testWidgets('tapping the Next card body opens Train', (tester) async {
    await show(tester, routine: _routine());
    expect(find.text('Open program'), findsNothing);
    await tester.tap(find.text('Pull day'));
    await tester.pumpAndSettle();
    expect(pushed, ['/train']);
  });

  testWidgets('there is no rest, done, weekday or missed text', (tester) async {
    await show(tester, routine: _routine());
    expect(find.text('Rest day'), findsNothing);
    expect(find.text('Done for today'), findsNothing);
    expect(find.textContaining('Missed'), findsNothing);
    expect(find.textContaining('Monday'), findsNothing);
  });

  testWidgets('an empty routine asks to add a workout and cannot start', (
    tester,
  ) async {
    await show(tester, routine: _routine(routine: const [], next: null));
    expect(find.text('Add a workout to Synthetic program'), findsOneWidget);
    expect(find.byType(NsHeroFrame), findsNothing);
    expect(find.text('Your program has no workouts yet.'), findsOneWidget);
    expect(find.byTooltip('Start Pull day'), findsNothing);
    final semantics = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel('Add a workout to Synthetic program'),
      findsOneWidget,
    );
    semantics.dispose();
    await tester.tap(find.byTooltip('Add a workout to Synthetic program'));
    await tester.pumpAndSettle();
    expect(pushed, ['/train/programs/prog/edit']);
  });

  testWidgets('a change at the tap shows a message and starts nothing', (
    tester,
  ) async {
    await show(tester, routine: _routine());
    // Set after the page is built, so the tap hits the failure.
    actions.failWith = ProgramWorkoutChanged();
    await tester.tap(find.byTooltip('Start Pull day'));
    await tester.pumpAndSettle();
    expect(
      find.text('This workout changed. Check the program and try again.'),
      findsOneWidget,
    );
    expect(pushed, isEmpty);
  });

  testWidgets('any other start failure also refreshes the program state', (
    tester,
  ) async {
    var builds = 0;
    await show(tester, routine: _routine(), onRoutineBuilt: () => builds++);
    final before = builds;
    actions.failWith = StateError('could not start');
    await tester.tap(find.byTooltip('Start Pull day'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not start this workout'), findsOneWidget);
    expect(builds, greaterThan(before));
  });

  testWidgets('a double tap on Start starts once', (tester) async {
    await show(tester, routine: _routine());
    await tester.tap(find.byTooltip('Start Pull day'));
    await tester.tap(find.byTooltip('Start Pull day'));
    await tester.pumpAndSettle();
    expect(actions.calls, hasLength(1));
    expect(pushed, ['/train/workout']);
    expect(find.textContaining('Could not start'), findsNothing);
  });

  testWidgets('no program: Pick a program, Build your own, Quick workout', (
    tester,
  ) async {
    await show(tester, libraryPlans: [_plan('a', 'Own plan', 2)]);
    expect(find.text('GET STARTED'), findsNothing);
    expect(find.text('Start with a program'), findsOneWidget);
    expect(find.text('No program yet'), findsNothing);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(NsHeroFrame), findsNothing);
    expect(find.text('Build your own'), findsOneWidget);
    expect(find.text('Quick workout'), findsOneWidget);
    expect(find.text('Own plan'), findsNothing);
    expect(find.textContaining('TODAY ·'), findsNothing);
    expect(find.text('Start workout'), findsNothing);
  });

  testWidgets('an unfinished workout comes before the program', (tester) async {
    await show(
      tester,
      routine: _routine(),
      unfinished: AsyncData(
        ActiveWorkoutView(
          WorkoutSessionRecord(
            uuid: 'open',
            name: 'Morning lift',
            status: WorkoutStatus.paused,
            startedAtUtc: DateTime.utc(2026, 11, 25, 7),
            originalOffsetMinutes: 0,
            revision: 2,
          ),
          const WorkoutRecoveryCheckpoint(
            sessionUuid: 'open',
            checkpointRevision: 2,
          ),
        ),
      ),
    );
    expect(find.text('UNFINISHED WORKOUT'), findsNothing);
    expect(find.text('Morning lift'), findsOneWidget);
    expect(find.textContaining('TODAY ·'), findsNothing);
  });

  testWidgets('a recovery error also comes before the program', (tester) async {
    await show(
      tester,
      routine: _routine(),
      unfinished: AsyncError(StateError('x'), StackTrace.empty),
    );
    expect(
      find.text(
        "Couldn't recover your unfinished workout. No local data was deleted.",
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.textContaining('TODAY ·'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'text scale 2.0 shows Next and a visible Start (${brightness.name})',
      (tester) async {
        await show(
          tester,
          routine: _routine(),
          textScale: 2,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Pull day'), findsOneWidget);
        final start = tester.getRect(
          find.widgetWithText(FilledButton, 'Start'),
        );
        expect(start.height, greaterThanOrEqualTo(48));
        expect(start.right, lessThanOrEqualTo(390));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
