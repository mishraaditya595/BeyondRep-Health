import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';

import 'fixtures/objectbox_pre_distance.g.dart' as pre_distance;

void main() {
  test('pre-distance database upgrades with a null distance', () {
    final dir = Directory.systemTemp.createTempSync('beyondrep-distance-');
    try {
      final old = Store(pre_distance.getObjectBoxModel(), directory: dir.path);
      old.box<WorkoutSetEntity>().putMany([
        WorkoutSetEntity(
          uuid: '00000000-0000-4000-8000-000000000301',
          exerciseUuid: '00000000-0000-4000-8000-000000000201',
          position: 0,
          status: 'completed',
          reps: 8,
          loadGrams: 60000,
          updatedAtMs: 1,
        ),
        WorkoutSetEntity(
          uuid: '00000000-0000-4000-8000-000000000302',
          exerciseUuid: '00000000-0000-4000-8000-000000000202',
          position: 0,
          status: 'completed',
          durationSeconds: 45,
          updatedAtMs: 1,
        ),
      ]);
      old.close();

      final upgraded = Store(getObjectBoxModel(), directory: dir.path);
      try {
        final box = upgraded.box<WorkoutSetEntity>();
        final sets = box.getAll()..sort((a, b) => a.uuid.compareTo(b.uuid));
        expect(sets.map((s) => s.reps), [8, null]);
        expect(sets.map((s) => s.durationSeconds), [null, 45]);
        expect(sets.map((s) => s.loadGrams), [60000, null]);
        expect(sets.map((s) => s.distanceMeters), [null, null]);

        box.put(
          sets.first
            ..reps = null
            ..distanceMeters = 20,
        );
        final carry = box.getAll().firstWhere((s) => s.uuid == sets.first.uuid);
        expect(carry.distanceMeters, 20);
        expect(carry.loadGrams, 60000);
      } finally {
        upgraded.close();
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
