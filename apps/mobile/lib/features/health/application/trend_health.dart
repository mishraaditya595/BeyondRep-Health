import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/health_connection_repository.dart';
import '../data/health_reader.dart';
import '../domain/daily_series.dart';
import '../domain/health_types.dart';
import '../domain/readiness.dart';
import '../domain/readiness_on.dart';
import '../domain/sleep_nights.dart';
import '../domain/training_load.dart';
import 'body_weight.dart';
import 'energy_history_cache.dart';
import 'health_overview.dart';
import 'health_summary_controller.dart';

/// Health values for the Progress trends, per local day. Held in memory
/// only; joined with workouts on screen and never written anywhere.
/// Whether morning energy could be worked out from the history read.
enum TrendEnergyStatus {
  /// Sleep and HRV or resting heart rate were read.
  read,

  /// Sleep, or both HRV and resting heart rate, are not allowed.
  notAllowed,

  /// The read failed, or failed earlier today and is not repeated.
  failed,
}

class TrendHealth {
  const TrendHealth({
    required this.morningEnergy,
    required this.weight,
    required this.energy,
  });

  /// The day's start energy, for days that have a score.
  final List<DayValue> morningEnergy;

  /// The latest weight of each day.
  final List<DayValue> weight;

  final TrendEnergyStatus energy;
}

/// The start energy of every day [history] can score, as the energy tuning
/// works it out: the day's night, HRV and resting heart rate against the
/// earlier days, plus [load].
List<DayValue> morningEnergyOf(EnergyHistory history, List<LoadSession> load) {
  if (!history.usable) return const [];
  final nights = buildNights(history.sleep!);
  final byDate = {for (final n in nights) n.date: n};
  final hrvDaily = hrvDailyOf(history.hrv ?? const [], nights);
  final rhrDaily = reduceDaily(
    history.restingHr ?? const [],
    DailyReduction.latest,
  );
  return [
    for (final n in nights)
      if (readinessOn(
            n.date,
            byDate,
            nights,
            const {},
            rhrDaily,
            hrvDaily,
            rhrDaily,
            load,
          ).result
          case ReadinessReady(:final readiness))
        (day: n.date, value: readiness.value.toDouble()),
  ];
}

/// Loading while the health overview loads; null when it is not this
/// account's. The energy history comes from [EnergyHistoryCache] under the
/// overview's key, so the energy tuning and the trends share one read a day;
/// the trends add at most one read of their own per key.
final trendHealthProvider = FutureProvider.autoDispose<TrendHealth?>((
  ref,
) async {
  final owner = ref.watch(healthOwnerIdProvider);
  if (owner == null) return null;
  final overviewF = ref.watch(healthOverviewProvider.future);
  final weightF = ref.watch(bodyWeightSamplesProvider.future);
  final overview = await overviewF;
  if (!ref.mounted || overview == null || overview.ownerId != owner) {
    return null;
  }
  final repository = ref.read(healthConnectionRepositoryProvider);
  final reader = ref.read(healthReaderProvider);
  final today = dayOf(overview.readAt);
  final historyF = ref.read(energyHistoryCacheProvider.notifier).sharedFor((
    owner: owner,
    day: today,
    connectedAt: repository.connectedAt(owner),
    accessScope: repository.accessScope(owner),
  ), () => readEnergyHistory(reader, today, overview.readAt));
  EnergyHistory? history;
  List<HealthSample>? weights;
  try {
    history = await historyF;
  } catch (_) {}
  try {
    weights = await weightF;
  } catch (_) {}
  if (!ref.mounted || ref.read(healthOwnerIdProvider) != owner) return null;
  final load = switch (overview.readiness) {
    SectionData(:final value) => value.loadSessions,
    SectionGap() => const <LoadSession>[],
  };
  return TrendHealth(
    morningEnergy: history == null ? const [] : morningEnergyOf(history, load),
    weight: weights == null
        ? const []
        : reduceDaily(weights, DailyReduction.latest),
    energy: switch (history) {
      null => TrendEnergyStatus.failed,
      EnergyHistory(usable: true) => TrendEnergyStatus.read,
      EnergyHistory(failed: true) => TrendEnergyStatus.failed,
      _ => TrendEnergyStatus.notAllowed,
    },
  );
});
