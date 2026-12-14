import 'dart:io';

import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/program_swaps.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_test/flutter_test.dart';

import 'swap_test_support.dart';

const _press = 'builtin.v1.synthetic-press';
const _fly = 'builtin.v1.synthetic-fly';

final _notEditable = isA<StateError>().having(
  (e) => e.message,
  'message',
  'Workout is not editable',
);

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

  test('adding an exercise after removing the first keeps the order', () {
    final planUuid = importSwapProgram(programs, [_press, _fly]);
    final session = engine.startWorkout(
      sessionUuid: SecureUuidFactory().newId(),
      planUuid: planUuid,
      startedAtUtc: DateTime.now().toUtc(),
      originalOffsetMinutes: 0,
    );
    actions.removeExercise(session, session.exercises.first);
    final removed = repository.getSession(session.uuid)!;
    final third = library.listExercises().firstWhere((e) => e.uuid == _press);
    actions.addExercise(removed, third);
    final after = repository.getSession(session.uuid)!;
    final ordered = [...after.exercises]
      ..sort((a, b) => a.position.compareTo(b.position));
    expect([for (final e in ordered) e.definitionUuid], [_fly, _press]);
    expect(ordered.map((e) => e.position).toSet(), hasLength(2));
  });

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
    library.materializeCatalogExercise(
      id: _press,
      name: 'Press',
      muscleGroup: 'Chest',
      equipment: 'Barbell',
      category: 'Push',
      mode: 'reps_load',
      release: 4,
      primaryMuscles: const ['chest'],
      secondaryMuscles: const [],
    );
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
      throwsA(_notEditable),
    );
  });

  test('a finished session cannot swap', () {
    final session = startDay();
    final done = engine.finishWorkout(
      session.uuid,
      expectedRevision: session.revision,
      finishedAtUtc: DateTime.now().toUtc(),
    );
    expect(
      () => actions.swapExercise(
        done,
        done.exercises.single,
        swapChoice(_fly),
        4,
      ),
      throwsA(_notEditable),
    );
    expect(
      repository.getSession(session.uuid)!.exercises.single.definitionUuid,
      _press,
    );
  });

  void archiveDefinition(String uuid) {
    final box = store.box<ExerciseDefinitionEntity>();
    final row = box.getAll().firstWhere((e) => e.uuid == uuid);
    row.archivedAtMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    box.put(row);
  }

  test('an exercise whose definition is archived can still be swapped', () {
    final session = startDay();
    archiveDefinition(_press);
    actions.swapExercise(
      session,
      session.exercises.single,
      swapChoice(_fly),
      4,
    );
    expect(
      repository.getSession(session.uuid)!.exercises.single.definitionUuid,
      _fly,
    );
  });

  test('programSwaps names an archived definition', () {
    final session = startDay();
    actions.swapExercise(
      session,
      session.exercises.single,
      swapChoice(_fly),
      4,
    );
    archiveDefinition(_press);
    final swaps = actions.programSwaps(repository.getSession(session.uuid)!);
    expect(swaps.single.fromName, 'Name of $_press');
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

  test('keepSwapsInProgram leaves a row the user edited meanwhile', () {
    final session = startDay();
    actions.swapExercise(
      session,
      session.exercises.single,
      swapChoice(_fly),
      4,
    );
    final after = repository.getSession(session.uuid)!;
    final swaps = actions.programSwaps(after);
    library.materializeCatalogExercise(
      id: 'builtin.v1.synthetic-third',
      name: 'Third',
      muscleGroup: 'Chest',
      equipment: 'Cable',
      category: 'Push',
      mode: 'reps_load',
      release: 4,
      primaryMuscles: const ['chest'],
      secondaryMuscles: const [],
    );
    final plan = library.getPlan(after.planUuid!)!;
    final row = plan.exercises.single;
    library.savePlan(
      uuid: plan.uuid,
      name: plan.name,
      description: plan.description,
      exercises: [
        PlanExerciseRecord(
          uuid: row.uuid,
          exerciseUuid: 'builtin.v1.synthetic-third',
          position: row.position,
          targetSets: row.targetSets,
          targetRepsMin: row.targetRepsMin,
          targetRepsMax: row.targetRepsMax,
          restSeconds: row.restSeconds,
        ),
      ],
      expectedUpdatedAtMs: plan.updatedAtMs,
    );
    expect(actions.keepSwapsInProgram(after, swaps), 0);
    expect(
      library.getPlan(after.planUuid!)!.exercises.single.exerciseUuid,
      'builtin.v1.synthetic-third',
    );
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

  group('programSwaps after a reorder', () {
    const alt = 'builtin.v1.synthetic-alt';

    /// Records the first set of the exercise defined by [definition] and
    /// returns the session as stored.
    WorkoutSessionRecord recordFirstSet(String sessionUuid, String definition) {
      final session = repository.getSession(sessionUuid)!;
      final exercise = session.exercises.lastWhere(
        (e) => e.definitionUuid == definition,
      );
      final set = session.sets.firstWhere(
        (s) => s.exerciseUuid == exercise.uuid,
      );
      repository.saveSet(
        sessionUuid: sessionUuid,
        expectedRevision: session.revision,
        set: WorkoutSetRecord(
          uuid: set.uuid,
          exerciseUuid: set.exerciseUuid,
          position: set.position,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.completed,
          reps: 5,
          loadGrams: 60000,
          completedAtUtc: DateTime.now().toUtc(),
        ),
      );
      return repository.getSession(sessionUuid)!;
    }

    /// Records a set on the latest [from] exercise, then swaps it for [to].
    WorkoutSessionRecord swapAfterSet(
      String sessionUuid,
      String from,
      String to,
    ) {
      final session = recordFirstSet(sessionUuid, from);
      actions.swapExercise(
        session,
        session.exercises.lastWhere((e) => e.definitionUuid == from),
        swapChoice(to),
        4,
      );
      return repository.getSession(sessionUuid)!;
    }

    /// Stores the session's exercises in [order], given as indexes into the
    /// current order.
    WorkoutSessionRecord reorder(
      WorkoutSessionRecord session,
      List<int> order,
    ) {
      actions.reorderExercises(session, [
        for (final i in order) session.exercises[i].uuid,
      ]);
      return repository.getSession(session.uuid)!;
    }

    test('a swap after a recorded set is still offered', () {
      final started = startDay();
      final swapped = swapAfterSet(started.uuid, _press, _fly);
      expect(swapped.exercises.map((e) => e.definitionUuid), [_press, _fly]);
      final after = reorder(swapped, [1, 0]);
      expect(after.exercises.map((e) => e.definitionUuid), [_fly, _press]);
      final swaps = actions.programSwaps(after);
      expect(swaps.single.toDefinitionUuid, _fly);
      expect(swaps.single.fromName, 'Name of $_press');
    });

    test('the latest of a chain is offered after moving it up (A to C)', () {
      final started = startDay();
      swapAfterSet(started.uuid, _press, _fly);
      final chain = swapAfterSet(started.uuid, _fly, alt);
      expect(chain.exercises.map((e) => e.definitionUuid), [_press, _fly, alt]);
      final after = reorder(chain, [0, 2, 1]);
      expect(after.exercises.map((e) => e.definitionUuid), [_press, alt, _fly]);
      expect(actions.programSwaps(after).map((e) => e.toDefinitionUuid), [alt]);
    });

    test('swapping back and then reordering offers nothing', () {
      final started = startDay();
      swapAfterSet(started.uuid, _press, _fly);
      final back = swapAfterSet(started.uuid, _fly, _press);
      expect(back.exercises.map((e) => e.definitionUuid), [
        _press,
        _fly,
        _press,
      ]);
      expect(back.exercises.last.swappedFromDefinitionUuid, isNull);
      expect(actions.programSwaps(back), isEmpty);
      final after = reorder(back, [0, 2, 1]);
      expect(after.exercises.map((e) => e.definitionUuid), [
        _press,
        _press,
        _fly,
      ]);
      expect(actions.programSwaps(after), isEmpty);
    });
  });
}
