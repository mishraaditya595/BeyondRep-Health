import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/health_reader.dart';
import '../domain/health_types.dart';
import 'health_summary_controller.dart';

/// Body weight samples from Apple Health / Health Connect for the last year;
/// null when not allowed, the read failed, or the account changed during the
/// read. Read on demand and held in memory only; the latest weight and the
/// Progress trends share this one read.
final bodyWeightSamplesProvider =
    FutureProvider.autoDispose<List<HealthSample>?>((ref) async {
      final owner = ref.watch(healthOwnerIdProvider);
      if (owner == null) return null;
      final now = DateTime.now();
      final SeriesResult<List<HealthSample>> result;
      try {
        result = await ref
            .read(healthReaderProvider)
            .readSeries(
              HealthSeriesType.weight,
              now.subtract(const Duration(days: 365)),
              now,
            );
      } catch (_) {
        return null;
      }
      if (!ref.mounted || ref.read(healthOwnerIdProvider) != owner) {
        return null;
      }
      if (result is! SeriesData<List<HealthSample>>) return null;
      return result.data;
    });

/// Latest body weight in grams, looking back a year; null when none, not
/// allowed, failed, or the account changed during the read, so volume that
/// counts bodyweight moves is worked out when shown and nothing is stored.
final bodyWeightGramsProvider = FutureProvider.autoDispose<int?>((ref) async {
  final samples = await ref.watch(bodyWeightSamplesProvider.future);
  if (samples == null || samples.isEmpty) return null;
  final latest = samples.reduce((a, b) => b.to.isAfter(a.to) ? b : a);
  final grams = (latest.value * 1000).round();
  return grams > 0 ? grams : null;
});
