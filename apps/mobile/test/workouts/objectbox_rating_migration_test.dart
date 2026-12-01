import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';

import 'fixtures/objectbox_pre_rating.g.dart' as pre_rating;

void main() {
  test('old database opens with no feel or note', () {
    final dir = Directory.systemTemp.createTempSync('beyondrep-rating-');
    try {
      final old = Store(pre_rating.getObjectBoxModel(), directory: dir.path);
      old.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: '00000000-0000-4000-8000-000000000601',
          name: 'Synthetic session',
          status: 'completed',
          startedAtMs: 1,
          completedAtMs: 2,
          originalOffsetMinutes: 0,
          updatedAtMs: 2,
        ),
      );
      old.close();

      final upgraded = Store(getObjectBoxModel(), directory: dir.path);
      try {
        final entity = upgraded.box<WorkoutSessionEntity>().getAll().single;
        expect(entity.feel, 0);
        expect(entity.note, '');
        final record = ObjectBoxWorkoutRepository(upgraded)
            .getSession('00000000-0000-4000-8000-000000000601')!;
        expect(record.feel, isNull);
        expect(record.note, isNull);

        entity
          ..feel = 7
          ..note = 'Felt strong';
        upgraded.box<WorkoutSessionEntity>().put(entity);
        final again = ObjectBoxWorkoutRepository(upgraded)
            .getSession('00000000-0000-4000-8000-000000000601')!;
        expect(again.feel, 7);
        expect(again.note, 'Felt strong');
      } finally {
        upgraded.close();
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
