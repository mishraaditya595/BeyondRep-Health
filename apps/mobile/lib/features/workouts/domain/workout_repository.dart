import 'workout_models.dart';

abstract interface class WorkoutRepository {
  WorkoutSessionRecord createSession({
    required String uuid,
    required String name,
    DateTime? startedAtUtc,
    String? planUuid,
    int? originalOffsetMinutes,
  });
  WorkoutSessionRecord? getSession(String uuid);
  void addExercise(WorkoutExerciseRecord exercise);

  /// Finished (completed, not deleted) sessions started from [programUuid],
  /// most recently completed first, without exercises or sets. Enough to
  /// decide which workout is Next.
  List<WorkoutSessionRecord> listProgramSessions(String programUuid);

  /// The caller's observed revision is mandatory for changing a set.
  /// An identical retry returns without a write, even if revision advanced.
  /// A changed stale command throws [WorkoutRevisionConflict].

  /// Set + session revision + recovery checkpoint commit atomically.
  void saveSet({
    required String sessionUuid,
    required WorkoutSetRecord set,
    required int expectedRevision,

    /// Optional rest deadline, committed atomically with a completed set.
    /// Zero/null means no automatic rest timer.
    int? restSeconds,
  });

  /// Deletes one set of an editable session. Remaining sets of the exercise
  /// are re-numbered, the session revision advances and the recovery
  /// checkpoint is updated in the same transaction. A set that is already
  /// gone is an exact retry and returns without a write; a stale revision for
  /// an existing set throws [WorkoutRevisionConflict].
  void removeSet({
    required String sessionUuid,
    required String setUuid,
    required int expectedRevision,
  });

  /// Deletes one exercise and all its sets from an editable session. The
  /// session revision advances and the recovery checkpoint is updated in the
  /// same transaction; other exercises keep their positions. A stale revision
  /// throws [WorkoutRevisionConflict]; an unknown exercise throws
  /// [StateError]. Touches ObjectBox only: in-progress sessions are never
  /// backed up.
  void removeExercise({
    required String sessionUuid,
    required String exerciseUuid,
    required int expectedRevision,
  });

  /// Rewrites the positions of an editable session's exercises to 0..n-1 in
  /// the order of [orderedExerciseUuids], which must be exactly the session's
  /// exercise UUIDs, else [StateError] and nothing changes. Sets are not
  /// touched. The session revision advances and the recovery checkpoint is
  /// updated in the same transaction. The order already stored returns
  /// without a write; a stale revision throws [WorkoutRevisionConflict].
  void reorderExercises({
    required String sessionUuid,
    required List<String> orderedExerciseUuids,
    required int expectedRevision,
  });

  /// Replaces [oldExerciseUuid] with [replacement] in one transaction (see
  /// the exercise swap design). The repository sets the replacement's
  /// swappedFromDefinitionUuid (old.swappedFrom ?? old.definitionUuid, or null
  /// when that equals replacement.definitionUuid) and planExerciseUuid
  /// (copied from old); values the caller passes in those fields are ignored.
  /// With no completed set the old exercise is deleted and the replacement
  /// takes its place and sets; otherwise the replacement is inserted after it
  /// and takes the sets that are not completed. An exact retry (the
  /// replacement already exists with the same definition) returns without a
  /// write; a stale revision throws [WorkoutRevisionConflict].
  void swapExercise({
    required String sessionUuid,
    required String oldExerciseUuid,
    required WorkoutExerciseRecord replacement,
    required int expectedRevision,
  });

  /// Changes only the rating of a completed, non-deleted workout: [feel] and
  /// [note] for a strength workout, [effort] and [note] for an activity (null
  /// clears). The fields, the revision advance and the outbox entry for the
  /// new revision commit in one transaction. Unchanged values return without
  /// a write; a stale revision throws [WorkoutRevisionConflict]; a workout
  /// that is missing, deleted or not completed throws [StateError]; [feel] on
  /// an activity or [effort] on a strength workout throws [ArgumentError].
  WorkoutSessionRecord updateWorkoutReflection({
    required String sessionUuid,
    required int expectedRevision,
    int? feel,
    int? effort,
    String? note,
  });

  /// Legacy primitive: use LiveWorkoutEngine.finishWorkout in production.
  /// The caller's observed session revision is always required.
  @Deprecated('Use LiveWorkoutEngine.finishWorkout')
  void finishSession(
    String uuid, {
    required int expectedRevision,
    required DateTime finishedAtUtc,
  });
}

/// Caller must reload the latest session and re-apply its intended change.
class WorkoutRevisionConflict implements Exception {
  const WorkoutRevisionConflict(this.expected, this.actual);
  final int expected;
  final int actual;

  @override
  String toString() =>
      'Workout revision conflict (expected $expected, actual $actual)';
}
