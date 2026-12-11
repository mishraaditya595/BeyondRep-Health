import '../../progress/domain/bodyweight_volume.dart';
import '../../progress/muscle_recovery.dart';
import '../../workouts/domain/workout_models.dart';

/// How the live workout is going: shown in the logger's stats strip.
class SessionStats {
  const SessionStats({
    required this.volumeGrams,
    required this.completedWorkingSets,
    required this.muscles,
  });

  /// Gram-reps, by the same rule as the finished workout page.
  final int volumeGrams;

  /// Ticked working sets, timed ones included, warm-ups never.
  final int completedWorkingSets;

  /// Muscles worked by ticked working sets: primary at 1, secondary at half.
  final MuscleRecovery muscles;
}

SessionStats sessionStats(WorkoutSessionRecord session, {int? bodyGrams}) {
  final done = {
    for (final set in session.sets)
      if (set.kind == WorkoutSetKind.working &&
          set.status == WorkoutSetStatus.completed)
        set.exerciseUuid: 0,
  };
  var count = 0;
  for (final set in session.sets) {
    if (set.kind == WorkoutSetKind.working &&
        set.status == WorkoutSetStatus.completed) {
      count++;
    }
  }
  final load = <Muscle, double>{};
  for (final exercise in session.exercises) {
    if (!done.containsKey(exercise.uuid)) continue;
    for (final name in exercise.secondaryMusclesSnapshot) {
      final muscle = muscleFromName(name);
      if (muscle != null && (load[muscle] ?? 0) < secondaryMuscleWeight) {
        load[muscle] = secondaryMuscleWeight;
      }
    }
    for (final name in exercise.primaryMusclesSnapshot) {
      final muscle = muscleFromName(name);
      if (muscle != null) load[muscle] = 1.0;
    }
  }
  return SessionStats(
    volumeGrams: strengthVolumeGrams(session, bodyGrams),
    completedWorkingSets: count,
    muscles: MuscleRecovery(load),
  );
}
