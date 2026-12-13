import 'dart:io';

import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/program_swaps.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/programs/data/program_sync_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_test/flutter_test.dart';

import 'swap_test_support.dart';

const _row1 = 'row-1';
const _row2 = 'row-2';

WorkoutPlanRecord plan({int? programArchived, String? program = 'prog-1'}) =>
    WorkoutPlanRecord(
      uuid: 'plan-1',
      name: 'Day A',
      description: '',
      updatedAtMs: 10,
      archivedAtMs: programArchived,
      programUuid: program,
      exercises: const [
        PlanExerciseRecord(
          uuid: _row1,
          exerciseUuid: 'A',
          position: 0,
          targetSets: 3,
        ),
        PlanExerciseRecord(
          uuid: _row2,
          exerciseUuid: 'X',
          position: 1,
          targetSets: 3,
        ),
      ],
    );

WorkoutExerciseRecord ex(
  String uuid,
  int position, {
  String? definition,
  String? from,
  String? row,
  int added = 0,
}) => WorkoutExerciseRecord(
  uuid: uuid,
  sessionUuid: 's',
  definitionUuid: definition,
  nameSnapshot: 'Name $definition',
  position: position,
  swappedFromDefinitionUuid: from,
  planExerciseUuid: row,
  addedSequence: added,
);

WorkoutSessionRecord session(List<WorkoutExerciseRecord> exercises) =>
    WorkoutSessionRecord(
      uuid: 's',
      name: 'Day A',
      status: WorkoutStatus.inProgress,
      startedAtUtc: DateTime.utc(2026, 11, 30),
      originalOffsetMinutes: 0,
      revision: 1,
      planUuid: 'plan-1',
      exercises: exercises,
    );

void main() {
  group('programSwapsFor', () {
    test('none for a quick or template session without row links', () {
      final s = session([ex('e1', 0, definition: 'B', from: 'A')]);
      expect(programSwapsFor(s, plan()), isEmpty);
    });

    test('lists one swap', () {
      final s = session([ex('e1', 0, definition: 'B', from: 'A', row: _row1)]);
      final swaps = programSwapsFor(s, plan(), nameOf: (id) => 'was $id');
      expect(swaps, hasLength(1));
      expect(swaps.single.planExerciseUuid, _row1);
      expect(swaps.single.toDefinitionUuid, 'B');
      expect(swaps.single.toName, 'Name B');
      expect(swaps.single.fromName, 'was A');
    });

    test('the latest exercise of a chain wins (A to C)', () {
      final s = session([
        ex('e1', 0, definition: 'B', from: 'A', row: _row1),
        ex('e2', 1, definition: 'C', from: 'A', row: _row1),
      ]);
      final swaps = programSwapsFor(s, plan());
      expect(swaps.map((e) => e.toDefinitionUuid), ['C']);
    });

    test('the exercise added last wins over a higher position', () {
      final moved = session([
        ex('e2', 0, definition: 'C', from: 'A', row: _row1, added: 9),
        ex('e1', 1, definition: 'B', from: 'A', row: _row1, added: 5),
      ]);
      expect(programSwapsFor(moved, plan()).map((e) => e.toDefinitionUuid), [
        'C',
      ]);
      final swappedBack = session([
        ex('e2', 0, definition: 'A', row: _row1, added: 9),
        ex('e1', 1, definition: 'B', from: 'A', row: _row1, added: 5),
      ]);
      expect(programSwapsFor(swappedBack, plan()), isEmpty);
    });

    test('skips a row that is gone or changed', () {
      final gone = session([
        ex('e1', 0, definition: 'B', from: 'A', row: 'missing'),
      ]);
      expect(programSwapsFor(gone, plan()), isEmpty);
      final changed = session([
        ex('e1', 0, definition: 'B', from: 'Z', row: _row1),
      ]);
      expect(programSwapsFor(changed, plan()), isEmpty);
    });

    test('empty without a plan, program or for an archived workout', () {
      final s = session([ex('e1', 0, definition: 'B', from: 'A', row: _row1)]);
      expect(programSwapsFor(s, null), isEmpty);
      expect(programSwapsFor(s, plan(program: null)), isEmpty);
      expect(programSwapsFor(s, plan(programArchived: 5)), isEmpty);
    });
  });

  group('applyProgramSwaps', () {
    late Directory directory;
    late Store store;
    late ObjectBoxWorkoutLibraryRepository library;
    late ObjectBoxProgramRepository programs;
    late String planUuid;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('beyondrep-swap-prog-');
      store = Store(getObjectBoxModel(), directory: directory.path);
      library = ObjectBoxWorkoutLibraryRepository(store);
      programs = ObjectBoxProgramRepository(store);
      planUuid = importSwapProgram(
        programs,
        ['builtin.v1.synthetic-press', 'builtin.v1.synthetic-row'],
        timedIds: const {'builtin.v1.synthetic-row'},
      );
      library.materializeCatalogExercise(
        id: 'builtin.v1.synthetic-fly',
        name: 'Fly',
        muscleGroup: 'Chest',
        equipment: 'Dumbbell',
        category: 'Push',
        mode: 'reps_load',
        release: 4,
        primaryMuscles: const ['chest'],
        secondaryMuscles: const [],
      );
    });

    tearDown(() {
      store.close();
      directory.deleteSync(recursive: true);
    });

    int pendingProgramEntries() => store
        .box<ProgramSyncOutboxEntity>()
        .getAll()
        .where((e) => e.state == 'pending')
        .length;

    test('changes only the row exercise and queues the program', () {
      final before = library.getPlan(planUuid)!;
      final target = before.exercises.first;
      store.box<ProgramSyncOutboxEntity>().removeAll();
      final changed = applyProgramSwaps(library, before, [
        ProgramSwap(
          planExerciseUuid: target.uuid,
          fromName: 'Press',
          toName: 'Fly',
          toDefinitionUuid: 'builtin.v1.synthetic-fly',
        ),
      ]);
      expect(changed, 1);
      final after = library.getPlan(planUuid)!;
      final row = after.exercises.firstWhere((r) => r.uuid == target.uuid);
      expect(row.exerciseUuid, 'builtin.v1.synthetic-fly');
      expect(row.targetSets, target.targetSets);
      expect(row.targetRepsMin, target.targetRepsMin);
      expect(row.targetRepsMax, target.targetRepsMax);
      expect(row.restSeconds, target.restSeconds);
      expect(row.notes, target.notes);
      expect(row.position, target.position);
      expect(
        after.exercises.last.exerciseUuid,
        before.exercises.last.exerciseUuid,
      );
      expect(pendingProgramEntries(), 1);
    });

    test('keeps the duration target of a timed row', () {
      final before = library.getPlan(planUuid)!;
      final timed = before.exercises.last;
      expect(timed.targetDurationSeconds, 45);
      library.materializeCatalogExercise(
        id: 'builtin.v1.synthetic-hold',
        name: 'Hold',
        muscleGroup: 'Chest',
        equipment: 'Bodyweight',
        category: 'Core',
        mode: 'duration',
        release: 4,
        primaryMuscles: const ['chest'],
        secondaryMuscles: const [],
      );
      expect(
        applyProgramSwaps(library, before, [
          ProgramSwap(
            planExerciseUuid: timed.uuid,
            fromName: 'Row',
            toName: 'Hold',
            toDefinitionUuid: 'builtin.v1.synthetic-hold',
          ),
        ]),
        1,
      );
      final row = library.getPlan(planUuid)!.exercises.last;
      expect(row.exerciseUuid, 'builtin.v1.synthetic-hold');
      expect(row.targetDurationSeconds, 45);
      expect(row.targetRepsMin, isNull);
    });

    test('a stale plan returns 0 and changes nothing', () {
      final before = library.getPlan(planUuid)!;
      // Someone else saved the workout meanwhile.
      library.savePlan(
        uuid: before.uuid,
        name: before.name,
        description: before.description,
        exercises: before.exercises,
        expectedUpdatedAtMs: before.updatedAtMs,
      );
      final saved = library.getPlan(planUuid)!;
      expect(
        applyProgramSwaps(library, before, [
          ProgramSwap(
            planExerciseUuid: before.exercises.first.uuid,
            fromName: 'Press',
            toName: 'Fly',
            toDefinitionUuid: 'builtin.v1.synthetic-fly',
          ),
        ]),
        0,
      );
      final after = library.getPlan(planUuid)!;
      expect(after.updatedAtMs, saved.updatedAtMs);
      expect(
        after.exercises.map((r) => r.exerciseUuid),
        saved.exercises.map((r) => r.exerciseUuid),
      );
    });
  });
}
