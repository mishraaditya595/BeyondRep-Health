/// What a set of an exercise records, decided by the exercise's input mode
/// (docs/superpowers/specs/2026-12-14-carry-sled-sprint-logging-design.md).
library;

import 'workout_models.dart';

/// The one value a set of an exercise is logged in.
enum ExerciseMeasure { reps, seconds, metres }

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
