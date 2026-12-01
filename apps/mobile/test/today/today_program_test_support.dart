import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/app/beyondrep_app.dart';
import 'package:beyondrep/features/account/account_auth_controller.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/today/today_page.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/train_library_state.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';

import '../support/fake_account_auth.dart';
import '../support/fake_health_summary.dart';

// Wednesday 25 Nov 2026.
final programWednesday = DateTime(2026, 11, 25, 10);

WorkoutPlanRecord programPlan(String id, String name, int exercises) =>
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

/// A routine of push (3 exercises), pull (2) and legs (4). [next] is the
/// Next workout, or none for an empty routine.
ProgramRoutineView programRoutineFixture({
  List<String> routine = const ['push', 'pull', 'legs'],
  String? next = 'pull',
}) {
  final library = {
    'push': programPlan('push', 'Push day', 3),
    'pull': programPlan('pull', 'Pull day', 2),
    'legs': programPlan('legs', 'Leg day', 4),
  };
  return ProgramRoutineView(
    program: TrainingProgramRecord(
      uuid: 'prog',
      name: 'Synthetic program',
      description: '',
      sourceId: 'prog.x',
      sourceRelease: 4,
      isActive: true,
      updatedAtMs: 0,
      routine: routine,
    ),
    plans: [for (final id in routine) library[id]!],
    nextPlanUuid: routine.isEmpty ? null : next,
  );
}

/// A library holding only the exercise the plan fixtures use ('squat'), as
/// the store would, so Today counts exercises the way Train does.
class SquatOnlyLibrary implements WorkoutLibraryRepository {
  @override
  List<ExerciseRecord> listExercises({bool includeArchived = false}) => const [
    ExerciseRecord(
      uuid: 'squat',
      name: 'Squat',
      muscleGroup: 'legs',
      equipment: 'barbell',
      movementCategory: 'squat',
      inputMode: 'weight_reps',
      isBuiltIn: true,
      updatedAtMs: 0,
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final squatOnlyLibraryOverride = workoutLibraryRepositoryProvider
    .overrideWithValue(SquatOnlyLibrary());

class ProgramStartCall {
  ProgramStartCall(this.programUuid, this.planUuid);
  final String programUuid;
  final String planUuid;
}

class FakeProgramActions implements WorkoutActions {
  final calls = <ProgramStartCall>[];
  Object? failWith;

  @override
  WorkoutSessionRecord startProgramWorkout({
    required String programUuid,
    required String planUuid,
    DateTime? now,
  }) {
    if (failWith != null) throw failWith!;
    calls.add(ProgramStartCall(programUuid, planUuid));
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

/// Pumps Today with the program card on a fixed [routine], at any size.
/// [shell] wraps it in the app's adaptive shell (tab bar or rail).
Future<FakeProgramActions> pumpTodayProgram(
  WidgetTester tester, {
  ProgramRoutineView? routine,
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
  double textScale = 1,
  bool shell = false,
}) async {
  final actions = FakeProgramActions();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/today',
    routes: [
      GoRoute(
        path: '/today',
        builder: (_, _) => shell
            ? AdaptiveShell(location: '/today', child: const TodayPage())
            : const Scaffold(body: TodayPage()),
      ),
      for (final path in [
        '/train',
        '/health',
        '/train/workout',
        '/train/programs/:uuid/edit',
      ])
        GoRoute(
          path: path,
          builder: (_, _) => const Scaffold(body: Text('Route')),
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
        activeWorkoutProvider.overrideWithValue(const AsyncData(null)),
        workoutActionsProvider.overrideWithValue(actions),
        programRoutineProvider.overrideWith((ref) => routine),
        squatOnlyLibraryOverride,
        programsLoadFailedProvider.overrideWithValue(false),
        trainLibraryProvider.overrideWith(
          (ref) async => const WorkoutLibrarySnapshot(exercises: [], plans: []),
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
  return actions;
}
