import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/progress/domain/exercise_performance.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

const def = 'builtin.v1.lat-pulldown';

WorkoutSetRecord set(
  String id,
  int position, {
  int? reps,
  int? seconds,
  int? metres,
  int? grams,
  LoadUnit unit = LoadUnit.kg,
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  List<SetDrop> drops = const [],
  String exercise = 'e1',
}) => WorkoutSetRecord(
  uuid: id,
  exerciseUuid: exercise,
  position: position,
  kind: kind,
  status: status,
  reps: reps,
  durationSeconds: seconds,
  distanceMeters: metres,
  loadGrams: grams,
  inputUnit: unit,
  completedAtUtc: status == WorkoutSetStatus.completed
      ? DateTime.utc(2026, 1, 1)
      : null,
  drops: drops,
);

WorkoutSessionRecord session(
  String id,
  DateTime at,
  List<WorkoutSetRecord> sets, {
  String definition = def,
  WorkoutStatus status = WorkoutStatus.completed,
  String name = 'Pull day',
}) => WorkoutSessionRecord(
  uuid: id,
  name: name,
  status: status,
  startedAtUtc: at.subtract(const Duration(hours: 1)),
  completedAtUtc: status == WorkoutStatus.completed ? at : null,
  originalOffsetMinutes: 60,
  revision: 1,
  exercises: [
    WorkoutExerciseRecord(
      uuid: 'e1',
      sessionUuid: id,
      definitionUuid: definition,
      nameSnapshot: 'Lat Pulldown',
      position: 0,
    ),
  ],
  sets: sets,
);

ExercisePerformance perf(List<WorkoutSessionRecord> sessions) =>
    exercisePerformance(WorkoutHistorySnapshot(sessions: sessions), def);

void main() {
  final nov = DateTime.utc(2026, 11, 1, 10);
  final dec = DateTime.utc(2026, 12, 1, 10);

  test('an empty snapshot is empty', () {
    final p = perf(const []);
    expect(p.isEmpty, isTrue);
    expect(p.sessions, isEmpty);
    expect(p.heaviestGrams, isNull);
    expect(p.series(ExerciseMetric.heaviestWeight), isEmpty);
  });

  test('epley is limited to 1 to 12 reps', () {
    expect(epleyOneRepMax(50000, 7), closeTo(61666.67, 0.01));
    expect(epleyOneRepMax(50000, 1), closeTo(51666.67, 0.01));
    expect(epleyOneRepMax(50000, 13), isNull);
    expect(epleyOneRepMax(50000, 0), isNull);
  });

  test('warm-ups, skipped and planned sets count in no record', () {
    final p = perf([
      session('s1', nov, [
        set('a', 0, reps: 10, grams: 100000, kind: WorkoutSetKind.warmup),
        set('b', 1, reps: 8, grams: 120000, status: WorkoutSetStatus.skipped),
        set('c', 2, reps: 8, grams: 130000, status: WorkoutSetStatus.planned),
        set('d', 3, reps: 6, grams: 50000),
      ]),
    ]);
    expect(p.heaviestGrams, 50000);
    expect(p.setRecords, {6: 50000});
    expect(p.bestSet?.loadGrams, 50000);
    expect(p.series(ExerciseMetric.heaviestWeight).single.value, 50);
    // History keeps the warm-up but not the skipped or planned sets.
    expect(p.sessions.single.sets.map((s) => s.uuid), ['a', 'd']);
  });

  test('drops add to volume but not to weight, 1RM or set records', () {
    final p = perf([
      session('s1', nov, [
        set(
          'a',
          0,
          reps: 8,
          grams: 45000,
          drops: const [SetDrop(loadGrams: 35000, reps: 4)],
        ),
      ]),
    ]);
    expect(p.heaviestGrams, 45000);
    expect(p.setRecords, {8: 45000});
    expect(p.bestOneRepMaxGrams, closeTo(45000 * (1 + 8 / 30), 0.01));
    expect(p.bestSet?.volumeGrams, 45000 * 8 + 35000 * 4);
    expect(p.bestSessionVolumeGrams, 45000 * 8 + 35000 * 4);
    expect(
      p.series(ExerciseMetric.bestSetVolume).single.value,
      closeTo(500, 0.001),
    );
  });

  test('set records keep the exact rep counts', () {
    final p = perf([
      session('s1', nov, [
        set('a', 0, reps: 6, grams: 50000),
        set('b', 1, reps: 8, grams: 45000),
        set('c', 2, reps: 8, grams: 40000),
      ]),
    ]);
    expect(p.setRecords.keys.toList(), [6, 8]);
    expect(p.setRecords[6], 50000);
    expect(p.setRecords[8], 45000);
  });

  test('best set and session volume', () {
    final p = perf([
      session('s1', nov, [
        set('a', 0, reps: 12, grams: 45000),
        set('b', 1, reps: 6, grams: 50000),
      ]),
      session('s2', dec, [set('c', 0, reps: 10, grams: 40000)]),
    ]);
    expect(p.bestSet?.loadGrams, 45000);
    expect(p.bestSet?.reps, 12);
    expect(p.bestSet?.volumeGrams, 540000);
    expect(p.bestSessionVolumeGrams, 540000 + 300000);
  });

  test('kg and lb sets compare by grams and show the newest set unit', () {
    final lb100 = LoadUnits.toGrams(100, LoadUnit.lb);
    final p = perf([
      session('s1', nov, [set('a', 0, reps: 5, grams: 50000)]),
      session('s2', dec, [
        set('b', 0, reps: 5, grams: lb100, unit: LoadUnit.lb),
      ]),
    ]);
    expect(p.unit, LoadUnit.lb);
    expect(p.heaviestGrams, 50000);
    expect(p.toDisplay(50000), closeTo(110.23, 0.01));
    final series = p.series(ExerciseMetric.heaviestWeight);
    expect(series.map((e) => e.value.round()), [110, 100]);
  });

  test('a timed exercise has longest time and no weight', () {
    final p = perf([
      session('s1', nov, [set('a', 0, seconds: 40)]),
      session('s2', dec, [set('b', 0, seconds: 30), set('c', 1, seconds: 45)]),
    ]);
    expect(p.kind, ExerciseKind.timed);
    expect(p.longestSeconds, 45);
    expect(p.bestSessionSeconds, 75);
    expect(p.heaviestGrams, isNull);
    expect(p.bestOneRepMaxGrams, isNull);
    expect(p.series(ExerciseMetric.heaviestWeight).map((e) => e.value), [
      40,
      45,
    ]);
  });

  test('a carry has longest and best session distance and heaviest load', () {
    final p = perf([
      session('s1', nov, [
        set('a', 0, metres: 40, grams: 60000),
        set('w', 1, metres: 90, grams: 99000, kind: WorkoutSetKind.warmup),
      ]),
      session('s2', dec, [
        set('b', 0, metres: 20, grams: 80000),
        set('c', 1, metres: 30, grams: 70000),
      ]),
    ]);
    expect(p.kind, ExerciseKind.distance);
    expect(p.longestMeters, 40);
    expect(p.bestSessionMeters, 50);
    expect(p.heaviestGrams, 80000);
    expect(p.longestSeconds, isNull);
    expect(p.bestOneRepMaxGrams, isNull);
    expect(p.bestSet, isNull);
    expect(p.setRecords, isEmpty);
    expect(p.series(ExerciseMetric.heaviestWeight).map((e) => e.value), [
      40,
      30,
    ]);
  });

  test('a sprint with its time is a distance exercise, not a timed one', () {
    final p = perf([
      session('s1', nov, [set('a', 0, metres: 20, seconds: 4)]),
    ]);
    expect(p.kind, ExerciseKind.distance);
    expect(p.longestMeters, 20);
    expect(p.heaviestGrams, isNull);
  });

  test('a loaded hold has longest time and heaviest load', () {
    final p = perf([
      session('s1', nov, [set('a', 0, seconds: 45, grams: 20000)]),
      session('s2', dec, [set('b', 0, seconds: 30, grams: 24000)]),
    ]);
    expect(p.kind, ExerciseKind.timed);
    expect(p.longestSeconds, 45);
    expect(p.heaviestGrams, 24000);
  });

  test('a load-less reps exercise is bodyweight', () {
    final p = perf([
      session('s1', nov, [set('a', 0, reps: 10), set('b', 1, reps: 12)]),
      session('s2', dec, [set('c', 0, reps: 9), set('d', 1, reps: 8)]),
    ]);
    expect(p.kind, ExerciseKind.bodyweight);
    expect(p.mostReps, 12);
    expect(p.mostRepsInSession, 22);
    expect(p.heaviestGrams, isNull);
    expect(p.setRecords, isEmpty);
    expect(p.series(ExerciseMetric.oneRepMax).map((e) => e.value), [12, 9]);
  });

  test('other exercises and unfinished sessions are ignored', () {
    final p = perf([
      session('s1', nov, [set('a', 0, reps: 5, grams: 99000)], definition: 'x'),
      session('s2', dec, [
        set('b', 0, reps: 5, grams: 98000),
      ], status: WorkoutStatus.inProgress),
      session('s3', dec, [set('c', 0, reps: 5, grams: 40000)]),
    ]);
    expect(p.sessions.map((s) => s.sessionUuid), ['s3']);
    expect(p.heaviestGrams, 40000);
  });

  test('sessions come newest first and a series oldest first', () {
    final p = perf([
      session('s1', nov, [set('a', 0, reps: 5, grams: 40000)]),
      session('s2', dec, [set('b', 0, reps: 5, grams: 50000)]),
    ]);
    expect(p.sessions.map((s) => s.sessionUuid), ['s2', 's1']);
    expect(p.sessions.first.sessionName, 'Pull day');
    expect(p.sessions.first.originalOffsetMinutes, 60);
    final series = p.series(ExerciseMetric.heaviestWeight);
    expect(series.map((e) => e.value), [40, 50]);
    expect(series.first.at, nov);
  });

  test('series(since) filters older sessions', () {
    final p = perf([
      session('s1', nov, [set('a', 0, reps: 5, grams: 40000)]),
      session('s2', dec, [set('b', 0, reps: 5, grams: 50000)]),
    ]);
    final series = p.series(
      ExerciseMetric.heaviestWeight,
      since: DateTime.utc(2026, 11, 15),
    );
    expect(series.map((e) => e.value), [50]);
  });

  test('one rep max skips sessions with only sets above 12 reps', () {
    final p = perf([
      session('s1', nov, [set('a', 0, reps: 15, grams: 20000)]),
    ]);
    expect(p.bestOneRepMaxGrams, isNull);
    expect(p.series(ExerciseMetric.oneRepMax), isEmpty);
    expect(p.series(ExerciseMetric.heaviestWeight), hasLength(1));
  });

  test('kind: any timed set makes it timed, any load makes it weighted', () {
    // Newest session has no load, an older one did: still weighted.
    final weighted = perf([
      session('s1', nov, [set('a', 0, reps: 5, grams: 20000)]),
      session('s2', dec, [set('b', 0, reps: 10)]),
    ]);
    expect(weighted.kind, ExerciseKind.weighted);
    expect(weighted.heaviestGrams, 20000);
    // Newest set is a plain rep set but an older one was timed.
    final timed = perf([
      session('s1', nov, [set('a', 0, seconds: 30)]),
      session('s2', dec, [set('b', 0, reps: 5)]),
    ]);
    expect(timed.kind, ExerciseKind.timed);
  });

  test('sets with zero reps never count', () {
    final p = perf([
      session('s1', nov, [
        set('a', 0, reps: 0, grams: 90000),
        set('b', 1, reps: 5, grams: 40000),
      ]),
    ]);
    expect(p.heaviestGrams, 40000);
    expect(p.setRecords, {5: 40000});
    final bw = perf([
      session('s1', nov, [set('a', 0, reps: 0), set('b', 1, reps: 7)]),
    ]);
    expect(bw.kind, ExerciseKind.bodyweight);
    expect(bw.mostReps, 7);
  });

  test('the display unit is that of the newest loaded set', () {
    final p = perf([
      session('s1', nov, [
        set('a', 0, reps: 5, grams: 45359, unit: LoadUnit.lb),
      ]),
      session('s2', dec, [
        set('b', 0, reps: 5, grams: 40000),
        set('c', 1, reps: 10, unit: LoadUnit.lb),
      ]),
    ]);
    expect(p.unit, LoadUnit.kg);
  });

  test('the same exercise twice in one workout stays separate', () {
    final s = WorkoutSessionRecord(
      uuid: 'twice',
      name: 'Pull day',
      status: WorkoutStatus.completed,
      startedAtUtc: dec.subtract(const Duration(hours: 1)),
      completedAtUtc: dec,
      originalOffsetMinutes: 0,
      revision: 1,
      exercises: const [
        WorkoutExerciseRecord(
          uuid: 'second',
          sessionUuid: 'twice',
          definitionUuid: def,
          nameSnapshot: 'Lat Pulldown',
          position: 3,
        ),
        WorkoutExerciseRecord(
          uuid: 'first',
          sessionUuid: 'twice',
          definitionUuid: def,
          nameSnapshot: 'Lat Pulldown',
          position: 0,
        ),
      ],
      sets: [
        set('b', 0, reps: 8, grams: 30000, exercise: 'second'),
        set('a', 0, reps: 8, grams: 50000, exercise: 'first'),
      ],
    );
    final p = perf([s]);
    expect(p.sessions.map((e) => e.sets.single.uuid), ['a', 'b']);
    // One session: one chart point, volume summed across both blocks.
    expect(p.series(ExerciseMetric.heaviestWeight), hasLength(1));
    expect(p.bestSessionVolumeGrams, 50000 * 8 + 30000 * 8);
  });
}
