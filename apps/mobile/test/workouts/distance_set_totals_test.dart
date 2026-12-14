import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/health/domain/energy_tuning.dart';
import 'package:beyondrep/features/progress/domain/bodyweight_volume.dart';
import 'package:beyondrep/features/progress/finished_workout_format.dart';
import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/train/domain/session_stats.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Carry, sled and sprint sets in the session totals: no tonnage, one set
/// each for recovery and set counts, their own energy volume, and a time
/// headline for a sled-only workout (docs/superpowers/specs/
/// 2026-12-14-carry-sled-sprint-logging-design.md, section 3).

final _now = DateTime.utc(2026, 12, 10, 12);

typedef _Set = ({int? metres, int? secs, int? grams, int? reps});

WorkoutSessionRecord _session(
  String id,
  DateTime start,
  List<_Set> sets, {
  String definition = 'builtin.v1.sled-push',
  String name = 'Sled push',
  String equipment = 'other',
  List<String> primary = const ['quads'],
}) => WorkoutSessionRecord(
  uuid: id,
  name: id,
  status: WorkoutStatus.completed,
  startedAtUtc: start,
  completedAtUtc: start.add(const Duration(minutes: 30)),
  originalOffsetMinutes: 0,
  revision: 1,
  exercises: [
    WorkoutExerciseRecord(
      uuid: '$id-e',
      sessionUuid: id,
      definitionUuid: definition,
      nameSnapshot: name,
      muscleSnapshot: 'Legs',
      equipmentSnapshot: equipment,
      primaryMusclesSnapshot: primary,
      position: 0,
    ),
  ],
  sets: [
    for (final (i, s) in sets.indexed)
      WorkoutSetRecord(
        uuid: '$id-s$i',
        exerciseUuid: '$id-e',
        position: i,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: s.reps,
        durationSeconds: s.secs,
        distanceMeters: s.metres,
        loadGrams: s.grams,
        completedAtUtc: start.add(Duration(minutes: i + 1)),
      ),
  ],
);

_Set _sled(int metres, {int? grams, int? secs}) =>
    (metres: metres, secs: secs, grams: grams, reps: null);

void main() {
  group('energy tuning', () {
    test('a carry or sled is compared by its metres', () {
      final earlier = [
        _session('e1', DateTime.utc(2026, 11, 1, 10), [
          _sled(20, grams: 100000),
          _sled(20, grams: 100000),
        ]),
        _session('e2', DateTime.utc(2026, 11, 3, 10), [
          _sled(20, grams: 100000),
          _sled(20, grams: 100000),
        ]),
      ];
      final now = _session('now', DateTime.utc(2026, 11, 10, 10), [
        _sled(20, grams: 100000),
        _sled(20, grams: 100000),
        _sled(20, grams: 100000),
      ]);
      expect(sessionPerformance(now, earlier), closeTo(1.5, 1e-9));
    });

    test('a sprint is compared by its metres, not its seconds', () {
      final earlier = [
        for (final (i, id) in ['e1', 'e2'].indexed)
          _session(id, DateTime.utc(2026, 11, 1 + i, 10), [
            _sled(20, secs: 4),
            _sled(20, secs: 4),
          ]),
      ];
      final now = _session('now', DateTime.utc(2026, 11, 10, 10), [
        _sled(30, secs: 3),
        _sled(30, secs: 3),
      ]);
      expect(sessionPerformance(now, earlier), closeTo(1.5, 1e-9));
    });

    test('metres are never compared with seconds', () {
      final earlier = [
        for (final (i, id) in ['e1', 'e2'].indexed)
          _session(id, DateTime.utc(2026, 11, 1 + i, 10), [
            (metres: null, secs: 40, grams: null, reps: null),
          ]),
      ];
      final now = _session('now', DateTime.utc(2026, 11, 10, 10), [_sled(40)]);
      expect(sessionPerformance(now, earlier), isNull);
    });
  });

  group('tonnage and set counts', () {
    final sledOnly = _session('sled', DateTime.utc(2026, 12, 10, 9), [
      _sled(20, grams: 120000),
      _sled(20, grams: 120000),
    ]);

    test('carries and sleds add no tonnage', () {
      expect(strengthVolumeGrams(sledOnly, 80000), 0);
      final carry = _session(
        'carry',
        DateTime.utc(2026, 12, 10, 9),
        [_sled(40, grams: 60000)],
        name: "Bodyweight farmer's walk",
        equipment: 'bodyweight',
      );
      expect(strengthVolumeGrams(carry, 80000), 0);
      expect(bodyweightExtraGrams(carry, 80000), 0);
    });

    test('the live stats count each distance set and no volume', () {
      final stats = sessionStats(sledOnly, bodyGrams: 80000);
      expect(stats.volumeGrams, 0);
      expect(stats.completedWorkingSets, 2);
    });

    test('an all-sled workout headline shows the workout time', () {
      final headline = sessionHeadline(sledOnly, LoadUnit.kg);
      expect(headline.metric, NsMetric.time);
      expect(headline.value, '30:00');
      expect(headline.unit, isNull);
    });
  });

  test('recovery counts a carry set as one set', () {
    final carry = MuscleRecovery.fromWorkouts([
      _session('c', _now, [_sled(40, grams: 60000)]),
    ], _now.add(const Duration(minutes: 30)));
    final reps = MuscleRecovery.fromWorkouts([
      _session('r', _now, [(metres: null, secs: null, grams: 60000, reps: 8)]),
    ], _now.add(const Duration(minutes: 30)));
    expect(carry.loadOf(Muscle.quads), greaterThan(0));
    expect(carry.loadOf(Muscle.quads), reps.loadOf(Muscle.quads));
  });
}
