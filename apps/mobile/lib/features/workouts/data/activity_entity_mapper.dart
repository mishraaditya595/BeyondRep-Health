import '../domain/activity.dart';
import 'workout_entities.dart';

/// The activity details of a stored session, or null for a strength session.
/// A stored kind or distance source this build does not know fails closed
/// like an unknown status, so a newer database is never shown as strength.
ActivitySummary? activitySummaryOf(WorkoutSessionEntity e) {
  final storedKind = e.activityKind;
  if (storedKind == null) return null;
  final kind = ActivityKind.fromWire(storedKind);
  if (kind == null) {
    throw StateError('Unsupported stored activity kind');
  }
  final storedSource = e.activityDistanceSource;
  final source = storedSource == null
      ? null
      : DistanceSource.fromWire(storedSource);
  if (storedSource != null && source == null) {
    throw StateError('Unsupported stored distance source');
  }
  final pausedAtMs = e.activityPausedAtMs;
  return ActivitySummary(
    kind: kind,
    indoor: e.activityIndoor ?? true,
    distanceMeters: e.activityDistanceMeters,
    distanceSource: source,
    movingSeconds: e.activityMovingSeconds,
    effort: e.activityEffort,
    pausedMs: e.activityPausedMs,
    pausedAtUtc: pausedAtMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(pausedAtMs, isUtc: true),
  );
}

/// Removes every activity value from a session being turned into a tombstone,
/// like its name and exercises, so a deleted activity leaves nothing behind.
void clearActivityValues(WorkoutSessionEntity e) {
  e.activityKind = null;
  e.activityIndoor = null;
  e.activityDistanceMeters = null;
  e.activityDistanceSource = null;
  e.activityMovingSeconds = null;
  e.activityEffort = null;
  e.activityPausedMs = 0;
  e.activityPausedAtMs = null;
}

/// Removes the rating and note from a session being turned into a tombstone,
/// so a deleted workout leaves no free text behind.
void clearReflectionValues(WorkoutSessionEntity e) {
  e.feel = 0;
  e.note = '';
}
