import '../workouts/domain/workout_library_models.dart';
import '../workouts/domain/workout_library_repository.dart';
import '../workouts/domain/workout_models.dart';

/// One exercise swapped during a workout that the saved program row it
/// replaced can still take over.
class ProgramSwap {
  const ProgramSwap({
    required this.planExerciseUuid,
    required this.fromName,
    required this.toName,
    required this.toDefinitionUuid,
  });

  final String planExerciseUuid;
  final String fromName;
  final String toName;
  final String toDefinitionUuid;
}

/// Swaps that can still update [plan]: for each `planExerciseUuid`, the
/// exercise carrying it that joined the workout last, with a
/// `swappedFromDefinitionUuid`, whose row still exists in [plan] and still
/// uses that original exercise.
/// [nameOf] names the original exercise (the session no longer holds it).
List<ProgramSwap> programSwapsFor(
  WorkoutSessionRecord session,
  WorkoutPlanRecord? plan, {
  String Function(String definitionUuid)? nameOf,
}) {
  if (plan == null || plan.programUuid == null || plan.archivedAtMs != null) {
    return const [];
  }
  final latest = <String, WorkoutExerciseRecord>{};
  for (final e in session.exercises) {
    final key = e.planExerciseUuid;
    if (key == null) continue;
    final best = latest[key];
    if (best == null || _addedAfter(e, best)) latest[key] = e;
  }
  final swaps = <ProgramSwap>[];
  for (final e in session.exercises) {
    final key = e.planExerciseUuid;
    final from = e.swappedFromDefinitionUuid;
    final to = e.definitionUuid;
    if (key == null || from == null || to == null) continue;
    if (!identical(latest[key], e)) continue;
    final row = plan.exercises.where((r) => r.uuid == key).firstOrNull;
    if (row == null || row.exerciseUuid != from) continue;
    swaps.add(
      ProgramSwap(
        planExerciseUuid: key,
        fromName: nameOf?.call(from) ?? '',
        toName: e.nameSnapshot,
        toDefinitionUuid: to,
      ),
    );
  }
  return swaps;
}

/// [a] joined the workout after [b]: by `addedSequence` when both are known
/// and differ, else by position (a swap after a recorded set adds its
/// replacement below the exercise it replaced).
bool _addedAfter(WorkoutExerciseRecord a, WorkoutExerciseRecord b) =>
    a.addedSequence != 0 &&
        b.addedSequence != 0 &&
        a.addedSequence != b.addedSequence
    ? a.addedSequence > b.addedSequence
    : a.position > b.position;

/// Points each swapped row of [plan] at its new exercise, keeping targets and
/// the row uuid, through `savePlan` (which queues the program backup in the
/// same transaction). Returns the number of rows changed; 0 when nothing
/// applied. A stale plan makes `savePlan` throw its conflict.
int applyProgramSwaps(
  WorkoutLibraryRepository library,
  WorkoutPlanRecord plan,
  List<ProgramSwap> swaps,
) {
  final byRow = {for (final s in swaps) s.planExerciseUuid: s};
  var changed = 0;
  final rows = <PlanExerciseRecord>[];
  for (final r in plan.exercises) {
    final swap = byRow[r.uuid];
    if (swap == null || swap.toDefinitionUuid == r.exerciseUuid) {
      rows.add(r);
      continue;
    }
    changed++;
    rows.add(
      PlanExerciseRecord(
        uuid: r.uuid,
        exerciseUuid: swap.toDefinitionUuid,
        position: r.position,
        targetSets: r.targetSets,
        targetRepsMin: r.targetRepsMin,
        targetRepsMax: r.targetRepsMax,
        targetDurationSeconds: r.targetDurationSeconds,
        restSeconds: r.restSeconds,
        notes: r.notes,
      ),
    );
  }
  if (changed == 0) return 0;
  try {
    library.savePlan(
      uuid: plan.uuid,
      name: plan.name,
      description: plan.description,
      exercises: rows,
      expectedUpdatedAtMs: plan.updatedAtMs,
    );
  } on PlanEditConflict {
    return 0;
  }
  return changed;
}
