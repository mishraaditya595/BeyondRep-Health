import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:flutter_test/flutter_test.dart';

import 'route_track_fixtures.dart';

RouteTracker _tracker(ActivityKind kind) =>
    RouteTracker(RouteTuning.forKind(kind));

void main() {
  test('haversine of 0.01 degree latitude is about 1112 m', () {
    expect(haversineMeters(51.5, 0, 51.51, 0), closeTo(1111.95, 0.5));
  });

  test('a 400 m track run 5 times measures 2000 m within 2%', () {
    final t = _tracker(ActivityKind.run);
    for (final f in trackLoop(
      laps: 5,
      speedMps: 3.5,
      accuracy: 5,
      noiseMeters: 2,
      seed: 1,
      startMs: 0,
    )) {
      t.add(f);
    }
    expect(t.distanceMeters, closeTo(2000, 40));
    expect(t.autoPausedMsAt(600000), 0);
  });

  for (final (noise, tolerance, seed) in [
    (2.0, 36.0, 3),
    (3.0, 48.0, 3),
    (4.0, 72.0, 3),
  ]) {
    test('a walk around the track counts every lap at noise $noise m', () {
      final t = _tracker(ActivityKind.walk);
      for (final f in trackLoop(
        laps: 3,
        speedMps: 1.4,
        accuracy: 5,
        noiseMeters: noise,
        seed: seed,
        startMs: 0,
      )) {
        t.add(f);
      }
      expect(t.distanceMeters, closeTo(1200, tolerance));
    });
  }

  test('a run around the track at noise 4 m stays within 4%', () {
    final t = _tracker(ActivityKind.run);
    for (final f in trackLoop(
      laps: 5,
      speedMps: 3.5,
      accuracy: 5,
      noiseMeters: 4,
      seed: 7,
      startMs: 0,
    )) {
      t.add(f);
    }
    expect(t.distanceMeters, closeTo(2000, 80));
  });

  test('standing still for a minute adds under 10 m and auto-pauses', () {
    final t = _tracker(ActivityKind.walk);
    for (final f in standStill(
      seconds: 60,
      noiseMeters: 4,
      accuracy: 10,
      seed: 2,
      startMs: 0,
    )) {
      t.add(f);
    }
    expect(t.distanceMeters, lessThan(10));
    expect(t.autoPaused, isTrue);
    expect(t.autoPausedMsAt(60000), inInclusiveRange(48000, 60000));
  });

  test('auto-pause ends when the person walks on and counts that step', () {
    final t = _tracker(ActivityKind.walk);
    for (final f in standStill(
      seconds: 30,
      noiseMeters: 2,
      accuracy: 10,
      seed: 4,
      startMs: 0,
    )) {
      t.add(f);
    }
    expect(t.autoPaused, isTrue);
    for (final f in straightWalk(
      meters: 200,
      speedMps: 1.4,
      startMs: 30000,
      accuracy: 10,
    )) {
      t.add(f);
    }
    expect(t.autoPaused, isFalse);
    t.settle();
    expect(t.distanceMeters, closeTo(200, 10));
    expect(t.autoPausedMsAt(300000), closeTo(30000, 3000));
  });

  test('a 90 s tunnel gap in a 1 km walk still measures 1 km within 3%', () {
    final t = _tracker(ActivityKind.walk);
    for (final f in straightWalk(
      meters: 1000,
      speedMps: 1.4,
      gapFromSecond: 300,
      gapSeconds: 90,
      startMs: 0,
    )) {
      t.add(f);
    }
    expect(t.distanceMeters, closeTo(1000, 30));
  });

  test('a fix 500 m away is rejected and adds nothing', () {
    final t = _tracker(ActivityKind.walk);
    t.add(fixAt(northM: 0, timeMs: 0));
    t.add(fixAt(northM: 10, timeMs: 5000));
    final before = t.distanceMeters;
    expect(
      t.add(fixAt(northM: 500, timeMs: 6000)),
      RouteFixVerdict.implausible,
    );
    expect(t.distanceMeters, before);
  });

  test('fixes worse than 25 m accuracy are ignored', () {
    final t = _tracker(ActivityKind.walk);
    expect(
      t.add(fixAt(northM: 0, timeMs: 0, accuracy: 50)),
      RouteFixVerdict.inaccurate,
    );
    expect(t.distanceMeters, 0);
    expect(t.snapshot().lastAccepted, isNull);
    expect(t.lastAccuracyMeters, 50);
    expect(t.lastFixAtMs, 0);
  });

  test('a fix with a non-increasing time is rejected', () {
    final t = _tracker(ActivityKind.walk);
    t.add(fixAt(northM: 0, timeMs: 5000));
    expect(t.add(fixAt(northM: 20, timeMs: 5000)), RouteFixVerdict.inaccurate);
  });

  test('five consistent fixes away from a bad first anchor re-anchor', () {
    final t = _tracker(ActivityKind.walk);
    t.add(fixAt(northM: 2000, timeMs: 0));
    for (final f in straightWalk(meters: 200, speedMps: 1.4, startMs: 1000)) {
      t.add(f);
    }
    expect(t.distanceMeters, closeTo(200, 15));
    final points = t.takeAccepted();
    expect(points.where((p) => p.startsSegment).length, 2);
  });

  test('no distance is counted across breakSegment', () {
    final t = _tracker(ActivityKind.walk);
    for (final f in straightWalk(meters: 100, speedMps: 1.4, startMs: 0)) {
      t.add(f);
    }
    t.takeAccepted();
    t.breakSegment();
    expect(t.add(fixAt(northM: 400, timeMs: 200000)), RouteFixVerdict.accepted);
    expect(t.distanceMeters, closeTo(100, 5));
    final points = t.takeAccepted();
    expect(points.last.startsSegment, isTrue);
    expect(points.length, 2); // the settled tail, then the new segment
  });

  test('restored snapshot keeps distance and starts a new segment', () {
    final first = _tracker(ActivityKind.walk);
    for (final f in straightWalk(meters: 50, speedMps: 1.4, startMs: 0)) {
      first.add(f);
    }
    final snap = first.snapshot();
    expect(snap.lastAccepted, isNotNull);
    final t = RouteTracker(
      RouteTuning.forKind(ActivityKind.walk),
      restored: snap,
    );
    expect(t.distanceMeters, snap.distanceMeters);
    t.add(fixAt(northM: 300, timeMs: 500000));
    expect(t.distanceMeters, snap.distanceMeters);
    expect(t.takeAccepted().single.startsSegment, isTrue);
  });

  test(
    'current speed is over the last 30 s and null when auto-paused or stale',
    () {
      final t = _tracker(ActivityKind.run);
      final run = trackLoop(
        laps: 1,
        speedMps: 3.5,
        accuracy: 5,
        noiseMeters: 0,
        seed: 5,
        startMs: 0,
      );
      for (final f in run) {
        t.add(f);
      }
      final last = run.last.timeMs;
      expect(t.currentSpeedMps(last), closeTo(3.5, 0.3));
      expect(t.currentSpeedMps(last + 11000), isNull);

      final still = _tracker(ActivityKind.run);
      final stand = standStill(
        seconds: 40,
        noiseMeters: 1,
        accuracy: 5,
        seed: 6,
        startMs: 0,
      );
      for (final f in stand) {
        still.add(f);
      }
      expect(still.autoPaused, isTrue);
      expect(still.currentSpeedMps(stand.last.timeMs), isNull);
    },
  );

  test('forKind rejects swim and sports', () {
    expect(() => RouteTuning.forKind(ActivityKind.swim), throwsArgumentError);
    expect(
      () => RouteTuning.forKind(ActivityKind.football),
      throwsArgumentError,
    );
  });

  test('forKind uses per-kind speed limits', () {
    expect(RouteTuning.forKind(ActivityKind.hike).maxSpeedMps, 4);
    expect(RouteTuning.forKind(ActivityKind.run).autoPauseBelowMps, 0.8);
    expect(RouteTuning.forKind(ActivityKind.cycle).maxSpeedMps, 30);
  });

  test('takeAccepted returns each accepted point once with segment flags', () {
    final t = _tracker(ActivityKind.walk);
    t.add(fixAt(northM: 0, timeMs: 0));
    t.add(fixAt(northM: 16, timeMs: 3000));
    t.add(fixAt(northM: 16.5, timeMs: 6000)); // jitter, not a point
    final first = t.takeAccepted();
    expect(first.length, 2);
    expect(first[0].startsSegment, isTrue);
    expect(first[1].startsSegment, isFalse);
    expect(t.takeAccepted(), isEmpty);
    t.breakSegment();
    t.add(fixAt(northM: 50, timeMs: 9000));
    final next = t.takeAccepted();
    expect(next.last.startsSegment, isTrue);
    expect(next.last.fix.timeMs, 9000);
  });

  test('settle counts the tail after the last accepted fix', () {
    final t = _tracker(ActivityKind.walk);
    for (final f in straightWalk(
      meters: 100,
      speedMps: 1.4,
      startMs: 0,
      accuracy: 10,
    )) {
      t.add(f);
    }
    final before = t.distanceMeters;
    t.takeAccepted();
    t.settle();
    expect(t.distanceMeters, greaterThan(before));
    expect(t.distanceMeters, closeTo(100, 4));
    expect(t.takeAccepted().length, 1);
    final after = t.distanceMeters;
    t.settle();
    expect(t.distanceMeters, after);
    expect(t.takeAccepted(), isEmpty);
  });

  test('settle does nothing while auto-paused', () {
    final t = _tracker(ActivityKind.walk);
    for (final f in standStill(
      seconds: 40,
      noiseMeters: 2,
      accuracy: 10,
      seed: 4,
      startMs: 0,
    )) {
      t.add(f);
    }
    expect(t.autoPaused, isTrue);
    final distance = t.distanceMeters;
    t.takeAccepted();
    t.settle();
    expect(t.distanceMeters, distance);
    expect(t.takeAccepted(), isEmpty);
  });

  test('breakSegment settles before breaking', () {
    final t = _tracker(ActivityKind.walk);
    for (final f in straightWalk(
      meters: 100,
      speedMps: 1.4,
      startMs: 0,
      accuracy: 10,
    )) {
      t.add(f);
    }
    t.breakSegment();
    expect(t.distanceMeters, closeTo(100, 4));
  });

  for (final kind in [ActivityKind.walk, ActivityKind.run]) {
    for (final accuracy in [5.0, 10.0]) {
      test('a 120 s stop counts as paused wherever it happens '
          '(${kind.wire}, accuracy $accuracy m)', () {
        final speed = kind == ActivityKind.run ? 2.5 : 1.4;
        for (final offset in [0.0, 0.7, 1.4, 2.1]) {
          final t = _tracker(kind);
          for (final f in straightWalk(
            meters: 100 + offset,
            speedMps: speed,
            startMs: 0,
            accuracy: accuracy,
          )) {
            t.add(f);
          }
          final standStart = t.lastFixAtMs! + 1000;
          for (final f in standStill(
            seconds: 120,
            noiseMeters: 0.7,
            accuracy: accuracy,
            seed: 11,
            startMs: standStart,
            northM: 100 + offset,
          )) {
            t.add(f);
          }
          for (final f in straightWalk(
            meters: 80,
            speedMps: speed,
            startMs: standStart + 120000,
            accuracy: accuracy,
            fromNorthM: 100 + offset,
          )) {
            t.add(f);
          }
          expect(t.autoPaused, isFalse, reason: 'offset $offset');
          expect(
            t.autoPausedMsAt(standStart + 400000),
            closeTo(120000, 5000),
            reason: 'offset $offset',
          );
        }
      });
    }
  }
}
