import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/train/domain/session_stats.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutExerciseRecord exercise(
  String uuid, {
  String name = 'Barbell row',
  String equipment = 'Barbell',
  List<String> primary = const ['lats'],
  List<String> secondary = const ['biceps'],
}) => WorkoutExerciseRecord(
  uuid: uuid,
  sessionUuid: 's',
  nameSnapshot: name,
  position: 0,
  equipmentSnapshot: equipment,
  primaryMusclesSnapshot: primary,
  secondaryMusclesSnapshot: secondary,
);

WorkoutSetRecord set(
  String uuid, {
  String exercise = 'e1',
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  int? reps = 10,
  int? loadGrams = 50000,
  int? durationSeconds,
  List<SetDrop> drops = const [],
}) => WorkoutSetRecord(
  uuid: uuid,
  exerciseUuid: exercise,
  position: 0,
  kind: kind,
  status: status,
  reps: reps,
  loadGrams: loadGrams,
  durationSeconds: durationSeconds,
  drops: drops,
);

WorkoutSessionRecord session(
  List<WorkoutSetRecord> sets, {
  List<WorkoutExerciseRecord>? exercises,
}) => WorkoutSessionRecord(
  uuid: 's',
  name: 'Pull day',
  status: WorkoutStatus.inProgress,
  startedAtUtc: DateTime.utc(2026, 12, 11, 8),
  originalOffsetMinutes: 0,
  revision: 1,
  exercises: exercises ?? [exercise('e1')],
  sets: sets,
);

void main() {
  test('an empty session is zero volume, zero sets and no muscles', () {
    final stats = sessionStats(session([]));
    expect(stats.volumeGrams, 0);
    expect(stats.completedWorkingSets, 0);
    expect(stats.muscles.load, isEmpty);
  });

  test('only completed working sets count', () {
    final stats = sessionStats(
      session([
        set('a'),
        set('b', kind: WorkoutSetKind.warmup),
        set('c', status: WorkoutSetStatus.planned),
      ]),
    );
    expect(stats.completedWorkingSets, 1);
    expect(stats.volumeGrams, 500000);
  });

  test('drops add to volume', () {
    final stats = sessionStats(
      session([
        set('a', drops: const [SetDrop(loadGrams: 40000, reps: 5)]),
      ]),
    );
    expect(stats.volumeGrams, 500000 + 200000);
    expect(stats.completedWorkingSets, 1);
  });

  test('a timed set counts as a set and adds no volume', () {
    final stats = sessionStats(
      session([set('a', reps: null, loadGrams: null, durationSeconds: 60)]),
    );
    expect(stats.completedWorkingSets, 1);
    expect(stats.volumeGrams, 0);
  });

  test('bodyweight reps add the body part when the weight is known', () {
    final pullUps = session(
      [set('a', reps: 8, loadGrams: null)],
      exercises: [exercise('e1', name: 'Pull-up', equipment: 'Bodyweight')],
    );
    expect(sessionStats(pullUps).volumeGrams, 0);
    expect(sessionStats(pullUps, bodyGrams: 80000).volumeGrams, 640000);
  });

  test('muscles come from ticked working sets only, secondary at half', () {
    final stats = sessionStats(
      session(
        [
          set('a'),
          set('b', exercise: 'e2', status: WorkoutSetStatus.planned),
          set('c', exercise: 'e3', kind: WorkoutSetKind.warmup),
        ],
        exercises: [
          exercise('e1'),
          exercise('e2', primary: ['chest'], secondary: []),
          exercise('e3', primary: ['quads'], secondary: []),
        ],
      ),
    );
    final lats = muscleFromName('lats')!;
    final biceps = muscleFromName('biceps')!;
    expect(stats.muscles.load[lats], 1.0);
    expect(stats.muscles.load[biceps], secondaryMuscleWeight);
    expect(stats.muscles.load.containsKey(muscleFromName('chest')), isFalse);
    expect(stats.muscles.load.containsKey(muscleFromName('quads')), isFalse);
  });

  test('exercises without muscle snapshots leave the map empty', () {
    final stats = sessionStats(
      session(
        [set('a')],
        exercises: [exercise('e1', primary: [], secondary: [])],
      ),
    );
    expect(stats.muscles.load, isEmpty);
    expect(stats.completedWorkingSets, 1);
  });
}
