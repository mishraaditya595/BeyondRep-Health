import '../../health/domain/health_types.dart';
import '../../workouts/domain/non_training.dart';
import '../../workouts/domain/workout_models.dart';
import 'progress_overview.dart';
import 'workout_history_models.dart';

/// The two views of the Progress trends.
enum TrendPeriod { week, month }

const trendWeeks = 8;
const trendMonths = 6;

/// Scored mornings a period needs before it shows an energy average.
const _minEnergyDays = {TrendPeriod.week: 3, TrendPeriod.month: 7};

/// Completed periods with both volume and energy the comparison needs.
const _minInsightPeriods = 4;

/// Energy points between the bigger and smaller halves worth a sentence.
const _minEnergyDifference = 5.0;

/// One week or month. Nothing here is estimated or stored: values are null,
/// never zero, when the period has nothing to show.
class TrendBucket {
  const TrendBucket({
    required this.start,
    required this.current,
    required this.volumeGramReps,
    required this.sessions,
    required this.energy,
    required this.energyDays,
    this.weightKg,
    this.strengthPercent,
  });

  /// First day of the period, as a UTC date.
  final DateTime start;

  /// The period holding today, still in progress.
  final bool current;

  /// Loaded working-set volume; null when no loaded set was logged.
  final int? volumeGramReps;

  /// Finished BeyondRep sessions, stretch-only sessions left out.
  final int sessions;

  /// Mean morning energy over [energyDays]; null below the minimum days.
  final double? energy;
  final int energyDays;

  /// Mean of the period's daily weights.
  final double? weightKg;

  /// Mean change of top working-set loads against each exercise's first
  /// period in the view; 0 for the baseline period, null without one.
  final double? strengthPercent;
}

DateTime _utcDate(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// The period starts of [period] ending with the one holding [today] (a UTC
/// date holding the device's local calendar day). Weeks run Sunday to
/// Saturday, as on the Progress tiles.
List<DateTime> trendPeriodStarts(TrendPeriod period, DateTime today) {
  switch (period) {
    case TrendPeriod.week:
      final start = weekDays(today).first;
      return [
        for (var i = trendWeeks - 1; i >= 0; i--)
          DateTime.utc(start.year, start.month, start.day - 7 * i),
      ];
    case TrendPeriod.month:
      return [
        for (var i = trendMonths - 1; i >= 0; i--)
          DateTime.utc(today.year, today.month - i),
      ];
  }
}

/// Index of the period holding [day] in [starts], or null when outside.
int? _indexOf(List<DateTime> starts, DateTime end, DateTime day) {
  if (day.isBefore(starts.first) || !day.isBefore(end)) return null;
  for (var i = starts.length - 1; i >= 0; i--) {
    if (!day.isBefore(starts[i])) return i;
  }
  return null;
}

double? _mean(List<double> v) =>
    v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;

/// Volume, sessions, morning energy, weight and strength per period of
/// [period] ending with the one holding [today]. [morningEnergy] and
/// [weight] are per local day; [bodyGrams] counts bodyweight moves as the
/// Progress tiles do. A stretch-only session is not training, so it is not
/// counted; [nonTrainingByDefinition] decides what is a stretch where a
/// logged exercise has a stored definition.
List<TrendBucket> trainingTrends({
  required TrendPeriod period,
  required DateTime today,
  required Iterable<WorkoutSessionRecord> sessions,
  List<DayValue> morningEnergy = const [],
  List<DayValue> weight = const [],
  int? bodyGrams,
  Map<String, bool> nonTrainingByDefinition = const {},
}) {
  final starts = trendPeriodStarts(period, today);
  final last = starts.last;
  final end = switch (period) {
    TrendPeriod.week => DateTime.utc(last.year, last.month, last.day + 7),
    TrendPeriod.month => DateTime.utc(last.year, last.month + 1),
  };
  final n = starts.length;

  final bySession = List.generate(n, (_) => <WorkoutSessionRecord>[]);
  for (final s in sessions) {
    if (s.status != WorkoutStatus.completed || s.completedAtUtc == null) {
      continue;
    }
    final i = _indexOf(starts, end, originalLocalDay(s));
    if (i != null) bySession[i].add(s);
  }

  List<List<double>> bucketed(List<DayValue> values) {
    final out = List.generate(n, (_) => <double>[]);
    for (final v in values) {
      if (!v.value.isFinite) continue;
      final i = _indexOf(starts, end, _utcDate(v.day));
      if (i != null) out[i].add(v.value);
    }
    return out;
  }

  final energy = bucketed(morningEnergy);
  final weights = bucketed(weight);
  final strength = _strengthByPeriod(starts, end, bySession, bodyGrams);

  return [
    for (var i = 0; i < n; i++)
      () {
        final summary = calculateWorkoutHistory(
          bySession[i],
          bodyGrams: bodyGrams,
        );
        return TrendBucket(
          start: starts[i],
          current: i == n - 1,
          volumeGramReps: summary.loadedWorkingSets == 0
              ? null
              : summary.loadedVolumeGramReps,
          sessions: bySession[i]
              .where(
                (s) => !isNonTrainingOnly(
                  s,
                  nonTrainingByDefinition: nonTrainingByDefinition,
                ),
              )
              .length,
          energy: energy[i].length >= _minEnergyDays[period]!
              ? _mean(energy[i])
              : null,
          energyDays: energy[i].length,
          weightKg: _mean(weights[i]),
          strengthPercent: strength[i],
        );
      }(),
  ];
}

/// Per period, the mean percent change of each exercise's best top load
/// against its first period in the view.
List<double?> _strengthByPeriod(
  List<DateTime> starts,
  DateTime end,
  List<List<WorkoutSessionRecord>> bySession,
  int? bodyGrams,
) {
  final n = starts.length;
  final trends = calculateWorkoutHistory(
    bySession.expand((s) => s),
    bodyGrams: bodyGrams,
  ).exerciseTrends;
  // exercise key -> period -> best grams
  final best = <String, Map<int, int>>{};
  for (final t in trends) {
    for (final p in t.points) {
      final i = _indexOf(starts, end, p.originalLocalDay);
      if (i == null || p.grams <= 0) continue;
      final perPeriod = best.putIfAbsent(t.key, () => {});
      final held = perPeriod[i];
      if (held == null || p.grams > held) perPeriod[i] = p.grams;
    }
  }
  int? baseline;
  for (final perPeriod in best.values) {
    for (final i in perPeriod.keys) {
      if (baseline == null || i < baseline) baseline = i;
    }
  }
  return [
    for (var i = 0; i < n; i++)
      () {
        if (i == baseline) return 0.0;
        final changes = <double>[];
        for (final perPeriod in best.values) {
          final here = perPeriod[i];
          if (here == null) continue;
          final first = perPeriod.keys.reduce((a, b) => a < b ? a : b);
          if (first >= i) continue;
          changes.add((here / perPeriod[first]! - 1) * 100);
        }
        return _mean(changes);
      }(),
  ];
}

/// Morning energy in the bigger-volume half of the completed periods next
/// to the smaller half.
class VolumeEnergyInsight {
  const VolumeEnergyInsight({
    required this.biggerEnergy,
    required this.smallerEnergy,
    required this.biggerPeriods,
    required this.smallerPeriods,
  });

  final double biggerEnergy, smallerEnergy;
  final int biggerPeriods, smallerPeriods;

  /// Bigger minus smaller; negative when energy was lower in bigger periods.
  double get difference => biggerEnergy - smallerEnergy;
}

VolumeEnergyInsight? volumeEnergyInsight(List<TrendBucket> buckets) {
  final usable = [
    for (final b in buckets)
      if (!b.current && b.volumeGramReps != null && b.energy != null) b,
  ];
  if (usable.length < _minInsightPeriods) return null;
  final sorted = [...usable]
    ..sort((a, b) => a.volumeGramReps!.compareTo(b.volumeGramReps!));
  final half = sorted.length ~/ 2;
  final smaller = sorted.sublist(0, half);
  final bigger = sorted.sublist(sorted.length - half);
  // A tie across the split puts equal periods on both sides at random.
  if (bigger.first.volumeGramReps == smaller.last.volumeGramReps) return null;
  final result = VolumeEnergyInsight(
    biggerEnergy: _mean([for (final b in bigger) b.energy!])!,
    smallerEnergy: _mean([for (final b in smaller) b.energy!])!,
    biggerPeriods: bigger.length,
    smallerPeriods: smaller.length,
  );
  if (result.difference.abs() < _minEnergyDifference) return null;
  return result;
}

/// Weight change across the view next to the latest change in top loads.
/// A description side by side, not a cause.
class WeightStrengthInsight {
  const WeightStrengthInsight({
    required this.from,
    required this.weightChangeKg,
    required this.strengthPercent,
  });

  /// Start of the first period with a weight; the change runs from there.
  final DateTime from;
  final double weightChangeKg;
  final double strengthPercent;
}

WeightStrengthInsight? weightStrengthInsight(List<TrendBucket> buckets) {
  final weighed = [
    for (final b in buckets)
      if (b.weightKg != null) b,
  ];
  // The baseline period is 0 by definition; a change needs a later one.
  final strength = [
    for (final b in buckets)
      if (b.strengthPercent != null) b.strengthPercent!,
  ];
  if (weighed.length < 2 || strength.length < 2) return null;
  return WeightStrengthInsight(
    from: weighed.first.start,
    weightChangeKg: weighed.last.weightKg! - weighed.first.weightKg!,
    strengthPercent: strength.last,
  );
}
