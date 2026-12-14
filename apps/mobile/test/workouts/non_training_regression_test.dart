import 'package:beyondrep/features/progress/domain/exercise_performance.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/train/domain/session_stats.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Non-training sets are stored as warm-up sets (non_training.dart). These
/// pin that the consumers which already filter on working sets keep a
/// stretch out, even with muscles left on its snapshot.
final _finished = DateTime.utc(2026, 3, 1, 11);

WorkoutSessionRecord _stretchSession({
  WorkoutStatus status = WorkoutStatus.completed,
}) => WorkoutSessionRecord(
  uuid: 's',
  name: 'Mobility',
  status: status,
  startedAtUtc: DateTime.utc(2026, 3, 1, 10),
  completedAtUtc: status == WorkoutStatus.completed ? _finished : null,
  originalOffsetMinutes: 0,
  revision: 1,
  exercises: const [
    WorkoutExerciseRecord(
      uuid: 'e',
      sessionUuid: 's',
      definitionUuid: 'builtin.v1.hamstring-stretch',
      nameSnapshot: 'Standing hamstring stretch',
      muscleSnapshot: 'Legs',
      position: 0,
      primaryMusclesSnapshot: ['hamstrings'],
    ),
  ],
  sets: [
    for (var i = 0; i < 3; i++)
      WorkoutSetRecord(
        uuid: 'set-$i',
        exerciseUuid: 'e',
        position: i,
        kind: WorkoutSetKind.warmup,
        status: WorkoutSetStatus.completed,
        durationSeconds: 45,
        completedAtUtc: DateTime.utc(2026, 3, 1, 10, 10 + i),
      ),
  ],
);

void main() {
  test('the recovery map ignores a stretch', () {
    final recovery = MuscleRecovery.fromWorkouts([
      _stretchSession(),
    ], _finished.add(const Duration(hours: 1)));
    expect(recovery.load.values.every((v) => v == 0), isTrue);
    expect(recovery.groups.values.every((v) => v == 0), isTrue);
  });

  test('the history summary counts no working sets or volume', () {
    final summary = calculateWorkoutHistory([_stretchSession()]);
    expect(summary.completedWorkouts, 1);
    expect(summary.completedWorkingSets, 0);
    expect(summary.loadedVolumeGramReps, 0);
    expect(summary.exerciseTrends, isEmpty);
  });

  test('the live stats strip counts no working sets', () {
    final stats = sessionStats(
      _stretchSession(status: WorkoutStatus.inProgress),
    );
    expect(stats.completedWorkingSets, 0);
    expect(stats.volumeGrams, 0);
    expect(stats.muscles.load.values.every((v) => v == 0), isTrue);
  });

  test('records see no performed sets', () {
    final performance = exercisePerformance(
      WorkoutHistorySnapshot(sessions: [_stretchSession()]),
      'builtin.v1.hamstring-stretch',
    );
    expect(performance.longestSeconds, isNull);
    expect(performance.heaviestGrams, isNull);
  });
}
