import 'muscles.dart';

const _groups = {
  'chest': 'Chest',
  'lats': 'Back',
  'traps': 'Back',
  'lowerBack': 'Back',
  'quads': 'Legs',
  'hamstrings': 'Legs',
  'glutes': 'Legs',
  'calves': 'Legs',
  'shoulders': 'Shoulders',
  'biceps': 'Arms',
  'triceps': 'Arms',
  'forearms': 'Arms',
  'abs': 'Core',
  'obliques': 'Core',
  'neck': 'Back',
  'adductors': 'Legs',
  'hipFlexors': 'Legs',
};

/// The coarse group shown on a custom exercise, derived from its first
/// primary muscle. Throws [ArgumentError] for a name outside
/// [muscleVocabulary].
String muscleGroupForMuscle(String muscle) {
  final group = _groups[muscle];
  if (group == null) throw ArgumentError.value(muscle, 'muscle', 'unknown');
  return group;
}
