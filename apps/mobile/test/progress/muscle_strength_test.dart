import 'package:beyondrep/features/progress/domain/muscle_strength.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2026-12-15: the six months are Jul to Dec.
final today = DateTime.utc(2026, 12, 15);

/// A finished session of [finished] with one completed working set of [kg]
/// for [exercise], a catalogue exercise working [primary] (or a custom one
/// of logged [group] when [primary] is empty).
WorkoutSessionRecord lift(
  DateTime finished,
  String exercise,
  double kg, {
  List<String> primary = const ['chest'],
  List<String> secondary = const [],
  String group = '',
  WorkoutSetKind kind = WorkoutSetKind.working,
  String? name,
}) {
  final id = '${finished.toIso8601String()}-$exercise';
  return WorkoutSessionRecord(
    uuid: id,
    name: id,
    status: WorkoutStatus.completed,
    startedAtUtc: finished.subtract(const Duration(minutes: 40)),
    completedAtUtc: finished,
    originalOffsetMinutes: 0,
    revision: 3,
    exercises: [
      WorkoutExerciseRecord(
        uuid: '$id-e',
        sessionUuid: id,
        definitionUuid: exercise,
        nameSnapshot: name ?? exercise,
        position: 0,
        muscleSnapshot: group,
        primaryMusclesSnapshot: primary,
        secondaryMusclesSnapshot: secondary,
      ),
    ],
    sets: [
      WorkoutSetRecord(
        uuid: '$id-s',
        exerciseUuid: '$id-e',
        position: 0,
        kind: kind,
        status: WorkoutSetStatus.completed,
        reps: 5,
        loadGrams: (kg * 1000).round(),
      ),
    ],
  );
}

MuscleStrength of(List<MuscleStrength> all, String muscle) =>
    all.firstWhere((m) => m.muscle == muscle);

void main() {
  test('returns all 17 muscles in display order', () {
    final all = muscleStrength(today: today, sessions: const []);
    expect(all, hasLength(17));
    expect(all.first.muscle, 'chest');
    expect(all.every((m) => !m.hasTrend && m.entries == 0), isTrue);
  });

  test('a gap month is null, not zero, and the first month is 0', () {
    final all = muscleStrength(
      today: today,
      sessions: [
        lift(DateTime.utc(2026, 7, 5), 'bench', 60),
        lift(DateTime.utc(2026, 9, 5), 'bench', 66),
        lift(DateTime.utc(2026, 12, 5), 'bench', 69),
      ],
    );
    final chest = of(all, 'chest');
    expect(chest.percent, [
      0.0,
      null,
      closeTo(10, 0.01),
      null,
      null,
      closeTo(15, 0.01),
    ]);
    expect(chest.hasTrend, isTrue);
    expect(chest.latestPercent, closeTo(15, 0.01));
    expect(chest.exercises.single.firstGrams, 60000);
    expect(chest.exercises.single.latestGrams, 69000);
    expect(chest.exercises.single.percent, closeTo(15, 0.01));
  });

  test('one month of logs is not a trend', () {
    final all = muscleStrength(
      today: today,
      sessions: [lift(DateTime.utc(2026, 12, 5), 'bench', 60)],
    );
    expect(of(all, 'chest').hasTrend, isFalse);
    expect(of(all, 'chest').entries, 1);
    expect(of(all, 'chest').exercises.single.percent, isNull);
  });

  test('a new exercise has no change before its second month', () {
    final all = muscleStrength(
      today: today,
      sessions: [
        lift(DateTime.utc(2026, 7, 5), 'bench', 60),
        lift(DateTime.utc(2026, 8, 5), 'bench', 63),
        lift(DateTime.utc(2026, 8, 6), 'fly', 10),
      ],
    );
    expect(of(all, 'chest').percent, [
      0.0,
      closeTo(5, 0.01),
      null,
      null,
      null,
      null,
    ]);
  });

  test('two exercises of one muscle average; secondary is not counted', () {
    final all = muscleStrength(
      today: today,
      sessions: [
        lift(DateTime.utc(2026, 11, 5), 'bench', 60, secondary: ['triceps']),
        lift(DateTime.utc(2026, 11, 6), 'fly', 10),
        lift(DateTime.utc(2026, 12, 5), 'bench', 66, secondary: ['triceps']),
        lift(DateTime.utc(2026, 12, 6), 'fly', 11),
      ],
    );
    expect(of(all, 'chest').percent.last, closeTo(10, 0.01));
    expect(of(all, 'triceps').entries, 0);
  });

  test('a custom exercise counts for its logged group', () {
    final all = muscleStrength(
      today: today,
      sessions: [
        lift(
          DateTime.utc(2026, 11, 5),
          'my row',
          40,
          primary: [],
          group: 'Back',
        ),
        lift(
          DateTime.utc(2026, 12, 5),
          'my row',
          44,
          primary: [],
          group: 'Back',
        ),
      ],
    );
    expect(of(all, 'lats').hasTrend, isTrue);
    expect(of(all, 'lowerBack').hasTrend, isTrue);
  });

  test('warm-up sets add no point', () {
    final all = muscleStrength(
      today: today,
      sessions: [
        lift(
          DateTime.utc(2026, 11, 5),
          'bench',
          60,
          kind: WorkoutSetKind.warmup,
        ),
      ],
    );
    expect(of(all, 'chest').entries, 0);
  });

  test('two exercises with the same name both count', () {
    final all = muscleStrength(
      today: today,
      sessions: [
        lift(
          DateTime.utc(2026, 11, 5),
          'row-bb',
          40,
          primary: ['lats'],
          name: 'Row',
        ),
        lift(
          DateTime.utc(2026, 12, 5),
          'row-bb',
          44,
          primary: ['lats'],
          name: 'Row',
        ),
        lift(
          DateTime.utc(2026, 11, 6),
          'row-db',
          20,
          primary: ['lats'],
          name: 'Row',
        ),
        lift(
          DateTime.utc(2026, 12, 6),
          'row-db',
          20,
          primary: ['lats'],
          name: 'Row',
        ),
      ],
    );
    final lats = of(all, 'lats');
    expect(lats.exercises, hasLength(2));
    expect(lats.percent.last, closeTo(5, 0.01));
  });

  test('a snapshot of unknown muscle names falls back to the group', () {
    final all = muscleStrength(
      today: today,
      sessions: [
        lift(
          DateTime.utc(2026, 11, 5),
          'x',
          40,
          primary: ['legacy'],
          group: 'Chest',
        ),
        lift(
          DateTime.utc(2026, 12, 5),
          'x',
          44,
          primary: ['legacy'],
          group: 'Chest',
        ),
      ],
    );
    expect(of(all, 'chest').hasTrend, isTrue);
  });

  test('the window crosses a year boundary', () {
    final all = muscleStrength(
      today: DateTime.utc(2027, 1, 15),
      sessions: [
        lift(DateTime.utc(2026, 12, 5), 'bench', 60),
        lift(DateTime.utc(2027, 1, 5), 'bench', 66),
        lift(DateTime.utc(2026, 7, 5), 'bench', 10),
      ],
    );
    // Aug 2026 to Jan 2027; July is outside.
    expect(of(all, 'chest').percent, [
      null,
      null,
      null,
      null,
      0.0,
      closeTo(10, 0.01),
    ]);
  });
}
