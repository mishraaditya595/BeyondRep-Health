const minWeightKg = 20.0;
const maxWeightKg = 400.0;

final _weightPattern = RegExp(r'^\d+(\.\d*)?$');

/// Kilograms from what the user typed (one comma or point as the separator,
/// digits only) in a unit of [gramsPerUnit] grams; null when it is not a
/// number or is outside [minWeightKg]..[maxWeightKg]. The typed value rounds
/// to 0.1 of its unit, then converts to kg at 0.001 so the same value shows
/// again.
double? parseWeightKg(String input, {double gramsPerUnit = 1000}) {
  final text = input.trim().replaceFirst(',', '.');
  if (!_weightPattern.hasMatch(text)) return null;
  final value = double.parse(text);
  if (!value.isFinite) return null;
  final typed = (value * 10).round() / 10;
  final kg = (typed * gramsPerUnit).round() / 1000;
  return kg < minWeightKg || kg > maxWeightKg ? null : kg;
}
