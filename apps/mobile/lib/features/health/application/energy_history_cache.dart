import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/health_reader.dart';
import '../domain/energy_tuning.dart';
import '../domain/health_types.dart';
import 'health_summary_controller.dart';

/// What a held history belongs to: one account, one local day, one
/// connection and one access scope. Any change reads again.
typedef EnergyHistoryKey = ({
  String owner,
  DateTime day,
  DateTime? connectedAt,
  int accessScope,
});

/// Sleep, HRV and resting heart rate for the energy tuning. A null list is a
/// read that failed or was not allowed. Held in memory only.
class EnergyHistory {
  const EnergyHistory({
    this.sleep,
    this.hrv,
    this.restingHr,
    this.failed = false,
  });

  final List<SleepSegment>? sleep;
  final List<HealthSample>? hrv;
  final List<HealthSample>? restingHr;

  /// A read threw or failed; the entry is not kept so the next read retries.
  final bool failed;

  bool get usable => sleep != null && (hrv != null || restingHr != null);
}

/// Holds the one history read for the current key so a resume re-read does
/// not repeat the three long reads (platform read quota). A new key replaces
/// the held entry, so only one account's data is ever held. Memory only.
class EnergyHistoryCache
    extends Notifier<({EnergyHistoryKey key, Future<EnergyHistory> history})?> {
  /// Watches the owner so a sign-out or account switch drops what is held.
  @override
  ({EnergyHistoryKey key, Future<EnergyHistory> history})? build() {
    ref.watch(healthOwnerIdProvider);
    return null;
  }

  void clear() => state = null;

  Future<EnergyHistory> historyFor(
    EnergyHistoryKey key,
    Future<EnergyHistory> Function() read,
  ) {
    final held = state;
    if (held != null && held.key == key) return held.history;
    final history = read();
    state = (key: key, history: history);
    history.then((h) {
      if (h.failed && ref.mounted && state?.key == key) state = null;
    }, onError: (_) {});
    return history;
  }

  EnergyHistoryKey? _sideRead;

  /// For readers other than the energy tuning, which may refresh often: the
  /// held read for [key], or one read of their own per key. After that, null
  /// until the key changes, so a failed or dropped read is not repeated on
  /// every refresh (platform read quota).
  Future<EnergyHistory>? sharedFor(
    EnergyHistoryKey key,
    Future<EnergyHistory> Function() read,
  ) {
    final held = state;
    if (held != null && held.key == key) return held.history;
    if (_sideRead == key) return null;
    _sideRead = key;
    return historyFor(key, read);
  }
}

final energyHistoryCacheProvider =
    NotifierProvider<
      EnergyHistoryCache,
      ({EnergyHistoryKey key, Future<EnergyHistory> history})?
    >(EnergyHistoryCache.new);

/// The [energyHistoryDays] read of sleep, HRV and resting heart rate up to
/// [now], for the local day [today]. The energy tuning and the Progress
/// trends share it through [EnergyHistoryCache]. Never throws.
Future<EnergyHistory> readEnergyHistory(
  HealthReader reader,
  DateTime today,
  DateTime now,
) async {
  DateTime daysAgo(int n, [int hour = 0]) =>
      DateTime(today.year, today.month, today.day - n, hour);
  var failed = false;
  List<T>? data<T>(SeriesResult<List<T>> r) {
    if (r is SeriesFailed<List<T>>) failed = true;
    return r is SeriesData<List<T>> ? r.data : null;
  }

  Future<List<T>?> once<T>(
    Future<SeriesResult<List<T>>> Function() read,
  ) async {
    try {
      return data(await read());
    } catch (_) {
      failed = true;
      return null;
    }
  }

  final from = daysAgo(energyHistoryDays, 18);
  final sleepF = once(() => reader.readSleep(from, now));
  final hrvF = once(() => reader.readSeries(HealthSeriesType.hrv, from, now));
  final rhrF = once(
    () => reader.readSeries(
      HealthSeriesType.restingHeartRate,
      daysAgo(energyHistoryDays),
      now,
    ),
  );
  final sleep = await sleepF;
  final hrv = await hrvF;
  final rhr = await rhrF;
  return EnergyHistory(sleep: sleep, hrv: hrv, restingHr: rhr, failed: failed);
}
