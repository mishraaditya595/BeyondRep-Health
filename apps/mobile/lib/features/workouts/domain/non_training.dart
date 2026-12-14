/// Non-training exercises (warm-ups, stretches, foam rolling, balance drills)
/// are catalogue exercises of category `mobility`. They are always timed,
/// have no muscles, and their sets are saved as warm-up sets, so they never
/// count toward recovery, training load or volume
/// (docs/superpowers/specs/2026-12-14-non-training-exercises-design.md).
library;

import 'dart:math' as math;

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
/// or drops. Its measure is kept, so a set that does not fit the exercise is
/// still refused.
WorkoutSetRecord asNonTrainingSet(WorkoutSetRecord set) => WorkoutSetRecord(
  uuid: set.uuid,
  exerciseUuid: set.exerciseUuid,
  position: set.position,
  kind: WorkoutSetKind.warmup,
  status: set.status,
  reps: set.reps,
  durationSeconds: set.durationSeconds,
  distanceMeters: set.distanceMeters,
  inputUnit: set.inputUnit,
  completedAtUtc: set.completedAtUtc,
);

/// Whether a logged exercise looks non-training without its definition (a
/// restored or watch-imported workout): a blank muscle group, no muscles and
/// only warm-up sets. [sets] are that exercise's sets.
bool looksNonTraining(
  WorkoutExerciseRecord exercise,
  Iterable<WorkoutSetRecord> sets,
) =>
    exercise.muscleSnapshot.trim().isEmpty &&
    exercise.primaryMusclesSnapshot.isEmpty &&
    exercise.secondaryMusclesSnapshot.isEmpty &&
    sets.isNotEmpty &&
    sets.every((s) => s.kind == WorkoutSetKind.warmup);

/// Whether a logged exercise is non-training: by its stored definition's
/// status in [nonTrainingByDefinition] (keyed by definition UUID, see
/// `nonTrainingByDefinitionOf`) when it has one, otherwise by
/// [looksNonTraining]. [sets] are that exercise's sets.
bool isNonTrainingExercise(
  WorkoutExerciseRecord exercise,
  Iterable<WorkoutSetRecord> sets, {
  Map<String, bool> nonTrainingByDefinition = const {},
}) =>
    nonTrainingByDefinition[exercise.definitionUuid] ??
    looksNonTraining(exercise, sets);

/// A strength session whose completed work is all non-training (a
/// stretch-only session), judged by [isNonTrainingExercise]. It still counts
/// in history, the calendar and the streak, but adds no training load and
/// teaches the energy model nothing.
bool isNonTrainingOnly(
  WorkoutSessionRecord session, {
  Map<String, bool> nonTrainingByDefinition = const {},
}) {
  if (session.activity != null) return false;
  final done = {
    for (final s in session.sets)
      if (s.status == WorkoutSetStatus.completed) s.exerciseUuid,
  };
  final worked = [
    for (final e in session.exercises)
      if (done.contains(e.uuid)) e,
  ];
  return worked.isNotEmpty &&
      worked.every(
        (e) => isNonTrainingExercise(e, [
          for (final s in session.sets)
            if (s.exerciseUuid == e.uuid) s,
        ], nonTrainingByDefinition: nonTrainingByDefinition),
      );
}

/// A completed strength session's training minutes: its wall time less the
/// seconds of its completed timed warm-up sets, never below zero.
double trainingMinutesOf(WorkoutSessionRecord session) {
  final wall = session.completedAtUtc!
      .difference(session.startedAtUtc)
      .inSeconds;
  final warmUp = session.sets
      .where(
        (s) =>
            s.status == WorkoutSetStatus.completed &&
            s.kind == WorkoutSetKind.warmup,
      )
      .fold(0, (sum, s) => sum + (s.durationSeconds ?? 0));
  return math.max(0, wall - warmUp) / 60;
}
