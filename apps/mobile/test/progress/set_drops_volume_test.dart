import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/progress/domain/progress_overview.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/finished_workout_format.dart';
import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

const _drop = SetDrop(loadGrams: 50000, reps: 4);

WorkoutSessionRecord _session(List<SetDrop> drops, {int count = 2}) {
  final end = DateTime.utc(2026, 10, 22, 18);
  return WorkoutSessionRecord(
    uuid: 's',
    name: 'Push',
    status: WorkoutStatus.completed,
    startedAtUtc: end.subtract(const Duration(minutes: 30)),
    completedAtUtc: end,
    originalOffsetMinutes: 0,
    revision: 1,
    exercises: const [
      WorkoutExerciseRecord(
        uuid: 'e',
        sessionUuid: 's',
        definitionUuid: 'bench',
        nameSnapshot: 'Bench',
        muscleSnapshot: 'Arms',
        position: 0,
      ),
    ],
    sets: [
      for (var i = 0; i < count; i++)
        WorkoutSetRecord(
          uuid: 's$i',
          exerciseUuid: 'e',
          position: i,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.completed,
          reps: 10,
          loadGrams: 60000,
          rpe: 8,
          completedAtUtc: end,
          drops: drops,
        ),
    ],
  );
}

void main() {
  test('the finished workout headline volume counts drops', () {
    expect(sessionHeadline(_session(const []), LoadUnit.kg).value, '1200');
    expect(sessionHeadline(_session(const [_drop]), LoadUnit.kg).value, '1600');
  });

  test('the week overview volume counts drops', () {
    final today = DateTime.utc(2026, 10, 24);
    final plain = weekOverview(
      WorkoutHistorySnapshot(sessions: [_session(const [])]),
      today,
    );
    final dropped = weekOverview(
      WorkoutHistorySnapshot(
        sessions: [
          _session(const [_drop]),
        ],
      ),
      today,
    );
    expect(plain.volumeGramReps, 1200000);
    expect(dropped.volumeGramReps, 1200000 + 2 * 200000);
  });

  test('muscle recovery adds a quarter of a set per drop', () {
    final now = DateTime.utc(2026, 10, 22, 18);
    final plain = MuscleRecovery.fromWorkouts([_session(const [])], now);
    final dropped = MuscleRecovery.fromWorkouts([
      _session(const [_drop]),
    ], now);
    expect(plain.loadOf(Muscle.biceps), closeTo(.2, .001));
    expect(dropped.loadOf(Muscle.biceps), closeTo(.25, .001));
  });
}
