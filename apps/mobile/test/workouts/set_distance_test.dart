import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/workouts/domain/set_distance.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSetRecord _set({
  int? metres,
  int? seconds,
  int? reps,
  int? grams,
  LoadUnit unit = LoadUnit.kg,
}) => WorkoutSetRecord(
  uuid: 's',
  exerciseUuid: 'e',
  position: 0,
  kind: WorkoutSetKind.working,
  status: WorkoutSetStatus.completed,
  reps: reps,
  durationSeconds: seconds,
  distanceMeters: metres,
  loadGrams: grams,
  inputUnit: unit,
);

void main() {
  test('formatSetDistance: metres below 1000, kilometres from 1000', () {
    expect(formatSetDistance(1), '1 m');
    expect(formatSetDistance(40), '40 m');
    expect(formatSetDistance(999), '999 m');
    expect(formatSetDistance(1000), '1 km');
    expect(formatSetDistance(1500), '1.5 km');
    expect(formatSetDistance(1250), '1.25 km');
    expect(formatSetDistance(1001), '1.001 km');
    expect(formatSetDistance(100000), '100 km');
  });

  group('formatTimedOrDistanceSet', () {
    test('load and distance', () {
      expect(
        formatTimedOrDistanceSet(_set(metres: 20, grams: 60000)),
        '60 kg × 20 m',
      );
    });

    test('distance alone, and a zero load is no load', () {
      expect(formatTimedOrDistanceSet(_set(metres: 20)), '20 m');
      expect(formatTimedOrDistanceSet(_set(metres: 20, grams: 0)), '20 m');
    });

    test('load and time', () {
      expect(
        formatTimedOrDistanceSet(_set(seconds: 45, grams: 20000)),
        '20 kg × 45 s',
      );
      expect(formatTimedOrDistanceSet(_set(seconds: 45)), '45 s');
    });

    test('distance with its time', () {
      expect(
        formatTimedOrDistanceSet(_set(metres: 20, seconds: 4)),
        '20 m in 4 s',
      );
      expect(
        formatTimedOrDistanceSet(
          _set(metres: 1500, seconds: 300, grams: 40000),
        ),
        '40 kg × 1.5 km in 5 min',
      );
    });

    test('pounds when the set was logged in pounds', () {
      final grams = LoadUnits.toGrams(135, LoadUnit.lb);
      expect(
        formatTimedOrDistanceSet(
          _set(metres: 20, grams: grams, unit: LoadUnit.lb),
        ),
        '135 lb × 20 m',
      );
    });

    test('a reps set is not measured in time or distance', () {
      expect(formatTimedOrDistanceSet(_set(reps: 8, grams: 60000)), isNull);
    });
  });
}
