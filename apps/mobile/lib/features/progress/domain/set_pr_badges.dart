import '../../workouts/domain/workout_models.dart';
import 'exercise_performance.dart';
import 'workout_history_models.dart';

/// A personal record a set can earn, in the order the page shows them.
enum PrKind {
  weight('PR weight'),
  oneRepMax('PR 1RM'),
  set('PR set'),
  time('PR time'),
  distance('PR distance');

  const PrKind(this.label);

  final String label;
}

/// The records each completed working set of [exercise] earns in [session],
/// by set uuid, kinds in [PrKind] order; sets that earn nothing are absent.
///
/// A set earns a kind when it strictly beats every completed working set of
/// the same exercise definition in sessions completed before [session]. A
/// tie is not a record, and with no earlier set to beat nothing is earned.
/// Warm-ups and unticked sets never count. Loads compare in grams, so units
/// cannot matter. Uses the exercise page's rules (`exercisePerformance`).
/// Computed on demand, never stored.
Map<String, List<PrKind>> setPrBadges({
  required WorkoutHistorySnapshot history,
  required WorkoutSessionRecord session,
  required WorkoutExerciseRecord exercise,
}) {
  final definition = exercise.definitionUuid;
  final finished = session.completedAtUtc;
  if (definition == null || definition.isEmpty || finished == null) {
    return const {};
  }
  final earlier = exercisePerformance(
    WorkoutHistorySnapshot(
      sessions: [
        for (final s in history.sessions)
          if (s.uuid != session.uuid &&
              s.status == WorkoutStatus.completed &&
              s.completedAtUtc != null &&
              s.completedAtUtc!.isBefore(finished))
            s,
      ],
    ),
    definition,
  );
  final heaviest = earlier.heaviestGrams;
  final oneRepMax = earlier.bestOneRepMaxGrams;
  final setVolume = earlier.bestSet?.volumeGrams;
  final longest = earlier.longestSeconds;
  final farthest = earlier.longestMeters;
  final badges = <String, List<PrKind>>{};
  for (final set in session.sets) {
    if (set.exerciseUuid != exercise.uuid) continue;
    final kinds = <PrKind>[];
    if (isLoadedWorkingSet(set)) {
      if (heaviest != null && set.loadGrams! > heaviest) {
        kinds.add(PrKind.weight);
      }
      final estimate = epleyOneRepMax(set.loadGrams!, set.reps!);
      if (oneRepMax != null && estimate != null && estimate > oneRepMax) {
        kinds.add(PrKind.oneRepMax);
      }
      if (setVolume != null && set.volumeGrams > setVolume) {
        kinds.add(PrKind.set);
      }
    } else {
      // Loaded holds, carries and sleds: the weight record covers them too.
      if (isLoadedMeasureWorkingSet(set) &&
          heaviest != null &&
          set.loadGrams! > heaviest) {
        kinds.add(PrKind.weight);
      }
      if (isTimedWorkingSet(set) &&
          longest != null &&
          set.durationSeconds! > longest) {
        kinds.add(PrKind.time);
      }
      if (isDistanceWorkingSet(set) &&
          farthest != null &&
          set.distanceMeters! > farthest) {
        kinds.add(PrKind.distance);
      }
    }
    if (kinds.isNotEmpty) badges[set.uuid] = kinds;
  }
  return badges;
}
