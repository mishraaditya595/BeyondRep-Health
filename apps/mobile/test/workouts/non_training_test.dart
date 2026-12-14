import 'package:beyondrep/features/catalog/domain/exercise_choices.dart';
import 'package:beyondrep/features/workouts/domain/non_training.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:flutter_test/flutter_test.dart';

ExerciseRecord record({String category = 'Mobility', bool builtIn = true}) =>
    ExerciseRecord(
      uuid: 'builtin.v1.hamstring-stretch',
      name: 'Standing hamstring stretch',
      muscleGroup: 'Legs',
      equipment: 'Bodyweight',
      movementCategory: category,
      inputMode: 'duration',
      isBuiltIn: builtIn,
      updatedAtMs: 1,
    );

void main() {
  test('the non-training label is the mobility category label', () {
    expect(nonTrainingCategoryLabel, 'Mobility');
    expect(nonTrainingCategoryLabel, categoryLabel('mobility'));
  });

  test('a built-in Mobility definition is non-training', () {
    expect(record().isNonTraining, isTrue);
  });

  test('a custom exercise is never non-training', () {
    expect(record(builtIn: false).isNonTraining, isFalse);
  });

  test('a built-in training definition is not non-training', () {
    expect(record(category: 'Core').isNonTraining, isFalse);
  });
}
