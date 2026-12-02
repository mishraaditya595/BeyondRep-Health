import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';

void main() {
  group('ActivityKind', () {
    test('wire round-trips every kind', () {
      for (final kind in ActivityKind.values) {
        expect(ActivityKind.fromWire(kind.wire), kind, reason: kind.name);
      }
      expect(ActivityKind.otherSport.wire, 'other_sport');
      expect(ActivityKind.walk.wire, 'walk');
    });

    test('fromWire rejects unknown and non-strings', () {
      expect(ActivityKind.fromWire('Walk'), isNull);
      expect(ActivityKind.fromWire('other sport'), isNull);
      expect(ActivityKind.fromWire(''), isNull);
      expect(ActivityKind.fromWire(null), isNull);
      expect(ActivityKind.fromWire(1), isNull);
      expect(ActivityKind.fromWire(ActivityKind.walk), isNull);
    });

    test('hike is outdoor only and swim indoor only', () {
      expect(ActivityKind.hike.canBeIndoor, isFalse);
      expect(ActivityKind.hike.canBeOutdoor, isTrue);
      expect(ActivityKind.swim.canBeOutdoor, isFalse);
      expect(ActivityKind.swim.canBeIndoor, isTrue);
      expect(ActivityKind.walk.canBeIndoor, isTrue);
      expect(ActivityKind.walk.canBeOutdoor, isTrue);
    });

    test('sports take no distance and only sports are sports', () {
      for (final kind in [
        ActivityKind.football,
        ActivityKind.cricket,
        ActivityKind.basketball,
        ActivityKind.tennis,
        ActivityKind.badminton,
        ActivityKind.otherSport,
      ]) {
        expect(kind.isSport, isTrue, reason: kind.name);
        expect(kind.takesDistance, isFalse, reason: kind.name);
      }
      for (final kind in [
        ActivityKind.walk,
        ActivityKind.run,
        ActivityKind.cycle,
        ActivityKind.hike,
        ActivityKind.swim,
      ]) {
        expect(kind.isSport, isFalse, reason: kind.name);
        expect(kind.takesDistance, isTrue, reason: kind.name);
      }
    });

    test('labels match the brief', () {
      expect(ActivityKind.walk.label, 'Walk');
      expect(ActivityKind.otherSport.label, 'Other sport');
      expect(ActivityKind.badminton.label, 'Badminton');
    });

    test('default intensity and muscle effort', () {
      expect(ActivityKind.walk.defaultIntensity, 0.5);
      expect(ActivityKind.hike.defaultIntensity, 0.6);
      expect(ActivityKind.cycle.defaultIntensity, 0.7);
      expect(ActivityKind.swim.defaultIntensity, 0.7);
      expect(ActivityKind.run.defaultIntensity, 0.8);
      expect(ActivityKind.tennis.defaultIntensity, 0.8);

      expect(ActivityKind.walk.defaultMuscleEffort, 0.3);
      expect(ActivityKind.hike.defaultMuscleEffort, 0.6);
      expect(ActivityKind.cycle.defaultMuscleEffort, 0.6);
      expect(ActivityKind.swim.defaultMuscleEffort, 0.6);
      expect(ActivityKind.run.defaultMuscleEffort, 0.8);
      expect(ActivityKind.cricket.defaultMuscleEffort, 0.8);
    });

    test('muscle names are all drawn muscles', () {
      for (final kind in ActivityKind.values) {
        for (final name in [...kind.primaryMuscles, ...kind.secondaryMuscles]) {
          expect(
            muscleFromName(name),
            isNotNull,
            reason: '${kind.name} has unknown muscle $name',
          );
        }
      }
    });

    test('muscle lists follow the brief', () {
      expect(ActivityKind.run.primaryMuscles, [
        'quads',
        'hamstrings',
        'glutes',
        'calves',
      ]);
      expect(ActivityKind.run.secondaryMuscles, ['abs']);
      expect(ActivityKind.cycle.primaryMuscles, ['quads', 'glutes']);
      expect(ActivityKind.cycle.secondaryMuscles, ['hamstrings', 'calves']);
      expect(ActivityKind.swim.primaryMuscles, ['lats', 'shoulders']);
      expect(ActivityKind.swim.secondaryMuscles, ['triceps', 'chest', 'abs']);
      expect(ActivityKind.tennis.primaryMuscles, [
        'quads',
        'calves',
        'shoulders',
      ]);
      expect(ActivityKind.tennis.secondaryMuscles, [
        'forearms',
        'glutes',
        'obliques',
      ]);
    });
  });

  group('DistanceSource', () {
    test('wire round-trips and rejects unknown values', () {
      for (final source in DistanceSource.values) {
        expect(DistanceSource.fromWire(source.wire), source);
      }
      expect(DistanceSource.gps.wire, 'gps');
      expect(DistanceSource.typed.wire, 'typed');
      expect(DistanceSource.platformMeasured.wire, 'platform_measured');
      expect(DistanceSource.fromWire('GPS'), isNull);
      expect(DistanceSource.fromWire(null), isNull);
    });
  });

  group('ActivitySummary', () {
    test('default names', () {
      expect(
        const ActivitySummary(
          kind: ActivityKind.walk,
          indoor: true,
        ).defaultName,
        'Indoor walk',
      );
      expect(
        const ActivitySummary(kind: ActivityKind.run, indoor: true).defaultName,
        'Indoor run',
      );
      expect(
        const ActivitySummary(
          kind: ActivityKind.cycle,
          indoor: true,
        ).defaultName,
        'Indoor cycle',
      );
      expect(
        const ActivitySummary(
          kind: ActivityKind.walk,
          indoor: false,
        ).defaultName,
        'Outdoor walk',
      );
      expect(
        const ActivitySummary(
          kind: ActivityKind.run,
          indoor: false,
        ).defaultName,
        'Outdoor run',
      );
      expect(
        const ActivitySummary(
          kind: ActivityKind.cycle,
          indoor: false,
        ).defaultName,
        'Outdoor cycle',
      );
      expect(
        const ActivitySummary(
          kind: ActivityKind.hike,
          indoor: false,
        ).defaultName,
        'Hike',
      );
      expect(
        const ActivitySummary(
          kind: ActivityKind.swim,
          indoor: true,
        ).defaultName,
        'Pool swim',
      );
      expect(
        const ActivitySummary(
          kind: ActivityKind.tennis,
          indoor: false,
        ).defaultName,
        'Tennis',
      );
      expect(
        const ActivitySummary(
          kind: ActivityKind.otherSport,
          indoor: false,
        ).defaultName,
        'Other sport',
      );
    });

    test('local pause fields default to not paused', () {
      const summary = ActivitySummary(kind: ActivityKind.walk, indoor: false);
      expect(summary.pausedMs, 0);
      expect(summary.pausedAtUtc, isNull);
      expect(summary.distanceMeters, isNull);
      expect(summary.distanceSource, isNull);
      expect(summary.movingSeconds, isNull);
      expect(summary.effort, isNull);
    });

    test('max distance constant', () {
      expect(maxActivityDistanceMeters, 1000000);
    });
  });

  group('WorkoutSessionRecord.activity', () {
    test('strength session has null activity', () {
      final record = WorkoutSessionRecord(
        uuid: 'session-1',
        name: 'Push',
        status: WorkoutStatus.completed,
        startedAtUtc: DateTime.utc(2026, 11, 29, 8),
        originalOffsetMinutes: 0,
        revision: 1,
      );
      expect(record.activity, isNull);
    });
  });
}
