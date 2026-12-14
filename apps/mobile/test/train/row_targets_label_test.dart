import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/train/row_targets_sheet.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';

PlanExerciseRecord row({
  required int sets,
  int? min,
  int? max,
  int? seconds,
  int? rest,
}) => PlanExerciseRecord(
  uuid: 'r',
  exerciseUuid: 'e',
  position: 0,
  targetSets: sets,
  targetRepsMin: min,
  targetRepsMax: max,
  targetDurationSeconds: seconds,
  restSeconds: rest,
);

void main() {
  test('rowTargetsLabel uses singular and plural words', () {
    expect(rowTargetsLabel(row(sets: 1)), '1 set');
    expect(rowTargetsLabel(row(sets: 1, rest: 120)), '1 set · rest 2:00');
    expect(
      rowTargetsLabel(row(sets: 3, min: 8, max: 12, rest: 100)),
      '3 sets × 8–12 reps · rest 1:40',
    );
    expect(rowTargetsLabel(row(sets: 3, min: 10, max: 10)), '3 sets × 10 reps');
    expect(rowTargetsLabel(row(sets: 1, min: 1, max: 1)), '1 set × 1 rep');
    expect(rowTargetsLabel(row(sets: 4, min: 8)), '4 sets × 8 reps');
    expect(rowTargetsLabel(row(sets: 3, seconds: 30)), '3 sets × 30 s');
    // A distance row carries sets and rest only.
    expect(rowTargetsLabel(row(sets: 3, rest: 90)), '3 sets · rest 1:30');
  });
}
