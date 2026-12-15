import 'package:beyondrep/features/workouts/domain/exercise_measure.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSetRecord set({int? reps, int? seconds, int? metres}) =>
    WorkoutSetRecord(
      uuid: 'set',
      exerciseUuid: 'exercise',
      position: 0,
      kind: WorkoutSetKind.working,
      status: WorkoutSetStatus.planned,
      reps: reps,
      durationSeconds: seconds,
      distanceMeters: metres,
    );

void main() {
  test('each loggable mode has one measure', () {
    expect(measureForMode('reps_load'), ExerciseMeasure.reps);
    expect(measureForMode('reps'), ExerciseMeasure.reps);
    expect(measureForMode('duration'), ExerciseMeasure.seconds);
    expect(measureForMode('duration_load'), ExerciseMeasure.seconds);
    expect(measureForMode('distance_load'), ExerciseMeasure.metres);
  });

  test('a known mode wins over what the sets hold', () {
    expect(
      measureForMode('reps_load', sets: [set(seconds: 30)]),
      ExerciseMeasure.reps,
    );
    expect(
      measureForMode('duration', sets: [set(reps: 8)]),
      ExerciseMeasure.seconds,
    );
  });

  test('a missing mode falls back to the sets', () {
    expect(measureForMode(null), ExerciseMeasure.reps);
    expect(measureForMode(null, sets: [set(reps: 8)]), ExerciseMeasure.reps);
    expect(
      measureForMode(null, sets: [set(), set(seconds: 45)]),
      ExerciseMeasure.seconds,
    );
    expect(
      measureForMode(null, sets: [set(metres: 20, seconds: 4)]),
      ExerciseMeasure.metres,
    );
  });

  test('an unknown mode is logged in reps, as before', () {
    expect(measureForMode('timed'), ExerciseMeasure.reps);
  });

  test('which modes take a load', () {
    expect(modeTakesLoad('reps_load'), isTrue);
    expect(modeTakesLoad('duration_load'), isTrue);
    expect(modeTakesLoad('distance_load'), isTrue);
    expect(modeTakesLoad('duration'), isFalse);
    expect(modeTakesLoad('reps'), isFalse);
    expect(modeTakesLoad(null), isFalse);
  });
}
