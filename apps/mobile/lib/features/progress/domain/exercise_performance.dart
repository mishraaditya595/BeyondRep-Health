import 'dart:collection';

import '../../../core/units/load_units.dart';
import '../../workouts/domain/workout_models.dart';
import 'workout_history_models.dart';

enum ExerciseMetric { heaviestWeight, oneRepMax, bestSetVolume }

enum ExerciseKind { weighted, bodyweight, timed }

/// One finished session's sets of one exercise: every completed set, warm-ups
/// included, in position order.
class ExerciseSessionEntry {
  const ExerciseSessionEntry({
    required this.sessionUuid,
    required this.sessionName,
    required this.completedAtUtc,
    required this.originalOffsetMinutes,
    required this.sets,
  });

  final String sessionUuid;
  final String sessionName;
  final DateTime completedAtUtc;
  final int originalOffsetMinutes;
  final List<WorkoutSetRecord> sets;
}

/// Epley estimate in grams; only for sets of 1 to 12 reps.
double? epleyOneRepMax(int loadGrams, int reps) =>
    reps < 1 || reps > 12 ? null : loadGrams * (1 + reps / 30);

bool _counts(WorkoutSetRecord s) =>
    s.status == WorkoutSetStatus.completed && s.kind == WorkoutSetKind.working;

bool _isLoaded(WorkoutSetRecord s) =>
    _counts(s) && s.reps != null && (s.loadGrams ?? 0) > 0;

bool _isRepsOnly(WorkoutSetRecord s) =>
    _counts(s) && s.reps != null && (s.loadGrams ?? 0) == 0;

bool _isTimed(WorkoutSetRecord s) => _counts(s) && s.durationSeconds != null;

int _max(Iterable<int> values) =>
    values.fold(0, (best, v) => v > best ? v : best);

/// Everything the exercise page shows about one exercise, from completed
/// working sets only. Stored grams are never changed; [unit] is display only.
class ExercisePerformance {
  ExercisePerformance._({
    required this.kind,
    required this.unit,
    required this.sessions,
  });

  final ExerciseKind kind;
  final LoadUnit unit;

  /// Newest first. Only sessions with a completed set of this exercise.
  final List<ExerciseSessionEntry> sessions;

  bool get isEmpty => sessions.isEmpty;

  double toDisplay(int grams) => LoadUnits.fromGrams(grams, unit);

  Iterable<WorkoutSetRecord> get _allSets => sessions.expand((s) => s.sets);

  Iterable<WorkoutSetRecord> get _loaded => _allSets.where(_isLoaded);

  int? get heaviestGrams => kind != ExerciseKind.weighted || _loaded.isEmpty
      ? null
      : _max(_loaded.map((s) => s.loadGrams!));

  double? get bestOneRepMaxGrams {
    double? best;
    for (final s in _loaded) {
      final v = epleyOneRepMax(s.loadGrams!, s.reps!);
      if (v != null && (best == null || v > best)) best = v;
    }
    return kind == ExerciseKind.weighted ? best : null;
  }

  /// The set with the most volume, drops included. [loadGrams] and [reps] are
  /// the main entry.
  ({int loadGrams, int reps, int volumeGrams})? get bestSet {
    if (kind != ExerciseKind.weighted) return null;
    WorkoutSetRecord? best;
    for (final s in _loaded) {
      if (best == null || s.volumeGrams > best.volumeGrams) best = s;
    }
    return best == null
        ? null
        : (
            loadGrams: best.loadGrams!,
            reps: best.reps!,
            volumeGrams: best.volumeGrams,
          );
  }

  int? get bestSessionVolumeGrams {
    if (kind != ExerciseKind.weighted) return null;
    final totals = [
      for (final s in sessions)
        s.sets.where(_isLoaded).fold(0, (sum, set) => sum + set.volumeGrams),
    ].where((v) => v > 0);
    return totals.isEmpty ? null : _max(totals);
  }

  /// Heaviest main-entry load per exact rep count, sorted by reps.
  Map<int, int> get setRecords {
    final records = SplayTreeMap<int, int>();
    if (kind != ExerciseKind.weighted) return records;
    for (final s in _loaded) {
      final current = records[s.reps!];
      if (current == null || s.loadGrams! > current) {
        records[s.reps!] = s.loadGrams!;
      }
    }
    return records;
  }

  int? get mostReps {
    final reps = _allSets.where(_isRepsOnly).map((s) => s.reps!);
    return kind != ExerciseKind.bodyweight || reps.isEmpty ? null : _max(reps);
  }

  int? get mostRepsInSession {
    if (kind != ExerciseKind.bodyweight) return null;
    final totals = [
      for (final s in sessions)
        s.sets.where(_isRepsOnly).fold(0, (sum, set) => sum + set.reps!),
    ].where((v) => v > 0);
    return totals.isEmpty ? null : _max(totals);
  }

  int? get longestSeconds {
    final seconds = _allSets.where(_isTimed).map((s) => s.durationSeconds!);
    return kind != ExerciseKind.timed || seconds.isEmpty ? null : _max(seconds);
  }

  int? get bestSessionSeconds {
    if (kind != ExerciseKind.timed) return null;
    final totals = [
      for (final s in sessions)
        s.sets
            .where(_isTimed)
            .fold(0, (sum, set) => sum + set.durationSeconds!),
    ].where((v) => v > 0);
    return totals.isEmpty ? null : _max(totals);
  }

  /// One point per session, oldest first, in the display unit. Timed
  /// exercises give the best seconds and bodyweight the best reps, whatever
  /// the metric. Sessions without a value for the metric are left out.
  List<({DateTime at, double value})> series(
    ExerciseMetric metric, {
    DateTime? since,
  }) {
    final points = <({DateTime at, double value})>[];
    for (final session in sessions.reversed) {
      if (since != null && session.completedAtUtc.isBefore(since)) continue;
      final value = _sessionValue(session, metric);
      if (value != null) points.add((at: session.completedAtUtc, value: value));
    }
    return points;
  }

  double? _sessionValue(ExerciseSessionEntry session, ExerciseMetric metric) {
    switch (kind) {
      case ExerciseKind.timed:
        final v = session.sets.where(_isTimed).map((s) => s.durationSeconds!);
        return v.isEmpty ? null : _max(v).toDouble();
      case ExerciseKind.bodyweight:
        final v = session.sets.where(_isRepsOnly).map((s) => s.reps!);
        return v.isEmpty ? null : _max(v).toDouble();
      case ExerciseKind.weighted:
        final sets = session.sets.where(_isLoaded).toList();
        if (sets.isEmpty) return null;
        switch (metric) {
          case ExerciseMetric.heaviestWeight:
            return toDisplay(_max(sets.map((s) => s.loadGrams!)));
          case ExerciseMetric.bestSetVolume:
            return toDisplay(_max(sets.map((s) => s.volumeGrams)));
          case ExerciseMetric.oneRepMax:
            double? best;
            for (final s in sets) {
              final v = epleyOneRepMax(s.loadGrams!, s.reps!);
              if (v != null && (best == null || v > best)) best = v;
            }
            return best == null ? null : toDisplay(best.round());
        }
    }
  }
}

/// Completed sessions that used [definitionUuid] (the Previous column's rule).
ExercisePerformance exercisePerformance(
  WorkoutHistorySnapshot snapshot,
  String definitionUuid,
) {
  final entries = <ExerciseSessionEntry>[];
  for (final session in snapshot.sessions) {
    final finished = session.completedAtUtc;
    if (session.status != WorkoutStatus.completed || finished == null) continue;
    final ids = {
      for (final e in session.exercises)
        if (e.definitionUuid == definitionUuid) e.uuid,
    };
    if (ids.isEmpty) continue;
    final sets =
        session.sets
            .where(
              (s) =>
                  ids.contains(s.exerciseUuid) &&
                  s.status == WorkoutSetStatus.completed,
            )
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position));
    if (sets.isEmpty) continue;
    entries.add(
      ExerciseSessionEntry(
        sessionUuid: session.uuid,
        sessionName: session.name,
        completedAtUtc: finished,
        originalOffsetMinutes: session.originalOffsetMinutes,
        sets: List.unmodifiable(sets),
      ),
    );
  }
  entries.sort((a, b) => b.completedAtUtc.compareTo(a.completedAtUtc));

  var kind = ExerciseKind.weighted;
  WorkoutSetRecord? counted;
  for (final entry in entries) {
    final working = entry.sets.where(_counts);
    if (working.isNotEmpty) {
      counted = working.last;
      break;
    }
  }
  if (counted != null) {
    kind = _isTimed(counted)
        ? ExerciseKind.timed
        : (counted.loadGrams ?? 0) > 0
        ? ExerciseKind.weighted
        : ExerciseKind.bodyweight;
  }
  var unit = LoadUnit.kg;
  if (entries.isNotEmpty) {
    final u = entries.first.sets.last.inputUnit;
    if (u != LoadUnit.unknown) unit = u;
  }
  return ExercisePerformance._(
    kind: kind,
    unit: unit,
    sessions: List.unmodifiable(entries),
  );
}
