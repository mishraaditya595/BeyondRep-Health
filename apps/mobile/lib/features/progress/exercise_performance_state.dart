import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'domain/exercise_performance.dart';
import 'workout_history_state.dart';

/// One exercise's history and records, keyed by its definition id. Loading and
/// error come straight from the completed-workout history.
final exercisePerformanceProvider =
    Provider.family<AsyncValue<ExercisePerformance>, String>(
      (ref, definitionUuid) => ref
          .watch(completedWorkoutHistoryProvider)
          .whenData((history) => exercisePerformance(history, definitionUuid)),
    );
