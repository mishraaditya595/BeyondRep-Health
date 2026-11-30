import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/train/data/training_preference_entities.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';

import 'fixtures/objectbox_pre_swap.g.dart' as pre_swap;

void main() {
  test('pre-swap database upgrades with null swap fields', () {
    final dir = Directory.systemTemp.createTempSync('beyondrep-swap-');
    try {
      final old = Store(pre_swap.getObjectBoxModel(), directory: dir.path);
      old.box<WorkoutExerciseEntity>().put(
        WorkoutExerciseEntity(
          uuid: '00000000-0000-4000-8000-000000000201',
          sessionUuid: '00000000-0000-4000-8000-000000000101',
          nameSnapshot: 'Squat',
          position: 0,
        ),
      );
      old.close();

      final upgraded = Store(getObjectBoxModel(), directory: dir.path);
      try {
        final box = upgraded.box<WorkoutExerciseEntity>();
        final row = box.getAll().single;
        expect(row.nameSnapshot, 'Squat');
        expect(row.swappedFromDefinitionUuid, isNull);
        expect(row.planExerciseUuid, isNull);
        row.swappedFromDefinitionUuid = 'builtin.v1.bench-press';
        row.planExerciseUuid = 'plan-item-a';
        box.put(row);
        final read = box.getAll().single;
        expect(read.swappedFromDefinitionUuid, 'builtin.v1.bench-press');
        expect(read.planExerciseUuid, 'plan-item-a');

        final prefs = upgraded.box<TrainingPreferenceEntity>();
        expect(prefs.isEmpty(), isTrue);
        prefs.put(TrainingPreferenceEntity(equipment: ['Barbell', 'Dumbbell']));
        expect(prefs.getAll().single.equipment, ['Barbell', 'Dumbbell']);
      } finally {
        upgraded.close();
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
