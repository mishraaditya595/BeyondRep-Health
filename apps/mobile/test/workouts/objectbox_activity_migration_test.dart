import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/objectbox.g.dart';

import 'fixtures/objectbox_pre_activity.g.dart' as pre_activity;

void main() {
  test('pre-activity database opens with null activity fields', () {
    final dir = Directory.systemTemp.createTempSync('beyondrep-activity-');
    try {
      final old = Store(pre_activity.getObjectBoxModel(), directory: dir.path);
      old.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: '00000000-0000-4000-8000-000000000601',
          name: 'Old workout',
          status: 'completed',
          startedAtMs: 1000,
          completedAtMs: 2000,
          originalOffsetMinutes: 0,
          updatedAtMs: 2000,
        ),
      );
      old.close();

      final upgraded = Store(getObjectBoxModel(), directory: dir.path);
      try {
        final box = upgraded.box<WorkoutSessionEntity>();
        final session = box.getAll().single;
        expect(session.name, 'Old workout');
        expect(session.activityKind, isNull);
        expect(session.activityIndoor, isNull);
        expect(session.activityDistanceMeters, isNull);
        expect(session.activityDistanceSource, isNull);
        expect(session.activityMovingSeconds, isNull);
        expect(session.activityEffort, isNull);
        expect(session.activityPausedMs, 0);
        expect(session.activityPausedAtMs, isNull);
        expect(
          ObjectBoxWorkoutRepository(upgraded)
              .getSession(session.uuid)!
              .activity,
          isNull,
        );

        session
          ..activityKind = ActivityKind.walk.wire
          ..activityIndoor = true
          ..activityDistanceMeters = 1200;
        box.put(session);
        final reread = box.getAll().single;
        expect(reread.activityKind, 'walk');
        expect(reread.activityDistanceMeters, 1200);
      } finally {
        upgraded.close();
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
