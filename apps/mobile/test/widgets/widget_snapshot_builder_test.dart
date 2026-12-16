import 'dart:convert';

import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/domain/readiness.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/watch/domain/watch_account_key.dart';
import 'package:beyondrep/features/widgets/application/widget_snapshot_builder.dart';
import 'package:beyondrep/features/widgets/domain/widget_snapshot.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/health_overview_fixtures.dart';

final _key = watchAccountKey('synthetic-user');

// Tuesday 24 Nov 2026; its week starts Sunday 22 Nov.
final _localNow = DateTime(2026, 11, 24, 8);
final _nowUtc = DateTime.utc(2026, 11, 24, 8);

const _programId = '11111111-1111-4111-8111-111111111111';
String _id(int i) => '22222222-2222-4222-8222-${i.toString().padLeft(12, '0')}';

/// The built snapshot must decode under the strict contract rules.
WidgetSnapshot _valid(WidgetSnapshot s) {
  final json = jsonDecode(s.encode()) as Map<String, Object?>;
  final decoded = WidgetSnapshot.fromJson(json);
  expect(jsonDecode(decoded.encode()), equals(json));
  return decoded;
}

ExerciseRecord _exercise(String uuid, String group) => ExerciseRecord(
  uuid: uuid,
  name: 'Synthetic $uuid',
  muscleGroup: group,
  equipment: 'barbell',
  movementCategory: 'push',
  inputMode: 'reps',
  isBuiltIn: false,
  updatedAtMs: 0,
);

final _exercises = [
  _exercise('ex-0', 'chest'),
  _exercise('ex-1', 'back'),
  _exercise('ex-2', 'CHEST'),
  _exercise('ex-3', 'legs'),
  _exercise('ex-4', 'arms'),
  _exercise('ex-5', 'core'),
];

WorkoutPlanRecord _plan(
  int i,
  String name, {
  int exercises = 3,
  int sets = 3,
}) => WorkoutPlanRecord(
  uuid: _id(i),
  name: name,
  description: '',
  updatedAtMs: 0,
  exercises: [
    for (var k = 0; k < exercises; k++)
      PlanExerciseRecord(
        uuid: '${_id(i)}-pe-$k',
        exerciseUuid: 'ex-${k % 6}',
        position: k,
        targetSets: sets,
      ),
  ],
);

ProgramRoutineView _routine(
  List<WorkoutPlanRecord> plans, {
  String? next,
  String name = 'Synthetic program',
}) => ProgramRoutineView(
  program: TrainingProgramRecord(
    uuid: _programId,
    name: name,
    description: '',
    sourceId: 'src',
    sourceRelease: 1,
    isActive: true,
    updatedAtMs: 0,
    routine: [for (final p in plans) p.uuid],
  ),
  plans: plans,
  nextPlanUuid: plans.isEmpty ? null : next ?? plans.first.uuid,
);

WorkoutSessionRecord _session(
  String uuid,
  DateTime completedAt, {
  String? name,
  int sets = 2,
  int? loadGrams = 50000,
  LoadUnit unit = LoadUnit.kg,
  Duration length = const Duration(minutes: 45),
}) => WorkoutSessionRecord(
  uuid: uuid,
  name: name ?? 'Session $uuid',
  status: WorkoutStatus.completed,
  startedAtUtc: completedAt.subtract(length),
  originalOffsetMinutes: 0,
  revision: 1,
  completedAtUtc: completedAt,
  exercises: [
    WorkoutExerciseRecord(
      uuid: '$uuid-we',
      sessionUuid: uuid,
      nameSnapshot: 'Synthetic move',
      position: 0,
    ),
  ],
  sets: [
    for (var i = 0; i < sets; i++)
      WorkoutSetRecord(
        uuid: '$uuid-s$i',
        exerciseUuid: '$uuid-we',
        position: i,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: 10,
        loadGrams: loadGrams,
        inputUnit: unit,
        completedAtUtc: completedAt,
      ),
  ],
);

WidgetSnapshot _build({
  List<WorkoutSessionRecord> sessions = const [],
  ProgramRoutineView? routine,
  WidgetActiveInput? active,
  MuscleRecovery recovery = const MuscleRecovery({}),
  HealthOverview? overview,
  bool healthStale = false,
  DateTime? localNow,
  int maxBytes = widgetSnapshotMaxBytes,
  LoadUnit loadUnit = LoadUnit.kg,
}) => buildWidgetSnapshot(
  accountKey: _key,
  localNow: localNow ?? _localNow,
  nowUtc: localNow == null ? _nowUtc : localNow.toUtc(),
  uses24h: true,
  history: WorkoutHistorySnapshot(sessions: sessions),
  routine: routine,
  exercises: _exercises,
  active: active,
  recovery: recovery,
  overview: overview,
  healthStale: healthStale,
  maxBytes: maxBytes,
  loadUnit: loadUnit,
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

void main() {
  group('next workout and target', () {
    test('next workout from the routine', () {
      final plans = [_plan(1, 'Push'), _plan(2, 'Pull', exercises: 5, sets: 4)];
      final s = _valid(_build(routine: _routine(plans, next: _id(2))));
      final n = s.training.nextWorkout!;
      expect(n.programUuid, _programId);
      expect(n.planUuid, _id(2));
      expect(n.programTitle, 'Synthetic program');
      expect(n.workoutTitle, 'Pull');
      expect(n.position, 2);
      expect(n.roundLength, 2);
      expect(n.exerciseCount, 5);
      expect(n.setCount, 20);
      // ex-0 chest, ex-1 back, ex-2 CHEST (duplicate), ex-3 legs, ex-4 arms.
      expect(n.muscleGroups, ['Chest', 'Back', 'Legs', 'Arms']);
      expect(s.training.week.target, 2);
    });

    test('warm-ups and stretches add no muscle group or sets', () {
      final plan = WorkoutPlanRecord(
        uuid: _id(1),
        name: 'Legs',
        description: '',
        updatedAtMs: 0,
        exercises: [
          PlanExerciseRecord(
            uuid: '${_id(1)}-pe-0',
            exerciseUuid: 'stretch',
            position: 0,
            targetSets: 2,
          ),
          PlanExerciseRecord(
            uuid: '${_id(1)}-pe-1',
            exerciseUuid: 'ex-3',
            position: 1,
            targetSets: 3,
          ),
        ],
      );
      const stretch = ExerciseRecord(
        uuid: 'stretch',
        name: 'Hamstring stretch',
        muscleGroup: 'Full body',
        equipment: 'bodyweight',
        movementCategory: 'Mobility',
        inputMode: 'duration',
        isBuiltIn: true,
        updatedAtMs: 0,
      );
      final n = buildWidgetNextWorkout(_routine([plan]), [
        stretch,
        ..._exercises,
      ])!;
      expect(n.exerciseCount, 2);
      expect(n.setCount, 3);
      expect(n.muscleGroups, ['Legs']);
    });

    test('no program gives no next_workout and no target', () {
      final s = _valid(_build());
      expect(s.training.nextWorkout, isNull);
      expect(s.training.week.target, isNull);
    });

    test('empty routine gives target absent', () {
      final s = _valid(_build(routine: _routine([])));
      expect(s.training.nextWorkout, isNull);
      expect(s.training.week.target, isNull);
    });

    test('muscle_groups key is absent when no exercise has a group', () {
      final s = _valid(_build(routine: _routine([_plan(1, 'Push')])));
      // Unknown exercise ids: swap the library for an empty one.
      final bare = _valid(
        buildWidgetSnapshot(
          accountKey: _key,
          localNow: _localNow,
          nowUtc: _nowUtc,
          uses24h: true,
          history: const WorkoutHistorySnapshot(sessions: []),
          routine: _routine([_plan(1, 'Push')]),
          exercises: const [],
          active: null,
          recovery: const MuscleRecovery({}),
          overview: null,
          healthStale: false,
        ),
      );
      expect(s.training.nextWorkout!.muscleGroups, isNotNull);
      expect(bare.training.nextWorkout!.muscleGroups, isNull);
    });

    test('contract caps clamp instead of producing an invalid snapshot', () {
      final plans = [
        for (var i = 0; i < 40; i++)
          _plan(i + 1, 'W$i', exercises: 70, sets: 20),
      ];
      final s = _valid(_build(routine: _routine(plans, next: _id(40))));
      final n = s.training.nextWorkout!;
      expect(n.roundLength, 30);
      expect(n.position, 30);
      expect(n.exerciseCount, 60);
      expect(n.setCount, 600);
      expect(s.training.week.target, 30);
    });

    test('an empty title omits next_workout', () {
      final blankProgram = _build(
        routine: _routine([_plan(1, 'Push')], name: '   '),
      );
      final blankPlan = _build(routine: _routine([_plan(1, '  ')]));
      expect(_valid(blankProgram).training.nextWorkout, isNull);
      expect(_valid(blankPlan).training.nextWorkout, isNull);
    });

    test('long titles are capped at 60 code points', () {
      final long = '\u{1F3CB}' * 80;
      final s = _valid(_build(routine: _routine([_plan(1, long)], name: long)));
      expect(s.training.nextWorkout!.workoutTitle.runes.length, 60);
      expect(s.training.nextWorkout!.programTitle.runes.length, 60);
    });
  });

  group('week', () {
    test('week counts BeyondRep sessions Sunday to Saturday', () {
      final s = _valid(
        _build(
          sessions: [
            _session('a', DateTime.utc(2026, 11, 21, 12)), // Saturday before
            _session('b', DateTime.utc(2026, 11, 22, 12)), // Sunday
            _session('c', DateTime.utc(2026, 11, 22, 18)), // Sunday again
            _session('d', DateTime.utc(2026, 11, 24, 7)), // Tuesday
            _session('e', DateTime.utc(2026, 11, 28, 12)), // Saturday
            _session('f', DateTime.utc(2026, 11, 29, 12)), // next Sunday
          ],
        ),
      );
      final w = s.training.week;
      expect(w.weekStartLocalDate, '2026-11-22');
      expect(w.workoutsDone, 4);
      expect(w.dayCounts, [2, 0, 1, 0, 0, 0, 1]);
      expect(w.trainingMinutes, 4 * 45);
      expect(w.streakWeeks, 2);
    });

    test('day counts and workouts done clamp at the contract bounds', () {
      final s = _valid(
        _build(
          sessions: [
            for (var i = 0; i < 120; i++)
              _session('s$i', DateTime.utc(2026, 11, 23, 12)),
          ],
        ),
      );
      expect(s.training.week.workoutsDone, 99);
      expect(s.training.week.dayCounts[1], 20);
    });

    test('volume absent without loaded sets', () {
      final s = _valid(
        _build(
          sessions: [
            _session('a', DateTime.utc(2026, 11, 23, 12), loadGrams: null),
          ],
        ),
      );
      expect(s.training.week.volume, isNull);
      expect(s.training.week.workoutsDone, 1);
    });

    test('volume in kg is rounded', () {
      // 2 sets x 10 reps x 50 kg = 1000 kg.
      final s = _valid(
        _build(sessions: [_session('a', DateTime.utc(2026, 11, 23, 12))]),
      );
      expect(s.loadUnit, 'kg');
      expect(s.training.week.volume, 1000);
    });

    test('volume in lb when the Weight unit setting is lb', () {
      final s = _valid(
        _build(
          sessions: [_session('a', DateTime.utc(2026, 11, 23, 12))],
          loadUnit: LoadUnit.lb,
        ),
      );
      expect(s.loadUnit, 'lb');
      expect(s.training.week.volume, (1000000 / 453.59237).round());
    });

    test('sets logged in lb still total in the chosen kg', () {
      final s = _valid(
        _build(
          sessions: [
            _session('a', DateTime.utc(2026, 11, 23, 12), unit: LoadUnit.lb),
          ],
        ),
      );
      expect(s.loadUnit, 'kg');
      expect(s.training.week.volume, 1000);
    });
  });

  group('recovery', () {
    test('recovery sorted, capped at 8, recovered flag at 0.1', () {
      final s = _valid(
        _build(
          recovery: const MuscleRecovery(
            {},
            groups: {
              'Chest': 0.9,
              'Back': 0.5,
              'Legs': 0.1,
              'Arms': 0.0999,
              'Core': 0.3,
              'Neck': 0.0,
              'A': 0.2,
              'B': 0.21,
              'C': 0.22,
              'D': 0.23,
            },
          ),
        ),
      );
      final r = s.training.recovery!;
      expect(r.length, 8);
      expect(
        [for (final g in r) g.group],
        ['Chest', 'Back', 'Core', 'D', 'C', 'B', 'A', 'Legs'],
      );
      expect(r.first.loadMilli, 900);
      expect(r.last.loadMilli, 100);
      expect(r.last.recovered, isFalse); // 0.1 is not below 0.1
    });

    test('a load just under 0.1 is recovered', () {
      final s = _valid(
        _build(recovery: const MuscleRecovery({}, groups: {'Arms': 0.0999})),
      );
      expect(s.training.recovery!.single.recovered, isTrue);
      expect(s.training.recovery!.single.loadMilli, 99);
    });

    test('load milli rounds down so a level never rises', () {
      final s = _valid(
        _build(
          recovery: const MuscleRecovery(
            {},
            groups: {'Legs': 0.3996, 'Back': 0.7},
          ),
        ),
      );
      final byGroup = {
        for (final g in s.training.recovery!) g.group: g.loadMilli,
      };
      expect(byGroup['Legs'], 399);
      expect(byGroup['Back'], 700);
    });

    test('no loaded groups gives no recovery key', () {
      final s = _valid(
        _build(recovery: const MuscleRecovery({}, groups: {'Chest': 0.0})),
      );
      expect(s.training.recovery, isNull);
    });

    test('group names are capped at 24 code points', () {
      final s = _valid(
        _build(recovery: MuscleRecovery({}, groups: {'\u{1F4AA}' * 40: 0.5})),
      );
      expect(s.training.recovery!.single.group.runes.length, 24);
    });
  });

  group('active and latest', () {
    test('watch session becomes active_session source watch', () {
      final started = DateTime.utc(2026, 11, 24, 7, 30, 15, 123, 456);
      final s = _valid(
        _build(
          active: WidgetActiveInput(
            source: 'watch',
            kind: 'strength',
            title: 'Morning lift',
            startedAtUtc: started,
            paused: true,
          ),
        ),
      );
      final a = s.training.activeSession!;
      expect(a.source, 'watch');
      expect(a.kind, 'strength');
      expect(a.title, 'Morning lift');
      expect(a.paused, isTrue);
      expect(a.startedAtUtc, DateTime.utc(2026, 11, 24, 7, 30, 15, 123));
    });

    test('an empty active title omits active_session', () {
      final s = _valid(
        _build(
          active: WidgetActiveInput(
            source: 'phone',
            kind: 'activity',
            title: '  ',
            startedAtUtc: _nowUtc,
          ),
        ),
      );
      expect(s.training.activeSession, isNull);
    });

    test('latest workout is the newest finished session', () {
      final s = _valid(
        _build(
          sessions: [
            _session('old', DateTime.utc(2026, 11, 20, 12), name: 'Old'),
            _session(
              'new',
              DateTime.utc(2026, 11, 23, 12),
              name: 'New',
              sets: 4,
            ),
            _session('mid', DateTime.utc(2026, 11, 22, 12), name: 'Mid'),
          ],
        ),
      );
      final l = s.training.latestWorkout!;
      expect(l.title, 'New');
      expect(l.finishedLocalDate, '2026-11-23');
      expect(l.durationMinutes, 45);
      expect(l.setCount, 4);
    });

    test('an empty latest title omits latest_workout', () {
      final s = _valid(
        _build(
          sessions: [_session('a', DateTime.utc(2026, 11, 23), name: ' ')],
        ),
      );
      expect(s.training.latestWorkout, isNull);
    });
  });

  group('health', () {
    test('health null gives no health block', () {
      expect(_valid(_build()).health, isNull);
    });

    test('overview read yesterday gives no values from today', () {
      final s = _valid(
        _build(
          overview: overview(
            body: SectionData(
              BodyOverview(
                weight: (day: DateTime(2026, 11, 20), value: 81.0),
                weightDaily: const [],
                bodyFat: null,
                weightVsMonth: null,
              ),
            ),
          ),
          localNow: DateTime(2026, 11, 25, 0, 5),
        ),
      );
      // Nothing from today: no energy, sleep, heart, steps or kcal.
      final h = s.health!;
      expect(h.energy, isNull);
      expect(h.sleep, isNull);
      expect(h.heart, isNull);
      expect(h.activity, isNull);
      expect(h.body!.weightKg, 81.0);
      expect(h.body!.measuredLocalDate, '2026-11-20');
    });

    test('body weight keeps grams, so a pounds entry shows again', () {
      final s = _valid(
        _build(
          overview: overview(
            body: SectionData(
              BodyOverview(
                // 180.0 lb typed on the phone.
                weight: (day: DateTime(2026, 11, 20), value: 81.647),
                weightDaily: const [],
                bodyFat: null,
                weightVsMonth: null,
              ),
            ),
          ),
        ),
      );
      expect(s.health!.body!.weightKg, 81.647);
    });

    test('today values are copied', () {
      final s = _valid(_build(overview: overview(readiness: _ready(77))));
      final h = s.health!;
      expect(h.stale, isFalse);
      expect(h.energy!.score, 77);
      expect(h.energy!.band, isNotNull);
      expect(h.energy!.headline!.runes.length, lessThanOrEqualTo(24));
      expect(h.energy!.asOfUtc, overviewReadAt.toUtc());
      expect(h.sleep!.asleepMinutes, 372);
      expect(h.sleep!.score, 74);
      expect(h.sleep!.deepMinutes, 63);
      expect(h.sleep!.remMinutes, 93);
      expect(h.sleep!.coreMinutes, 216);
      expect(h.heart!.restingBpm, 54);
      expect(h.heart!.hrvMs, 52);
      expect(h.activity!.steps, 8214);
      expect(h.activity!.activeKcal, 412);
    });

    test('missing steps is absent not zero', () {
      final s = _valid(
        _build(
          overview: overview(
            sleep: const SectionGap(MetricGap.noData),
            heart: const SectionGap(MetricGap.noData),
            activity: SectionData(
              ActivityOverview(
                stepsToday: null,
                stepsDaily: const [],
                activeEnergyToday: 300,
                activeEnergyDaily: const [],
                stepsWeekAverage: null,
              ),
            ),
          ),
        ),
      );
      final json = s.toJson()['health']! as Map;
      expect((json['activity']! as Map).containsKey('steps'), isFalse);
      expect((json['activity']! as Map)['active_kcal'], 300);
      expect(json.containsKey('sleep'), isFalse);
      expect(json.containsKey('heart'), isFalse);
    });

    test('a learning energy carries the days left', () {
      final notReady = SectionData(
        ReadinessOverview(
          result: const ReadinessNotReady(daysUntilBaseline: 3),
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
      final s = _valid(_build(overview: overview(readiness: notReady)));
      expect(s.health!.energy!.learningDaysLeft, 3);
      expect(s.health!.energy!.score, isNull);
    });

    test('no baseline days and no score omit energy', () {
      final s = _valid(
        _build(
          overview: overview(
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
          ),
        ),
      );
      expect(s.health!.energy, isNull);
    });

    test('stale flag', () {
      final fresh = _valid(_build(overview: overview()));
      final stale = _valid(_build(overview: overview(), healthStale: true));
      expect(fresh.health!.stale, isFalse);
      expect((fresh.toJson()['health']! as Map).containsKey('stale'), isFalse);
      expect(stale.health!.stale, isTrue);
    });

    test('every band has a short headline without plan wording', () {
      final expected = {
        50: 'Watch your effort',
        20: 'Take it easier',
        90: 'Good to train',
      };
      for (final e in expected.entries) {
        final h = _valid(_build(overview: overview(readiness: _ready(e.key))))
            .health!;
        expect(h.energy!.headline, e.value);
      }
      for (final band in ReadinessBand.values) {
        final text = widgetEnergyHeadline(band).toLowerCase();
        expect(text.runes.length, lessThanOrEqualTo(24));
        expect(text, isNot(contains('plan')));
        expect(text, isNot(contains('readiness')));
      }
    });

    test('weight is rounded to whole grams', () {
      final s = _valid(
        _build(
          overview: overview(
            body: SectionData(
              BodyOverview(
                weight: (day: DateTime(2026, 11, 20), value: 81.234567),
                weightDaily: const [],
                bodyFat: null,
                weightVsMonth: null,
              ),
            ),
          ),
        ),
      );
      expect(s.health!.body!.weightKg, 81.235);
    });

    test('weight keeps its own date', () {
      final s = _valid(_build(overview: phoneOnly()));
      expect(s.health!.body!.weightKg, 81.0);
      expect(s.health!.body!.measuredLocalDate, '2026-11-20');
    });

    test('no weight gives no body', () {
      final s = _valid(
        _build(overview: overview(body: const SectionGap(MetricGap.noData))),
      );
      expect(s.health!.body, isNull);
    });
  });

  group('envelope', () {
    test('expires at next local midnight across DST', () {
      // 8 Mar 2026 is a US spring-forward day: the local day is 23 hours.
      final local = DateTime(2026, 3, 8, 12);
      final s = _valid(_build(localNow: local, sessions: const []));
      expect(s.expiresAtUtc, DateTime(2026, 3, 9).toUtc());
      expect(s.expiresAtUtc.isAfter(s.generatedAtUtc), isTrue);
      final back = s.expiresAtUtc.toLocal();
      expect([back.day, back.hour], [9, 0]);
      expect(s.localDate, '2026-03-08');
    });

    test('envelope fields', () {
      final s = _valid(_build());
      expect(s.accountKey, _key);
      expect(s.generatedAtUtc, _nowUtc);
      expect(s.uses24h, isTrue);
      expect(s.localDate, '2026-11-24');
      expect(s.expiresAtUtc, DateTime(2026, 11, 25).toUtc());
    });

    test('trims to the byte cap', () {
      final long = '\u{1F3CB}' * 60;
      final plans = [_plan(1, long)];
      List<WorkoutSessionRecord> sessions() => [
        _session('a', DateTime.utc(2026, 11, 23, 12), name: long),
      ];
      final recovery = MuscleRecovery(
        {},
        groups: {
          for (var i = 0; i < 8; i++) '${'\u{1F4AA}' * 20}$i': 0.9 - i / 20,
        },
      );
      WidgetSnapshot at(int max) => _build(
        routine: _routine(plans, name: long),
        sessions: sessions(),
        recovery: recovery,
        maxBytes: max,
      );
      int size(WidgetSnapshot s) => utf8.encode(s.encode()).length;

      final full = at(widgetSnapshotMaxBytes);
      expect(full.training.recovery!.length, 8);
      expect(full.training.nextWorkout!.muscleGroups, isNotNull);
      expect(full.training.latestWorkout, isNotNull);

      // A little smaller: only the lowest-load recovery items go first.
      final slightly = at(size(full) - 1);
      expect(size(slightly), lessThan(size(full)));
      expect(slightly.training.recovery!.length, 7);
      expect(slightly.training.recovery!.first.loadMilli, 900);
      expect(slightly.training.nextWorkout!.muscleGroups, isNotNull);
      expect(slightly.training.latestWorkout, isNotNull);

      // A budget that fits once recovery and muscle groups are gone still
      // holds the latest workout: groups are dropped before it.
      final withoutGroups = buildWidgetSnapshot(
        accountKey: _key,
        localNow: _localNow,
        nowUtc: _nowUtc,
        uses24h: true,
        history: WorkoutHistorySnapshot(sessions: sessions()),
        routine: _routine(plans, name: long),
        exercises: const [],
        active: null,
        recovery: const MuscleRecovery({}),
        overview: null,
        healthStale: false,
      );
      expect(withoutGroups.training.latestWorkout, isNotNull);
      final middle = at(size(withoutGroups));
      expect(middle.training.recovery, isNull);
      expect(middle.training.nextWorkout!.muscleGroups, isNull);
      expect(middle.training.latestWorkout, isNotNull);

      // Then the muscle groups, then the latest workout.
      final noRecovery = at(size(at(0)) + 1);
      expect(noRecovery.training.recovery, isNull);
      final bare = at(0);
      expect(bare.training.recovery, isNull);
      expect(bare.training.nextWorkout!.muscleGroups, isNull);
      expect(bare.training.latestWorkout, isNull);
      expect(bare.training.nextWorkout, isNotNull);
    });
  });
}
