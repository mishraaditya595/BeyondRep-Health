import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/progress/domain/bodyweight_volume.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/finished_workout_format.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutExerciseRecord _exercise({
  String name = 'Pull-up',
  String equipment = 'Bodyweight, Pull-up bar',
  String? definition = 'builtin.v1.pull-up',
}) => WorkoutExerciseRecord(
  uuid: 'e',
  sessionUuid: 's',
  definitionUuid: definition,
  nameSnapshot: name,
  equipmentSnapshot: equipment,
  position: 0,
);

WorkoutSetRecord _set({
  int? reps = 10,
  int? load,
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  List<SetDrop> drops = const [],
  int? seconds,
}) => WorkoutSetRecord(
  uuid: 'x${reps}_$load',
  exerciseUuid: 'e',
  position: 0,
  kind: kind,
  status: status,
  reps: seconds == null ? reps : null,
  durationSeconds: seconds,
  loadGrams: load,
  drops: drops,
);

WorkoutSessionRecord _session(
  WorkoutExerciseRecord exercise,
  List<WorkoutSetRecord> sets,
) => WorkoutSessionRecord(
  uuid: 's',
  name: 'Pull',
  status: WorkoutStatus.completed,
  startedAtUtc: DateTime.utc(2026, 12, 10, 10),
  completedAtUtc: DateTime.utc(2026, 12, 10, 11),
  originalOffsetMinutes: 0,
  revision: 1,
  exercises: [exercise],
  sets: sets,
);

void main() {
  const body = 80000;

  group('bodyweightShare', () {
    test('is null without bodyweight equipment', () {
      expect(bodyweightShare(_exercise(equipment: 'Barbell')), isNull);
      expect(bodyweightShare(_exercise(equipment: '')), isNull);
    });
    test('pull-up style moves count the whole body', () {
      expect(bodyweightShare(_exercise()), 1.0);
      expect(
        bodyweightShare(_exercise(name: 'Dip', equipment: 'Bodyweight')),
        1.0,
      );
    });
    test('push-ups and inverted rows count part of the body', () {
      expect(
        bodyweightShare(_exercise(name: 'Push-up', equipment: 'Bodyweight')),
        0.65,
      );
      expect(
        bodyweightShare(
          _exercise(name: 'Inverted row', equipment: 'Bodyweight'),
        ),
        0.6,
      );
    });
  });

  group('bodyweightExtraGrams', () {
    test('a plain bodyweight set adds body weight x reps', () {
      final s = _session(_exercise(), [_set(reps: 10)]);
      expect(bodyweightExtraGrams(s, body), 800000);
    });
    test('added load stays in the normal volume, extra is the body part', () {
      final s = _session(_exercise(), [_set(reps: 5, load: 10000)]);
      expect(bodyweightExtraGrams(s, body), 400000);
    });
    test('push-up uses its share, rounded to whole grams', () {
      final s = _session(_exercise(name: 'Push-up', equipment: 'Bodyweight'), [
        _set(reps: 10),
      ]);
      expect(bodyweightExtraGrams(s, body), 520000);
    });
    test('drops repeat the body part for their reps', () {
      final s = _session(_exercise(), [
        _set(
          reps: 5,
          load: 20000,
          drops: const [SetDrop(loadGrams: 10000, reps: 3)],
        ),
      ]);
      expect(bodyweightExtraGrams(s, body), 80000 * 8);
    });
    test('warm-ups, skipped, planned and timed sets add nothing', () {
      final s = _session(_exercise(), [
        _set(kind: WorkoutSetKind.warmup),
        _set(reps: 9, status: WorkoutSetStatus.skipped),
        _set(reps: 8, status: WorkoutSetStatus.planned),
        _set(seconds: 30),
      ]);
      expect(bodyweightExtraGrams(s, body), 0);
    });
    test('non-bodyweight exercises add nothing', () {
      final s = _session(_exercise(equipment: 'Barbell'), [_set(load: 50000)]);
      expect(bodyweightExtraGrams(s, body), 0);
    });
    test('unknown or zero body weight adds nothing', () {
      final s = _session(_exercise(), [_set()]);
      expect(bodyweightExtraGrams(s, null), 0);
      expect(bodyweightExtraGrams(s, 0), 0);
    });
  });

  group('volume totals', () {
    final pullUps = _session(_exercise(), [
      _set(reps: 10),
      _set(reps: 5, load: 10000),
    ]);

    test('the headline counts body weight and added load', () {
      // 15 reps x 80 kg + 5 reps x 10 kg
      expect(
        sessionHeadline(pullUps, LoadUnit.kg, bodyGrams: body).value,
        '1250',
      );
    });
    test('without a body weight a pull-up-only workout has no volume', () {
      final plain = _session(_exercise(), [_set(reps: 10)]);
      expect(sessionHeadline(plain, LoadUnit.kg).value, isNot('800'));
      expect(calculateWorkoutHistory([plain]).loadedVolumeGramReps, 0);
    });
    test('the history summary counts the sets as loaded', () {
      final summary = calculateWorkoutHistory([pullUps], bodyGrams: body);
      expect(summary.loadedVolumeGramReps, 1250000);
      expect(summary.loadedWorkingSets, 2);
      expect(summary.unloadedWorkingSets, 0);
    });
  });
}
