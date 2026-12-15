import '../../../core/units/load_units.dart';
import '../../workouts/domain/durations.dart';
import '../../workouts/domain/muscles.dart';
import '../../workouts/domain/set_distance.dart';
import '../../workouts/domain/workout_models.dart';
import 'bodyweight_volume.dart';

/// Only explicit, locally committed COMPLETED BeyondRep workouts are history.
class WorkoutHistorySnapshot {
  const WorkoutHistorySnapshot({required this.sessions});
  final List<WorkoutSessionRecord> sessions;
}

enum WorkoutHistoryPeriod { last30Days, last90Days, all }

/// A rolling window around an explicitly supplied UTC clock.
List<WorkoutSessionRecord> workoutsInPeriod(
  WorkoutHistorySnapshot snapshot,
  WorkoutHistoryPeriod period,
  DateTime nowUtc,
) {
  final cutoff = switch (period) {
    WorkoutHistoryPeriod.last30Days => nowUtc.toUtc().subtract(
      const Duration(days: 30),
    ),
    WorkoutHistoryPeriod.last90Days => nowUtc.toUtc().subtract(
      const Duration(days: 90),
    ),
    WorkoutHistoryPeriod.all => null,
  };
  return snapshot.sessions
      .where(
        (s) =>
            s.status == WorkoutStatus.completed &&
            s.completedAtUtc != null &&
            (cutoff == null || !s.completedAtUtc!.isBefore(cutoff)),
      )
      .toList();
}

class WorkoutHistorySummary {
  const WorkoutHistorySummary({
    required this.completedWorkouts,
    required this.completedWorkingSets,
    required this.loadedVolumeGramReps,
    required this.loadedWorkingSets,
    required this.unloadedWorkingSets,
    required this.zeroLoadWorkingSets,
    required this.exerciseTrends,
  });

  final int completedWorkouts;
  final int completedWorkingSets;

  /// Sum of reps * grams for loaded working sets. NOT calories or total
  /// volume when bodyweight/unloaded sets are present.
  final int loadedVolumeGramReps;
  final int loadedWorkingSets;
  final int unloadedWorkingSets;
  final int zeroLoadWorkingSets;
  final List<ExerciseStrengthTrend> exerciseTrends;
}

class ExerciseStrengthPoint {
  const ExerciseStrengthPoint({
    required this.sessionUuid,
    required this.performedAtUtc,
    required this.grams,
    required this.reps,
    required this.inputUnit,
    required this.originalOffsetMinutes,
  });

  final String sessionUuid;
  final DateTime performedAtUtc;
  final int grams;
  final int reps;
  final LoadUnit inputUnit;
  final int originalOffsetMinutes;

  /// Local day reconstructed from the original session offset (not the
  /// current device timezone), keeping chart labels consistent with history.
  DateTime get originalLocalDay {
    final at = performedAtUtc.toUtc().add(
      Duration(minutes: originalOffsetMinutes),
    );
    return DateTime.utc(at.year, at.month, at.day);
  }
}

class ExerciseStrengthTrend {
  const ExerciseStrengthTrend({
    required this.key,
    required this.name,
    required this.points,
    this.muscles = const [],
  });
  final String key;
  final String name;

  /// Muscle names (the body map's names) this exercise works as primary, from
  /// its latest logged snapshot; a custom exercise gives the muscles of its
  /// logged group.
  final List<String> muscles;
  final List<ExerciseStrengthPoint> points;

  int get bestLoadGrams => points
      .map((p) => p.grams)
      .fold<int>(0, (best, grams) => grams > best ? grams : best);
}

/// Pure summaries: use only performed working sets from finished sessions.
/// Warm-ups, skipped/planned, unknown status/kind and incomplete values never
/// become strength or volume numbers. No 1RM/calorie claims.
/// [bodyGrams] is the latest known body weight. With it, bodyweight
/// exercises count their body part too (see [bodyweightExtraGrams]); without
/// it they count as before.
WorkoutHistorySummary calculateWorkoutHistory(
  Iterable<WorkoutSessionRecord> source, {
  int? bodyGrams,
}) {
  final sessions = source
      .where(
        (s) => s.status == WorkoutStatus.completed && s.completedAtUtc != null,
      )
      .toList();
  var workouts = 0;
  var workingSets = 0;
  var loadedWorking = 0;
  var unloadedWorking = 0;
  var zeroLoadWorking = 0;
  var volume = 0;
  final trends = <String, List<ExerciseStrengthPoint>>{};
  final labels = <String, String>{};
  final labelTimes = <String, DateTime>{};
  final muscleNames = <String, List<String>>{};

  // Name snapshots lacking a definition ID join a definition only when
  // name, equipment AND muscle match a single unambiguous definition.
  // Different variants (e.g. barbell vs dumbbell) remain distinct.
  String signature(WorkoutExerciseRecord e) =>
      '${e.nameSnapshot.trim().toLowerCase()}|'
      '${e.equipmentSnapshot.trim().toLowerCase()}|'
      '${e.muscleSnapshot.trim().toLowerCase()}';
  final definitionsBySignature = <String, Set<String>>{};
  for (final session in sessions) {
    for (final exercise in session.exercises) {
      final id = exercise.definitionUuid;
      if (id != null && id.isNotEmpty) {
        definitionsBySignature
            .putIfAbsent(signature(exercise), () => <String>{})
            .add('definition:$id');
      }
    }
  }

  for (final session in sessions) {
    workouts++;
    volume += bodyweightExtraGrams(session, bodyGrams);
    final exercises = {
      for (final exercise in session.exercises) exercise.uuid: exercise,
    };
    final bestByExercise = <String, WorkoutSetRecord>{};
    for (final set in session.sets) {
      if (set.status != WorkoutSetStatus.completed ||
          set.kind != WorkoutSetKind.working ||
          (set.reps == null &&
              set.durationSeconds == null &&
              set.distanceMeters == null)) {
        continue;
      }
      workingSets++;
      // Timed and distance sets count as work done but carry no reps, so no
      // loaded volume (carries and sleds add no tonnage) and no
      // strength-trend point.
      if (set.reps == null) continue;
      final exercise0 = exercises[set.exerciseUuid];
      if ((set.loadGrams ?? 0) == 0 &&
          bodyGrams != null &&
          bodyGrams > 0 &&
          exercise0 != null &&
          bodyweightShare(exercise0) != null) {
        // Counted by its body part above; no strength-trend point.
        loadedWorking++;
        continue;
      }
      if (set.loadGrams == null) {
        unloadedWorking++;
        continue;
      }
      if (set.loadGrams! == 0) {
        zeroLoadWorking++;
        continue;
      }
      loadedWorking++;
      // int arithmetic: no floating-point rounding and no estimated 1RM.
      volume += set.volumeGrams;
      final exercise = exercises[set.exerciseUuid];
      if (exercise == null) continue;
      final identified = exercise.definitionUuid;
      final sig = signature(exercise);
      final matches = definitionsBySignature[sig];
      final key = identified != null && identified.isNotEmpty
          ? 'definition:$identified'
          : matches != null && matches.length == 1
          ? matches.single
          : 'snapshot:$sig';
      final loggedAt = session.completedAtUtc!;
      if (labelTimes[key] == null || !loggedAt.isBefore(labelTimes[key]!)) {
        labelTimes[key] = loggedAt;
        labels[key] = exercise.nameSnapshot;
        // As the body map: names it does not know are dropped, and an
        // exercise left with none counts for its logged group.
        final known = [
          for (final name in exercise.primaryMusclesSnapshot)
            if (muscleVocabulary.contains(name)) name,
        ];
        muscleNames[key] = known.isNotEmpty
            ? known
            : muscleNamesOfGroup(exercise.muscleSnapshot);
      }
      final previous = bestByExercise[key];
      if (previous == null ||
          set.loadGrams! > previous.loadGrams! ||
          (set.loadGrams == previous.loadGrams && set.reps! > previous.reps!)) {
        bestByExercise[key] = set;
      }
    }
    for (final entry in bestByExercise.entries) {
      final sample = entry.value;
      trends
          .putIfAbsent(entry.key, () => [])
          .add(
            ExerciseStrengthPoint(
              sessionUuid: session.uuid,
              // Trend points represent a completed workout. The chosen set
              // supplies load/reps, but the date must match the history row
              // even when that set was logged before midnight.
              performedAtUtc: session.completedAtUtc!,
              grams: sample.loadGrams!,
              reps: sample.reps!,
              inputUnit: sample.inputUnit,
              originalOffsetMinutes: session.originalOffsetMinutes,
            ),
          );
    }
  }
  final result = [
    for (final entry in trends.entries)
      ExerciseStrengthTrend(
        key: entry.key,
        name: labels[entry.key]!,
        muscles: muscleNames[entry.key] ?? const [],
        points: entry.value
          ..sort((a, b) {
            final time = a.performedAtUtc.compareTo(b.performedAtUtc);
            return time != 0 ? time : a.sessionUuid.compareTo(b.sessionUuid);
          }),
      ),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return WorkoutHistorySummary(
    completedWorkouts: workouts,
    completedWorkingSets: workingSets,
    loadedWorkingSets: loadedWorking,
    unloadedWorkingSets: unloadedWorking,
    zeroLoadWorkingSets: zeroLoadWorking,
    loadedVolumeGramReps: volume,
    exerciseTrends: List.unmodifiable(result),
  );
}

/// Human-readable gym-log date under the offset captured when the session
/// began, without assuming the phone's CURRENT timezone or its DST rules.
DateTime originalLocalDay(WorkoutSessionRecord workout) {
  final instant = workout.completedAtUtc ?? workout.startedAtUtc;
  final shifted = instant.toUtc().add(
    Duration(minutes: workout.originalOffsetMinutes),
  );
  return DateTime.utc(shifted.year, shifted.month, shifted.day);
}

int countWorkingSets(WorkoutSessionRecord session) => session.sets
    .where(
      (s) =>
          s.kind == WorkoutSetKind.working &&
          s.status == WorkoutSetStatus.completed &&
          (s.reps != null ||
              s.durationSeconds != null ||
              s.distanceMeters != null),
    )
    .length;

/// Readable load for display. Integer grams stay the source of truth; never
/// round and re-store the shown value.
String formatLoadAmount(int grams, LoadUnit unit) {
  final value = LoadUnits.fromGrams(grams, unit);
  final precision = unit == LoadUnit.lb ? 2 : 3;
  var display = value.toStringAsFixed(precision);
  while (display.contains('.') && display.endsWith('0')) {
    display = display.substring(0, display.length - 1);
  }
  if (display.endsWith('.')) {
    display = display.substring(0, display.length - 1);
  }
  return display;
}

/// A set measured in time or distance as text: "60 kg × 20 m", "20 m",
/// "20 kg × 45 s", "20 m in 4 s". The load shows in the unit the set was
/// logged in, and only when above zero. Null for a reps set.
String? formatTimedOrDistanceSet(WorkoutSetRecord set) {
  final metres = set.distanceMeters;
  final seconds = set.durationSeconds;
  if (metres == null && seconds == null) return null;
  final measure = metres == null
      ? formatDurationSeconds(seconds!)
      : seconds == null
      ? formatSetDistance(metres)
      : '${formatSetDistance(metres)} in ${formatDurationSeconds(seconds)}';
  final load = set.loadGrams;
  if (load == null || load <= 0) return measure;
  final lb = set.inputUnit == LoadUnit.lb;
  return '${formatLoadAmount(load, lb ? LoadUnit.lb : LoadUnit.kg)} '
      '${lb ? 'lb' : 'kg'} × $measure';
}
