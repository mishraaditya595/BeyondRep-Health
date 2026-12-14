import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../workouts/domain/exercise_measure.dart';
import '../workouts/domain/workout_library_models.dart';
import '../workouts/domain/workout_models.dart';

/// What [exercise] is logged in: reps, seconds or metres. The definition
/// decides; a definition missing on this device (a restored workout) falls
/// back to what its sets already hold.
ExerciseMeasure exerciseMeasureOf(
  WorkoutExerciseRecord exercise,
  List<WorkoutSetRecord> sets,
  Map<String, ExerciseRecord> definitions,
) =>
    measureForMode(definitions[exercise.definitionUuid]?.inputMode, sets: sets);

/// Whether the sets of [exercise] have a load field: reps sets, and loaded
/// time or distance. A plain timed exercise has none; without a definition a
/// timed exercise shows one only when a set already holds a load.
bool exerciseShowsLoad(
  WorkoutExerciseRecord exercise,
  List<WorkoutSetRecord> sets,
  Map<String, ExerciseRecord> definitions,
) {
  final mode = definitions[exercise.definitionUuid]?.inputMode;
  return switch (exerciseMeasureOf(exercise, sets, definitions)) {
    ExerciseMeasure.seconds when mode == null => sets.any(
      (s) => s.loadGrams != null,
    ),
    ExerciseMeasure.seconds => modeTakesLoad(mode),
    _ => true,
  };
}

/// Wall-clock source for the set stopwatch. Tests replace it because
/// `tester.pump` advances timers but not `DateTime.now`.
final timedSetClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
