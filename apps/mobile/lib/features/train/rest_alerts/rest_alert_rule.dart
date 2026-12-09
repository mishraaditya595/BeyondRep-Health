import '../../workouts/domain/live_workout_engine.dart';

enum RestAlertKind { warning, end }

class RestAlert {
  const RestAlert({required this.kind, required this.atUtc});

  final RestAlertKind kind;
  final DateTime atUtc;

  @override
  bool operator ==(Object other) =>
      other is RestAlert && other.kind == kind && other.atUtc == atUtc;

  @override
  int get hashCode => Object.hash(kind, atUtc);
}

/// How long before the rest deadline the light warning buzzes.
const restWarningLead = Duration(seconds: 10);

/// A deadline this far in the past when first seen (relaunch) gets no alert.
const _staleLimit = Duration(seconds: 5);

/// The alerts still due for a running rest, in firing order.
///
/// The warning is dropped when it is already past (rests of 10 s or less get
/// only the end). The end is kept for up to 5 s after the deadline so a rest
/// that finished a moment ago still buzzes; the caller fires an alert whose
/// time is already past immediately.
List<RestAlert> restAlertsFor({
  required int? deadlineUtcMs,
  required RestTimerStatus status,
  required bool workoutPaused,
  required DateTime nowUtc,
}) {
  if (deadlineUtcMs == null ||
      workoutPaused ||
      status != RestTimerStatus.running) {
    return const [];
  }
  final deadline = DateTime.fromMillisecondsSinceEpoch(
    deadlineUtcMs,
    isUtc: true,
  );
  if (nowUtc.difference(deadline) > _staleLimit) {
    return const [];
  }
  final warningAt = deadline.subtract(restWarningLead);
  return [
    if (warningAt.isAfter(nowUtc))
      RestAlert(kind: RestAlertKind.warning, atUtc: warningAt),
    RestAlert(kind: RestAlertKind.end, atUtc: deadline),
  ];
}

/// Whether the phone itself buzzes and schedules rest notifications.
///
/// Only one device buzzes: a watch that runs the workout or has joined it
/// (and is reachable) takes the buzz instead of the phone.
bool phoneShouldAlert({
  required bool enabled,
  required bool watchOwnsWorkout,
  required bool watchJoinedThisSession,
  required bool watchReachable,
}) {
  if (!enabled || watchOwnsWorkout) {
    return false;
  }
  return !(watchJoinedThisSession && watchReachable);
}
