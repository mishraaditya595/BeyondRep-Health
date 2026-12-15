import 'package:beyondrep/features/health/domain/health_types.dart';
import 'package:beyondrep/features/progress/domain/training_trends.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// A finished session ending [finished] (UTC, offset 0) with one completed
/// working set per entry of [sets]: (exercise, kg, reps).
WorkoutSessionRecord session(
  String id,
  DateTime finished, {
  List<(String, double, int)> sets = const [('bench', 100, 5)],
  WorkoutStatus status = WorkoutStatus.completed,
}) {
  final exercises = {for (final s in sets) s.$1};
  return WorkoutSessionRecord(
    uuid: id,
    name: id,
    status: status,
    startedAtUtc: finished.subtract(const Duration(minutes: 40)),
    completedAtUtc: status == WorkoutStatus.completed ? finished : null,
    originalOffsetMinutes: 0,
    revision: 3,
    exercises: [
      for (final (i, e) in exercises.indexed)
        WorkoutExerciseRecord(
          uuid: '$id-$e',
          sessionUuid: id,
          definitionUuid: e,
          nameSnapshot: e,
          position: i,
        ),
    ],
    sets: [
      for (final (i, s) in sets.indexed)
        WorkoutSetRecord(
          uuid: '$id-set-$i',
          exerciseUuid: '$id-${s.$1}',
          position: i,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.completed,
          reps: s.$3,
          loadGrams: (s.$2 * 1000).round(),
        ),
    ],
  );
}

/// A finished session ending [finished] with one completed timed warm-up
/// set per exercise of [exercises], as stretches and foam rolling are
/// stored: no muscles, no load.
WorkoutSessionRecord stretchSession(
  String id,
  DateTime finished, {
  List<String> exercises = const ['hamstring-stretch'],
}) => WorkoutSessionRecord(
  uuid: id,
  name: id,
  status: WorkoutStatus.completed,
  startedAtUtc: finished.subtract(const Duration(minutes: 15)),
  completedAtUtc: finished,
  originalOffsetMinutes: 0,
  revision: 3,
  exercises: [
    for (final (i, e) in exercises.indexed)
      WorkoutExerciseRecord(
        uuid: '$id-$e',
        sessionUuid: id,
        definitionUuid: e,
        nameSnapshot: e,
        position: i,
      ),
  ],
  sets: [
    for (final (i, e) in exercises.indexed)
      WorkoutSetRecord(
        uuid: '$id-set-$i',
        exerciseUuid: '$id-$e',
        position: i,
        kind: WorkoutSetKind.warmup,
        status: WorkoutSetStatus.completed,
        durationSeconds: 60,
      ),
  ],
);

/// A finished session ending [finished] with one completed loaded carry:
/// a working set of 40 m with 60 kg and no reps.
WorkoutSessionRecord carrySession(String id, DateTime finished) =>
    WorkoutSessionRecord(
      uuid: id,
      name: id,
      status: WorkoutStatus.completed,
      startedAtUtc: finished.subtract(const Duration(minutes: 20)),
      completedAtUtc: finished,
      originalOffsetMinutes: 0,
      revision: 3,
      exercises: [
        WorkoutExerciseRecord(
          uuid: '$id-carry',
          sessionUuid: id,
          definitionUuid: 'farmer-carry',
          nameSnapshot: 'Farmer carry',
          muscleSnapshot: 'Full body',
          position: 0,
        ),
      ],
      sets: [
        WorkoutSetRecord(
          uuid: '$id-set-0',
          exerciseUuid: '$id-carry',
          position: 0,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.completed,
          distanceMeters: 40,
          loadGrams: 60000,
        ),
      ],
    );

DayValue dv(int month, int day, double value) =>
    (day: DateTime(2026, month, day), value: value);

void main() {
  // Saturday 24 Oct 2026; this week is Sun 18 to Sat 24 Oct.
  final today = DateTime.utc(2026, 10, 24);

  group('trendPeriodStarts', () {
    test('8 Sunday weeks ending with the current one', () {
      final starts = trendPeriodStarts(TrendPeriod.week, today);
      expect(starts, hasLength(8));
      expect(starts.first, DateTime.utc(2026, 8, 30));
      expect(starts.last, DateTime.utc(2026, 10, 18));
    });

    test('6 calendar months ending with the current one', () {
      final starts = trendPeriodStarts(TrendPeriod.month, today);
      expect(starts, [
        for (final m in [5, 6, 7, 8, 9, 10]) DateTime.utc(2026, m),
      ]);
    });

    test('months cross the year boundary', () {
      final starts = trendPeriodStarts(
        TrendPeriod.month,
        DateTime.utc(2027, 2, 3),
      );
      expect(starts.first, DateTime.utc(2026, 9));
      expect(starts.last, DateTime.utc(2027, 2));
    });
  });

  group('trainingTrends volume', () {
    test('sums each week and marks only the current one', () {
      final buckets = trainingTrends(
        period: TrendPeriod.week,
        today: today,
        sessions: [
          session('a', DateTime.utc(2026, 10, 19, 18)), // 500 kg
          session(
            'b',
            DateTime.utc(2026, 10, 22, 18),
            sets: [('bench', 100, 5), ('bench', 100, 5)],
          ), // 1000 kg
          session('c', DateTime.utc(2026, 10, 13, 18)),
          session('old', DateTime.utc(2026, 8, 1, 18)), // before the view
          session(
            'paused',
            DateTime.utc(2026, 10, 20, 18),
            status: WorkoutStatus.paused,
          ),
        ],
      );
      expect(buckets, hasLength(8));
      expect(buckets.last.volumeGramReps, 1500000);
      expect(buckets.last.sessions, 2);
      expect(buckets.last.current, isTrue);
      expect(buckets[6].volumeGramReps, 500000);
      expect(buckets[6].current, isFalse);
      expect(buckets.first.volumeGramReps, isNull);
      expect(buckets.first.sessions, 0);
    });

    test('a period with only unloaded sets has no volume, never zero', () {
      final buckets = trainingTrends(
        period: TrendPeriod.month,
        today: today,
        sessions: [
          session('a', DateTime.utc(2026, 9, 3, 18), sets: [('plank', 0, 1)]),
        ],
      );
      final september = buckets[4];
      expect(september.start, DateTime.utc(2026, 9));
      expect(september.sessions, 1);
      expect(september.volumeGramReps, isNull);
    });

    test('a stretch-only session is not a training session', () {
      final buckets = trainingTrends(
        period: TrendPeriod.week,
        today: today,
        sessions: [
          session('a', DateTime.utc(2026, 10, 19, 18)),
          stretchSession('s', DateTime.utc(2026, 10, 20, 7)),
          stretchSession('t', DateTime.utc(2026, 10, 13, 7)),
        ],
      );
      expect(buckets.last.sessions, 1);
      expect(buckets.last.volumeGramReps, 500000);
      expect(buckets[6].sessions, 0);
      expect(buckets[6].volumeGramReps, isNull);
      expect(buckets[6].strengthPercent, isNull);
    });

    test('stored definitions decide what is a stretch', () {
      final mobility = stretchSession(
        's',
        DateTime.utc(2026, 10, 20, 7),
        exercises: ['cat-cow'],
      );
      // Logged like a stretch but its definition is a training exercise.
      final plank = stretchSession(
        'p',
        DateTime.utc(2026, 10, 21, 7),
        exercises: ['plank'],
      );
      final buckets = trainingTrends(
        period: TrendPeriod.week,
        today: today,
        sessions: [mobility, plank],
        nonTrainingByDefinition: const {'cat-cow': true, 'plank': false},
      );
      expect(buckets.last.sessions, 1);
    });

    test('a stretch alongside training still counts the session', () {
      final mixed = session('m', DateTime.utc(2026, 10, 19, 18));
      final stretch = stretchSession('x', DateTime.utc(2026, 10, 19, 18));
      final both = WorkoutSessionRecord(
        uuid: 'm',
        name: 'm',
        status: WorkoutStatus.completed,
        startedAtUtc: mixed.startedAtUtc,
        completedAtUtc: mixed.completedAtUtc,
        originalOffsetMinutes: 0,
        revision: 3,
        exercises: [...mixed.exercises, ...stretch.exercises],
        sets: [...mixed.sets, ...stretch.sets],
      );
      final buckets = trainingTrends(
        period: TrendPeriod.week,
        today: today,
        sessions: [both],
      );
      expect(buckets.last.sessions, 1);
      expect(buckets.last.volumeGramReps, 500000);
    });

    test('carries and sleds count the session but add no volume', () {
      final buckets = trainingTrends(
        period: TrendPeriod.week,
        today: today,
        sessions: [
          session('a', DateTime.utc(2026, 10, 19, 18)), // 500 kg
          carrySession('c', DateTime.utc(2026, 10, 20, 18)),
          carrySession('d', DateTime.utc(2026, 10, 13, 18)),
        ],
        bodyGrams: 80000,
      );
      expect(buckets.last.sessions, 2);
      expect(buckets.last.volumeGramReps, 500000);
      expect(buckets[6].sessions, 1);
      expect(buckets[6].volumeGramReps, isNull);
      expect(buckets[6].strengthPercent, isNull);
    });
  });

  group('trainingTrends energy and weight', () {
    test('a week needs 3 scored mornings, a month 7', () {
      final weeks = trainingTrends(
        period: TrendPeriod.week,
        today: today,
        sessions: const [],
        morningEnergy: [
          dv(10, 18, 60),
          dv(10, 19, 70),
          dv(10, 20, 80), // this week: 70
          dv(10, 12, 50),
          dv(10, 13, 90), // last week: only 2
        ],
      );
      expect(weeks.last.energy, 70);
      expect(weeks.last.energyDays, 3);
      expect(weeks[6].energy, isNull);
      expect(weeks[6].energyDays, 2);

      final months = trainingTrends(
        period: TrendPeriod.month,
        today: today,
        sessions: const [],
        morningEnergy: [
          for (var d = 1; d <= 7; d++) dv(10, d, 60 + d.toDouble()),
          for (var d = 1; d <= 6; d++) dv(9, d, 50),
        ],
      );
      expect(months.last.energy, 64);
      expect(months[4].energy, isNull);
    });

    test('weight is the mean of the days in the period', () {
      final weeks = trainingTrends(
        period: TrendPeriod.week,
        today: today,
        sessions: const [],
        weight: [dv(10, 19, 80), dv(10, 23, 81), dv(10, 5, 82)],
      );
      expect(weeks.last.weightKg, 80.5);
      expect(weeks[5].weightKg, 82);
      expect(weeks[6].weightKg, isNull);
    });
  });

  group('trainingTrends strength', () {
    test('change of top loads against each exercise\'s first period', () {
      final buckets = trainingTrends(
        period: TrendPeriod.week,
        today: today,
        sessions: [
          // Week of 27 Sep: the baseline.
          session('w1', DateTime.utc(2026, 9, 29, 18)),
          // Week of 11 Oct: bench 110 (+10%), squat logged for the first time.
          session(
            'w3',
            DateTime.utc(2026, 10, 13, 18),
            sets: [('bench', 110, 5), ('squat', 100, 5)],
          ),
          // This week: bench 100 (0%), squat 105 (+5%).
          session(
            'w4',
            DateTime.utc(2026, 10, 20, 18),
            sets: [('bench', 100, 5), ('squat', 105, 5)],
          ),
        ],
      );
      expect(buckets[4].start, DateTime.utc(2026, 9, 27));
      expect(buckets[4].strengthPercent, 0);
      expect(buckets[5].strengthPercent, isNull);
      expect(buckets[6].strengthPercent, closeTo(10, 1e-9));
      expect(buckets[7].strengthPercent, closeTo(2.5, 1e-9));
      expect(buckets.first.strengthPercent, isNull);
    });

    test('a later period with only first-time exercises has no value', () {
      final buckets = trainingTrends(
        period: TrendPeriod.week,
        today: today,
        sessions: [
          session('a', DateTime.utc(2026, 10, 6, 18)),
          session(
            'b',
            DateTime.utc(2026, 10, 20, 18),
            sets: [('squat', 100, 5)],
          ),
        ],
      );
      expect(buckets[5].strengthPercent, 0);
      expect(buckets[7].strengthPercent, isNull);
    });
  });

  group('volumeEnergyInsight', () {
    TrendBucket b(int i, int? volume, double? energy, {bool current = false}) =>
        TrendBucket(
          start: DateTime.utc(2026, 9, 1 + 7 * i),
          current: current,
          volumeGramReps: volume,
          sessions: volume == null ? 0 : 1,
          energy: energy,
          energyDays: energy == null ? 0 : 5,
        );

    test('compares energy in the bigger and smaller halves', () {
      final insight = volumeEnergyInsight([
        b(0, 1000, 70),
        b(1, 4000, 58),
        b(2, 2000, 72),
        b(3, 5000, 60),
        b(4, 9000, 20, current: true), // partial week, left out
      ]);
      expect(insight, isNotNull);
      expect(insight!.biggerEnergy, 59);
      expect(insight.smallerEnergy, 71);
      expect(insight.difference, -12);
      expect(insight.biggerPeriods, 2);
      expect(insight.smallerPeriods, 2);
    });

    test('needs 4 completed periods and a 5 point difference', () {
      expect(
        volumeEnergyInsight([
          b(0, 1000, 70),
          b(1, 4000, 58),
          b(2, 2000, 72),
          b(3, null, 60),
        ]),
        isNull,
      );
      expect(
        volumeEnergyInsight([
          b(0, 1000, 70),
          b(1, 4000, 67),
          b(2, 2000, 70),
          b(3, 5000, 67),
        ]),
        isNull,
      );
    });

    test('no split when the halves meet at the same volume', () {
      // The middle two weeks tie, so which half each falls in is arbitrary.
      expect(
        volumeEnergyInsight([
          b(0, 1000, 70),
          b(1, 3000, 50),
          b(2, 3000, 80),
          b(3, 5000, 60),
        ]),
        isNull,
      );
    });
  });

  group('weightStrengthInsight', () {
    TrendBucket b(int i, double? kg, double? strength) => TrendBucket(
      start: DateTime.utc(2026, 9, 1 + 7 * i),
      current: false,
      volumeGramReps: null,
      sessions: 0,
      energy: null,
      energyDays: 0,
      weightKg: kg,
      strengthPercent: strength,
    );

    test('weight first to last and the latest strength change', () {
      final insight = weightStrengthInsight([
        b(0, null, null),
        b(1, 80, 0),
        b(2, 80.6, 4),
        b(3, 81.2, null),
      ]);
      expect(insight, isNotNull);
      expect(insight!.weightChangeKg, closeTo(1.2, 1e-9));
      expect(insight.strengthPercent, 4);
      // The change runs from the first period with a weight.
      expect(insight.from, DateTime.utc(2026, 9, 8));
    });

    test('null without two weights or a strength change', () {
      expect(weightStrengthInsight([b(0, 80, 0), b(1, null, 5)]), isNull);
      expect(weightStrengthInsight([b(0, 80, 0), b(1, 81, null)]), isNull);
    });
  });
}
