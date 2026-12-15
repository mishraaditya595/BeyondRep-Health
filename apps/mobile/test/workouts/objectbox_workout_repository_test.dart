// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_repository.dart';
import 'package:beyondrep/objectbox.g.dart';

void main() {
  late Directory directory;
  late Store store;
  late ObjectBoxWorkoutRepository repository;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-objectbox-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    repository = ObjectBoxWorkoutRepository(store);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  WorkoutSetRecord makeSet({
    String uuid = 'set-1',
    String exerciseId = 'exercise-1',
    int reps = 5,
    int? grams = 80000,
    int position = 0,
    WorkoutSetStatus status = WorkoutSetStatus.completed,
    DateTime? completedAtUtc,
  }) => WorkoutSetRecord(
    uuid: uuid,
    exerciseUuid: exerciseId,
    position: position,
    kind: WorkoutSetKind.working,
    status: status,
    reps: reps,
    loadGrams: grams,
    inputUnit: LoadUnit.kg,
    completedAtUtc: completedAtUtc ?? DateTime.utc(2026, 10, 24, 10),
  );

  WorkoutSessionRecord start({
    String id = 'session-1',
    String exerciseId = 'exercise-1',
    bool withDefinition = false,
  }) {
    repository.createSession(
      uuid: id,
      name: 'Morning strength',
      startedAtUtc: DateTime.utc(2026, 10, 24, 9),
      originalOffsetMinutes: 330,
    );
    repository.addExercise(
      WorkoutExerciseRecord(
        uuid: exerciseId,
        sessionUuid: id,
        nameSnapshot: 'Bench press',
        position: 0,
        definitionUuid: withDefinition ? exerciseId : null,
      ),
    );
    return repository.getSession(id)!;
  }

  test(
    'weighted exercise requires a positive load at the persistence boundary',
    () {
      final active = start(
        id: 'weighted-session',
        exerciseId: 'weighted-exercise',
        withDefinition: true,
      );
      store.box<ExerciseDefinitionEntity>().put(
        ExerciseDefinitionEntity(
          uuid: 'weighted-exercise',
          name: 'Bench press',
          inputMode: 'reps_load',
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      WorkoutSetRecord set({int? grams}) => WorkoutSetRecord(
        uuid: 'weighted-set',
        exerciseUuid: 'weighted-exercise',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: 8,
        loadGrams: grams,
        completedAtUtc: DateTime.utc(2026, 10, 24, 10),
      );
      expect(
        () => repository.saveSet(
          sessionUuid: active.uuid,
          set: set(),
          expectedRevision: active.revision,
        ),
        throwsArgumentError,
      );
      expect(
        () => repository.saveSet(
          sessionUuid: active.uuid,
          set: set(grams: 0),
          expectedRevision: active.revision,
        ),
        throwsArgumentError,
      );
      repository.saveSet(
        sessionUuid: active.uuid,
        set: set(grams: 60000),
        expectedRevision: active.revision,
      );
      expect(repository.getSession(active.uuid)!.sets.single.loadGrams, 60000);
    },
  );

  test('bodyweight rep exercise remains valid without added load', () {
    final active = start(
      id: 'bodyweight-session',
      exerciseId: 'bodyweight-exercise',
      withDefinition: true,
    );
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: 'bodyweight-exercise',
        name: 'Push-up',
        equipment: 'Bodyweight',
        inputMode: 'reps_load',
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
    final bodyweight = WorkoutSetRecord(
      uuid: 'bodyweight-set',
      exerciseUuid: 'bodyweight-exercise',
      position: 0,
      kind: WorkoutSetKind.working,
      status: WorkoutSetStatus.completed,
      reps: 12,
      completedAtUtc: DateTime.utc(2026, 10, 24, 10),
    );
    repository.saveSet(
      sessionUuid: active.uuid,
      set: bodyweight,
      expectedRevision: active.revision,
    );
    expect(repository.getSession(active.uuid)!.sets.single.loadGrams, isNull);
  });

  test('timed exercise remains valid without external load', () {
    final active = start(
      id: 'timed-session',
      exerciseId: 'timed-exercise',
      withDefinition: true,
    );
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: 'timed-exercise',
        name: 'Plank',
        inputMode: 'duration',
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
    final timed = WorkoutSetRecord(
      uuid: 'timed-set',
      exerciseUuid: 'timed-exercise',
      position: 0,
      kind: WorkoutSetKind.working,
      status: WorkoutSetStatus.completed,
      durationSeconds: 45,
      completedAtUtc: DateTime.utc(2026, 10, 24, 10),
    );
    repository.saveSet(
      sessionUuid: active.uuid,
      set: timed,
      expectedRevision: active.revision,
    );
    expect(repository.getSession(active.uuid)!.sets.single.loadGrams, isNull);
  });

  test('drops survive a reopen and a change in drops is a real edit', () {
    final first = start();
    WorkoutSetRecord withDrops(List<SetDrop> drops) => WorkoutSetRecord(
      uuid: 'set-1',
      exerciseUuid: 'exercise-1',
      position: 0,
      kind: WorkoutSetKind.working,
      status: WorkoutSetStatus.completed,
      reps: 6,
      loadGrams: 60000,
      completedAtUtc: DateTime.utc(2026, 10, 24, 10),
      drops: drops,
    );
    repository.saveSet(
      sessionUuid: first.uuid,
      set: withDrops(const []),
      expectedRevision: first.revision,
    );
    final rev = repository.getSession('session-1')!.revision;
    repository.saveSet(
      sessionUuid: first.uuid,
      set: withDrops(const [SetDrop(loadGrams: 50000, reps: 4)]),
      expectedRevision: rev,
    );
    expect(repository.getSession('session-1')!.revision, rev + 1);
    store.close();
    store = Store(getObjectBoxModel(), directory: directory.path);
    repository = ObjectBoxWorkoutRepository(store);
    expect(repository.getSession('session-1')!.sets.single.drops, const [
      SetDrop(loadGrams: 50000, reps: 4),
    ]);
  });

  test(
    'native DB reopens with all acknowledged sets, nulls and units intact',
    () {
      final first = start();
      final nullable = WorkoutSetRecord(
        uuid: 'set-1',
        exerciseUuid: 'exercise-1',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.planned,
        inputUnit: LoadUnit.lb,
      );
      repository.saveSet(
        sessionUuid: first.uuid,
        set: nullable,
        expectedRevision: first.revision,
      );
      final revision = repository.getSession('session-1')!.revision;
      store.close();
      store = Store(getObjectBoxModel(), directory: directory.path);
      repository = ObjectBoxWorkoutRepository(store);

      final restored = repository.getSession('session-1')!;
      expect(restored.startedAtUtc, DateTime.utc(2026, 10, 24, 9));
      expect(restored.originalOffsetMinutes, 330);
      expect(restored.revision, revision);
      expect(restored.exercises.single.nameSnapshot, 'Bench press');
      final set = restored.sets.single;
      expect(set.reps, isNull);
      expect(set.loadGrams, isNull);
      expect(set.rpe, isNull);
      expect(set.completedAtUtc, isNull);
      expect(set.inputUnit, LoadUnit.lb);
      expect(set.status, WorkoutSetStatus.planned);
    },
  );

  test('identical save retry is a no-op and stale edit cannot overwrite newer reps', () {
    final active = start();
    final first = makeSet();
    repository.saveSet(
      sessionUuid: active.uuid,
      set: first,
      expectedRevision: active.revision,
    );
    final nextRev = repository.getSession(active.uuid)!.revision;
    repository.saveSet(
      sessionUuid: active.uuid,
      set: first,
      expectedRevision: active.revision,
    );
    expect(repository.getSession(active.uuid)!.revision, nextRev);

    final revised = makeSet(reps: 6);
    repository.saveSet(
      sessionUuid: active.uuid,
      set: revised,
      expectedRevision: nextRev,
    );
    final savedRev = repository.getSession(active.uuid)!.revision;
    expect(
      () => repository.saveSet(
        sessionUuid: active.uuid,
        set: makeSet(reps: 5),
        expectedRevision: nextRev,
      ),
      throwsA(isA<WorkoutRevisionConflict>()),
    );
    final finalState = repository.getSession(active.uuid)!;
    expect(finalState.sets.single.reps, 6);
    expect(finalState.revision, savedRev);
  });

  test('missing checkpoint rolls back set insert and session revision', () {
    final active = start();
    final state = store.box<WorkoutSessionStateEntity>();
    final checkpoint = state.getAll().single;
    state.remove(checkpoint.id);
    expect(
      () => repository.saveSet(
        sessionUuid: active.uuid,
        set: makeSet(),
        expectedRevision: active.revision,
      ),
      throwsStateError,
    );
    expect(store.box<WorkoutSetEntity>().count(), 0);
    expect(repository.getSession(active.uuid)!.revision, active.revision);
  });

  test(
    'foreign exercise, occupied positions and invalid input do not write',
    () {
      final first = start();
      // With the single-active invariant, finish A before starting B.
      repository.finishSession(
        first.uuid,
        expectedRevision: first.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 24, 10),
      );
      final second = start(id: 'session-2', exerciseId: 'exercise-2');
      expect(
        () => repository.saveSet(
          sessionUuid: second.uuid,
          set: makeSet(exerciseId: 'exercise-1'),
          expectedRevision: second.revision,
        ),
        throwsStateError,
      );
      expect(
        () => repository.addExercise(
          const WorkoutExerciseRecord(
            uuid: 'exercise-3',
            sessionUuid: 'session-2',
            nameSnapshot: 'Another press',
            position: 0,
          ),
        ),
        throwsStateError,
      );
      expect(
        () => repository.saveSet(
          sessionUuid: second.uuid,
          set: makeSet(reps: -1, exerciseId: 'exercise-2'),
          expectedRevision: second.revision,
        ),
        throwsArgumentError,
      );
      expect(repository.getSession(first.uuid)!.sets, isEmpty);
      expect(repository.getSession(second.uuid)!.sets, isEmpty);
    },
  );

  test('position collision is rejected for distinct set UUIDs', () {
    final active = start();
    repository.saveSet(
      sessionUuid: active.uuid,
      set: makeSet(),
      expectedRevision: active.revision,
    );
    final next = repository.getSession(active.uuid)!;
    expect(
      () => repository.saveSet(
        sessionUuid: active.uuid,
        set: makeSet(uuid: 'set-2'),
        expectedRevision: next.revision,
      ),
      throwsStateError,
    );
    expect(repository.getSession(active.uuid)!.sets, hasLength(1));
  });

  test('create/exercise repeats are idempotent, stale finish is rejected', () {
    final first = start();
    final originalRevision = first.revision;
    repository.createSession(
      uuid: first.uuid,
      name: first.name,
      startedAtUtc: first.startedAtUtc,
      originalOffsetMinutes: first.originalOffsetMinutes,
    );
    repository.addExercise(
      const WorkoutExerciseRecord(
        uuid: 'exercise-1',
        sessionUuid: 'session-1',
        nameSnapshot: 'Bench press',
        position: 0,
      ),
    );
    expect(repository.getSession(first.uuid)!.revision, originalRevision);
    final finishedAt = DateTime.utc(2026, 10, 24, 11);
    repository.finishSession(
      first.uuid,
      expectedRevision: originalRevision,
      finishedAtUtc: finishedAt,
    );
    final completeRev = repository.getSession(first.uuid)!.revision;
    expect(
      () => repository.finishSession(
        first.uuid,
        expectedRevision: originalRevision,
        finishedAtUtc: finishedAt,
      ),
      throwsA(isA<WorkoutRevisionConflict>()),
    );
    expect(repository.getSession(first.uuid)!.revision, completeRev);
    expect(repository.getSession(first.uuid)!.status, WorkoutStatus.completed);
    expect(
      () => repository.saveSet(
        sessionUuid: first.uuid,
        set: makeSet(),
        expectedRevision: completeRev,
      ),
      throwsStateError,
    );
  });

  test('legacy finish rejects a stale revision and preserves active sets', () {
    final s = start();
    repository.saveSet(
      sessionUuid: s.uuid,
      expectedRevision: s.revision,
      set: makeSet(),
    );
    final changed = repository.getSession(s.uuid)!;
    expect(
      () => repository.finishSession(
        s.uuid,
        expectedRevision: s.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 24, 11),
      ),
      throwsA(isA<WorkoutRevisionConflict>()),
    );
    expect(repository.getSession(s.uuid)!.status, WorkoutStatus.inProgress);
    expect(repository.getSession(s.uuid)!.revision, changed.revision);
  });

  test('soft-deleted and unknown status sessions are read-only', () {
    final active = start();
    final sessions = store.box<WorkoutSessionEntity>();
    final item = sessions.getAll().single;
    item.status = 'future_recording_status';
    sessions.put(item);
    expect(repository.getSession(active.uuid)!.status, WorkoutStatus.unknown);
    expect(
      () => repository.addExercise(
        const WorkoutExerciseRecord(
          uuid: 'extra',
          sessionUuid: 'session-1',
          nameSnapshot: 'Row',
          position: 1,
        ),
      ),
      throwsStateError,
    );
    item.status = WorkoutStatus.inProgress.name;
    item.deletedAtMs = DateTime.utc(2026, 10, 24).millisecondsSinceEpoch;
    sessions.put(item);
    expect(repository.getSession(active.uuid), isNull);
    expect(
      () => repository.saveSet(
        sessionUuid: active.uuid,
        set: makeSet(),
        expectedRevision: active.revision,
      ),
      throwsStateError,
    );
    expect(
      () => repository.finishSession(
        active.uuid,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 24, 11),
      ),
      throwsStateError,
    );
  });

  test(
    'future set status/kind/unit is represented, never crashes a session read',
    () {
      final active = start();
      repository.saveSet(
        sessionUuid: active.uuid,
        set: makeSet(),
        expectedRevision: active.revision,
      );
      final box = store.box<WorkoutSetEntity>();
      final entity = box.getAll().single;
      entity.kind = 'experimental_kind';
      entity.status = 'future_status';
      entity.inputUnit = 'stones';
      box.put(entity);
      final reloaded = repository.getSession(active.uuid)!;
      expect(reloaded.sets.single.kind, WorkoutSetKind.unknown);
      expect(reloaded.sets.single.status, WorkoutSetStatus.unknown);
      expect(reloaded.sets.single.inputUnit, LoadUnit.unknown);
      expect(
        () => repository.saveSet(
          sessionUuid: active.uuid,
          set: reloaded.sets.single,
          expectedRevision: reloaded.revision,
        ),
        throwsArgumentError,
      );
    },
  );

  group('removeSet', () {
    WorkoutSessionRecord seedThree() {
      final session = start();
      var revision = session.revision;
      for (var n = 0; n < 3; n++) {
        repository.saveSet(
          sessionUuid: session.uuid,
          expectedRevision: revision,
          set: makeSet(
            uuid: 'set-$n',
            position: n,
            status: WorkoutSetStatus.planned,
            reps: n + 1,
          ),
        );
        revision = repository.getSession(session.uuid)!.revision;
      }
      return repository.getSession(session.uuid)!;
    }

    test('removes the set, compacts positions and advances the revision', () {
      final session = seedThree();
      repository.removeSet(
        sessionUuid: session.uuid,
        setUuid: 'set-1',
        expectedRevision: session.revision,
      );
      final after = repository.getSession(session.uuid)!;
      expect(after.sets.map((e) => e.uuid), ['set-0', 'set-2']);
      expect(after.sets.map((e) => e.position), [0, 1]);
      expect(after.revision, session.revision + 1);
      final checkpoint = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(checkpoint.checkpointRevision, after.revision);
      expect(checkpoint.selectedSetUuid, isNot('set-1'));
    });

    test('stale revision conflicts and leaves every set in place', () {
      final session = seedThree();
      expect(
        () => repository.removeSet(
          sessionUuid: session.uuid,
          setUuid: 'set-1',
          expectedRevision: session.revision - 1,
        ),
        throwsA(isA<WorkoutRevisionConflict>()),
      );
      expect(repository.getSession(session.uuid)!.sets, hasLength(3));
    });

    test('an exact retry after a committed removal is a no-op', () {
      final session = seedThree();
      repository.removeSet(
        sessionUuid: session.uuid,
        setUuid: 'set-1',
        expectedRevision: session.revision,
      );
      final committed = repository.getSession(session.uuid)!;
      repository.removeSet(
        sessionUuid: session.uuid,
        setUuid: 'set-1',
        expectedRevision: session.revision,
      );
      final retried = repository.getSession(session.uuid)!;
      expect(retried.revision, committed.revision);
      expect(retried.sets, hasLength(2));
    });

    test('finished sessions cannot lose sets', () {
      final session = seedThree();
      repository.finishSession(
        session.uuid,
        expectedRevision: session.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 24, 11),
      );
      final finished = repository.getSession(session.uuid)!;
      expect(
        () => repository.removeSet(
          sessionUuid: session.uuid,
          setUuid: 'set-1',
          expectedRevision: finished.revision,
        ),
        throwsStateError,
      );
      expect(repository.getSession(session.uuid)!.sets, hasLength(3));
    });
  });

  group('swapExercise', () {
    WorkoutExerciseRecord ex(
      String uuid,
      int position, {
      String? definition,
      int? rest,
      String? swappedFrom,
      String? planRow,
    }) => WorkoutExerciseRecord(
      uuid: uuid,
      sessionUuid: 'session-1',
      nameSnapshot: 'Exercise $uuid',
      position: position,
      definitionUuid: definition,
      restSeconds: rest,
      swappedFromDefinitionUuid: swappedFrom,
      planExerciseUuid: planRow,
    );

    // exercises: A(def-a) pos 0 with 3 sets, B pos 1, C pos 2.
    // statuses for A's sets are given; set uuids a0..a2.
    WorkoutSessionRecord seed(
      List<WorkoutSetStatus> statuses, {
      int? rest,
      String? planRow,
      String? aSwappedFrom,
    }) {
      repository.createSession(
        uuid: 'session-1',
        name: 'Strength',
        startedAtUtc: DateTime.utc(2026, 10, 24, 9),
        originalOffsetMinutes: 0,
      );
      repository.addExercise(
        ex(
          'A',
          0,
          definition: 'def-a',
          rest: rest,
          planRow: planRow,
          swappedFrom: aSwappedFrom,
        ),
      );
      repository.addExercise(ex('B', 1, definition: 'def-b'));
      repository.addExercise(ex('C', 2, definition: 'def-c'));
      var revision = repository.getSession('session-1')!.revision;
      for (var n = 0; n < statuses.length; n++) {
        final done = statuses[n] == WorkoutSetStatus.completed;
        repository.saveSet(
          sessionUuid: 'session-1',
          expectedRevision: revision,
          set: WorkoutSetRecord(
            uuid: 'a$n',
            exerciseUuid: 'A',
            position: n,
            kind: WorkoutSetKind.working,
            status: statuses[n],
            reps: done ? 5 : null,
            loadGrams: done ? 50000 : null,
            inputUnit: LoadUnit.kg,
            completedAtUtc: done ? DateTime.utc(2026, 10, 24, 10) : null,
          ),
        );
        revision = repository.getSession('session-1')!.revision;
      }
      return repository.getSession('session-1')!;
    }

    const planned = WorkoutSetStatus.planned;
    const done = WorkoutSetStatus.completed;

    List<String> order(WorkoutSessionRecord s) =>
        (s.exercises.toList()..sort((a, b) => a.position.compareTo(b.position)))
            .map((e) => e.uuid)
            .toList();

    test('replaces an exercise with no completed sets', () {
      final s = seed([planned, planned, WorkoutSetStatus.skipped]);
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 5, definition: 'def-n'),
        expectedRevision: s.revision,
      );
      final after = repository.getSession('session-1')!;
      expect(order(after), ['N', 'B', 'C']);
      expect(after.exercises.firstWhere((e) => e.uuid == 'N').position, 0);
      expect(after.sets.map((e) => e.uuid).toSet(), {'a0', 'a1', 'a2'});
      expect(after.sets.every((e) => e.exerciseUuid == 'N'), isTrue);
      expect(after.sets.map((e) => e.position).toList()..sort(), [0, 1, 2]);
      expect(after.revision, s.revision + 1);
      final checkpoint = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(checkpoint.checkpointRevision, after.revision);
    });

    test('inserts after when sets are completed and moves planned sets', () {
      final s = seed([done, done, planned]);
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: s.revision,
      );
      final after = repository.getSession('session-1')!;
      expect(order(after), ['A', 'N', 'B', 'C']);
      final aSets = after.sets.where((e) => e.exerciseUuid == 'A').toList()
        ..sort((a, b) => a.position.compareTo(b.position));
      expect(aSets.map((e) => e.uuid), ['a0', 'a1']);
      expect(aSets.map((e) => e.position), [0, 1]);
      final nSets = after.sets.where((e) => e.exerciseUuid == 'N').toList();
      expect(nSets.map((e) => e.uuid), ['a2']);
      expect(nSets.single.position, 0);
      expect(nSets.single.status, WorkoutSetStatus.planned);
    });

    test('renumbers moved sets from zero when a middle set was logged', () {
      final s = seed([planned, done, planned]);
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: s.revision,
      );
      final after = repository.getSession('session-1')!;
      final aSets = after.sets.where((e) => e.exerciseUuid == 'A').toList();
      expect(aSets.map((e) => (e.uuid, e.position)), [('a1', 0)]);
      final nSets = after.sets.where((e) => e.exerciseUuid == 'N').toList()
        ..sort((a, b) => a.position.compareTo(b.position));
      expect(nSets.map((e) => (e.uuid, e.position)), [('a0', 0), ('a2', 1)]);
    });

    test('shifts later positions and keeps them contiguous', () {
      final s = seed([done, planned]);
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: s.revision,
      );
      final after = repository.getSession('session-1')!;
      final positions = after.exercises.map((e) => e.position).toList()..sort();
      expect(positions, [0, 1, 2, 3]);
      expect(order(after), ['A', 'N', 'B', 'C']);
    });

    test('chain keeps the original and swap-back clears it', () {
      var s = seed([planned]);
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N1', 0, definition: 'def-n1', swappedFrom: 'ignored'),
        expectedRevision: s.revision,
      );
      s = repository.getSession('session-1')!;
      expect(
        s.exercises.firstWhere((e) => e.uuid == 'N1').swappedFromDefinitionUuid,
        'def-a',
      );
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'N1',
        replacement: ex('N2', 0, definition: 'def-n2'),
        expectedRevision: s.revision,
      );
      s = repository.getSession('session-1')!;
      expect(
        s.exercises.firstWhere((e) => e.uuid == 'N2').swappedFromDefinitionUuid,
        'def-a',
      );
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'N2',
        replacement: ex('N3', 0, definition: 'def-a'),
        expectedRevision: s.revision,
      );
      s = repository.getSession('session-1')!;
      expect(
        s.exercises.firstWhere((e) => e.uuid == 'N3').swappedFromDefinitionUuid,
        isNull,
      );
    });

    test('copies planExerciseUuid and rest', () {
      final s = seed([planned], rest: 90, planRow: 'row-1');
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n', planRow: 'ignored'),
        expectedRevision: s.revision,
      );
      final n = repository
          .getSession('session-1')!
          .exercises
          .firstWhere((e) => e.uuid == 'N');
      expect(n.planExerciseUuid, 'row-1');
      expect(n.restSeconds, 90);
      expect(n.swappedFromDefinitionUuid, 'def-a');
    });

    test('keeps the replacement rest when it has one', () {
      final s = seed([planned], rest: 90);
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n', rest: 45),
        expectedRevision: s.revision,
      );
      final n = repository
          .getSession('session-1')!
          .exercises
          .firstWhere((e) => e.uuid == 'N');
      expect(n.restSeconds, 45);
    });

    test('exact retry does not write', () {
      final s = seed([planned]);
      void swap(int revision) => repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: revision,
      );
      swap(s.revision);
      final committed = repository.getSession('session-1')!;
      swap(s.revision);
      final retried = repository.getSession('session-1')!;
      expect(retried.revision, committed.revision);
      expect(retried.exercises, hasLength(3));
    });

    test('stale revision throws and changes nothing', () {
      final s = seed([done, planned]);
      expect(
        () => repository.swapExercise(
          sessionUuid: 'session-1',
          oldExerciseUuid: 'A',
          replacement: ex('N', 0, definition: 'def-n'),
          expectedRevision: s.revision - 1,
        ),
        throwsA(isA<WorkoutRevisionConflict>()),
      );
      final after = repository.getSession('session-1')!;
      expect(after.revision, s.revision);
      expect(order(after), ['A', 'B', 'C']);
      expect(after.sets.every((e) => e.exerciseUuid == 'A'), isTrue);
    });

    test('finished session throws', () {
      final s = seed([planned]);
      repository.finishSession(
        'session-1',
        expectedRevision: s.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 24, 11),
      );
      final finished = repository.getSession('session-1')!;
      expect(
        () => repository.swapExercise(
          sessionUuid: 'session-1',
          oldExerciseUuid: 'A',
          replacement: ex('N', 0, definition: 'def-n'),
          expectedRevision: finished.revision,
        ),
        throwsStateError,
      );
    });

    test('unknown old exercise or reused replacement uuid throws', () {
      final s = seed([planned]);
      expect(
        () => repository.swapExercise(
          sessionUuid: 'session-1',
          oldExerciseUuid: 'missing',
          replacement: ex('N', 0, definition: 'def-n'),
          expectedRevision: s.revision,
        ),
        throwsStateError,
      );
      expect(
        () => repository.swapExercise(
          sessionUuid: 'session-1',
          oldExerciseUuid: 'A',
          replacement: ex('B', 0, definition: 'def-n'),
          expectedRevision: s.revision,
        ),
        throwsStateError,
      );
    });

    test('keeps the rest deadline and repoints the selected exercise', () {
      final s = seed([planned, planned]);
      repository.saveSet(
        sessionUuid: 'session-1',
        expectedRevision: s.revision,
        restSeconds: 60,
        set: WorkoutSetRecord(
          uuid: 'a0',
          exerciseUuid: 'A',
          position: 0,
          kind: WorkoutSetKind.working,
          status: done,
          reps: 5,
          loadGrams: 50000,
          inputUnit: LoadUnit.kg,
          completedAtUtc: DateTime.utc(2026, 10, 24, 10),
        ),
      );
      final before = store.box<WorkoutSessionStateEntity>().getAll().single;
      final deadline = before.restDeadlineUtcMs;
      expect(deadline, isNotNull);
      expect(before.selectedExerciseUuid, 'A');
      final revision = repository.getSession('session-1')!.revision;
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: revision,
      );
      final after = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(after.restDeadlineUtcMs, deadline);
      expect(after.restState, 'running');
      expect(after.selectedExerciseUuid, 'N');
      // The selected set a0 is completed and stays with A, so it is cleared.
      expect(after.selectedSetUuid, isNull);
      expect(after.checkpointRevision, revision + 1);
    });

    test('keeps the selected set when it moved to the replacement', () {
      final s = seed([done, planned]);
      repository.saveSet(
        sessionUuid: 'session-1',
        expectedRevision: s.revision,
        set: WorkoutSetRecord(
          uuid: 'a1',
          exerciseUuid: 'A',
          position: 1,
          kind: WorkoutSetKind.working,
          status: planned,
          inputUnit: LoadUnit.kg,
        ),
      );
      // Select a1 (planned, will move) then swap.
      final revision = repository.getSession('session-1')!.revision;
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: revision,
      );
      final after = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(after.selectedExerciseUuid, 'N');
      expect(after.selectedSetUuid, 'a1');
    });

    test('clears the selected set when it stays on the old exercise', () {
      final s = seed([done, planned]);
      // checkpoint selects a1 (last saved); select a0 instead via a resave.
      repository.saveSet(
        sessionUuid: 'session-1',
        expectedRevision: s.revision,
        set: WorkoutSetRecord(
          uuid: 'a0',
          exerciseUuid: 'A',
          position: 0,
          kind: WorkoutSetKind.working,
          status: done,
          reps: 6,
          loadGrams: 50000,
          inputUnit: LoadUnit.kg,
          completedAtUtc: DateTime.utc(2026, 10, 24, 10),
        ),
      );
      final revision = repository.getSession('session-1')!.revision;
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: revision,
      );
      final after = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(after.selectedExerciseUuid, 'N');
      expect(after.selectedSetUuid, isNull);
    });

    test('keeps a selected set on another exercise', () {
      final s = seed([done, planned]);
      repository.saveSet(
        sessionUuid: 'session-1',
        expectedRevision: s.revision,
        set: WorkoutSetRecord(
          uuid: 'b0',
          exerciseUuid: 'B',
          position: 0,
          kind: WorkoutSetKind.working,
          status: planned,
          inputUnit: LoadUnit.kg,
        ),
      );
      final revision = repository.getSession('session-1')!.revision;
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: revision,
      );
      final after = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(after.selectedExerciseUuid, 'B');
      expect(after.selectedSetUuid, 'b0');
    });

    test('swaps in a paused session', () {
      final s = seed([planned]);
      final box = store.box<WorkoutSessionEntity>();
      final entity = box.getAll().single..status = WorkoutStatus.paused.name;
      box.put(entity);
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: s.revision,
      );
      final after = repository.getSession('session-1')!;
      expect(order(after), ['N', 'B', 'C']);
      expect(after.revision, s.revision + 1);
    });

    test('skipped sets move with planned ones after a logged set', () {
      final s = seed([done, WorkoutSetStatus.skipped, planned]);
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: s.revision,
      );
      final after = repository.getSession('session-1')!;
      final nSets = after.sets.where((e) => e.exerciseUuid == 'N').toList()
        ..sort((a, b) => a.position.compareTo(b.position));
      expect(nSets.map((e) => (e.uuid, e.position, e.status)), [
        ('a1', 0, WorkoutSetStatus.skipped),
        ('a2', 1, planned),
      ]);
      expect(
        after.sets.where((e) => e.exerciseUuid == 'A').map((e) => e.uuid),
        ['a0'],
      );
    });

    test('swapping the last exercise shifts nothing', () {
      final s = seed([planned]);
      repository.saveSet(
        sessionUuid: 'session-1',
        expectedRevision: s.revision,
        set: WorkoutSetRecord(
          uuid: 'c0',
          exerciseUuid: 'C',
          position: 0,
          kind: WorkoutSetKind.working,
          status: done,
          reps: 5,
          loadGrams: 1000,
          inputUnit: LoadUnit.kg,
          completedAtUtc: DateTime.utc(2026, 10, 24, 10),
        ),
      );
      final revision = repository.getSession('session-1')!.revision;
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'C',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: revision,
      );
      final after = repository.getSession('session-1')!;
      expect(order(after), ['A', 'B', 'C', 'N']);
      expect(after.exercises.map((e) => e.position).toList()..sort(), [
        0,
        1,
        2,
        3,
      ]);
    });

    test('swap survives store reopen', () {
      final s = seed([done, planned], rest: 75, planRow: 'row-1');
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'A',
        replacement: ex('N', 0, definition: 'def-n'),
        expectedRevision: s.revision,
      );
      final revision = repository.getSession('session-1')!.revision;
      store.close();
      store = Store(getObjectBoxModel(), directory: directory.path);
      repository = ObjectBoxWorkoutRepository(store);
      final after = repository.getSession('session-1')!;
      expect(after.revision, revision);
      expect(order(after), ['A', 'N', 'B', 'C']);
      final n = after.exercises.firstWhere((e) => e.uuid == 'N');
      expect(n.swappedFromDefinitionUuid, 'def-a');
      expect(n.planExerciseUuid, 'row-1');
      expect(n.restSeconds, 75);
      expect(after.sets.firstWhere((e) => e.uuid == 'a1').exerciseUuid, 'N');
    });
  });

  group('removeExercise', () {
    WorkoutSessionRecord seedTwoExercises() {
      final session = start();
      repository.addExercise(
        WorkoutExerciseRecord(
          uuid: 'exercise-2',
          sessionUuid: session.uuid,
          nameSnapshot: 'Row',
          position: 1,
        ),
      );
      var revision = repository.getSession(session.uuid)!.revision;
      for (final (uuid, exercise, position, status) in [
        ('a-0', 'exercise-1', 0, WorkoutSetStatus.completed),
        ('a-1', 'exercise-1', 1, WorkoutSetStatus.planned),
        ('b-0', 'exercise-2', 0, WorkoutSetStatus.completed),
      ]) {
        repository.saveSet(
          sessionUuid: session.uuid,
          expectedRevision: revision,
          set: makeSet(
            uuid: uuid,
            exerciseId: exercise,
            position: position,
            status: status,
          ),
        );
        revision = repository.getSession(session.uuid)!.revision;
      }
      return repository.getSession(session.uuid)!;
    }

    test('removeExercise deletes the exercise and its planned and completed '
        'sets', () {
      final session = seedTwoExercises();
      repository.removeExercise(
        sessionUuid: session.uuid,
        exerciseUuid: 'exercise-1',
        expectedRevision: session.revision,
      );
      final after = repository.getSession(session.uuid)!;
      expect(after.exercises.map((e) => e.uuid), ['exercise-2']);
      expect(after.sets.map((e) => e.uuid), ['b-0']);
      expect(after.revision, session.revision + 1);
      final checkpoint = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(checkpoint.checkpointRevision, after.revision);
    });

    test(
      'a stale revision throws WorkoutRevisionConflict and changes nothing',
      () {
        final session = seedTwoExercises();
        expect(
          () => repository.removeExercise(
            sessionUuid: session.uuid,
            exerciseUuid: 'exercise-1',
            expectedRevision: session.revision - 1,
          ),
          throwsA(isA<WorkoutRevisionConflict>()),
        );
        final after = repository.getSession(session.uuid)!;
        expect(after.exercises, hasLength(2));
        expect(after.sets, hasLength(3));
        expect(after.revision, session.revision);
      },
    );

    test('a finished session is refused', () {
      final session = seedTwoExercises();
      repository.finishSession(
        session.uuid,
        expectedRevision: session.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 24, 11),
      );
      final finished = repository.getSession(session.uuid)!;
      expect(
        () => repository.removeExercise(
          sessionUuid: session.uuid,
          exerciseUuid: 'exercise-1',
          expectedRevision: finished.revision,
        ),
        throwsStateError,
      );
      expect(repository.getSession(session.uuid)!.exercises, hasLength(2));
    });

    test('an unknown exercise throws and writes nothing', () {
      final session = seedTwoExercises();
      expect(
        () => repository.removeExercise(
          sessionUuid: session.uuid,
          exerciseUuid: 'nope',
          expectedRevision: session.revision,
        ),
        throwsStateError,
      );
      expect(repository.getSession(session.uuid)!.revision, session.revision);
    });

    test('other exercises keep their sets and order', () {
      final session = seedTwoExercises();
      repository.removeExercise(
        sessionUuid: session.uuid,
        exerciseUuid: 'exercise-1',
        expectedRevision: session.revision,
      );
      final after = repository.getSession(session.uuid)!;
      expect(after.exercises.single.position, 1);
      expect(after.sets.single.exerciseUuid, 'exercise-2');
      expect(after.sets.single.position, 0);
    });

    test('removing the selected exercise clears the checkpoint selection', () {
      final session = seedTwoExercises();
      final before = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(before.selectedExerciseUuid, 'exercise-2');
      repository.removeExercise(
        sessionUuid: session.uuid,
        exerciseUuid: 'exercise-2',
        expectedRevision: session.revision,
      );
      final after = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(after.selectedExerciseUuid, isNull);
      expect(after.selectedSetUuid, isNull);
    });

    test('removing another exercise keeps the checkpoint selection', () {
      final session = seedTwoExercises();
      repository.removeExercise(
        sessionUuid: session.uuid,
        exerciseUuid: 'exercise-1',
        expectedRevision: session.revision,
      );
      final after = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(after.selectedExerciseUuid, 'exercise-2');
    });

    test('a running rest timer keeps running', () {
      final session = seedTwoExercises();
      final box = store.box<WorkoutSessionStateEntity>();
      final running = box.getAll().single
        ..restState = 'running'
        ..restDeadlineUtcMs = DateTime.now()
            .toUtc()
            .add(const Duration(minutes: 5))
            .millisecondsSinceEpoch;
      box.put(running);
      repository.removeExercise(
        sessionUuid: session.uuid,
        exerciseUuid: 'exercise-1',
        expectedRevision: session.revision,
      );
      final after = box.getAll().single;
      expect(after.restState, 'running');
      expect(after.restDeadlineUtcMs, running.restDeadlineUtcMs);
    });

    test('no outbox entry is written', () {
      final session = seedTwoExercises();
      repository.removeExercise(
        sessionUuid: session.uuid,
        exerciseUuid: 'exercise-1',
        expectedRevision: session.revision,
      );
      expect(store.box<WorkoutSyncOutboxEntity>().isEmpty(), isTrue);
    });
  });

  group('reorderExercises', () {
    WorkoutSessionRecord seedThreeExercises() {
      final session = start();
      for (final (uuid, name, position) in [
        ('exercise-2', 'Row', 1),
        ('exercise-3', 'Squat', 2),
      ]) {
        repository.addExercise(
          WorkoutExerciseRecord(
            uuid: uuid,
            sessionUuid: session.uuid,
            nameSnapshot: name,
            position: position,
          ),
        );
      }
      var revision = repository.getSession(session.uuid)!.revision;
      for (final (uuid, exercise, position) in [
        ('a-0', 'exercise-1', 0),
        ('c-0', 'exercise-3', 0),
        ('c-1', 'exercise-3', 1),
      ]) {
        repository.saveSet(
          sessionUuid: session.uuid,
          expectedRevision: revision,
          set: makeSet(uuid: uuid, exerciseId: exercise, position: position),
        );
        revision = repository.getSession(session.uuid)!.revision;
      }
      return repository.getSession(session.uuid)!;
    }

    List<(String, int)> positions(String sessionUuid) => [
      for (final e in repository.getSession(sessionUuid)!.exercises)
        (e.uuid, e.position),
    ];

    test('moves the third exercise to the top and keeps the sets with their '
        'exercise', () {
      final session = seedThreeExercises();
      repository.reorderExercises(
        sessionUuid: session.uuid,
        orderedExerciseUuids: ['exercise-3', 'exercise-1', 'exercise-2'],
        expectedRevision: session.revision,
      );
      final after = repository.getSession(session.uuid)!;
      expect(positions(session.uuid), [
        ('exercise-3', 0),
        ('exercise-1', 1),
        ('exercise-2', 2),
      ]);
      expect(
        {
          for (final set in after.sets)
            set.uuid: (set.exerciseUuid, set.position),
        },
        {
          'a-0': ('exercise-1', 0),
          'c-0': ('exercise-3', 0),
          'c-1': ('exercise-3', 1),
        },
      );
      expect(after.revision, session.revision + 1);
      final checkpoint = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(checkpoint.checkpointRevision, after.revision);
    });

    test('closes gaps left by a removed exercise', () {
      final seeded = seedThreeExercises();
      repository.removeExercise(
        sessionUuid: seeded.uuid,
        exerciseUuid: 'exercise-1',
        expectedRevision: seeded.revision,
      );
      final session = repository.getSession(seeded.uuid)!;
      repository.reorderExercises(
        sessionUuid: session.uuid,
        orderedExerciseUuids: ['exercise-3', 'exercise-2'],
        expectedRevision: session.revision,
      );
      expect(positions(session.uuid), [('exercise-3', 0), ('exercise-2', 1)]);
    });

    test('the same order is an exact retry and writes nothing, even with a '
        'stale revision', () {
      final session = seedThreeExercises();
      final checkpoint = store.box<WorkoutSessionStateEntity>().getAll().single;
      repository.reorderExercises(
        sessionUuid: session.uuid,
        orderedExerciseUuids: ['exercise-1', 'exercise-2', 'exercise-3'],
        expectedRevision: session.revision - 1,
      );
      expect(repository.getSession(session.uuid)!.revision, session.revision);
      final after = store.box<WorkoutSessionStateEntity>().getAll().single;
      expect(after.savedAtMs, checkpoint.savedAtMs);
    });

    test('a stale revision throws WorkoutRevisionConflict and changes '
        'nothing', () {
      final session = seedThreeExercises();
      expect(
        () => repository.reorderExercises(
          sessionUuid: session.uuid,
          orderedExerciseUuids: ['exercise-3', 'exercise-1', 'exercise-2'],
          expectedRevision: session.revision - 1,
        ),
        throwsA(isA<WorkoutRevisionConflict>()),
      );
      expect(positions(session.uuid), [
        ('exercise-1', 0),
        ('exercise-2', 1),
        ('exercise-3', 2),
      ]);
      expect(repository.getSession(session.uuid)!.revision, session.revision);
    });

    test('a revision below 1 throws ArgumentError', () {
      final session = seedThreeExercises();
      expect(
        () => repository.reorderExercises(
          sessionUuid: session.uuid,
          orderedExerciseUuids: ['exercise-3', 'exercise-1', 'exercise-2'],
          expectedRevision: 0,
        ),
        throwsArgumentError,
      );
    });

    test('a missing or deleted session throws StateError', () {
      expect(
        () => repository.reorderExercises(
          sessionUuid: 'nope',
          orderedExerciseUuids: const [],
          expectedRevision: 1,
        ),
        throwsStateError,
      );
      final session = seedThreeExercises();
      final box = store.box<WorkoutSessionEntity>();
      box.put(
        box.getAll().single
          ..deletedAtMs = DateTime.utc(2026, 10, 24, 11).millisecondsSinceEpoch,
      );
      expect(
        () => repository.reorderExercises(
          sessionUuid: session.uuid,
          orderedExerciseUuids: ['exercise-3', 'exercise-1', 'exercise-2'],
          expectedRevision: session.revision,
        ),
        throwsStateError,
      );
    });

    test('a list that is not exactly the session exercises throws and '
        'changes nothing', () {
      final session = seedThreeExercises();
      for (final order in [
        ['exercise-3', 'exercise-1'],
        ['exercise-3', 'exercise-1', 'exercise-1'],
        ['exercise-3', 'exercise-1', 'exercise-2', 'stranger'],
        ['exercise-3', 'exercise-1', 'stranger'],
      ]) {
        expect(
          () => repository.reorderExercises(
            sessionUuid: session.uuid,
            orderedExerciseUuids: order,
            expectedRevision: session.revision,
          ),
          throwsStateError,
          reason: '$order',
        );
      }
      expect(positions(session.uuid), [
        ('exercise-1', 0),
        ('exercise-2', 1),
        ('exercise-3', 2),
      ]);
      expect(repository.getSession(session.uuid)!.revision, session.revision);
    });

    test('a finished session is refused', () {
      final session = seedThreeExercises();
      repository.finishSession(
        session.uuid,
        expectedRevision: session.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 24, 11),
      );
      final finished = repository.getSession(session.uuid)!;
      expect(
        () => repository.reorderExercises(
          sessionUuid: session.uuid,
          orderedExerciseUuids: ['exercise-3', 'exercise-1', 'exercise-2'],
          expectedRevision: finished.revision,
        ),
        throwsStateError,
      );
      expect(positions(session.uuid).first, ('exercise-1', 0));
    });

    test('reorders a paused session', () {
      final session = seedThreeExercises();
      final box = store.box<WorkoutSessionEntity>();
      box.put(box.getAll().single..status = WorkoutStatus.paused.name);
      repository.reorderExercises(
        sessionUuid: session.uuid,
        orderedExerciseUuids: ['exercise-3', 'exercise-1', 'exercise-2'],
        expectedRevision: session.revision,
      );
      final after = repository.getSession(session.uuid)!;
      expect(after.status, WorkoutStatus.paused);
      expect(after.revision, session.revision + 1);
      expect(positions(session.uuid).first, ('exercise-3', 0));
    });

    test('moves the checkpoint savedAtMs forward, even past a clock that is '
        'behind it', () {
      final session = seedThreeExercises();
      final box = store.box<WorkoutSessionStateEntity>();
      final ahead = DateTime.now().toUtc().millisecondsSinceEpoch + 3600000;
      box.put(box.getAll().single..savedAtMs = ahead);
      repository.reorderExercises(
        sessionUuid: session.uuid,
        orderedExerciseUuids: ['exercise-3', 'exercise-1', 'exercise-2'],
        expectedRevision: session.revision,
      );
      expect(box.getAll().single.savedAtMs, greaterThan(ahead));
    });

    test('no outbox entry is written', () {
      final session = seedThreeExercises();
      repository.reorderExercises(
        sessionUuid: session.uuid,
        orderedExerciseUuids: ['exercise-3', 'exercise-1', 'exercise-2'],
        expectedRevision: session.revision,
      );
      expect(store.box<WorkoutSyncOutboxEntity>().isEmpty(), isTrue);
    });
  });

  group('non-training exercises', () {
    void putDefinition(
      String uuid, {
      String category = 'Mobility',
      bool builtIn = true,
      String mode = 'duration',
    }) => store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: uuid,
        name: 'Definition $uuid',
        muscleGroup: 'Legs',
        equipment: 'Bodyweight',
        movementCategory: category,
        inputMode: mode,
        isBuiltIn: builtIn,
        createdAtMs: 1,
        updatedAtMs: 1,
        primaryMuscles: category == 'Mobility' ? [] : ['abs'],
      ),
    );

    WorkoutExerciseRecord stretchRecord({
      String uuid = 'exercise-1',
      String definition = 'builtin.v1.hamstring-stretch',
      int position = 0,
    }) => WorkoutExerciseRecord(
      uuid: uuid,
      sessionUuid: 'session-1',
      definitionUuid: definition,
      nameSnapshot: 'Standing hamstring stretch',
      muscleSnapshot: 'Legs',
      equipmentSnapshot: 'Bodyweight',
      position: position,
      primaryMusclesSnapshot: const ['hamstrings'],
      secondaryMusclesSnapshot: const ['glutes'],
    );

    WorkoutSessionRecord startStretch() {
      putDefinition('builtin.v1.hamstring-stretch');
      repository.createSession(
        uuid: 'session-1',
        name: 'Mobility',
        startedAtUtc: DateTime.utc(2026, 10, 24, 9),
        originalOffsetMinutes: 0,
      );
      repository.addExercise(stretchRecord());
      return repository.getSession('session-1')!;
    }

    final loggedAsWorking = WorkoutSetRecord(
      uuid: 'set-1',
      exerciseUuid: 'exercise-1',
      position: 0,
      kind: WorkoutSetKind.working,
      status: WorkoutSetStatus.completed,
      durationSeconds: 45,
      loadGrams: 10000,
      rpe: 8,
      completedAtUtc: DateTime.utc(2026, 10, 24, 10),
    );

    test('addExercise blanks the snapshot muscles of a non-training '
        'exercise, and an exact retry is a no-op', () {
      final active = startStretch();
      final exercise = active.exercises.single;
      expect(exercise.muscleSnapshot, '');
      expect(exercise.primaryMusclesSnapshot, isEmpty);
      expect(exercise.secondaryMusclesSnapshot, isEmpty);
      repository.addExercise(stretchRecord());
      expect(repository.getSession('session-1')!.revision, active.revision);
    });

    test('a custom Mobility exercise keeps its snapshot', () {
      putDefinition('custom-1', builtIn: false);
      repository.createSession(
        uuid: 'session-1',
        name: 'Mobility',
        startedAtUtc: DateTime.utc(2026, 10, 24, 9),
        originalOffsetMinutes: 0,
      );
      repository.addExercise(stretchRecord(definition: 'custom-1'));
      final exercise = repository.getSession('session-1')!.exercises.single;
      expect(exercise.muscleSnapshot, 'Legs');
      expect(exercise.primaryMusclesSnapshot, ['hamstrings']);
    });

    test('saveSet stores a non-training set as a warm-up with no load, '
        'effort or drops', () {
      final active = startStretch();
      repository.saveSet(
        sessionUuid: 'session-1',
        set: loggedAsWorking,
        expectedRevision: active.revision,
      );
      final set = repository.getSession('session-1')!.sets.single;
      expect(set.kind, WorkoutSetKind.warmup);
      expect(set.durationSeconds, 45);
      expect(set.loadGrams, isNull);
      expect(set.rpe, isNull);
      expect(set.drops, isEmpty);
    });

    test('a non-training set with metres is refused', () {
      final active = startStretch();
      expect(
        () => repository.saveSet(
          sessionUuid: 'session-1',
          set: WorkoutSetRecord(
            uuid: 'set-1',
            exerciseUuid: 'exercise-1',
            position: 0,
            kind: WorkoutSetKind.working,
            status: WorkoutSetStatus.completed,
            distanceMeters: 20,
            completedAtUtc: DateTime.utc(2026, 12, 14, 10),
          ),
          expectedRevision: active.revision,
        ),
        throwsArgumentError,
      );
      expect(repository.getSession('session-1')!.sets, isEmpty);
    });

    test('an exact retry of a normalised set is a no-op', () {
      final active = startStretch();
      repository.saveSet(
        sessionUuid: 'session-1',
        set: loggedAsWorking,
        expectedRevision: active.revision,
      );
      final saved = repository.getSession('session-1')!;
      // The same command again, with the revision it was first sent with.
      repository.saveSet(
        sessionUuid: 'session-1',
        set: loggedAsWorking,
        expectedRevision: active.revision,
      );
      expect(repository.getSession('session-1')!.revision, saved.revision);
    });

    test('a swap between training and non-training is rejected', () {
      startStretch();
      putDefinition('builtin.v1.plank', category: 'Core');
      var session = repository.getSession('session-1')!;
      expect(
        () => repository.swapExercise(
          sessionUuid: 'session-1',
          oldExerciseUuid: 'exercise-1',
          replacement: const WorkoutExerciseRecord(
            uuid: 'exercise-2',
            sessionUuid: 'session-1',
            definitionUuid: 'builtin.v1.plank',
            nameSnapshot: 'Plank',
            position: 0,
          ),
          expectedRevision: session.revision,
        ),
        throwsStateError,
      );
      repository.addExercise(
        const WorkoutExerciseRecord(
          uuid: 'exercise-3',
          sessionUuid: 'session-1',
          definitionUuid: 'builtin.v1.plank',
          nameSnapshot: 'Plank',
          position: 1,
        ),
      );
      session = repository.getSession('session-1')!;
      expect(
        () => repository.swapExercise(
          sessionUuid: 'session-1',
          oldExerciseUuid: 'exercise-3',
          replacement: stretchRecord(uuid: 'exercise-4', position: 1),
          expectedRevision: session.revision,
        ),
        throwsStateError,
      );
      expect(repository.getSession('session-1')!.exercises.map((e) => e.uuid), [
        'exercise-1',
        'exercise-3',
      ]);
    });

    test('a swap between two non-training exercises blanks the '
        'replacement snapshot', () {
      final active = startStretch();
      putDefinition('builtin.v1.calf-stretch');
      repository.swapExercise(
        sessionUuid: 'session-1',
        oldExerciseUuid: 'exercise-1',
        replacement: stretchRecord(
          uuid: 'exercise-2',
          definition: 'builtin.v1.calf-stretch',
        ),
        expectedRevision: active.revision,
      );
      final exercise = repository.getSession('session-1')!.exercises.single;
      expect(exercise.uuid, 'exercise-2');
      expect(exercise.muscleSnapshot, '');
      expect(exercise.primaryMusclesSnapshot, isEmpty);
    });
  });

  group('timed exercises', () {
    WorkoutSessionRecord startWith(
      String definitionUuid,
      String inputMode, {
      String equipment = '',
    }) {
      store.box<ExerciseDefinitionEntity>().put(
        ExerciseDefinitionEntity(
          uuid: definitionUuid,
          name: 'Definition',
          equipment: equipment,
          inputMode: inputMode,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      repository.createSession(
        uuid: 'session-1',
        name: 'Timed',
        startedAtUtc: DateTime.utc(2026, 10, 24, 9),
        originalOffsetMinutes: 0,
      );
      repository.addExercise(
        WorkoutExerciseRecord(
          uuid: 'exercise-1',
          sessionUuid: 'session-1',
          definitionUuid: definitionUuid,
          nameSnapshot: 'Definition',
          position: 0,
        ),
      );
      return repository.getSession('session-1')!;
    }

    WorkoutSetRecord timedSet({
      int? reps,
      int? seconds,
      int? metres,
      int? grams,
    }) => WorkoutSetRecord(
      uuid: 'set-1',
      exerciseUuid: 'exercise-1',
      position: 0,
      kind: WorkoutSetKind.working,
      status: WorkoutSetStatus.completed,
      reps: reps,
      durationSeconds: seconds,
      distanceMeters: metres,
      loadGrams: grams,
      completedAtUtc: DateTime.utc(2026, 10, 24, 10),
    );

    void rejects(WorkoutSessionRecord active, WorkoutSetRecord set) {
      expect(
        () => repository.saveSet(
          sessionUuid: 'session-1',
          set: set,
          expectedRevision: active.revision,
        ),
        throwsArgumentError,
      );
      final after = repository.getSession('session-1')!;
      expect(after.revision, active.revision);
      expect(after.sets, isEmpty);
    }

    test('a weighted hold takes seconds and a load, never reps or metres', () {
      final active = startWith(
        'custom-hold',
        'duration_load',
        equipment: 'Dumbbell',
      );
      rejects(active, timedSet(reps: 5, grams: 20000));
      rejects(active, timedSet(metres: 20, grams: 20000));
      repository.saveSet(
        sessionUuid: 'session-1',
        set: timedSet(seconds: 45, grams: 20000),
        expectedRevision: active.revision,
      );
      final set = repository.getSession('session-1')!.sets.single;
      expect(set.durationSeconds, 45);
      expect(set.loadGrams, 20000);
    });

    test('a weighted hold needs no load', () {
      final active = startWith(
        'custom-hold',
        'duration_load',
        equipment: 'Dumbbell',
      );
      repository.saveSet(
        sessionUuid: 'session-1',
        set: timedSet(seconds: 45),
        expectedRevision: active.revision,
      );
      expect(repository.getSession('session-1')!.sets.single.loadGrams, isNull);
    });

    test('a carry takes metres with an optional load, never reps', () {
      final active = startWith(
        'custom-carry',
        'distance_load',
        equipment: 'Dumbbell',
      );
      rejects(active, timedSet(reps: 5, grams: 60000));
      repository.saveSet(
        sessionUuid: 'session-1',
        set: timedSet(metres: 20),
        expectedRevision: active.revision,
      );
      final set = repository.getSession('session-1')!.sets.single;
      expect(set.distanceMeters, 20);
      expect(set.loadGrams, isNull);
    });

    test('a sprint keeps seconds next to its metres', () {
      final active = startWith('custom-sprint', 'distance_load');
      repository.saveSet(
        sessionUuid: 'session-1',
        set: timedSet(metres: 40, seconds: 6),
        expectedRevision: active.revision,
      );
      final set = repository.getSession('session-1')!.sets.single;
      expect(set.distanceMeters, 40);
      expect(set.durationSeconds, 6);
    });

    test('a rep exercise refuses metres', () {
      rejects(startWith('builtin.v1.squat', 'reps_load'), timedSet(metres: 20));
    });

    test('a timed exercise refuses metres', () {
      rejects(startWith('builtin.v1.plank', 'duration'), timedSet(metres: 20));
    });

    test('a plank set with seconds saves and reads back', () {
      final active = startWith('builtin.v1.plank', 'duration');
      repository.saveSet(
        sessionUuid: 'session-1',
        set: timedSet(seconds: 45),
        expectedRevision: active.revision,
      );
      final set = repository.getSession('session-1')!.sets.single;
      expect(set.durationSeconds, 45);
      expect(set.reps, isNull);
    });

    test('a plank set with reps throws and changes nothing', () {
      final active = startWith('builtin.v1.plank', 'duration');
      expect(
        () => repository.saveSet(
          sessionUuid: 'session-1',
          set: timedSet(reps: 5),
          expectedRevision: active.revision,
        ),
        throwsArgumentError,
      );
      final after = repository.getSession('session-1')!;
      expect(after.revision, active.revision);
      expect(after.sets, isEmpty);
    });

    test('a squat set with seconds throws', () {
      final active = startWith('builtin.v1.squat', 'reps_load');
      expect(
        () => repository.saveSet(
          sessionUuid: 'session-1',
          set: timedSet(seconds: 45),
          expectedRevision: active.revision,
        ),
        throwsArgumentError,
      );
      expect(repository.getSession('session-1')!.sets, isEmpty);
    });

    test('a custom exercise set with seconds throws', () {
      final active = startWith('custom-1', 'reps_load');
      expect(
        () => repository.saveSet(
          sessionUuid: 'session-1',
          set: timedSet(seconds: 45),
          expectedRevision: active.revision,
        ),
        throwsArgumentError,
      );
    });

    test('a missing definition allows seconds or reps', () {
      final active = start();
      repository.saveSet(
        sessionUuid: 'session-1',
        set: timedSet(seconds: 45),
        expectedRevision: active.revision,
      );
      expect(
        repository.getSession('session-1')!.sets.single.durationSeconds,
        45,
      );
    });
  });

  group('distance sets', () {
    WorkoutSetRecord carry({int metres = 20, int? grams = 60000}) =>
        WorkoutSetRecord(
          uuid: 'set-1',
          exerciseUuid: 'exercise-1',
          position: 0,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.completed,
          distanceMeters: metres,
          loadGrams: grams,
          completedAtUtc: DateTime.utc(2026, 12, 14, 10),
        );

    test('metres survive a reopen', () {
      final active = start();
      repository.saveSet(
        sessionUuid: 'session-1',
        set: carry(),
        expectedRevision: active.revision,
      );
      store.close();
      store = Store(getObjectBoxModel(), directory: directory.path);
      repository = ObjectBoxWorkoutRepository(store);
      final set = repository.getSession('session-1')!.sets.single;
      expect(set.distanceMeters, 20);
      expect(set.loadGrams, 60000);
      expect(set.reps, isNull);
    });

    test('a change in metres is a real edit, not an exact retry', () {
      final active = start();
      repository.saveSet(
        sessionUuid: 'session-1',
        set: carry(),
        expectedRevision: active.revision,
      );
      final saved = repository.getSession('session-1')!;
      repository.saveSet(
        sessionUuid: 'session-1',
        set: carry(metres: 40),
        expectedRevision: saved.revision,
      );
      final after = repository.getSession('session-1')!;
      expect(after.revision, saved.revision + 1);
      expect(after.sets.single.distanceMeters, 40);
    });
  });

  test('feel and note round-trip through the record', () {
    start();
    expect(repository.getSession('session-1')!.feel, isNull);
    expect(repository.getSession('session-1')!.note, isNull);
    final box = store.box<WorkoutSessionEntity>();
    final entity = box.getAll().single
      ..feel = 8
      ..note = 'Synthetic note';
    box.put(entity);
    final record = repository.getSession('session-1')!;
    expect(record.feel, 8);
    expect(record.note, 'Synthetic note');
  });

  test('program sessions carry feel and note', () {
    start();
    final box = store.box<WorkoutSessionEntity>();
    box.put(
      box.getAll().single
        ..status = 'completed'
        ..completedAtMs = DateTime.utc(2026, 10, 24, 10).millisecondsSinceEpoch
        ..programUuid = 'program-1'
        ..feel = 6
        ..note = 'Synthetic note',
    );
    final listed = repository.listProgramSessions('program-1').single;
    expect(listed.feel, 6);
    expect(listed.note, 'Synthetic note');
    box.put(
      box.getAll().single
        ..feel = 0
        ..note = '',
    );
    final plain = repository.listProgramSessions('program-1').single;
    expect(plain.feel, isNull);
    expect(plain.note, isNull);
  });
}
