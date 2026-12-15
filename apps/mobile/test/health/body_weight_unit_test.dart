import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/application/body_weight_unit.dart';
import 'package:beyondrep/features/health/domain/trend.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final day = DateTime(2026, 12, 1);
  final body = BodyOverview(
    weight: (day: day, value: 81.646627),
    weightDaily: [(day: day, value: 81.646627)],
    bodyFat: (day: day, value: 18.5),
    weightVsMonth: const TrendResult(
      direction: TrendDirection.down,
      tone: TrendTone.neutral,
      delta: -0.45359237,
    ),
    weightSince: day,
  );

  test('kilograms are left as they are', () {
    expect(bodyIn(body, LoadUnit.kg), same(body));
    expect(weightIn(72.4, LoadUnit.kg), 72.4);
    expect(weightUnitLabel(LoadUnit.kg), 'kg');
  });

  test('pounds convert weights and the change, not body fat', () {
    final lb = bodyIn(body, LoadUnit.lb);
    expect(lb.weight!.value, closeTo(180.0, 0.001));
    expect(lb.weightDaily.single.value, closeTo(180.0, 0.001));
    expect(lb.weightVsMonth!.delta, closeTo(-1.0, 0.0001));
    expect(lb.weightVsMonth!.direction, TrendDirection.down);
    expect(lb.bodyFat!.value, 18.5);
    expect(lb.weightSince, day);
    expect(weightUnitLabel(LoadUnit.lb), 'lb');
  });

  test('pounds are rounded to 0.1 lb and converted to kg', () {
    expect(parseBodyWeightKg('180', LoadUnit.lb), 81.647);
    expect(parseBodyWeightKg('165,3', LoadUnit.lb), 74.979);
  });

  test('pounds keep the same 20 to 400 kg range', () {
    expect(parseBodyWeightKg('44.1', LoadUnit.lb), isNotNull);
    expect(parseBodyWeightKg('44.0', LoadUnit.lb), isNull);
    expect(parseBodyWeightKg('881.8', LoadUnit.lb), isNotNull);
    expect(parseBodyWeightKg('881.9', LoadUnit.lb), isNull);
  });
}
