import '../../workouts/domain/workout_models.dart';

/// Share of the body that a bodyweight exercise moves, or null when the
/// exercise does not use bodyweight equipment.
double? bodyweightShare(WorkoutExerciseRecord exercise) {
  if (!exercise.equipmentSnapshot.toLowerCase().contains('bodyweight')) {
    return null;
  }
  final name = exercise.nameSnapshot.toLowerCase();
  if (name.contains('push-up') || name.contains('push up')) return 0.65;
  if (name.contains('inverted row')) return 0.6;
  return 1.0;
}

/// The body part of a session's volume, in gram-reps: body weight times the
/// exercise's share times the reps of each completed working set, drops
/// included. Added load is already in [WorkoutSetRecord.volumeGrams], so the
/// two add up to (body part + added load) x reps. Zero when the body weight
/// is unknown, and for warm-ups, timed sets and non-bodyweight exercises.
int bodyweightExtraGrams(WorkoutSessionRecord session, int? bodyGrams) {
  if (bodyGrams == null || bodyGrams <= 0) return 0;
  final shares = {
    for (final e in session.exercises) e.uuid: bodyweightShare(e),
  };
  var total = 0;
  for (final set in session.sets) {
    final share = shares[set.exerciseUuid];
    final reps = set.reps;
    if (share == null ||
        reps == null ||
        set.kind != WorkoutSetKind.working ||
        set.status != WorkoutSetStatus.completed) {
      continue;
    }
    final int repsWithDrops =
        reps + set.drops.fold<int>(0, (sum, d) => sum + d.reps);
    final int bodyPart = (bodyGrams * share).round();
    total += bodyPart * repsWithDrops;
  }
  return total;
}

/// A strength session's volume in gram-reps: the body part of bodyweight
/// exercises plus every completed working set with reps and a positive load,
/// drops included. Warm-ups, timed and unticked sets add nothing.
int strengthVolumeGrams(WorkoutSessionRecord session, int? bodyGrams) {
  var volume = bodyweightExtraGrams(session, bodyGrams);
  for (final set in session.sets) {
    final load = set.loadGrams;
    if (set.kind != WorkoutSetKind.working ||
        set.status != WorkoutSetStatus.completed ||
        set.reps == null ||
        load == null ||
        load <= 0) {
      continue;
    }
    volume += set.volumeGrams;
  }
  return volume;
}
