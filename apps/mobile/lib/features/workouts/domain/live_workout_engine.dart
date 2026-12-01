import 'activity.dart';
import 'workout_library_models.dart';
import 'workout_models.dart';

/// Crash-recoverable phone-only workout lifecycle. Commands mutate exactly
/// one local ObjectBox transaction and do not imply cloud backup.
abstract interface class LiveWorkoutEngine {
  /// Starts a quick empty workout or atomically copies a saved plan's exercises
  /// and planned sets. A repeated session UUID with identical start arguments
  /// returns the already committed session, never duplicate children.
  ///
  /// [programDay] marks the session as started for a program day (local only,
  /// never synced). It requires [planUuid], and the plan must belong to that
  /// program, otherwise [ArgumentError] and nothing is written.
  WorkoutSessionRecord startWorkout({
    required String sessionUuid,
    String? planUuid,
    String? quickName,
    ({String programUuid, String localDate})? programDay,
    required DateTime startedAtUtc,
    required int originalOffsetMinutes,
  });

  /// Starts a workout from in-memory plan rows (a catalogue template whose
  /// exercises are already materialized) without saving a plan: same checks
  /// and writes as [startWorkout], `planUuid` null, planned sets with no
  /// values. A replay with the same UUID, name and start returns the
  /// committed session.
  WorkoutSessionRecord startTemplateWorkout({
    required String sessionUuid,
    required String name,
    required List<PlanExerciseRecord> rows,
    required DateTime startedAtUtc,
    required int originalOffsetMinutes,
  });

  /// Returns an in-progress or paused session after fresh app startup.
  /// Unknown/ambiguous active states fail closed rather than being discarded.
  WorkoutSessionRecord? recoverActiveWorkout();

  WorkoutRecoveryCheckpoint? readCheckpoint(String sessionUuid);

  /// Starts a wall-clock rest countdown, independent of frame updates.
  /// Timer writes use checkpoint CAS so a delayed skip cannot cancel a
  /// newer timer. The session revision does not change for timer-only edits.
  WorkoutRecoveryCheckpoint startRestTimer(
    String sessionUuid, {
    required int expectedRevision,
    required int expectedCheckpointSavedAtMs,
    required int seconds,
  });

  WorkoutRecoveryCheckpoint clearRestTimer(
    String sessionUuid, {
    required int expectedRevision,
    required int expectedCheckpointSavedAtMs,
  });

  /// Starts a phone activity: a session with an [ActivitySummary] and no
  /// exercises, sets, plan or program day. Same active-session and replay
  /// rules as [startWorkout]. The name defaults to the kind's default name;
  /// [ActivityKind.otherSport] needs one. An [indoor] value the kind cannot
  /// do throws [ArgumentError] and nothing is written.
  WorkoutSessionRecord startActivity({
    required String sessionUuid,
    required ActivityKind kind,
    required bool indoor,
    String? name,
    required DateTime startedAtUtc,
    required int originalOffsetMinutes,
  });

  /// [atUtc] (default now) is when an activity's pause begins or ends; a
  /// strength session ignores it.
  WorkoutSessionRecord pauseWorkout(
    String sessionUuid, {
    required int expectedRevision,
    DateTime? atUtc,
  });

  WorkoutSessionRecord resumeWorkout(
    String sessionUuid, {
    required int expectedRevision,
    DateTime? atUtc,
  });

  /// Finishes a strength session. Throws [StateError] for an activity.
  /// [feel] is null or 1..10 and [note] is trimmed text of at most 500
  /// characters (blank means none); both are saved in the finish transaction
  /// ([ArgumentError] otherwise).
  WorkoutSessionRecord finishWorkout(
    String sessionUuid, {
    required int expectedRevision,
    required DateTime finishedAtUtc,
    int? feel,
    String? note,
  });

  /// Finishes a phone activity with the same replay, conflict and state
  /// checks as [finishWorkout] and the outbox entry in the same transaction.
  /// [distanceMeters] is null or 1..[maxActivityDistanceMeters] and null for
  /// a sport; [effort] is null or 1..10 ([ArgumentError] otherwise). [note]
  /// is as for [finishWorkout]; an activity never has a feel. For an
  /// outdoor activity with no [distanceMeters], the saved distance is the
  /// phone-only GPS route distance (source `gps`) when it is at least 1 m,
  /// else null; a given [distanceMeters] is a typed override. An outdoor
  /// activity's moving time also excludes the route's auto-paused time.
  /// Throws [StateError] for a strength session.
  WorkoutSessionRecord finishActivity(
    String sessionUuid, {
    required int expectedRevision,
    required DateTime finishedAtUtc,
    int? distanceMeters,
    int? effort,
    String? note,
  });

  /// Preserves a discarded session record for audit/reconciliation, but
  /// removes the active checkpoint. History UI must filter to completed only.
  WorkoutSessionRecord discardWorkout(
    String sessionUuid, {
    required int expectedRevision,
  });
}

/// Frozen decoding contract; unknown future states are never treated as idle.
enum RestTimerStatus { idle, running, paused, unknown }

RestTimerStatus restTimerStatusFromStorage(String value) => switch (value) {
  'idle' => RestTimerStatus.idle,
  'running' => RestTimerStatus.running,
  'paused' => RestTimerStatus.paused,
  _ => RestTimerStatus.unknown,
};

/// The longest rest the engine accepts, in seconds.
const maxRestSeconds = 1800;

class WorkoutRecoveryCheckpoint {
  const WorkoutRecoveryCheckpoint({
    required this.sessionUuid,
    required this.checkpointRevision,
    this.selectedExerciseUuid,
    this.selectedSetUuid,
    this.restState = 'idle',
    this.restDeadlineUtcMs,
    this.restRemainingMsWhenPaused,
    this.savedAtMs = 0,
  });

  final String restState;
  RestTimerStatus get restStatus => restTimerStatusFromStorage(restState);
  final int? restDeadlineUtcMs;
  final int? restRemainingMsWhenPaused;

  /// Monotonic checkpoint write token for timer-only compare-and-set.
  final int savedAtMs;
  final String sessionUuid;
  final int checkpointRevision;
  final String? selectedExerciseUuid;
  final String? selectedSetUuid;
}
