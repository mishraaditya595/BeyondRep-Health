import '../../catalog/domain/catalog_models.dart';
import '../../workouts/domain/workout_library_models.dart';
import 'program_models.dart';

/// Local program storage. Every content change also queues a cloud backup
/// (ADR-0017); which program is active never leaves the phone.
abstract interface class ProgramRepository {
  /// Imports [program] in one transaction: materializes exercises, creates
  /// one plan per template of `program.workouts` in order, the program and its
  /// routine, and optionally makes it active. [requestUuid] becomes the
  /// program UUID, and a repeated request returns the existing program. Any
  /// failure leaves nothing behind.
  TrainingProgramRecord importProgram({
    required String requestUuid,
    required CatalogProgram program,
    required Map<String, List<TemplateRowInput>> templateRows,
    required Map<String, String> templateNames,
    Map<String, String> templateDescriptions = const {},
    required int release,
    required bool makeActive,
    required DateTime localToday,
  });

  /// Creates a custom program (sourceId 'custom', sourceRelease 0) in one
  /// transaction: one program-owned workout per [workouts] entry, the routine
  /// being [workouts] in order (it may be empty). Repeating [requestUuid]
  /// returns the existing program. More than [maxProgramWorkouts] workouts
  /// throws [ProgramWorkoutLimit]; a bad name is an [ArgumentError].
  TrainingProgramRecord createProgram({
    required String requestUuid,
    required String name,
    required String description,
    required List<ProgramWorkoutSource> workouts,
    required bool makeActive,
    required DateTime localToday,
  });

  /// Saves a whole routine in one transaction (the builder's Save): creates
  /// the program when [isNew] (a repeated [programUuid] returns the existing
  /// one), upserts every draft as a program-owned workout with its rows,
  /// archives owned workouts the drafts no longer list, writes the routine in
  /// draft order and queues one backup entry. A new program becomes active
  /// when none is. Throws [ProgramChanged], writing nothing, when
  /// [expectedUpdatedAtMs] differs from the stored value;
  /// [ProgramWorkoutLimit] for more than 30 drafts; [ArgumentError] for a
  /// duplicate workout, an empty name, a workout with no exercises or a workout another program owns.
  /// Exercise UUIDs must already exist locally.
  TrainingProgramRecord saveRoutine({
    required String programUuid,
    required bool isNew,
    required String name,
    required String description,
    required List<RoutineWorkoutDraft> workouts,
    int? expectedUpdatedAtMs,
    required DateTime localToday,
  });

  /// Renames and redescribes a live program. Same name rules as create.
  void updateDetails(
    String programUuid, {
    required String name,
    required String description,
  });

  /// In one transaction creates a program-owned workout (its plan UUID is
  /// [requestUuid]) and appends it to the routine. Repeating a [requestUuid]
  /// returns the existing workout and changes nothing. Throws
  /// [ProgramWorkoutLimit] at 30 workouts.
  String addWorkout(
    String programUuid,
    ProgramWorkoutSource source, {
    required String requestUuid,
  });

  /// Replaces the routine slot at [position] with [planUuid], which the
  /// program must own and not already list ([ArgumentError] otherwise). The
  /// workout it replaced is archived.
  void replaceWorkout(String programUuid, int position, String planUuid);

  /// Moves the workout at [from] to [to] (both 0 to length - 1).
  void moveWorkout(String programUuid, int from, int to);

  /// Removes [planUuid] from the routine and archives it.
  void removeWorkout(String programUuid, String planUuid);

  /// Activating deactivates every other program in the same transaction.
  void setActive(String programUuid, bool active, DateTime localToday);

  /// The program's non-archived plans in routine order.
  List<WorkoutPlanRecord> programPlans(String programUuid);

  /// Archives the program and its plans and deactivates it. Sessions are
  /// never touched.
  void archiveProgram(String programUuid, int nowMs);

  TrainingProgramRecord? getProgram(String programUuid);

  /// Non-archived programs, most recently updated first.
  List<TrainingProgramRecord> listPrograms();

  /// The same list as a stream that re-emits after every change.
  Stream<List<TrainingProgramRecord>> watchPrograms();

  TrainingProgramRecord? activeProgram();
}
