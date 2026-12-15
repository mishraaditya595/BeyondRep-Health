import 'dart:collection';

import '../../../core/units/load_units.dart';
import '../../workouts/domain/workout_models.dart';
import 'workout_history_models.dart';

enum ExerciseMetric { heaviestWeight, oneRepMax, bestSetVolume }

/// What an exercise's records measure: load and reps, reps alone, time
/// (with an optional load) or distance (with an optional load; a time logged
/// next to the distance is not a timed record).
enum ExerciseKind { weighted, bodyweight, timed, distance }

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
    _counts(s) && (s.reps ?? 0) >= 1 && (s.loadGrams ?? 0) > 0;

bool _isRepsOnly(WorkoutSetRecord s) =>
    _counts(s) && (s.reps ?? 0) >= 1 && (s.loadGrams ?? 0) == 0;

bool _isTimed(WorkoutSetRecord s) =>
    _counts(s) && s.durationSeconds != null && s.distanceMeters == null;

bool _isDistance(WorkoutSetRecord s) => _counts(s) && s.distanceMeters != null;

/// A timed or distance working set with a load: the weight record covers
/// loaded holds, carries and sleds too.
bool _isLoadedMeasure(WorkoutSetRecord s) =>
    (_isTimed(s) || _isDistance(s)) && (s.loadGrams ?? 0) > 0;

/// A completed working set with reps and a load: what the weighted records
/// count.
bool isLoadedWorkingSet(WorkoutSetRecord s) => _isLoaded(s);

/// A completed working set with a duration and no distance: what the timed
/// records count.
bool isTimedWorkingSet(WorkoutSetRecord s) => _isTimed(s);

/// A completed working set with a distance: what the distance records count.
bool isDistanceWorkingSet(WorkoutSetRecord s) => _isDistance(s);

/// A completed timed or distance working set with a load: what the weight
/// record of a loaded hold, carry or sled counts.
bool isLoadedMeasureWorkingSet(WorkoutSetRecord s) => _isLoadedMeasure(s);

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

  /// Sets per workout, newest first. A workout that used the exercise twice
  /// has two entries; its records and chart point are one.
  List<({DateTime at, List<WorkoutSetRecord> sets})> get _perSession {
    final groups = <String, ({DateTime at, List<WorkoutSetRecord> sets})>{};
    for (final e in sessions) {
      groups
          .putIfAbsent(e.sessionUuid, () => (at: e.completedAtUtc, sets: []))
          .sets
          .addAll(e.sets);
    }
    return groups.values.toList();
  }

  Iterable<WorkoutSetRecord> get _loaded => _allSets.where(_isLoaded);

  /// The heaviest main-entry load: of reps sets for a weighted exercise, of
  /// loaded timed or distance sets for a timed or distance one.
  int? get heaviestGrams {
    final loads = switch (kind) {
      ExerciseKind.weighted => _loaded.map((s) => s.loadGrams!),
      ExerciseKind.timed || ExerciseKind.distance =>
        _allSets.where(_isLoadedMeasure).map((s) => s.loadGrams!),
      ExerciseKind.bodyweight => const <int>[],
    };
    return loads.isEmpty ? null : _max(loads);
  }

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
  ({int loadGrams, int reps, int volumeGrams, int drops})? get bestSet {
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
            drops: best.drops.length,
          );
  }

  int? get bestSessionVolumeGrams {
    if (kind != ExerciseKind.weighted) return null;
    final totals = [
      for (final s in _perSession)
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
      for (final s in _perSession)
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
      for (final s in _perSession)
        s.sets
            .where(_isTimed)
            .fold(0, (sum, set) => sum + set.durationSeconds!),
    ].where((v) => v > 0);
    return totals.isEmpty ? null : _max(totals);
  }

  int? get longestMeters {
    final metres = _allSets.where(_isDistance).map((s) => s.distanceMeters!);
    return kind != ExerciseKind.distance || metres.isEmpty
        ? null
        : _max(metres);
  }

  int? get bestSessionMeters {
    if (kind != ExerciseKind.distance) return null;
    final totals = [
      for (final s in _perSession)
        s.sets
            .where(_isDistance)
            .fold(0, (sum, set) => sum + set.distanceMeters!),
    ].where((v) => v > 0);
    return totals.isEmpty ? null : _max(totals);
  }

  /// One point per session, oldest first, in the display unit. Timed
  /// exercises give the best seconds, distance exercises the best metres and
  /// bodyweight the best reps, whatever the metric. Sessions without a value
  /// for the metric are left out.
  List<({DateTime at, double value})> series(
    ExerciseMetric metric, {
    DateTime? since,
  }) {
    final points = <({DateTime at, double value})>[];
    for (final session in _perSession.reversed) {
      if (since != null && session.at.isBefore(since)) continue;
      final value = _sessionValue(session.sets, metric);
      if (value != null) points.add((at: session.at, value: value));
    }
    return points;
  }

  double? _sessionValue(List<WorkoutSetRecord> all, ExerciseMetric metric) {
    switch (kind) {
      case ExerciseKind.timed:
        final v = all.where(_isTimed).map((s) => s.durationSeconds!);
        return v.isEmpty ? null : _max(v).toDouble();
      case ExerciseKind.distance:
        final v = all.where(_isDistance).map((s) => s.distanceMeters!);
        return v.isEmpty ? null : _max(v).toDouble();
      case ExerciseKind.bodyweight:
        final v = all.where(_isRepsOnly).map((s) => s.reps!);
        return v.isEmpty ? null : _max(v).toDouble();
      case ExerciseKind.weighted:
        final sets = all.where(_isLoaded).toList();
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
    // One entry per use of the exercise, in workout order, so a workout that
    // repeats it keeps each block (and its set numbers) apart.
    final used =
        session.exercises
            .where((e) => e.definitionUuid == definitionUuid)
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position));
    for (final exercise in used) {
      final sets =
          session.sets
              .where(
                (s) =>
                    s.exerciseUuid == exercise.uuid &&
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
  }
  // List.sort is not stable: break ties by the original order.
  final order = {for (var i = 0; i < entries.length; i++) entries[i]: i};
  entries.sort((a, b) {
    final byTime = b.completedAtUtc.compareTo(a.completedAtUtc);
    return byTime != 0 ? byTime : order[a]!.compareTo(order[b]!);
  });

  final counted = entries.expand((e) => e.sets).where(_counts).toList();
  final ExerciseKind kind;
  if (counted.any(_isDistance)) {
    kind = ExerciseKind.distance;
  } else if (counted.any(_isTimed)) {
    kind = ExerciseKind.timed;
  } else if (counted.any((s) => (s.loadGrams ?? 0) > 0)) {
    kind = ExerciseKind.weighted;
  } else if (counted.isNotEmpty) {
    kind = ExerciseKind.bodyweight;
  } else {
    kind = ExerciseKind.weighted;
  }

  // Newest loaded set, else newest counted set, else newest completed set.
  LoadUnit? unitOf(bool Function(WorkoutSetRecord) test) {
    for (final entry in entries) {
      for (final set in entry.sets.reversed) {
        if (test(set) && set.inputUnit != LoadUnit.unknown) {
          return set.inputUnit;
        }
      }
    }
    return null;
  }

  final unit =
      unitOf((s) => _counts(s) && (s.loadGrams ?? 0) > 0) ??
      unitOf(_counts) ??
      unitOf((_) => true) ??
      LoadUnit.kg;
  return ExercisePerformance._(
    kind: kind,
    unit: unit,
    sessions: List.unmodifiable(entries),
  );
}
