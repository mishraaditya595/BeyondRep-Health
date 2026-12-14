import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/train/program_builder_state.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:flutter_test/flutter_test.dart';

class _Ids implements UuidFactory {
  var n = 0;
  @override
  String newId() =>
      '00000000-0000-4000-8000-${(n++).toString().padLeft(12, '0')}';
}

ExerciseRecord exercise(String id, {String mode = 'reps_weight'}) =>
    ExerciseRecord(
      uuid: id,
      name: id,
      muscleGroup: 'Back',
      equipment: 'Barbell',
      movementCategory: 'pull',
      inputMode: mode,
      isBuiltIn: true,
      updatedAtMs: 0,
    );

void main() {
  ProgramBuilderDraft blank() => ProgramBuilderDraft.blank(ids: _Ids());

  test('a blank draft is not dirty and a rename makes it dirty', () {
    final draft = blank();
    expect(draft.isDirty, isFalse);
    expect(draft.rename('Push Pull').isDirty, isTrue);
    expect(draft.rename('Push Pull').rename('').isDirty, isFalse);
  });

  test('a loaded draft is dirty only after a change', () {
    final loaded = ProgramBuilderDraft.loaded(
      ids: _Ids(),
      name: 'A',
      description: '',
      workouts: const [
        BuilderWorkout(planUuid: 'p1', name: 'Pull', description: '', rows: []),
      ],
    );
    expect(loaded.isDirty, isFalse);
    expect(loaded.renameWorkout(0, 'Pull day').isDirty, isTrue);
    expect(
      loaded.renameWorkout(0, 'Pull day').renameWorkout(0, 'Pull').isDirty,
      isFalse,
    );
  });

  test('addWorkout appends with a fresh plan uuid and stops at 30', () {
    var draft = blank();
    for (var i = 0; i < 31; i++) {
      draft = draft.addWorkout('W$i');
    }
    expect(draft.workouts, hasLength(30));
    expect({for (final w in draft.workouts) w.planUuid}, hasLength(30));
    expect(draft.workouts.last.name, 'W29');
  });

  test('addExercises: loaded time is 3 x 30 s, distance 3 sets only', () {
    final draft = blank().addWorkout('Carry').addExercises(0, [
      exercise('hold', mode: 'duration_load'),
      exercise('farmer', mode: 'distance_load'),
    ]);
    final [hold, farmer] = draft.workouts[0].rows;
    expect(hold.targetSets, 3);
    expect(hold.targetDurationSeconds, 30);
    expect([hold.targetRepsMin, hold.targetRepsMax], [null, null]);
    expect(farmer.targetSets, 3);
    expect(farmer.targetDurationSeconds, isNull);
    expect([farmer.targetRepsMin, farmer.targetRepsMax], [null, null]);
    expect(farmer.restSeconds, 90);
  });

  test('addExercises uses 3 x 8-12 rest 90, and 3 x 30 s for timed', () {
    final draft = blank().addWorkout('Pull').addExercises(0, [
      exercise('row'),
      exercise('plank', mode: 'duration'),
    ]);
    final rows = draft.workouts[0].rows;
    expect(rows.map((r) => r.position), [0, 1]);
    expect(
      [rows[0].targetSets, rows[0].targetRepsMin, rows[0].targetRepsMax],
      [3, 8, 12],
    );
    expect(rows[0].targetDurationSeconds, isNull);
    expect(rows[0].restSeconds, 90);
    expect(rows[1].targetDurationSeconds, 30);
    expect(rows[1].targetRepsMin, isNull);
    expect(rows[1].restSeconds, 90);
    for (final r in rows) {
      r.validate();
    }
  });

  test('setTargets and setNote change one row only', () {
    var draft = blank().addWorkout('Pull').addExercises(0, [
      exercise('row'),
      exercise('curl'),
    ]);
    final first = draft.workouts[0].rows[0].uuid;
    draft = draft.setTargets(
      0,
      first,
      sets: 4,
      repsMin: 6,
      repsMax: 8,
      restSeconds: 120,
    );
    draft = draft.setNote(0, first, 'Slow');
    final rows = draft.workouts[0].rows;
    expect(
      [rows[0].targetSets, rows[0].targetRepsMin, rows[0].targetRepsMax],
      [4, 6, 8],
    );
    expect(rows[0].restSeconds, 120);
    expect(rows[0].notes, 'Slow');
    expect(rows[1].targetSets, 3);
  });

  test('removeExercise and moveExercise keep positions in order', () {
    var draft = blank().addWorkout('Pull').addExercises(0, [
      exercise('a'),
      exercise('b'),
      exercise('c'),
    ]);
    draft = draft.moveExercise(0, 2, 0);
    expect(draft.workouts[0].rows.map((r) => r.exerciseUuid), ['c', 'a', 'b']);
    expect(draft.workouts[0].rows.map((r) => r.position), [0, 1, 2]);
    draft = draft.removeExercise(0, draft.workouts[0].rows[1].uuid);
    expect(draft.workouts[0].rows.map((r) => r.exerciseUuid), ['c', 'b']);
    expect(draft.workouts[0].rows.map((r) => r.position), [0, 1]);
  });

  test('swapExercise replaces the exercise and keeps targets and row uuid', () {
    var draft = blank().addWorkout('Pull').addExercises(0, [exercise('row')]);
    final row = draft.workouts[0].rows[0];
    draft = draft.setTargets(
      0,
      row.uuid,
      sets: 5,
      repsMin: 5,
      repsMax: 5,
      restSeconds: 180,
    );
    draft = draft.swapExercise(0, row.uuid, exercise('pulldown'));
    final swapped = draft.workouts[0].rows[0];
    expect(swapped.uuid, row.uuid);
    expect(swapped.exerciseUuid, 'pulldown');
    expect(swapped.targetSets, 5);
    expect(swapped.restSeconds, 180);
  });

  test('duplicateWorkout inserts after, names it "copy" and renews uuids', () {
    var draft = blank().addWorkout('Pull').addExercises(0, [exercise('row')]);
    draft = draft.duplicateWorkout(0);
    expect(draft.workouts.map((w) => w.name), ['Pull', 'Pull copy']);
    final a = draft.workouts[0];
    final b = draft.workouts[1];
    expect(b.planUuid, isNot(a.planUuid));
    expect(b.rows[0].uuid, isNot(a.rows[0].uuid));
    expect(b.rows[0].exerciseUuid, 'row');
  });

  test('moveWorkout and removeWorkout', () {
    var draft = blank().addWorkout('A').addWorkout('B').addWorkout('C');
    draft = draft.moveWorkout(0, 2);
    expect(draft.workouts.map((w) => w.name), ['B', 'C', 'A']);
    draft = draft.moveWorkout(2, 0);
    expect(draft.workouts.map((w) => w.name), ['A', 'B', 'C']);
    draft = draft.removeWorkout(1);
    expect(draft.workouts.map((w) => w.name), ['A', 'C']);
  });

  test('toRoutine returns the drafts in order', () {
    final draft = blank()
        .rename('P')
        .addWorkout('A')
        .addExercises(0, [exercise('row')])
        .addWorkout('B');
    final routine = draft.toRoutine();
    expect(routine.map((w) => w.name), ['A', 'B']);
    expect(routine[0].rows, hasLength(1));
    expect(routine[0].planUuid, draft.workouts[0].planUuid);
  });
}
