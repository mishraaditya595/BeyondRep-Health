import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/progress/domain/set_pr_badges.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _def = 'def-bench';

WorkoutSetRecord _set(
  String id, {
  int? load,
  int? reps,
  int? seconds,
  int? metres,
  int position = 0,
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  List<SetDrop> drops = const [],
  String exercise = 'e',
}) => WorkoutSetRecord(
  uuid: id,
  exerciseUuid: exercise,
  position: position,
  kind: kind,
  status: status,
  reps: reps,
  loadGrams: load,
  durationSeconds: seconds,
  distanceMeters: metres,
  drops: drops,
  completedAtUtc: DateTime.utc(2026, 11, 1),
);

WorkoutSessionRecord _session(
  String id,
  int day,
  List<WorkoutSetRecord> sets, {
  String def = _def,
  WorkoutStatus status = WorkoutStatus.completed,
}) => WorkoutSessionRecord(
  uuid: id,
  name: id,
  status: status,
  startedAtUtc: DateTime.utc(2026, 11, day, 9),
  completedAtUtc: status == WorkoutStatus.completed
      ? DateTime.utc(2026, 11, day, 10)
      : null,
  originalOffsetMinutes: 0,
  revision: 1,
  exercises: [
    WorkoutExerciseRecord(
      uuid: 'e',
      sessionUuid: id,
      nameSnapshot: 'Bench press',
      definitionUuid: def,
      position: 0,
    ),
  ],
  sets: sets,
);

Map<String, List<PrKind>> _badges(
  List<WorkoutSessionRecord> all,
  WorkoutSessionRecord session,
) => setPrBadges(
  history: WorkoutHistorySnapshot(sessions: all),
  session: session,
  exercise: session.exercises.first,
);

void main() {
  final past = _session('past', 1, [_set('p', load: 80000, reps: 5)]);

  test('a heavier set earns PR weight first, then 1RM and set', () {
    final now = _session('now', 5, [_set('n', load: 90000, reps: 5)]);
    final badges = _badges([past, now], now);
    expect(badges['n'], [PrKind.weight, PrKind.oneRepMax, PrKind.set]);
    expect(badges['n']!.first.label, 'PR weight');
    expect(PrKind.oneRepMax.label, 'PR 1RM');
    expect(PrKind.set.label, 'PR set');
    expect(PrKind.time.label, 'PR time');
  });

  test('PR 1RM without a heavier weight', () {
    // 80 kg x 5 = 93.3 kg estimate; 80 kg x 8 = 101.3 kg, same weight.
    final now = _session('now', 5, [_set('n', load: 80000, reps: 8)]);
    expect(_badges([past, now], now)['n'], [PrKind.oneRepMax, PrKind.set]);
  });

  test('PR set without a heavier weight or a better 1RM', () {
    final base = _session('base', 1, [_set('b', load: 100000, reps: 12)]);
    // 100 kg x 12 -> 140 kg estimate; 90 kg x 15 -> reps over 12, no 1RM;
    // volume 1350 > 1200.
    final now = _session('now', 5, [_set('n', load: 90000, reps: 15)]);
    expect(_badges([base, now], now)['n'], [PrKind.set]);
  });

  test('a tie is not a PR', () {
    final now = _session('now', 5, [_set('n', load: 80000, reps: 5)]);
    expect(_badges([past, now], now), isEmpty);
  });

  test('first time doing the exercise earns nothing', () {
    final now = _session('now', 5, [_set('n', load: 90000, reps: 5)]);
    expect(_badges([now], now), isEmpty);
  });

  test('later sessions and other exercises are not history', () {
    final now = _session('now', 5, [_set('n', load: 90000, reps: 5)]);
    final later = _session('later', 9, [_set('l', load: 120000, reps: 5)]);
    final other = _session('other', 2, [
      _set('o', load: 150000, reps: 5),
    ], def: 'def-squat');
    expect(_badges([later, other, now], now), isEmpty);
    expect(_badges([past, later, other, now], now)['n'], isNotEmpty);
  });

  test('an unfinished session is not history', () {
    final paused = _session('paused', 2, [
      _set('x', load: 200000, reps: 5),
    ], status: WorkoutStatus.paused);
    final now = _session('now', 5, [_set('n', load: 90000, reps: 5)]);
    expect(_badges([past, paused, now], now)['n'], isNotEmpty);
  });

  test('warm-ups and unticked sets never count, either side', () {
    final heavyWarm = _session('warm', 2, [
      _set('w', load: 150000, reps: 5, kind: WorkoutSetKind.warmup),
      _set(
        'u',
        load: 150000,
        reps: 5,
        status: WorkoutSetStatus.skipped,
        position: 1,
      ),
    ]);
    final now = _session('now', 5, [
      _set('a', load: 90000, reps: 5, kind: WorkoutSetKind.warmup),
      _set(
        'b',
        load: 90000,
        reps: 5,
        status: WorkoutSetStatus.planned,
        position: 1,
      ),
      _set('c', load: 90000, reps: 5, position: 2),
    ]);
    final badges = _badges([past, heavyWarm, now], now);
    expect(badges.keys, ['c']);
  });

  test('drops count towards PR set', () {
    final now = _session('now', 5, [
      _set(
        'n',
        load: 80000,
        reps: 5,
        drops: const [SetDrop(loadGrams: 60000, reps: 8)],
      ),
    ]);
    // Same weight, same 1RM; volume 400 + 480 kg beats 400 kg.
    expect(_badges([past, now], now)['n'], [PrKind.set]);
  });

  test('a timed set earns PR time for the longest hold', () {
    final plank = _session('plank', 1, [_set('p', seconds: 60)]);
    final now = _session('now', 5, [
      _set('n', seconds: 75),
      _set('t', seconds: 60, position: 1),
    ]);
    final badges = _badges([plank, now], now);
    expect(badges['n'], [PrKind.time]);
    expect(badges.containsKey('t'), isFalse);
  });

  test('a carry earns PR distance and PR weight', () {
    final before = _session('before', 1, [_set('p', metres: 40, load: 60000)]);
    final now = _session('now', 5, [
      _set('far', metres: 50, load: 60000),
      _set('heavy', metres: 20, load: 70000, position: 1),
      _set('both', metres: 45, load: 65000, position: 2),
      _set('tie', metres: 40, load: 60000, position: 3),
    ]);
    final badges = _badges([before, now], now);
    expect(badges['far'], [PrKind.distance]);
    expect(badges['heavy'], [PrKind.weight]);
    expect(badges['both'], [PrKind.weight, PrKind.distance]);
    expect(badges.containsKey('tie'), isFalse);
    expect(PrKind.distance.label, 'PR distance');
  });

  test('a sprint with its time earns no PR time', () {
    final before = _session('before', 1, [_set('p', metres: 20, seconds: 3)]);
    final now = _session('now', 5, [_set('n', metres: 20, seconds: 5)]);
    expect(_badges([before, now], now), isEmpty);
  });

  test('a heavier loaded hold earns PR weight', () {
    final before = _session('before', 1, [_set('p', seconds: 45, load: 20000)]);
    final now = _session('now', 5, [_set('n', seconds: 60, load: 24000)]);
    expect(_badges([before, now], now)['n'], [PrKind.weight, PrKind.time]);
  });

  test('pounds and kilograms compare by grams', () {
    final lb = _session('lb', 1, [
      WorkoutSetRecord(
        uuid: 'p',
        exerciseUuid: 'e',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: 5,
        loadGrams: 90718, // 200 lb
        inputUnit: LoadUnit.lb,
        completedAtUtc: DateTime.utc(2026, 11, 1),
      ),
    ]);
    // 91 kg beats 200 lb (90.718 kg) only when compared in grams; the raw
    // numbers (91 against 200) would say otherwise.
    final now = _session('now', 5, [_set('n', load: 91000, reps: 5)]);
    expect(_badges([lb, now], now)['n'], contains(PrKind.weight));
  });

  test('sessions completed at the same instant are not history of each '
      'other', () {
    final a = _session('a', 5, [_set('a1', load: 90000, reps: 5)]);
    final b = _session('b', 5, [_set('b1', load: 80000, reps: 5)]);
    expect(_badges([past, a, b], a)['a1'], contains(PrKind.weight));
    expect(_badges([a, b], a), isEmpty);
    expect(_badges([a, b], b), isEmpty);
  });

  test('exercises without a definition earn nothing', () {
    final nodef = WorkoutSessionRecord(
      uuid: 'now',
      name: 'now',
      status: WorkoutStatus.completed,
      startedAtUtc: DateTime.utc(2026, 11, 5, 9),
      completedAtUtc: DateTime.utc(2026, 11, 5, 10),
      originalOffsetMinutes: 0,
      revision: 1,
      exercises: const [
        WorkoutExerciseRecord(
          uuid: 'e',
          sessionUuid: 'now',
          nameSnapshot: 'Custom',
          position: 0,
        ),
      ],
      sets: [_set('n', load: 90000, reps: 5)],
    );
    expect(_badges([past, nodef], nodef), isEmpty);
  });

  test('two exercises in one session are judged separately', () {
    final squatPast = _session('sp', 1, [
      _set('sp1', load: 100000, reps: 5, exercise: 'e'),
    ], def: 'def-squat');
    final both = WorkoutSessionRecord(
      uuid: 'now',
      name: 'now',
      status: WorkoutStatus.completed,
      startedAtUtc: DateTime.utc(2026, 11, 5, 9),
      completedAtUtc: DateTime.utc(2026, 11, 5, 10),
      originalOffsetMinutes: 0,
      revision: 1,
      exercises: const [
        WorkoutExerciseRecord(
          uuid: 'eb',
          sessionUuid: 'now',
          nameSnapshot: 'Bench press',
          definitionUuid: _def,
          position: 0,
        ),
        WorkoutExerciseRecord(
          uuid: 'es',
          sessionUuid: 'now',
          nameSnapshot: 'Squat',
          definitionUuid: 'def-squat',
          position: 1,
        ),
      ],
      sets: [
        _set('bench', load: 90000, reps: 5, exercise: 'eb'),
        _set('squat', load: 90000, reps: 5, exercise: 'es'),
      ],
    );
    final all = WorkoutHistorySnapshot(sessions: [past, squatPast, both]);
    final bench = setPrBadges(
      history: all,
      session: both,
      exercise: both.exercises[0],
    );
    final squat = setPrBadges(
      history: all,
      session: both,
      exercise: both.exercises[1],
    );
    expect(bench.keys, ['bench']);
    expect(squat, isEmpty);
  });
}
