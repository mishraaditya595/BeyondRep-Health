/// Non-training exercises (warm-ups, stretches, foam rolling, balance drills)
/// are catalogue exercises of category `mobility`. They are always timed,
/// have no muscles, and their sets are saved as warm-up sets, so they never
/// count toward recovery, training load or volume
/// (docs/superpowers/specs/2026-12-14-non-training-exercises-design.md).
library;

import 'workout_models.dart';

/// The stored movement category label of a non-training exercise
/// (`categoryLabel('mobility')`).
const nonTrainingCategoryLabel = 'Mobility';

/// Whether a stored exercise definition is non-training: only catalogue
/// built-ins of the Mobility category, never a custom exercise.
bool isNonTrainingDefinition({
  required bool isBuiltIn,
  required String movementCategory,
}) => isBuiltIn && movementCategory == nonTrainingCategoryLabel;

/// [set] as a non-training set is stored: a warm-up set with no load, effort
/// or drops.
WorkoutSetRecord asNonTrainingSet(WorkoutSetRecord set) => WorkoutSetRecord(
  uuid: set.uuid,
  exerciseUuid: set.exerciseUuid,
  position: set.position,
  kind: WorkoutSetKind.warmup,
  status: set.status,
  reps: set.reps,
  durationSeconds: set.durationSeconds,
  inputUnit: set.inputUnit,
  completedAtUtc: set.completedAtUtc,
);
