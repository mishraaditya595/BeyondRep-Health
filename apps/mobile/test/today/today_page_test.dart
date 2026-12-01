import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/action_card.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/features/account/account_auth_controller.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/programs/domain/program_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/today/today_page.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/train_library_state.dart';
import 'package:beyondrep/features/watch/application/watch_status_provider.dart';
import 'package:beyondrep/features/watch/domain/watch_status.dart';
import 'package:beyondrep/features/watch/widgets/watch_status_banner.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/live_workout_engine.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';

import '../support/fake_account_auth.dart';
import '../support/health_overview_fixtures.dart';
import '../support/fake_health_overview.dart';
import '../support/fake_health_summary.dart';

// Tuesday 24 Nov 2026, 23:02 local.
final _now = DateTime(2026, 11, 24, 23, 2);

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

WorkoutSessionRecord _done(String id, DateTime atUtc, {String? plan}) =>
    WorkoutSessionRecord(
      uuid: id,
      name: id,
      status: WorkoutStatus.completed,
      startedAtUtc: atUtc.subtract(const Duration(minutes: 40)),
      completedAtUtc: atUtc,
      originalOffsetMinutes: 0,
      revision: 1,
      planUuid: plan,
    );

/// A program store with no programs; [fail] makes it unreadable.
class _Programs implements ProgramRepository {
  _Programs({this.fail = false});
  final bool fail;

  @override
  List<TrainingProgramRecord> listPrograms() {
    if (fail) throw StateError('store unavailable');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeActions implements WorkoutActions {
  final started = <String>[];
  final quick = <String>[];

  @override
  WorkoutSessionRecord startQuick(String name) {
    quick.add(name);
    return _done('quick', DateTime.utc(2026, 11, 24));
  }

  @override
  WorkoutSessionRecord startPlan(String planUuid) {
    started.add(planUuid);
    return _done('new', DateTime.utc(2026, 11, 24));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SeededWatch extends WatchLinkStateNotifier {
  _SeededWatch(this.initial);
  final WatchLinkState initial;
  @override
  WatchLinkState build() => initial;
}

void main() {
  late List<String> pushed;
  late _FakeActions actions;

  Future<void> show(
    WidgetTester tester, {
    Future<List<WorkoutPlanRecord>>? plans,
    Future<List<WorkoutSessionRecord>>? sessions,
    Future<List<WorkoutSessionRecord>> Function()? loadSessions,
    AsyncValue<ActiveWorkoutView?> unfinished = const AsyncData(null),
    bool settle = true,
    bool programsFail = false,
    double textScale = 1,
    Size size = const Size(390, 1600),
    HealthOverview? health,
    List<Override> overrides = const [],
    void Function()? onActiveBuilt,
  }) async {
    actions = _FakeActions();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    pushed = [];
    final router = GoRouter(
      initialLocation: '/today',
      routes: [
        GoRoute(
          path: '/today',
          builder: (_, _) => const Scaffold(body: TodayPage()),
        ),
        for (final path in [
          '/progress',
          '/train',
          '/train/workout',
          '/train/programs',
          '/train/programs/new',
          '/train/plans/:id/edit',
        ])
          GoRoute(
            path: path,
            builder: (_, state) {
              pushed.add(state.uri.path);
              return const Scaffold(body: Text('Train route'));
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
          localNowProvider.overrideWithValue(_now),
          if (onActiveBuilt == null)
            activeWorkoutProvider.overrideWithValue(unfinished)
          else
            activeWorkoutProvider.overrideWith((ref) {
              onActiveBuilt();
              return unfinished;
            }),
          workoutActionsProvider.overrideWithValue(actions),
          programRepositoryProvider.overrideWithValue(
            _Programs(fail: programsFail),
          ),
          trainLibraryProvider.overrideWith(
            (ref) async => WorkoutLibrarySnapshot(
              exercises: const [],
              plans: await (plans ?? Future.value(const [])),
            ),
          ),
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => WorkoutHistorySnapshot(
              sessions:
                  await (loadSessions?.call() ??
                      sessions ??
                      Future.value(const [])),
            ),
          ),
          fakeHealthSummary(
            FakeHealthSummaryController(
              health == null
                  ? const HealthNotConnected(
                      availability: HealthAvailability.available,
                      platform: HealthPlatformKind.appleHealth,
                    )
                  : HealthConnected(
                      readAt: _now,
                      platform: HealthPlatformKind.appleHealth,
                    ),
            ),
          ),
          accountAuthControllerProvider.overrideWithValue(auth),
          ...overrides,
          if (health != null) ...[
            fakeHealthOverview(FakeHealthOverviewController(health)),
            healthOwnerIdProvider.overrideWith((ref) => 'synthetic-owner'),
          ],
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          routerConfig: router,
        ),
      ),
    );
    settle ? await tester.pumpAndSettle() : await tester.pump();
  }

  testWidgets('without a paired watch Today shows nothing about it', (
    tester,
  ) async {
    await show(tester);
    expect(find.textContaining('watch'), findsNothing);
    expect(find.textContaining('Apple Watch'), findsNothing);
  });

  testWidgets('watch not installed puts its banner above the hero', (
    tester,
  ) async {
    await show(
      tester,
      overrides: [
        watchLinkStateProvider.overrideWith(
          () => _SeededWatch(
            const WatchLinkState(
              status: WatchNotInstalled(),
              device: WatchDeviceStatus(
                supported: true,
                paired: true,
                installed: false,
                reachable: false,
              ),
            ),
          ),
        ),
      ],
    );
    final banner = find.textContaining(
      "BeyondRep isn't on your watch yet",
      findRichText: true,
    );
    expect(banner, findsOneWidget);
    expect(
      tester.getTopLeft(banner).dy,
      lessThan(tester.getTopLeft(find.text('Start with a program')).dy),
    );
  });

  testWidgets('without a notice the hero sits 24 below the header', (
    tester,
  ) async {
    await show(tester);
    expect(
      tester.getRect(find.byType(NsActionCard)).top -
          tester.getRect(find.text('Tuesday, 24 November')).bottom,
      24,
    );
  });

  testWidgets('the watch banner has 24 above and 16 below', (tester) async {
    await show(
      tester,
      overrides: [
        watchLinkStateProvider.overrideWith(
          () => _SeededWatch(
            const WatchLinkState(
              status: WatchNotInstalled(),
              device: WatchDeviceStatus(
                supported: true,
                paired: true,
                installed: false,
                reachable: false,
              ),
            ),
          ),
        ),
      ],
    );
    final header = tester.getRect(find.text('Tuesday, 24 November'));
    final banner = tester.getRect(
      find.descendant(
        of: find.byType(WatchStatusBanner),
        matching: find.byType(InsightCard),
      ),
    );
    final hero = tester.getRect(find.byType(NsActionCard));
    expect(banner.top - header.bottom, 24);
    expect(hero.top - banner.bottom, 16);
  });

  testWidgets('a synced watch adds one quiet line at the bottom', (
    tester,
  ) async {
    await show(
      tester,
      overrides: [
        watchLinkStateProvider.overrideWith(
          () => _SeededWatch(
            WatchLinkState(
              status: WatchSynced(DateTime(2026, 11, 24, 10, 43)),
              device: const WatchDeviceStatus(
                supported: true,
                paired: true,
                installed: true,
                reachable: true,
              ),
            ),
          ),
        ),
      ],
    );
    final footer = find.text('Apple Watch · synced Today 10:43 AM');
    await tester.scrollUntilVisible(footer, 200);
    expect(footer, findsOneWidget);
    expect(
      tester.getTopLeft(footer).dy,
      greaterThan(tester.getTopLeft(find.text('This week')).dy),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('header shows the date as a quiet line and no demo label', (
    tester,
  ) async {
    await show(tester);
    expect(find.text('Tuesday, 24 November'), findsOneWidget);
    expect(find.text('TUESDAY · 24 NOV 2026'), findsNothing);
    expect(find.textContaining('FICTIONAL'), findsNothing);
    expect(find.textContaining('23 OCT'), findsNothing);
  });

  testWidgets('without a program the hero offers to pick one', (tester) async {
    await show(tester);
    expect(find.text('GET STARTED'), findsNothing);
    expect(find.text('Start with a program'), findsOneWidget);
    expect(
      find.text('A program gives you a workout each time you train.'),
      findsOneWidget,
    );
    expect(find.text('Build your own'), findsOneWidget);
    expect(find.text('Quick workout'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Pick a program'), findsOneWidget);
    semantics.dispose();
    await tester.tap(find.byTooltip('Pick a program'));
    await tester.pumpAndSettle();
    expect(pushed, ['/train/programs']);
  });

  testWidgets('without a program the hero offers to build your own', (
    tester,
  ) async {
    await show(tester);
    await tester.ensureVisible(find.text('Build your own'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Build your own'));
    await tester.pumpAndSettle();
    expect(pushed, ['/train/programs/new']);
  });

  testWidgets('without a program the hero starts a quick workout', (
    tester,
  ) async {
    await show(tester);
    expect(find.text('Go to Train'), findsNothing);
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    // The same name prompt Train uses.
    expect(find.text('Start an empty workout'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Synthetic quick');
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    expect(actions.quick, ['Synthetic quick']);
    expect(pushed, ['/train/workout']);
  });

  testWidgets('Today starts an activity with the same sheet as Train', (
    tester,
  ) async {
    await show(tester);
    final button = find.widgetWithText(OutlinedButton, 'Start activity');
    expect(button, findsOneWidget);
    // Under the hero, above Health.
    expect(
      tester.getTopLeft(button).dy,
      greaterThan(tester.getBottomLeft(find.byType(NsActionCard)).dy),
    );
    expect(
      tester.getTopLeft(button).dy,
      lessThan(tester.getTopLeft(find.text('Health')).dy),
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    for (final label in ['Walk', 'Run', 'Cycle', 'Hike', 'Swim', 'Sport']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('no Start activity while a workout is unfinished', (
    tester,
  ) async {
    await show(
      tester,
      unfinished: AsyncData(
        ActiveWorkoutView(
          WorkoutSessionRecord(
            uuid: 'open',
            name: 'Morning lift',
            status: WorkoutStatus.paused,
            startedAtUtc: DateTime.utc(2026, 11, 24, 7),
            originalOffsetMinutes: 0,
            revision: 2,
          ),
          const WorkoutRecoveryCheckpoint(
            sessionUuid: 'open',
            checkpointRevision: 1,
          ),
        ),
      ),
    );
    expect(find.text('Start activity'), findsNothing);
  });

  testWidgets('no Start activity while recovery needs attention', (
    tester,
  ) async {
    await show(
      tester,
      unfinished: AsyncError(StateError('checkpoint'), StackTrace.empty),
    );
    expect(find.text('Start activity'), findsNothing);
  });

  testWidgets('a program list that cannot load is not "Start with a program"', (
    tester,
  ) async {
    await show(tester, programsFail: true);
    expect(
      find.text(
        "Couldn't load your program. Your local workouts were not changed.",
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.text('Start with a program'), findsNothing);
    expect(find.text('Pick a program'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('saved workouts outside a program never appear on Today', (
    tester,
  ) async {
    await show(
      tester,
      plans: Future.value([_plan('a', 'Push day', 2), _plan('b', 'Legs', 5)]),
      sessions: Future.value([
        _done('1', DateTime.utc(2026, 11, 20, 9), plan: 'b'),
      ]),
    );
    expect(find.text('Start with a program'), findsOneWidget);
    expect(find.text('Push day'), findsNothing);
    expect(find.text('Legs'), findsNothing);
    expect(find.text('NEXT UP'), findsNothing);
    expect(find.text('Start workout'), findsNothing);
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('an unfinished workout is offered for resume first', (
    tester,
  ) async {
    await show(
      tester,
      plans: Future.value([_plan('a', 'Push day', 2)]),
      unfinished: AsyncData(
        ActiveWorkoutView(
          WorkoutSessionRecord(
            uuid: 'open',
            name: 'Morning lift',
            status: WorkoutStatus.paused,
            startedAtUtc: DateTime.utc(2026, 11, 24, 7),
            originalOffsetMinutes: 0,
            revision: 2,
          ),
          const WorkoutRecoveryCheckpoint(
            sessionUuid: 'open',
            checkpointRevision: 1,
          ),
        ),
      ),
    );
    expect(find.text('UNFINISHED WORKOUT'), findsNothing);
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Morning lift'), findsOneWidget);
    expect(
      find.text('Saved on this device. Pick up where you left off.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.fitness_center), findsOneWidget);
    expect(find.byIcon(Icons.directions_run), findsNothing);
    expect(find.text('Start workout'), findsNothing);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Resume Morning lift'), findsOneWidget);
    semantics.dispose();
    await tester.tap(find.byTooltip('Resume Morning lift'));
    await tester.pumpAndSettle();
    expect(actions.started, isEmpty);
    expect(pushed, ['/train/workout']);
  });

  testWidgets('recovery failure retries in place', (tester) async {
    var builds = 0;
    await show(
      tester,
      plans: Future.value([_plan('a', 'Push day', 2)]),
      unfinished: AsyncError(StateError('checkpoint'), StackTrace.empty),
      onActiveBuilt: () => builds++,
    );
    final before = builds;
    expect(
      find.text(
        "Couldn't recover your unfinished workout. No local data was deleted.",
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.text('Start workout'), findsNothing);
    expect(find.text('Open Train'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(builds, greaterThan(before));
    expect(actions.started, isEmpty);
    expect(pushed, isEmpty);
  });

  testWidgets('no demo energy check-in is shown', (tester) async {
    await show(tester);
    expect(find.text('Energy check-in'), findsNothing);
  });

  testWidgets('this week counts real finished workouts', (tester) async {
    await show(
      tester,
      sessions: Future.value([
        _done('sun', DateTime.utc(2026, 11, 22, 9)),
        _done('tue', DateTime.utc(2026, 11, 24, 9)),
        _done('last-week', DateTime.utc(2026, 11, 19, 9)),
      ]),
    );
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Workouts'), findsOneWidget);
    expect(find.text('Time'), findsOneWidget);
    expect(find.text('1h 20m'), findsOneWidget);
    expect(find.textContaining('planned sessions'), findsNothing);
    expect(find.textContaining('Sunday to Saturday'), findsNothing);
    // The card reads as one node: each day says whether it was trained.
    expect(
      find.bySemanticsLabel(
        RegExp('Sunday, trained\nMonday\nTuesday, today, trained\nWednesday'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('while history loads the week values read Loading', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await show(
      tester,
      sessions: Completer<List<WorkoutSessionRecord>>().future,
      settle: false,
    );
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('Loading')), findsWidgets);
    expect(find.bySemanticsLabel('No data'), findsNothing);
    handle.dispose();
  });

  testWidgets('week values use the training and time colours', (tester) async {
    await show(
      tester,
      sessions: Future.value([_done('tue', DateTime.utc(2026, 11, 24, 9))]),
    );
    final theme = BeyondRepTheme.build(Brightness.dark);
    Color colourOf(String text) {
      final rich = tester.widget<RichText>(
        find.descendant(
          of: find.byType(NsMetricValue),
          matching: find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == text,
          ),
        ),
      );
      final outer = (rich.text as TextSpan).children!.first as TextSpan;
      return outer.children!.first.style!.color!;
    }

    expect(colourOf('1'), theme.metricColor(NsMetric.training));
    expect(colourOf('40m'), theme.metricColor(NsMetric.time));
  });

  testWidgets('a trained day dot is filled with the training colour', (
    tester,
  ) async {
    await show(
      tester,
      sessions: Future.value([_done('tue', DateTime.utc(2026, 11, 24, 9))]),
    );
    final training = BeyondRepTheme.build(Brightness.dark)
        .metricColor(NsMetric.training);
    final dots = tester
        .widgetList<Container>(find.byType(Container))
        .where(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).shape == BoxShape.circle &&
              (c.decoration as BoxDecoration).color == training,
        );
    expect(dots, hasLength(1));
  });

  testWidgets('tapping the week card opens Progress', (tester) async {
    await show(tester);
    await tester.tap(find.text('This week'));
    await tester.pumpAndSettle();
    expect(pushed, ['/progress']);
  });

  testWidgets('a history that cannot load offers Try again', (tester) async {
    var reads = 0;
    await show(
      tester,
      loadSessions: () async {
        reads++;
        throw StateError('history');
      },
    );
    expect(
      find.text("Couldn't load finished workouts.", findRichText: true),
      findsOneWidget,
    );
    final before = reads;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(reads, greaterThan(before));
  });

  testWidgets('an empty week shows no workouts and zero time', (tester) async {
    await show(tester);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('0m'), findsOneWidget);
  });

  testWidgets('an unfinished activity shows the run icon', (tester) async {
    await show(
      tester,
      unfinished: AsyncData(
        ActiveWorkoutView(
          WorkoutSessionRecord(
            uuid: 'run',
            name: 'Morning run',
            status: WorkoutStatus.inProgress,
            startedAtUtc: DateTime.utc(2026, 11, 24, 7),
            originalOffsetMinutes: 0,
            revision: 2,
            activity: const ActivitySummary(
              kind: ActivityKind.run,
              indoor: false,
            ),
          ),
          const WorkoutRecoveryCheckpoint(
            sessionUuid: 'run',
            checkpointRevision: 1,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.directions_run), findsWidgets);
    expect(find.text('Morning run'), findsOneWidget);
    expect(
      find.text('Saved on this device. Time keeps counting.'),
      findsOneWidget,
    );
  });

  testWidgets('day dots: untrained is outlined, today has a 2 px ring', (
    tester,
  ) async {
    await show(
      tester,
      sessions: Future.value([_done('mon', DateTime.utc(2026, 11, 23, 9))]),
    );
    final theme = BeyondRepTheme.build(Brightness.dark);
    BoxDecoration decoOf(Container c) => c.decoration! as BoxDecoration;
    final containers = tester
        .widgetList<Container>(find.byType(Container))
        .where((c) => c.decoration is BoxDecoration)
        .map(decoOf)
        .where((d) => d.shape == BoxShape.circle)
        .toList();
    final untrained = containers.where(
      (d) =>
          d.color == null &&
          d.border != null &&
          (d.border! as Border).top.color == theme.colorScheme.outline,
    );
    // Seven days: one trained (filled), six untrained outlines.
    expect(untrained, hasLength(6));
    final rings = containers.where(
      (d) =>
          d.color == null &&
          d.border != null &&
          (d.border! as Border).top.color == theme.colorScheme.onSurface &&
          (d.border! as Border).top.width == 2,
    );
    expect(rings, hasLength(1));
  });

  for (final size in [const Size(390, 844), const Size(320, 640)]) {
    for (final scenario in ['none', 'health', 'unfinished']) {
      testWidgets('2x text ${size.width.toInt()} dp: $scenario no overflow', (
        tester,
      ) async {
        await show(
          tester,
          textScale: 2,
          size: size,
          health: scenario == 'health' ? overview() : null,
          unfinished: scenario == 'unfinished'
              ? AsyncData(
                  ActiveWorkoutView(
                    WorkoutSessionRecord(
                      uuid: 'open',
                      name: 'Morning lift',
                      status: WorkoutStatus.paused,
                      startedAtUtc: DateTime.utc(2026, 11, 24, 7),
                      originalOffsetMinutes: 0,
                      revision: 2,
                    ),
                    const WorkoutRecoveryCheckpoint(
                      sessionUuid: 'open',
                      checkpointRevision: 1,
                    ),
                  ),
                )
              : const AsyncData(null),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
