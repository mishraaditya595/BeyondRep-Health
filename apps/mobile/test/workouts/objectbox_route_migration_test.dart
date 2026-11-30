import 'dart:typed_data';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/workouts/data/activity_route_entities.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/objectbox.g.dart';

import 'fixtures/objectbox_pre_route.g.dart' as pre_route;

void main() {
  test(
    'pre-route database opens with unchanged activities and empty routes',
    () {
      final dir = Directory.systemTemp.createTempSync('beyondrep-route-mig-');
      try {
        final old = Store(pre_route.getObjectBoxModel(), directory: dir.path);
        old.box<WorkoutSessionEntity>().put(
          WorkoutSessionEntity(
              uuid: '00000000-0000-4000-8000-000000000701',
              name: 'Indoor run',
              status: 'completed',
              startedAtMs: 1000,
              completedAtMs: 2000000,
              originalOffsetMinutes: 0,
              updatedAtMs: 2000000,
            )
            ..activityKind = ActivityKind.run.wire
            ..activityIndoor = true
            ..activityDistanceMeters = 5000
            ..activityDistanceSource = DistanceSource.typed.wire
            ..activityMovingSeconds = 1800
            ..activityEffort = 6,
        );
        old.close();

        final upgraded = Store(getObjectBoxModel(), directory: dir.path);
        try {
          final session = upgraded.box<WorkoutSessionEntity>().getAll().single;
          expect(session.name, 'Indoor run');
          final activity = ObjectBoxWorkoutRepository(upgraded)
              .getSession(session.uuid)!
              .activity!;
          expect(activity.kind, ActivityKind.run);
          expect(activity.indoor, true);
          expect(activity.distanceMeters, 5000);
          expect(activity.distanceSource, DistanceSource.typed);
          expect(activity.movingSeconds, 1800);
          expect(activity.effort, 6);
          expect(upgraded.box<ActivityRouteEntity>().count(), 0);
          expect(upgraded.box<ActivityRouteChunkEntity>().count(), 0);

          upgraded.box<ActivityRouteChunkEntity>().put(
            ActivityRouteChunkEntity(
              sessionUuid: session.uuid,
              sequence: 0,
              startsSegment: true,
              points: Int32List.fromList([1, 2, 3, 4]),
            ),
          );
          expect(upgraded.box<ActivityRouteChunkEntity>().count(), 1);
        } finally {
          upgraded.close();
        }
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );
}
