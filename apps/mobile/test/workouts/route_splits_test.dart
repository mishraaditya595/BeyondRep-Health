import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/route_splits.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:flutter_test/flutter_test.dart';

import 'route_track_fixtures.dart';

void main() {
  final run = RouteTuning.forKind(ActivityKind.run);

  test('a steady 2.5 km run gives two full splits and a 500 m one', () {
    final fixes = straightWalk(meters: 2500, speedMps: 2.5, startMs: 0);
    final splits = routeSplits([fixes], run);
    expect(splits.map((s) => s.number), [1, 2, 3]);
    expect(splits[0].distanceMeters, closeTo(1000, 0.5));
    expect(splits[0].movingMs, closeTo(400000, 1500));
    expect(splits[2].distanceMeters, closeTo(500, 2));
    expect(splits[2].movingMs, closeTo(200000, 1500));
  });

  test('a 120 s stop inside km 1 is not moving time', () {
    // 600 m, stand still 120 s (no stored fixes, as auto-pause stores none), 900 m more.
    final a = straightWalk(meters: 600, speedMps: 2.5, startMs: 0);
    final b = straightWalk(
      meters: 900,
      speedMps: 2.5,
      startMs: a.last.timeMs + 120000,
      fromNorthM: 600,
    );
    final splits = routeSplits([
      [...a, ...b.skip(1)],
    ], run);
    expect(splits.first.movingMs, lessThan(400000 + 10000));
  });

  test('nothing is counted across a segment break', () {
    final a = straightWalk(meters: 800, speedMps: 2.5, startMs: 0);
    final b = straightWalk(
      meters: 800,
      speedMps: 2.5,
      startMs: a.last.timeMs + 60000,
      fromNorthM: 1800,
    );
    final splits = routeSplits([a, b], run);
    final total = splits.fold<double>(0, (t, s) => t + s.distanceMeters);
    expect(total, closeTo(1600, 3));
  });

  test('a tail under 10 m is not its own split', () {
    final fixes = straightWalk(meters: 1005, speedMps: 2.5, startMs: 0);
    expect(routeSplits([fixes], run), hasLength(1));
  });

  test('splits add up to the tracker distance on a noisy 5-lap loop', () {
    final tracker = RouteTracker(run);
    for (final f in trackLoop(
      laps: 5,
      speedMps: 3,
      accuracy: 5,
      noiseMeters: 3,
      seed: 7,
      startMs: 0,
    )) {
      tracker.add(f);
    }
    tracker.settle();
    final segments = <List<RouteFix>>[];
    for (final p in tracker.takeAccepted()) {
      if (p.startsSegment || segments.isEmpty) segments.add([]);
      segments.last.add(p.fix);
    }
    final total = routeSplits(
      segments,
      run,
    ).fold<double>(0, (t, s) => t + s.distanceMeters);
    expect(total, closeTo(tracker.snapshot().distanceMeters, 1));
  });

  test('empty, single-fix and stationary routes give no splits', () {
    expect(routeSplits(const [], run), isEmpty);
    expect(
      routeSplits([
        [fixAt(northM: 0, timeMs: 0)],
      ], run),
      isEmpty,
    );
    // Stored fixes are the tracker's accepted ones, never raw jitter.
    final tracker = RouteTracker(run);
    for (final f in standStill(
      seconds: 60,
      noiseMeters: 2,
      accuracy: 5,
      seed: 1,
      startMs: 0,
    )) {
      tracker.add(f);
    }
    tracker.settle();
    final stored = [for (final p in tracker.takeAccepted()) p.fix];
    expect(routeSplits([stored], run), isEmpty);
  });

  test('a backwards timestamp never makes moving time negative', () {
    final fixes = straightWalk(meters: 2500, speedMps: 2.5, startMs: 0);
    final broken = [
      for (var i = 0; i < fixes.length; i++)
        i == 100
            ? RouteFix(
                latitude: fixes[i].latitude,
                longitude: fixes[i].longitude,
                timeMs: fixes[i].timeMs - 600000,
                accuracyMeters: fixes[i].accuracyMeters,
              )
            : fixes[i],
    ];
    final splits = routeSplits([broken], run);
    expect(splits, isNotEmpty);
    expect(splits.every((s) => s.movingMs >= 0), isTrue);
  });
}
