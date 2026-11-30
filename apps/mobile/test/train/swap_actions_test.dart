import 'dart:io';

import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/program_swaps.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_test/flutter_test.dart';

import 'swap_test_support.dart';

const _press = 'builtin.v1.synthetic-press';
const _fly = 'builtin.v1.synthetic-fly';

void main() {
  late Directory directory;
  late Store store;
  late RepositoryWorkoutActions actions;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutRepository repository;
  late ObjectBoxWorkoutLibraryRepository library;
  late ObjectBoxProgramRepository programs;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-swap-act-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    engine = ObjectBoxLiveWorkoutEngine(store);
    repository = ObjectBoxWorkoutRepository(store);
    library = ObjectBoxWorkoutLibraryRepository(store);
    programs = ObjectBoxProgramRepository(store);
    actions = RepositoryWorkoutActions(
      engine,
      repository,
      library,
      SecureUuidFactory(),
      programs: programs,
    );
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  /// A program day session whose exercises carry their plan row uuids.
  WorkoutSessionRecord startDay() {
    final planUuid = importSwapProgram(programs, [_press]);
    return engine.startWorkout(
      sessionUuid: SecureUuidFactory().newId(),
      planUuid: planUuid,
      startedAtUtc: DateTime.now().toUtc(),
      originalOffsetMinutes: 0,
    );
  }

  test('swaps an exercise for a same-mode choice', () {
    final session = startDay();
    final current = session.exercises.single;
    actions.swapExercise(session, current, swapChoice(_fly), 4);
    final after = repository.getSession(session.uuid)!;
    final next = after.exercises.single;
    expect(next.definitionUuid, _fly);
    expect(next.swappedFromDefinitionUuid, _press);
    expect(next.planExerciseUuid, current.planExerciseUuid);
    expect(after.sets.every((s) => s.exerciseUuid == next.uuid), isTrue);
  });

  test('a choice with another input mode throws and changes nothing', () {
    final session = startDay();
    expect(
      () => actions.swapExercise(
        session,
        session.exercises.single,
        swapChoice(_fly, mode: 'duration'),
        4,
      ),
      throwsStateError,
    );
    expect(
      repository.getSession(session.uuid)!.exercises.single.definitionUuid,
      _press,
    );
  });

  test('an activity session cannot swap', () {
    final session = actions.startActivity(ActivityKind.run, indoor: true);
    expect(
      () => actions.swapExercise(
        session,
        const WorkoutExerciseRecord(
          uuid: 'x',
          sessionUuid: 's',
          nameSnapshot: 'x',
          position: 0,
          definitionUuid: _press,
        ),
        swapChoice(_fly),
        4,
      ),
      throwsStateError,
    );
  });

  test('programSwaps lists the swap and keepSwapsInProgram applies it', () {
    final session = startDay();
    expect(actions.programSwaps(session), isEmpty);
    actions.swapExercise(
      session,
      session.exercises.single,
      swapChoice(_fly),
      4,
    );
    final after = repository.getSession(session.uuid)!;
    final swaps = actions.programSwaps(after);
    expect(swaps.single.toDefinitionUuid, _fly);
    expect(swaps.single.fromName, 'Name of $_press');
    expect(actions.keepSwapsInProgram(after, swaps), 1);
    final plan = library.getPlan(after.planUuid!)!;
    expect(plan.exercises.single.exerciseUuid, _fly);
    // The row now uses the new exercise, so nothing is left to offer.
    expect(actions.programSwaps(after), isEmpty);
  });

  test('keepSwapsInProgram returns 0 when the workout is gone or changed', () {
    final session = startDay();
    actions.swapExercise(
      session,
      session.exercises.single,
      swapChoice(_fly),
      4,
    );
    final after = repository.getSession(session.uuid)!;
    final swaps = actions.programSwaps(after);
    final plan = library.getPlan(after.planUuid!)!;
    library.archivePlan(plan.uuid, expectedUpdatedAtMs: plan.updatedAtMs);
    expect(actions.keepSwapsInProgram(after, swaps), 0);
    const ghost = [
      ProgramSwap(
        planExerciseUuid: 'no-row',
        fromName: 'a',
        toName: 'b',
        toDefinitionUuid: _fly,
      ),
    ];
    expect(actions.keepSwapsInProgram(after, ghost), 0);
    final quick = WorkoutSessionRecord(
      uuid: 'q',
      name: 'Quick',
      status: WorkoutStatus.inProgress,
      startedAtUtc: DateTime.utc(2026, 11, 30),
      originalOffsetMinutes: 0,
      revision: 1,
    );
    expect(actions.keepSwapsInProgram(quick, swaps), 0);
  });
}
