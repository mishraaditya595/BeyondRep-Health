import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/workouts/domain/muscle_groups.dart';
import 'package:beyondrep/features/workouts/domain/muscles.dart';

void main() {
  test('every vocabulary muscle maps to its coarse group', () {
    const expected = {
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
    expect(expected.keys.toSet(), muscleVocabulary);
    for (final entry in expected.entries) {
      expect(muscleGroupForMuscle(entry.key), entry.value, reason: entry.key);
    }
  });

  test('an unknown muscle name throws ArgumentError', () {
    expect(() => muscleGroupForMuscle('wings'), throwsArgumentError);
    expect(() => muscleGroupForMuscle(''), throwsArgumentError);
  });
}
