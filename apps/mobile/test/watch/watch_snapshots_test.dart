import 'dart:convert';

import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/domain/energy.dart';
import 'package:beyondrep/features/health/domain/readiness.dart';
import 'package:beyondrep/features/health/domain/sleep_nights.dart';
import 'package:beyondrep/features/health/domain/sleep_score.dart';
import 'package:beyondrep/features/health/widgets/readiness_card.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/watch/application/watch_snapshots.dart';
import 'package:beyondrep/features/watch/domain/watch_account_key.dart';
import 'package:beyondrep/features/watch/domain/watch_message.dart';
import 'package:beyondrep/features/widgets/application/widget_snapshot_builder.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/health_overview_fixtures.dart';

final _key = watchAccountKey('synthetic-user');
final _now = DateTime.utc(2026, 11, 24, 2, 30);
const _id = '77777777-3333-4333-8333-000000000099';

WatchMessage _roundTrip(WatchMessage m) => WatchMessage.fromJson(
  jsonDecode(jsonEncode(m.toJson())) as Map<String, Object?>,
);

Section<ReadinessOverview> _ready(int value) => SectionData(
  ReadinessOverview(
    result: ReadinessReady(
      Readiness(
        value: value,
        band: readinessBandOf(value),
        parts: const [
          ReadinessPart(input: ReadinessInput.hrv, score: 70, weight: 0.4),
          ReadinessPart(input: ReadinessInput.sleep, score: 70, weight: 0.6),
        ],
      ),
    ),
    hasHrv: true,
    hasRestingHr: true,
    hasSleep: true,
    hrvVsNormal: null,
    restingHrVsNormal: null,
    hrvBaseline: null,
    restingHrBaseline: null,
    hrvIsSdnn: true,
  ),
);

ExerciseRecord _exercise(int i, {String mode = 'reps'}) => ExerciseRecord(
  uuid: 'ex-$i',
  name: 'Synthetic move $i',
  muscleGroup: 'chest',
  equipment: 'barbell',
  movementCategory: 'push',
  inputMode: mode,
  isBuiltIn: false,
  updatedAtMs: 0,
);

WorkoutPlanRecord _plan(
  String uuid,
  String name, {
  int exercises = 2,
  int sets = 3,
}) => WorkoutPlanRecord(
  uuid: uuid,
  name: name,
  description: '',
  updatedAtMs: 0,
  exercises: [
    for (var i = 0; i < exercises; i++)
      PlanExerciseRecord(
        uuid: '$uuid-pe-$i',
        exerciseUuid: 'ex-${i % 40}',
        position: i,
        targetSets: sets,
        targetRepsMin: 8,
        targetRepsMax: 12,
        restSeconds: 90,
      ),
  ],
);

WorkoutLibrarySnapshot _library(List<WorkoutPlanRecord> plans) =>
    WorkoutLibrarySnapshot(
      exercises: [for (var i = 0; i < 40; i++) _exercise(i)],
      plans: plans,
    );

final _localNow = DateTime(2026, 11, 24, 8);

/// An active program whose routine is [plans], in order. [next] is the Next
/// workout: the first by default, and none when [hasNext] is false.
ProgramRoutineView _routine(
  List<WorkoutPlanRecord> plans, {
  String? next,
  bool hasNext = true,
}) => ProgramRoutineView(
  program: TrainingProgramRecord(
    uuid: 'program-1',
    name: 'Synthetic program',
    description: '',
    sourceId: 'src',
    sourceRelease: 1,
    isActive: true,
    updatedAtMs: 0,
    routine: [for (final p in plans) p.uuid],
  ),
  plans: plans,
  nextPlanUuid: !hasNext || plans.isEmpty ? null : next ?? plans.first.uuid,
);

WorkoutSessionRecord _session(
  String uuid, {
  required String? planUuid,
  required DateTime completedAt,
  List<String> exerciseUuids = const ['ex-1'],
}) => WorkoutSessionRecord(
  uuid: uuid,
  name: 'Session $uuid',
  status: WorkoutStatus.completed,
  startedAtUtc: completedAt.subtract(const Duration(hours: 1)),
  originalOffsetMinutes: 0,
  revision: 1,
  planUuid: planUuid,
  completedAtUtc: completedAt,
  exercises: [
    for (final (i, e) in exerciseUuids.indexed)
      WorkoutExerciseRecord(
        uuid: '$uuid-we-$i',
        sessionUuid: uuid,
        definitionUuid: e,
        nameSnapshot: 'Synthetic move ${e.substring(3)}',
        position: i,
      ),
  ],
  sets: [
    for (var i = 0; i < exerciseUuids.length; i++)
      WorkoutSetRecord(
        uuid: '$uuid-s-$i',
        exerciseUuid: '$uuid-we-$i',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: 8,
        loadGrams: 50000,
        completedAtUtc: completedAt,
      ),
  ],
);

void main() {
  group('account messages', () {
    test('send times are cut to milliseconds', () {
      final micros = DateTime.utc(2026, 11, 24, 2, 30, 1, 123, 456);
      final binding = buildAccountBinding(
        accountKey: _key,
        unit: 'kg',
        messageId: _id,
        nowUtc: micros,
      );
      expect(binding.sentAtUtc, '2026-11-24T02:30:01.123Z');
      final cleared = buildAccountCleared(
        accountKey: _key,
        wipeUnsent: false,
        messageId: _id,
        nowUtc: micros,
      );
      expect(cleared.sentAtUtc, '2026-11-24T02:30:01.123Z');
      final plans = buildPlansSnapshot(
        accountKey: _key,
        library: _library([_plan('p', 'P')]),
        routine: null,
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: micros,
        messageId: _id,
      );
      expect(plans.sentAtUtc, '2026-11-24T02:30:01.123Z');
      expect(plans.generatedAtUtc, '2026-11-24T02:30:01.123Z');
    });

    test('binding round-trips through the codec', () {
      final m = buildAccountBinding(
        accountKey: _key,
        unit: 'lb',
        messageId: _id,
        nowUtc: _now,
      );
      final back = _roundTrip(m) as AccountBinding;
      expect(back.unit, 'lb');
      expect(back.accountKey, _key);
      expect(back.messageId, _id);
    });

    test('cleared round-trips with its wipe flag', () {
      final m = buildAccountCleared(
        accountKey: _key,
        wipeUnsent: true,
        messageId: _id,
        nowUtc: _now,
      );
      expect((_roundTrip(m) as AccountCleared).wipeUnsent, isTrue);
    });
  });

  group('health snapshot', () {
    test('omits missing values instead of zero', () {
      final o = overview(
        sleep: const SectionGap(MetricGap.noData),
        heart: const SectionGap(MetricGap.noData),
        activity: SectionData(
          ActivityOverview(
            stepsToday: null,
            stepsDaily: const [],
            activeEnergyToday: null,
            activeEnergyDaily: const [],
            stepsWeekAverage: null,
          ),
        ),
      );
      final m = buildHealthSnapshot(
        accountKey: _key,
        overview: o,
        localNow: DateTime(2026, 11, 24, 8),
        messageId: _id,
      )!;
      final body = m.bodyJson;
      expect(body.containsKey('steps'), isFalse);
      expect(body.containsKey('sleep'), isFalse);
      expect(body.containsKey('resting_hr_bpm'), isFalse);
      expect(body.containsKey('hrv_ms'), isFalse);
      expect(body.containsKey('readiness'), isFalse);
      expect(body['local_date'], '2026-11-24');
      _roundTrip(m);
    });

    test('carries today values with their units rounded to whole numbers', () {
      final m = buildHealthSnapshot(
        accountKey: _key,
        overview: overview(readiness: _ready(77)),
        localNow: DateTime(2026, 11, 24, 8),
        messageId: _id,
      )!;
      expect(m.steps, 8214);
      expect(m.restingHrBpm, 54);
      expect(m.hrvMs, 52);
      expect(m.hrvKind, 'sdnn');
      expect(m.sleep, {
        'score': 74,
        'asleep_minutes': 372,
        'deep_minutes': 63,
        'rem_minutes': 93,
        'core_minutes': 216,
        'awake_minutes': 22,
      });
      expect(m.activeEnergyKcal, 412);
      expect(m.asOfUtc, overviewReadAt.toUtc().toIso8601String());
      _roundTrip(m);
    });

    test('no health snapshot when readAt is yesterday', () {
      final m = buildHealthSnapshot(
        accountKey: _key,
        overview: overview(),
        localNow: DateTime(2026, 11, 25, 0, 5),
        messageId: _id,
      );
      expect(m, isNull);
    });

    test('no health snapshot without an overview', () {
      expect(
        buildHealthSnapshot(
          accountKey: _key,
          overview: null,
          localNow: DateTime(2026, 11, 24, 8),
          messageId: _id,
        ),
        isNull,
      );
    });

    test('readiness carries energy now with the start factors', () {
      final start = _ready(78);
      final startValue = (start as SectionData<ReadinessOverview>).value;
      final readiness = (startValue.result as ReadinessReady).readiness;
      final energy = Energy(
        value: 62,
        band: readinessBandOf(62),
        start: 78,
        items: const [],
      );
      final o = overview(
        readiness: start,
        energy: energySection(
          start,
          energy: energy,
          learning: const EnergyLearning(workoutsNeeded: 3),
          wake: DateTime(2026, 11, 24, 6, 31),
        ),
      );
      final m = buildHealthSnapshot(
        accountKey: _key,
        overview: o,
        localNow: DateTime(2026, 11, 24, 8),
        messageId: _id,
      )!;
      expect(m.readiness, {
        'score': 62,
        'band': 'fair',
        'headline': 'Train as planned, watch effort',
        'reason': 'Started at 78 · down 16 since morning · still learning',
        'factors': [
          for (final f in readinessFactors(o, startValue, readiness))
            {'input': f.input, 'status': f.status, 'tone': f.tone},
        ],
      });
      _roundTrip(m);
    });

    test('a ready start without a waking day sends no readiness', () {
      final start = _ready(78);
      final o = overview(
        readiness: start,
        energy: SectionData(
          EnergyOverview(
            day: DateTime(2026, 11, 24),
            wake: null,
            start: (start as SectionData<ReadinessOverview>).value,
            energy: null,
            learning: const EnergyLearning(),
          ),
        ),
      );
      final m = buildHealthSnapshot(
        accountKey: _key,
        overview: o,
        localNow: DateTime(2026, 11, 24, 8),
        messageId: _id,
      )!;
      expect(m.readiness, isNull);
    });

    test('after local midnight the previous waking day sends no readiness', () {
      final start = _ready(78);
      final o = overview(
        readiness: start,
        readAt: DateTime(2026, 11, 25, 0, 28),
        energy: energySection(
          start,
          wake: DateTime(2026, 11, 24, 7),
          day: DateTime(2026, 11, 24),
        ),
      );
      final m = buildHealthSnapshot(
        accountKey: _key,
        overview: o,
        localNow: DateTime(2026, 11, 25, 0, 30),
        messageId: _id,
      )!;
      expect(m.readiness, isNull);
    });

    test('the reason stays within 140 characters', () {
      final start = _ready(100);
      final o = overview(
        readiness: start,
        energy: energySection(
          start,
          energy: Energy(
            value: 0,
            band: readinessBandOf(0),
            start: 100,
            items: const [],
          ),
          learning: const EnergyLearning(workoutsNeeded: 12, daysNeeded: 9),
          wake: DateTime(2026, 11, 24, 6, 31),
        ),
      );
      final m = buildHealthSnapshot(
        accountKey: _key,
        overview: o,
        localNow: DateTime(2026, 11, 24, 8),
        messageId: _id,
      )!;
      expect(
        (m.readiness!['reason']! as String).length,
        lessThanOrEqualTo(140),
      );
    });

    test('not-ready readiness is omitted', () {
      final o = overview(
        readiness: const SectionData(
          ReadinessOverview(
            result: ReadinessNotReady(noSleep: true),
            hasHrv: false,
            hasRestingHr: false,
            hasSleep: false,
            hrvVsNormal: null,
            restingHrVsNormal: null,
            hrvBaseline: null,
            restingHrBaseline: null,
            hrvIsSdnn: true,
          ),
        ),
      );
      final m = buildHealthSnapshot(
        accountKey: _key,
        overview: o,
        localNow: DateTime(2026, 11, 24, 8),
        messageId: _id,
      )!;
      expect(m.readiness, isNull);
    });

    test('a night that ended on an earlier day is not sent as sleep', () {
      final o = overview(
        sleep: SectionData(sleepOverview(night(date: DateTime(2026, 11, 23)))),
      );
      final m = buildHealthSnapshot(
        accountKey: _key,
        overview: o,
        localNow: DateTime(2026, 11, 24, 8),
        messageId: _id,
      )!;
      expect(m.sleep, isNull);
    });
  });

  group('health snapshot extras', () {
    final localNow = DateTime(2026, 11, 24, 8);

    HealthSnapshot build(HealthOverview o) => buildHealthSnapshot(
      accountKey: _key,
      overview: o,
      localNow: localNow,
      messageId: _id,
    )!;

    SleepOverview nightsOf(List<SleepNight> nights, {bool staged = true}) =>
        SleepOverview(
          lastNight: nights.last,
          score: staged ? const SleepScore(value: 74, contributors: {}) : null,
          sleepAvgHr: null,
          nights: nights,
          vsWeek: null,
        );

    test('week holds the 7 days ending today, oldest first', () {
      final m = build(overview(readiness: _ready(77)));
      final week = m.week!;
      expect(
        [for (final d in week) d['local_date']],
        [
          '2026-11-18',
          '2026-11-19',
          '2026-11-20',
          '2026-11-21',
          '2026-11-22',
          '2026-11-23',
          '2026-11-24',
        ],
      );
      // Resting HR and HRV come from the daily series, rounded.
      expect(week.last['resting_hr_bpm'], 54);
      expect(week.last['hrv_ms'], 52);
      expect(week.first['resting_hr_bpm'], 55);
      _roundTrip(m);
    });

    test(
      'a day with no values is left out and a missing metric key is absent',
      () {
        final o = overview(
          sleep: SectionData(
            nightsOf([
              night(date: DateTime(2026, 11, 22), asleep: 400),
              night(),
            ]),
          ),
          heart: SectionData(
            HeartOverview(
              restingHr: null,
              restingHrDaily: [(day: DateTime(2026, 11, 20), value: 58.4)],
              hrv: null,
              hrvDaily: const [],
              vo2Max: null,
              vo2MaxDaily: const [],
              restingHrVsMonth: null,
              hrvVsNormal: null,
              hrvIsSdnn: true,
            ),
          ),
          activity: SectionData(
            ActivityOverview(
              stepsToday: null,
              stepsDaily: const [],
              activeEnergyToday: null,
              activeEnergyDaily: const [],
              stepsWeekAverage: null,
            ),
          ),
        );
        final week = build(o).week!;
        expect(
          [for (final d in week) d['local_date']],
          ['2026-11-20', '2026-11-22', '2026-11-24'],
        );
        expect(week[0], {'local_date': '2026-11-20', 'resting_hr_bpm': 58});
        expect(week[1], {'local_date': '2026-11-22', 'asleep_minutes': 400});
        expect(week[2].containsKey('steps'), isFalse);
        expect(week[2].containsKey('hrv_ms'), isFalse);
        expect(week[2]['asleep_minutes'], 372);
        expect(week[2]['sleep_score'], 74);
      },
    );

    test('no week at all when no day has a value', () {
      final o = overview(
        sleep: const SectionGap(MetricGap.noData),
        heart: const SectionGap(MetricGap.noData),
        activity: const SectionGap(MetricGap.noData),
      );
      expect(build(o).week, isNull);
      expect(build(o).bodyJson.containsKey('week'), isFalse);
    });

    test("today's steps in week come from stepsToday", () {
      final week = build(overview()).week!;
      // The daily series holds 10200 for today; the live count wins.
      expect(week.last['steps'], 8214);
      expect(week[5]['steps'], isNot(8214));
    });

    test('core and awake minutes only when the night has stages', () {
      final staged = build(overview()).sleep!;
      expect(staged['core_minutes'], 216);
      expect(staged['awake_minutes'], 22);
      final plain = build(
        overview(
          sleep: SectionData(
            sleepOverview(night(deep: 0, rem: 0), staged: false),
          ),
        ),
      ).sleep!;
      expect(plain.containsKey('core_minutes'), isFalse);
      expect(plain.containsKey('awake_minutes'), isFalse);
      expect(plain.containsKey('deep_minutes'), isFalse);
    });

    test('usual values only when a baseline exists', () {
      final without = build(overview(readiness: _ready(77)));
      expect(without.restingHrUsualBpm, isNull);
      expect(without.hrvUsualMs, isNull);
      expect(without.bodyJson.containsKey('hrv_usual_ms'), isFalse);

      final value = (_ready(77) as SectionData<ReadinessOverview>).value;
      final withBaseline = build(
        overview(
          readiness: SectionData(
            ReadinessOverview(
              result: value.result,
              hasHrv: true,
              hasRestingHr: true,
              hasSleep: true,
              hrvVsNormal: null,
              restingHrVsNormal: null,
              hrvBaseline: const Baseline(mean: 58.6, sd: 4, days: 20),
              restingHrBaseline: const Baseline(mean: 56.4, sd: 1.5, days: 20),
              hrvIsSdnn: true,
            ),
          ),
        ),
      );
      expect(withBaseline.restingHrUsualBpm, 56);
      expect(withBaseline.hrvUsualMs, 59);
      _roundTrip(withBaseline);
    });

    test('factors copied into readiness', () {
      final m = build(overview(readiness: _ready(77)));
      final factors = m.readiness!['factors']! as List;
      expect([for (final f in factors) (f as Map)['input']], ['sleep', 'hrv']);
    });

    test('full week snapshot stays under watchSnapshotMaxBytes', () {
      final m = build(overview(readiness: _ready(77)));
      expect(
        utf8.encode(jsonEncode(m.toJson())).length,
        lessThan(watchSnapshotMaxBytes ~/ 4),
      );
    });

    test('round-trips through WatchMessage.fromJson', () {
      final m = build(overview(readiness: _ready(77)));
      final back = _roundTrip(m) as HealthSnapshot;
      expect(back.week, m.week);
      expect(back.toJson(), m.toJson());
    });
  });

  group('plans snapshot', () {
    List<Object?> names(PlansSnapshot m) => [
      for (final p in m.plans) (p! as Map)['name'],
    ];

    test("puts the Next workout first, then the routine in order", () {
      final push = _plan('plan-push', 'Push');
      final pull = _plan('plan-pull', 'Pull');
      final legs = _plan('plan-legs', 'Legs');
      final zeta = _plan('plan-zeta', 'Zeta');
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: _library([_plan('own', 'Standalone')]),
        routine: _routine([push, pull, legs, zeta], next: 'plan-pull'),
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
      );
      expect(names(m), ['Pull', 'Push', 'Legs', 'Zeta']);
      expect(m.today, {
        'plan_id': 'plan-pull',
        'program_id': 'program-1',
        'local_date': '2026-11-24',
        'label': 'Pull',
      });
      _roundTrip(m);
    });

    test('a program without a Next still lists its workouts, no today', () {
      final push = _plan('plan-push', 'Push');
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: _library(const []),
        routine: _routine([push], hasNext: false),
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
      );
      expect(m.today, isNull);
      expect(names(m), ['Push']);
    });

    test('an empty routine sends no workouts and no today', () {
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: _library([_plan('own', 'Standalone')]),
        routine: _routine(const []),
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
      );
      expect(m.today, isNull);
      expect(m.plans, isEmpty);
    });

    test('without an active program nothing is listed and there is no '
        'today, even with saved workouts', () {
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: _library([_plan('plan-a', 'Alpha')]),
        routine: null,
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
      );
      expect(m.today, isNull);
      expect(m.plans, isEmpty);
      _roundTrip(m);
    });

    test('a workout with a blank name is sent as Workout', () {
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: _library(const []),
        routine: _routine([_plan('plan-a', '')]),
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
      );
      expect(names(m), ['Workout']);
    });

    test('maps targets, kind and rest from the workout', () {
      final mixed = WorkoutPlanRecord(
        uuid: 'p',
        name: 'Mixed',
        description: '',
        updatedAtMs: 0,
        exercises: const [
          PlanExerciseRecord(
            uuid: 'a',
            exerciseUuid: 'ex-0',
            position: 0,
            targetSets: 2,
            targetRepsMin: 8,
            targetRepsMax: 12,
            restSeconds: 60,
          ),
          PlanExerciseRecord(
            uuid: 'b',
            exerciseUuid: 'ex-1',
            position: 1,
            targetSets: 1,
            targetDurationSeconds: 45,
          ),
        ],
      );
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: WorkoutLibrarySnapshot(
          exercises: [
            _exercise(0),
            _exercise(1, mode: 'duration'),
          ],
          plans: const [],
        ),
        routine: _routine([mixed]),
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
      );
      final exercises = ((m.plans.single! as Map)['exercises']! as List);
      final first = exercises[0] as Map;
      final second = exercises[1] as Map;
      expect(first['kind'], 'reps');
      expect((first['sets'] as List), hasLength(2));
      expect((first['sets'] as List).first, {
        'position': 0,
        'kind': 'working',
        'target_reps': 8,
        'rest_seconds': 60,
      });
      expect(second['kind'], 'duration');
      expect((second['sets'] as List).single, {
        'position': 0,
        'kind': 'working',
        'target_seconds': 45,
      });
      _roundTrip(m);
    });

    group('non-training exercises', () {
      const stretch = ExerciseRecord(
        uuid: 'stretch',
        name: 'Hamstring stretch',
        muscleGroup: 'Legs',
        equipment: '',
        movementCategory: 'Mobility',
        inputMode: 'duration',
        isBuiltIn: true,
        updatedAtMs: 0,
      );

      test('a Mobility row sends every set as warm-up and no muscle', () {
        final plan = WorkoutPlanRecord(
          uuid: 'p',
          name: 'Legs',
          description: '',
          updatedAtMs: 0,
          exercises: const [
            PlanExerciseRecord(
              uuid: 'a',
              exerciseUuid: 'stretch',
              position: 0,
              targetSets: 2,
              targetDurationSeconds: 45,
            ),
            PlanExerciseRecord(
              uuid: 'b',
              exerciseUuid: 'ex-0',
              position: 1,
              targetSets: 1,
              targetRepsMin: 8,
            ),
          ],
        );
        final m = buildPlansSnapshot(
          accountKey: _key,
          library: WorkoutLibrarySnapshot(
            exercises: [stretch, _exercise(0)],
            plans: const [],
          ),
          routine: _routine([plan]),
          localNow: _localNow,
          recentSessions: const [],
          nowUtc: _now,
          messageId: _id,
        );
        final rows = ((m.plans.single! as Map)['exercises']! as List);
        final row = rows[0] as Map;
        expect(row['kind'], 'duration');
        expect(row.containsKey('muscle'), isFalse);
        expect(
          [for (final s in row['sets'] as List) (s as Map)['kind']],
          ['warmup', 'warmup'],
        );
        final lift = rows[1] as Map;
        expect(lift['muscle'], 'chest');
        expect(((lift['sets'] as List).single as Map)['kind'], 'working');
        _roundTrip(m);
      });

      test('recent exercises leave non-training exercises out', () {
        WorkoutSessionRecord stretched(
          String uuid, {
          required String? definition,
        }) => WorkoutSessionRecord(
          uuid: uuid,
          name: 'Session $uuid',
          status: WorkoutStatus.completed,
          startedAtUtc: DateTime.utc(2026, 11, 20, 9),
          originalOffsetMinutes: 0,
          revision: 1,
          completedAtUtc: DateTime.utc(2026, 11, 20, 10),
          exercises: [
            WorkoutExerciseRecord(
              uuid: '$uuid-we',
              sessionUuid: uuid,
              definitionUuid: definition,
              nameSnapshot: 'Hamstring stretch',
              position: 0,
            ),
          ],
          sets: [
            WorkoutSetRecord(
              uuid: '$uuid-s',
              exerciseUuid: '$uuid-we',
              position: 0,
              kind: WorkoutSetKind.warmup,
              status: WorkoutSetStatus.completed,
              durationSeconds: 45,
              completedAtUtc: DateTime.utc(2026, 11, 20, 10),
            ),
          ],
        );
        final m = buildPlansSnapshot(
          accountKey: _key,
          library: WorkoutLibrarySnapshot(
            exercises: [stretch, _exercise(1)],
            plans: const [],
          ),
          routine: null,
          localNow: _localNow,
          recentSessions: [
            stretched('with', definition: 'stretch'),
            stretched('without', definition: null),
            // A training custom exercise with only warm-up sets and a blank
            // snapshot: its definition keeps it a training exercise.
            stretched('custom', definition: 'ex-1'),
            _session(
              'lift',
              planUuid: null,
              completedAt: DateTime.utc(2026, 11, 19),
            ),
          ],
          nowUtc: _now,
          messageId: _id,
        );
        expect(
          [for (final e in m.recentExercises) (e! as Map)['exercise_id']],
          ['ex-1'],
        );
        expect((m.recentExercises.single! as Map)['name'], 'Hamstring stretch');
      });
    });

    group('phone-only exercises', () {
      ExerciseRecord carry(String uuid, String mode) => ExerciseRecord(
        uuid: uuid,
        name: 'Synthetic $mode',
        muscleGroup: 'Legs',
        equipment: 'other',
        movementCategory: 'Carry',
        inputMode: mode,
        isBuiltIn: false,
        updatedAtMs: 0,
      );

      PlanExerciseRecord row(String uuid, String exercise, int position) =>
          PlanExerciseRecord(
            uuid: uuid,
            exerciseUuid: exercise,
            position: position,
            targetSets: 3,
          );

      test('plans leave out carry and sled rows; an emptied plan is dropped, '
          'and with it today', () {
        final mixed = WorkoutPlanRecord(
          uuid: 'mixed',
          name: 'Mixed',
          description: '',
          updatedAtMs: 0,
          exercises: [
            row('a', 'sled', 0),
            row('b', 'ex-0', 1),
            row('c', 'hold', 2),
          ],
        );
        final strongman = WorkoutPlanRecord(
          uuid: 'strongman',
          name: 'Strongman',
          description: '',
          updatedAtMs: 0,
          exercises: [row('d', 'sled', 0), row('e', 'hold', 1)],
        );
        final m = buildPlansSnapshot(
          accountKey: _key,
          library: WorkoutLibrarySnapshot(
            exercises: [
              _exercise(0),
              carry('sled', 'distance_load'),
              carry('hold', 'duration_load'),
            ],
            plans: const [],
          ),
          routine: _routine([strongman, mixed]),
          localNow: _localNow,
          recentSessions: const [],
          nowUtc: _now,
          messageId: _id,
        );
        expect([for (final p in m.plans) (p! as Map)['plan_id']], ['mixed']);
        final rows = (m.plans.single! as Map)['exercises']! as List;
        expect([for (final r in rows) (r as Map)['exercise_id']], ['ex-0']);
        expect(m.today, isNull);
        _roundTrip(m);
      });

      test('recent exercises leave out carries, sleds and loaded holds', () {
        WorkoutSessionRecord logged(
          String uuid,
          String? definition,
          WorkoutSetRecord Function(String exercise) set,
        ) => WorkoutSessionRecord(
          uuid: uuid,
          name: 'Session $uuid',
          status: WorkoutStatus.completed,
          startedAtUtc: DateTime.utc(2026, 11, 20, 9),
          originalOffsetMinutes: 0,
          revision: 1,
          completedAtUtc: DateTime.utc(2026, 11, 20, 10),
          exercises: [
            WorkoutExerciseRecord(
              uuid: '$uuid-we',
              sessionUuid: uuid,
              definitionUuid: definition,
              nameSnapshot: 'Synthetic carry',
              muscleSnapshot: 'Legs',
              position: 0,
            ),
          ],
          sets: [set('$uuid-we')],
        );
        WorkoutSetRecord done(
          String exercise, {
          int? metres,
          int? seconds,
          int? grams,
        }) => WorkoutSetRecord(
          uuid: '$exercise-s',
          exerciseUuid: exercise,
          position: 0,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.completed,
          distanceMeters: metres,
          durationSeconds: seconds,
          loadGrams: grams,
          completedAtUtc: DateTime.utc(2026, 11, 20, 10),
        );
        final m = buildPlansSnapshot(
          accountKey: _key,
          library: WorkoutLibrarySnapshot(
            exercises: [
              _exercise(1),
              carry('sled', 'distance_load'),
              carry('hold', 'duration_load'),
            ],
            plans: const [],
          ),
          routine: null,
          localNow: _localNow,
          recentSessions: [
            // By definition, even before a value is logged.
            logged('sled', 'sled', (e) => done(e, seconds: 30)),
            logged('hold', 'hold', (e) => done(e, seconds: 30)),
            // Without a definition (a restored workout), by the sets.
            logged('farmer', null, (e) => done(e, metres: 40, grams: 60000)),
            logged('plate', null, (e) => done(e, seconds: 45, grams: 20000)),
            logged('plank', null, (e) => done(e, seconds: 45)),
            _session(
              'lift',
              planUuid: null,
              completedAt: DateTime.utc(2026, 11, 19),
            ),
          ],
          nowUtc: _now,
          messageId: _id,
        );
        expect(
          [for (final e in m.recentExercises) (e! as Map)['exercise_id']],
          ['plank-we', 'ex-1'],
        );
        _roundTrip(m);
      });
    });

    test('recent exercises are the last 30 distinct, newest first', () {
      final sessions = [
        for (var i = 0; i < 40; i++)
          _session(
            's$i',
            planUuid: null,
            completedAt: DateTime.utc(2026, 10, 1).add(Duration(days: i)),
            exerciseUuids: ['ex-$i'],
          ),
        // A repeat of ex-39 from an older session must not duplicate it.
        _session(
          'old',
          planUuid: null,
          completedAt: DateTime.utc(2026, 9, 1),
          exerciseUuids: ['ex-39'],
        ),
      ];
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: _library(const []),
        routine: null,
        localNow: _localNow,
        recentSessions: sessions,
        nowUtc: _now,
        messageId: _id,
      );
      final ids = [
        for (final e in m.recentExercises) (e! as Map)['exercise_id'],
      ];
      expect(ids, hasLength(30));
      expect(ids.first, 'ex-39');
      expect(ids.toSet(), hasLength(30));
      expect(ids.last, 'ex-10');
      _roundTrip(m);
    });

    test('archived workouts are left out', () {
      final archived = WorkoutPlanRecord(
        uuid: 'gone',
        name: 'Gone',
        description: '',
        updatedAtMs: 0,
        archivedAtMs: 1,
        exercises: const [],
      );
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: _library(const []),
        routine: _routine([archived, _plan('plan-a', 'Alpha')], next: 'plan-a'),
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
      );
      expect(names(m), ['Alpha']);
    });

    test(
      '150 workouts x 40 exercises stays under 60000 bytes and within caps',
      () {
        final plans = [
          for (var i = 0; i < 150; i++)
            _plan(
              'plan-$i',
              'Plan ${i.toString().padLeft(3, '0')}',
              exercises: 40,
              sets: 3,
            ),
        ];
        final today = _plan('plan-today', 'Program day', exercises: 40);
        final routine = _routine([today, ...plans]);
        final m = buildPlansSnapshot(
          accountKey: _key,
          library: _library(const []),
          routine: routine,
          localNow: _localNow,
          recentSessions: const [],
          nowUtc: _now,
          messageId: _id,
        );
        final bytes = utf8.encode(jsonEncode(m.toJson())).length;
        expect(bytes, lessThanOrEqualTo(60000));
        expect(m.plans.length, lessThanOrEqualTo(100));
        expect(m.plans, isNotEmpty);
        expect((m.plans.first! as Map)['name'], 'Program day');
        _roundTrip(m);
        // Deterministic: the same input gives the same output.
        final again = buildPlansSnapshot(
          accountKey: _key,
          library: _library(const []),
          routine: routine,
          localNow: _localNow,
          recentSessions: const [],
          nowUtc: _now,
          messageId: _id,
        );
        expect(jsonEncode(again.toJson()), jsonEncode(m.toJson()));
      },
    );

    test(
      'a workout too large for the limit is skipped and later ones stay',
      () {
        final m = buildPlansSnapshot(
          accountKey: _key,
          library: _library(const []),
          routine: _routine([
            _plan('plan-big', 'A huge workout', exercises: 40, sets: 30),
            _plan('plan-small', 'B small workout'),
          ], hasNext: false),
          localNow: _localNow,
          recentSessions: const [],
          nowUtc: _now,
          messageId: _id,
        );
        expect(names(m), ['B small workout']);
      },
    );

    test('maxBytes budgets the plans snapshot below the full limit', () {
      final plans = [
        for (var i = 0; i < 20; i++) _plan('plan-$i', 'Plan $i', exercises: 10),
      ];
      final routine = _routine(plans);
      final full = buildPlansSnapshot(
        accountKey: _key,
        library: _library(const []),
        routine: routine,
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
      );
      final small = buildPlansSnapshot(
        accountKey: _key,
        library: _library(const []),
        routine: routine,
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
        maxBytes: 6000,
      );
      expect(utf8.encode(jsonEncode(small.toJson())).length, lessThan(6001));
      expect(small.plans, isNotEmpty);
      expect(small.plans.length, lessThan(full.plans.length));
    });

    test('names and ids over the contract length are shortened', () {
      final long = 'n' * 300;
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: _library(const []),
        routine: _routine([_plan('p' * 200, long)]),
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
      );
      _roundTrip(m);
    });
  });

  group('plans snapshot training', () {
    final sessions = [
      _session(
        'done-1',
        planUuid: 'plan-push',
        completedAt: DateTime.utc(2026, 11, 22, 10),
      ),
      _session(
        'done-2',
        planUuid: 'plan-pull',
        completedAt: DateTime.utc(2026, 11, 23, 10),
      ),
    ];
    final routine = _routine([
      _plan('plan-push', 'Push'),
      _plan('plan-pull', 'Pull'),
    ], next: 'plan-pull');
    const loaded = MuscleRecovery(
      <Muscle, double>{},
      groups: {'Chest': 0.82, 'Back': 0.04},
    );

    Map<String, Object?> training({
      ProgramRoutineView? withRoutine,
      MuscleRecovery recovery = loaded,
    }) {
      final history = WorkoutHistorySnapshot(sessions: sessions);
      final r = withRoutine ?? routine;
      return buildWatchTraining(
        week: buildWidgetWeek(history, r, _localNow, 'kg'),
        recovery: buildWidgetRecovery(recovery),
        next: buildWidgetNextWorkout(r, _library(const []).exercises),
        localNow: _localNow,
      );
    }

    PlansSnapshot plans(Map<String, Object?>? training) => buildPlansSnapshot(
      accountKey: _key,
      library: _library(const []),
      routine: routine,
      localNow: _localNow,
      recentSessions: const [],
      nowUtc: _now,
      messageId: _id,
      training: training,
    );

    test('training equals the widget snapshot training for the same state', () {
      final history = WorkoutHistorySnapshot(sessions: sessions);
      final exercises = _library(const []).exercises;
      final widget = buildWidgetSnapshot(
        accountKey: _key,
        localNow: _localNow,
        nowUtc: _now,
        uses24h: true,
        history: history,
        routine: routine,
        exercises: exercises,
        active: null,
        recovery: loaded,
        overview: null,
        healthStale: false,
      );
      final t = training();
      expect(t['week'], widget.training.week.toJson());
      expect(t['recovery'], [
        for (final g in widget.training.recovery!) g.toJson(),
      ]);
      expect(t['next_position'], widget.training.nextWorkout!.position);
      expect(t['round_length'], widget.training.nextWorkout!.roundLength);
      expect(t['local_date'], '2026-11-24');
      expect((t['week']! as Map)['workouts_done'], 2);
    });

    test('no recovery key without loaded groups', () {
      final t = training(recovery: const MuscleRecovery(<Muscle, double>{}));
      expect(t.containsKey('recovery'), isFalse);
    });

    test('no position without a Next workout', () {
      final t = training(
        withRoutine: _routine([_plan('p', 'Push')], hasNext: false),
      );
      expect(t.containsKey('next_position'), isFalse);
      expect(t.containsKey('round_length'), isFalse);
    });

    test('a Next workout the budget drops keeps its round length, so the '
        'watch shows it missing, never Choose a program', () {
      final big = _routine([
        _plan('plan-big', 'Huge day', exercises: 40, sets: 30),
        _plan('plan-small', 'Small day'),
      ], next: 'plan-big');
      final sent = training(withRoutine: big);
      final m = buildPlansSnapshot(
        accountKey: _key,
        library: _library(const []),
        routine: big,
        localNow: _localNow,
        recentSessions: const [],
        nowUtc: _now,
        messageId: _id,
        training: sent,
      );
      expect(m.today, isNull);
      expect(m.plans.map((p) => (p! as Map)['plan_id']), ['plan-small']);
      expect(m.training?['round_length'], 2);
      expect(m.training?['next_position'], 1);
      _roundTrip(m);
    });

    test('round-trips through WatchMessage.fromJson', () {
      final sent = training();
      final decoded = _roundTrip(plans(sent)) as PlansSnapshot;
      expect(decoded.training, sent);
    });

    test('plans without training stay as before', () {
      final m = plans(null);
      expect(m.toJson()['body'], isNot(contains('training')));
      expect((_roundTrip(m) as PlansSnapshot).training, isNull);
    });

    test('the decoder rejects a malformed training object', () {
      Map<String, Object?> json(void Function(Map<String, Object?>) edit) {
        final j = jsonDecode(
          jsonEncode(plans(training()).toJson()),
        ) as Map<String, Object?>;
        edit(
          (j['body']! as Map<String, Object?>)['training']!
              as Map<String, Object?>,
        );
        return j;
      }

      for (final edit in <void Function(Map<String, Object?>)>[
        (t) => t.remove('round_length'),
        (t) => t['next_position'] = 9,
        (t) => (t['week']! as Map)['week_start_local_date'] = '2026-11-23',
        (t) => t['local_date'] = '2026-11-29',
        (t) => t['extra'] = 1,
      ]) {
        expect(
          () => WatchMessage.fromJson(json(edit)),
          throwsA(isA<WatchContractException>()),
        );
      }
    });
  });

  group('load unit', () {
    test('follows the latest completed session and defaults to kg', () {
      expect(watchLoadUnit(const []), 'kg');
      final lb = WorkoutSessionRecord(
        uuid: 'u',
        name: 'n',
        status: WorkoutStatus.completed,
        startedAtUtc: DateTime.utc(2026, 11, 1),
        originalOffsetMinutes: 0,
        revision: 1,
        completedAtUtc: DateTime.utc(2026, 11, 1, 1),
        exercises: const [],
        sets: [
          WorkoutSetRecord(
            uuid: 's',
            exerciseUuid: 'e',
            position: 0,
            kind: WorkoutSetKind.working,
            status: WorkoutSetStatus.completed,
            reps: 5,
            inputUnit: LoadUnit.lb,
            completedAtUtc: DateTime.utc(2026, 11, 1),
          ),
        ],
      );
      expect(watchLoadUnit([lb]), 'lb');
    });
  });
}
