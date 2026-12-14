import 'package:beyondrep/features/health/application/energy_history_cache.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/application/trend_health.dart';
import 'package:beyondrep/features/health/data/health_connection_repository.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/health/domain/health_types.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_health_overview.dart';
import '../support/fake_health_reader.dart';
import '../support/health_overview_fixtures.dart';

class _Repo implements HealthConnectionRepository {
  @override
  bool isConnected(String ownerAccountId) => true;
  @override
  DateTime? connectedAt(String ownerAccountId) => DateTime(2026, 9, 1);
  @override
  void connect(String ownerAccountId, DateTime at) {}
  @override
  void disconnect(String ownerAccountId) {}
  @override
  int accessScope(String ownerAccountId) => currentHealthAccessScope;
  @override
  void recordAccessScope(String ownerAccountId, int scope) {}
}

/// Twenty nights ending on the morning of 24 Nov 2026, each 23:00 to 07:00
/// with deep, REM and light sleep, and a resting heart rate every morning.
EnergyHistory _history({int nights = 20}) {
  final sleep = <SleepSegment>[];
  final rhr = <HealthSample>[];
  for (var i = 0; i < nights; i++) {
    final wake = DateTime(2026, 11, 24 - nights + 1 + i, 7);
    final bed = wake.subtract(const Duration(hours: 8));
    SleepSegment seg(int fromMin, int toMin, SleepStage stage) => (
      from: bed.add(Duration(minutes: fromMin)),
      to: bed.add(Duration(minutes: toMin)),
      stage: stage,
      source: 'Synthetic watch',
      sourceKey: 'synthetic',
    );
    sleep.addAll([
      seg(0, 90, SleepStage.deep),
      seg(90, 330, SleepStage.light),
      seg(330, 480, SleepStage.rem),
    ]);
    rhr.add((
      from: wake.add(const Duration(hours: 1)),
      to: wake.add(const Duration(hours: 1)),
      value: 55 + (i % 3).toDouble(),
      source: 'Synthetic watch',
    ));
  }
  return EnergyHistory(sleep: sleep, hrv: const [], restingHr: rhr);
}

void main() {
  test('a morning energy for each day with a score, from day 4 on', () {
    final values = morningEnergyOf(_history(), const []);
    expect(values, hasLength(17));
    expect(values.first.day, DateTime(2026, 11, 8));
    expect(values.last.day, DateTime(2026, 11, 24));
    for (final v in values) {
      expect(v.value, inInclusiveRange(0, 100));
    }
  });

  test('nothing from an unusable history', () {
    expect(morningEnergyOf(const EnergyHistory(), const []), isEmpty);
  });

  group('trendHealthProvider', () {
    late FakeHealthReader fake;
    setUp(() => fake = FakeHealthReader());

    ProviderContainer container({
      String owner = 'synthetic-owner',
      FakeHealthOverviewController? controller,
    }) {
      final c = ProviderContainer(
        overrides: [
          healthReaderProvider.overrideWithValue(fake),
          healthOwnerIdProvider.overrideWithValue(owner),
          healthConnectionRepositoryProvider.overrideWithValue(_Repo()),
          fakeHealthOverview(
            controller ?? FakeHealthOverviewController(overview()),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('uses the held energy history and the year of weights', () async {
      fake.series[HealthSeriesType.weight] = [
        (
          from: DateTime(2026, 11, 20, 7),
          to: DateTime(2026, 11, 20, 7),
          value: 80.4,
          source: 'Synthetic scale',
        ),
        (
          from: DateTime(2026, 11, 20, 21),
          to: DateTime(2026, 11, 20, 21),
          value: 80.8,
          source: 'Synthetic scale',
        ),
      ];
      final c = container();
      final sub = c.listen(trendHealthProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(energyHistoryCacheProvider.notifier).historyFor((
        owner: 'synthetic-owner',
        day: DateTime(2026, 11, 24),
        connectedAt: DateTime(2026, 9, 1),
        accessScope: currentHealthAccessScope,
      ), () async => _history());
      // Let the fake overview settle, then read.
      await Future<void>.delayed(Duration.zero);
      final health = await c.read(trendHealthProvider.future);
      expect(health, isNotNull);
      expect(health!.morningEnergy, hasLength(17));
      expect(health.weight, [(day: DateTime(2026, 11, 20), value: 80.8)]);
      expect(health.energy, TrendEnergyStatus.read);
      expect(fake.sleepCalls, isEmpty, reason: 'shares the held read');
    });

    test('reads the history itself when nothing is held', () async {
      final h = _history();
      fake.sleep = h.sleep!;
      fake.series[HealthSeriesType.restingHeartRate] = h.restingHr!;
      final c = container();
      final sub = c.listen(trendHealthProvider, (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);
      final health = await c.read(trendHealthProvider.future);
      expect(health!.morningEnergy, hasLength(17));
      expect(fake.sleepCalls, hasLength(1));
    });

    test('access not allowed says so, apart from a failed read', () async {
      fake.sleepResult = const SeriesNotAllowed();
      final c = container();
      final sub = c.listen(trendHealthProvider, (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);
      final health = await c.read(trendHealthProvider.future);
      expect(health!.energy, TrendEnergyStatus.notAllowed);
      expect(health.morningEnergy, isEmpty);
    });

    test('a failed read is not repeated when the overview refreshes', () async {
      fake.sleepResult = const SeriesFailed();
      final controller = FakeHealthOverviewController(overview());
      final c = container(controller: controller);
      final sub = c.listen(trendHealthProvider, (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);
      expect(
        (await c.read(trendHealthProvider.future))!.energy,
        TrendEnergyStatus.failed,
      );
      expect(fake.sleepCalls, hasLength(1));
      // A resume refresh on the same day: the trends keep their answer.
      controller.replace(overview());
      await Future<void>.delayed(Duration.zero);
      expect(
        (await c.read(trendHealthProvider.future))!.energy,
        TrendEnergyStatus.failed,
      );
      expect(fake.sleepCalls, hasLength(1), reason: 'Health Connect quota');
    });

    test('loading while the overview is still loading', () async {
      final c = container(
        controller: FakeHealthOverviewController(overview(), pending: true),
      );
      final sub = c.listen(trendHealthProvider, (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(trendHealthProvider).isLoading, isTrue);
      expect(c.read(trendHealthProvider).hasValue, isFalse);
    });

    test('null when the overview belongs to another account', () async {
      final c = container(owner: 'someone-else');
      final sub = c.listen(trendHealthProvider, (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);
      expect(await c.read(trendHealthProvider.future), isNull);
      expect(fake.sleepCalls, isEmpty);
    });
  });
}
