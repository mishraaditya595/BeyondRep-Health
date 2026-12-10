import 'package:beyondrep/features/health/application/body_weight.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/health/domain/health_types.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_health_reader.dart';

HealthSample _w(DateTime at, double kg) =>
    (from: at, to: at, value: kg, source: 'Synthetic scale');

void main() {
  late FakeHealthReader fake;
  setUp(() => fake = FakeHealthReader());

  ProviderContainer container({String? owner = 'owner-a'}) {
    final c = ProviderContainer(
      overrides: [
        healthReaderProvider.overrideWithValue(fake),
        healthOwnerIdProvider.overrideWith((ref) => owner),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('uses the newest weight, in grams', () async {
    final now = DateTime.now();
    fake.series[HealthSeriesType.weight] = [
      _w(now.subtract(const Duration(days: 20)), 82.4),
      _w(now.subtract(const Duration(days: 2)), 80.5),
      _w(now.subtract(const Duration(days: 40)), 85),
    ];
    expect(await container().read(bodyWeightGramsProvider.future), 80500);
  });

  test(
    'null with no samples, not allowed, a failing reader or no account',
    () async {
      expect(await container().read(bodyWeightGramsProvider.future), isNull);
      fake.seriesResults[HealthSeriesType.weight] = const SeriesNotAllowed();
      expect(await container().read(bodyWeightGramsProvider.future), isNull);
      fake.seriesResults.clear();
      fake.throwOnSeries = {HealthSeriesType.weight};
      expect(await container().read(bodyWeightGramsProvider.future), isNull);
      fake.throwOnSeries = {};
      fake.series[HealthSeriesType.weight] = [_w(DateTime.now(), 70)];
      expect(
        await container(owner: null).read(bodyWeightGramsProvider.future),
        isNull,
      );
    },
  );
}
