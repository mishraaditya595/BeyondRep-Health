import '../../workouts/domain/workout_library_models.dart';

/// A program the user added: an ordered routine of workouts (ADR-0019).
/// Local state except the content, which backs up through the program outbox.
class TrainingProgramRecord {
  const TrainingProgramRecord({
    required this.uuid,
    required this.name,
    required this.description,
    required this.sourceId,
    required this.sourceRelease,
    required this.isActive,
    required this.updatedAtMs,
    required this.routine,
    this.archivedAtMs,
  });

  final String uuid;
  final String name;
  final String description;
  final String sourceId;
  final int sourceRelease;
  final bool isActive;
  final int updatedAtMs;
  final int? archivedAtMs;

  /// Plan UUIDs in the order the person does them, each once (0 to 30).
  final List<String> routine;
}

/// Most workouts one program may hold.
const maxProgramWorkouts = 30;

/// The `sourceId` of a program the person built themselves.
const customProgramSourceId = 'custom';

/// Where a new program-owned workout's rows come from.
sealed class ProgramWorkoutSource {
  const ProgramWorkoutSource();
}

/// Rows built in the editor; exercise UUIDs must exist locally.
class DraftWorkoutSource extends ProgramWorkoutSource {
  const DraftWorkoutSource({
    required this.name,
    required this.description,
    required this.rows,
  });

  final String name;
  final String description;
  final List<PlanExerciseRecord> rows;
}

/// A catalogue template; exercises are materialized in the same transaction.
class TemplateWorkoutSource extends ProgramWorkoutSource {
  const TemplateWorkoutSource({
    required this.name,
    required this.description,
    required this.rows,
    required this.release,
  });

  final String name;
  final String description;
  final List<TemplateRowInput> rows;
  final int release;
}

/// A copy of an existing plan (an old saved plan or another program's
/// workout).
class CopyWorkoutSource extends ProgramWorkoutSource {
  const CopyWorkoutSource(this.planUuid);

  final String planUuid;
}

/// A program already owns [maxProgramWorkouts] workouts.
class ProgramWorkoutLimit implements Exception {
  const ProgramWorkoutLimit();

  @override
  String toString() => 'A program can hold up to $maxProgramWorkouts workouts.';
}

/// One workout of a routine as the builder saves it: a program-owned plan
/// with its rows. [planUuid] is the plan's UUID (new workouts get a fresh one).
class RoutineWorkoutDraft {
  const RoutineWorkoutDraft({
    required this.planUuid,
    required this.name,
    required this.description,
    required this.rows,
  });

  final String planUuid;
  final String name;
  final String description;
  final List<PlanExerciseRecord> rows;
}

/// The program was changed (on another phone, say) since the builder read it.
class ProgramChanged implements Exception {
  const ProgramChanged();

  @override
  String toString() => 'The program changed since it was opened.';
}
