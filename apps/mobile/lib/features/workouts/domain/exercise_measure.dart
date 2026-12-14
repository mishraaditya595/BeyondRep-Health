/// What a set of an exercise records, decided by the exercise's input mode
/// (docs/superpowers/specs/2026-12-14-carry-sled-sprint-logging-design.md).
library;

import 'workout_models.dart';

/// The one value a set of an exercise is logged in.
enum ExerciseMeasure { reps, seconds, metres }

/// The input modes this build stores, logs and backs up: the server's
/// `validate_program_workouts` takes exactly these. `reps` stays unused.
const exerciseInputModes = {
  'reps_load',
  'duration',
  'duration_load',
  'distance_load',
};

/// The measure of an exercise of [mode]: `duration` and `duration_load` log
/// seconds, `distance_load` logs metres, and every other mode logs reps. A
/// null mode (the definition is not on this device, as for a restored
/// workout) falls back to what [sets] already hold.
ExerciseMeasure measureForMode(
  String? mode, {
  Iterable<WorkoutSetRecord> sets = const [],
}) => switch (mode) {
  'duration' || 'duration_load' => ExerciseMeasure.seconds,
  'distance_load' => ExerciseMeasure.metres,
  null when sets.any((s) => s.distanceMeters != null) => ExerciseMeasure.metres,
  null when sets.any((s) => s.durationSeconds != null) =>
    ExerciseMeasure.seconds,
  _ => ExerciseMeasure.reps,
};

/// Whether an exercise of [mode] records a load next to its measure. The
/// load is required only for weighted `reps_load` exercises
/// (`exerciseRequiresExternalLoad`); for the other modes it is optional.
bool modeTakesLoad(String? mode) =>
    mode == 'reps_load' || mode == 'duration_load' || mode == 'distance_load';

/// Throws [ArgumentError] when a plan row's targets do not fit [measure]: a
/// reps row takes no seconds target, a seconds row no reps targets, and a
/// metres row neither (sets and rest only; no distance targets in plans).
void checkTargetsFit(
  ExerciseMeasure measure, {
  int? repsMin,
  int? repsMax,
  int? seconds,
}) {
  final reps = repsMin != null || repsMax != null;
  switch (measure) {
    case ExerciseMeasure.reps when seconds != null:
      throw ArgumentError('Rep exercise targets reps, not seconds');
    case ExerciseMeasure.seconds when reps:
      throw ArgumentError('Timed exercise targets seconds, not reps');
    case ExerciseMeasure.metres when reps || seconds != null:
      throw ArgumentError('Distance exercise targets sets only');
    default:
  }
}
