import '../../../core/units/load_units.dart';
import '../domain/health_types.dart';
import '../domain/trend.dart';
import '../domain/weight_entry.dart';
import 'health_overview.dart';

/// [kg] in the Weight unit setting (ADR-0028).
double weightIn(double kg, LoadUnit unit) =>
    unit == LoadUnit.lb ? kg * 1000 / LoadUnits.gramsPerPound : kg;

/// Kilograms from what the user typed in [unit]; see [parseWeightKg].
double? parseBodyWeightKg(String input, LoadUnit unit) => parseWeightKg(
  input,
  gramsPerUnit: unit == LoadUnit.lb ? LoadUnits.gramsPerPound : 1000,
);

String weightUnitLabel(LoadUnit unit) => unit == LoadUnit.lb ? 'lb' : 'kg';

/// [body] with its weights and weight change in [unit]; body fat stays a
/// percentage. Health platforms still give and take kilograms.
BodyOverview bodyIn(BodyOverview body, LoadUnit unit) {
  if (unit != LoadUnit.lb) return body;
  DayValue? one(DayValue? d) =>
      d == null ? null : (day: d.day, value: weightIn(d.value, unit));
  final trend = body.weightVsMonth;
  return BodyOverview(
    weight: one(body.weight),
    weightDaily: [for (final d in body.weightDaily) one(d)!],
    bodyFat: body.bodyFat,
    weightVsMonth: trend == null
        ? null
        : TrendResult(
            direction: trend.direction,
            tone: trend.tone,
            delta: weightIn(trend.delta, unit),
          ),
    weightSince: body.weightSince,
    weightGap: body.weightGap,
    bodyFatGap: body.bodyFatGap,
  );
}
