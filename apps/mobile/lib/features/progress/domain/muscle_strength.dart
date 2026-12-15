import '../../workouts/domain/muscles.dart';
import '../../workouts/domain/workout_models.dart';
import 'training_trends.dart';
import 'workout_history_models.dart';

/// Months a muscle's strength change looks back, one point per month.
const strengthMonths = trendMonths;

/// One exercise's best working-set load in the first and latest month it was
/// logged in the window; [percent] is null when it was logged in one month.
class MuscleExerciseChange {
  const MuscleExerciseChange({
    required this.name,
    required this.firstGrams,
    required this.latestGrams,
    required this.months,
  });

  final String name;
  final int firstGrams;
  final int latestGrams;

  /// Months of the window the exercise has a loaded working set in.
  final int months;

  double? get percent =>
      months < 2 ? null : (latestGrams / firstGrams - 1) * 100;
}

/// Strength change of one muscle per month of the window ending with the
/// month holding today. A month is null (never zero) when the muscle has no
/// comparable load in it.
class MuscleStrength {
  const MuscleStrength({
    required this.muscle,
    required this.percent,
    required this.exercises,
    required this.entries,
  });

  /// A body map muscle name, such as `lats`.
  final String muscle;

  /// Per month: 0 in the muscle's first month, then the mean change of its
  /// exercises' best loads against their own first month; null when none.
  final List<double?> percent;
  final List<MuscleExerciseChange> exercises;

  /// Loaded exercise-months behind the muscle: how much it was trained.
  final int entries;

  /// At least two comparable months, so there is a line to draw.
  bool get hasTrend => percent.whereType<double>().length >= 2;

  double? get latestPercent => percent.whereType<double>().lastOrNull;
}

/// Monthly strength change per muscle for all of [muscleDisplayOrder]. An
/// exercise counts for its primary muscles only; warm-ups, zero loads and
/// bodyweight sets add no point (see [calculateWorkoutHistory]).
List<MuscleStrength> muscleStrength({
  required DateTime today,
  required Iterable<WorkoutSessionRecord> sessions,
  int? bodyGrams,
}) {
  final starts = trendPeriodStarts(TrendPeriod.month, today);
  int? monthOf(DateTime day) {
    final i =
        (day.year - starts.first.year) * 12 + day.month - starts.first.month;
    return i < 0 || i >= starts.length ? null : i;
  }

  final trends = calculateWorkoutHistory(
    sessions,
    bodyGrams: bodyGrams,
  ).exerciseTrends;
  // muscle -> exercise key -> name and month -> best grams
  final byMuscle = <String, Map<String, ({String name, Map<int, int> best})>>{};
  for (final t in trends) {
    final best = <int, int>{};
    for (final p in t.points) {
      final i = monthOf(p.originalLocalDay);
      if (i == null || p.grams <= 0) continue;
      if (p.grams > (best[i] ?? 0)) best[i] = p.grams;
    }
    if (best.isEmpty) continue;
    for (final muscle in t.muscles) {
      byMuscle.putIfAbsent(muscle, () => {})[t.key] = (
        name: t.name,
        best: best,
      );
    }
  }

  return [
    for (final muscle in muscleDisplayOrder)
      () {
        final exercises = byMuscle[muscle] ?? const {};
        final firstMonth = exercises.values
            .expand((e) => e.best.keys)
            .fold<int?>(null, (a, i) => a == null || i < a ? i : a);
        double? at(int i) {
          if (i == firstMonth) return 0.0;
          final changes = <double>[];
          for (final e in exercises.values) {
            final best = e.best;
            final here = best[i];
            final first = best.keys.reduce((a, b) => a < b ? a : b);
            if (here == null || first >= i) continue;
            changes.add((here / best[first]! - 1) * 100);
          }
          return changes.isEmpty
              ? null
              : changes.reduce((a, b) => a + b) / changes.length;
        }

        return MuscleStrength(
          muscle: muscle,
          percent: [
            for (var i = 0; i < starts.length; i++)
              firstMonth == null ? null : at(i),
          ],
          exercises:
              [
                for (final e in exercises.entries)
                  () {
                    final best = e.value.best;
                    final months = best.keys.toList()..sort();
                    return MuscleExerciseChange(
                      name: e.value.name,
                      firstGrams: best[months.first]!,
                      latestGrams: best[months.last]!,
                      months: months.length,
                    );
                  }(),
              ]..sort(
                (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
              ),
          entries: exercises.values.fold(0, (n, e) => n + e.best.length),
        );
      }(),
  ];
}
