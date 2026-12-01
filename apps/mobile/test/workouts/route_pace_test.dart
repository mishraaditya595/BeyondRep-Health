import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/route_pace.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:flutter_test/flutter_test.dart';

/// Metres per degree of latitude on the haversine sphere.
const _metersPerDegree = 111194.9266;

/// A straight north-going segment: one fix every 10 m, one entry of
/// [metresPerSecond] per 10 m step.
List<RouteFix> seg(
  List<double> metresPerSecond, {
  double fromNorthM = 0,
  int startMs = 0,
}) {
  RouteFix fix(double north, double ms) => RouteFix(
    latitude: north / _metersPerDegree,
    longitude: 0,
    timeMs: ms.round(),
    accuracyMeters: 5,
  );
  var north = fromNorthM;
  var ms = startMs.toDouble();
  final fixes = [fix(north, ms)];
  for (final speed in metresPerSecond) {
    north += 10;
    ms += 10 / speed * 1000;
    fixes.add(fix(north, ms));
  }
  return fixes;
}

/// [meters] at a constant [mps], as per-step speeds for [seg].
List<double> leg(double meters, double mps) =>
    List.filled((meters / 10).round(), mps);

double _north(RouteFix f) => f.latitude * _metersPerDegree;

void main() {
  final run = RouteTuning.forKind(ActivityKind.run);
  final fastSlow = [...leg(1000, 4), ...leg(1000, 2)];

  test('even pace gives no colouring', () {
    expect(routePace([seg(leg(2000, 3))], run), isNull);
  });

  test('fast then slow splits green to orange', () {
    final pace = routePace([seg(fastSlow)], run);
    expect(pace, isNotNull);
    final ts = pace!.chunks.map((c) => c.t!).toList();
    expect(ts.first, 0);
    expect(ts.last, 1);
    for (var i = 1; i < ts.length; i++) {
      expect(ts[i], greaterThanOrEqualTo(ts[i - 1]));
    }
    for (final t in ts) {
      expect((t * 11).roundToDouble(), closeTo(t * 11, 1e-9));
    }
    for (final c in pace.chunks) {
      expect(c.points.length, greaterThanOrEqualTo(2));
    }
  });

  test('under 400 m gives no colouring', () {
    final route = seg([...leg(200, 4), ...leg(190, 2)]);
    expect(routePace([route], run), isNull);
  });

  test('decreasing timestamps give no colouring', () {
    final route = seg(fastSlow);
    final f = route[100];
    route[100] = RouteFix(
      latitude: f.latitude,
      longitude: f.longitude,
      timeMs: route[99].timeMs - 1000,
      accuracyMeters: f.accuracyMeters,
    );
    expect(routePace([route], run), isNull);
  });

  test('no time passing gives no colouring', () {
    final route = [
      for (final f in seg(fastSlow))
        RouteFix(
          latitude: f.latitude,
          longitude: f.longitude,
          timeMs: 5000,
          accuracyMeters: f.accuracyMeters,
        ),
    ];
    expect(routePace([route], run), isNull);
  });

  test('gaps are never bridged', () {
    final a = seg(fastSlow);
    final b = seg(fastSlow, fromNorthM: 5000, startMs: 2000000);
    final pace = routePace([a, b], run)!;
    for (final c in pace.chunks) {
      final inA = c.points.every((p) => _north(p) <= 2000.5);
      final inB = c.points.every((p) => _north(p) >= 4999.5);
      expect(inA || inB, isTrue);
    }
    final firstOfB = pace.chunks.firstWhere(
      (c) => _north(c.points.first) >= 4999.5,
    );
    expect(firstOfB.points.first.latitude, b.first.latitude);
    expect(firstOfB.points.first.longitude, b.first.longitude);
    expect(firstOfB.points.first.timeMs, b.first.timeMs);
  });

  test('single-fix segment adds no chunk', () {
    final lone = seg([], fromNorthM: 5000, startMs: 2000000);
    expect(lone.length, 1);
    final pace = routePace([seg(fastSlow), lone], run);
    expect(pace, isNotNull);
    for (final c in pace!.chunks) {
      expect(c.points.length, greaterThanOrEqualTo(2));
      expect(c.points.every((p) => _north(p) <= 2000.5), isTrue);
    }
  });

  test('short segment uses its own average', () {
    // 80 m, fast then slow: a window clipped to the segment would give each
    // of its three chunks a different pace.
    final a = seg(leg(1000, 4));
    final b = seg(
      [...leg(40, 4), ...leg(40, 1.5)],
      fromNorthM: 3000,
      startMs: 1000000,
    );
    final c = seg(leg(1000, 2), fromNorthM: 6000, startMs: 2000000);
    final pace = routePace([a, b, c], run)!;
    final mine = pace.chunks.where((k) {
      final n = _north(k.points.first);
      return n >= 2999.5 && n <= 3081;
    }).toList();
    expect(mine.length, 1);
    expect(mine.single.t, isNotNull);
    expect(mine.single.t, greaterThan(0));
    expect(mine.single.t, lessThan(1));
  });

  test('zero-distance steps are skipped', () {
    final route = seg(fastSlow);
    final withDuplicates = [
      for (var i = 0; i < route.length; i++) ...[
        route[i],
        if (i % 7 == 3)
          RouteFix(
            latitude: route[i].latitude,
            longitude: route[i].longitude,
            timeMs: route[i].timeMs + 500,
            accuracyMeters: 5,
          ),
      ],
    ];
    final pace = routePace([withDuplicates], run);
    expect(pace, isNotNull);
    for (final c in pace!.chunks) {
      expect(c.t, isNotNull);
      expect(c.t!.isFinite, isTrue);
    }
  });

  test('GPS jump stays finite', () {
    // 4 km fast, one 200 m step in 1 s, 1 km fast, 5 km slow.
    final a = seg(leg(4000, 4));
    final b = seg(
      [...leg(1000, 4), ...leg(5000, 2)],
      fromNorthM: 4200,
      startMs: a.last.timeMs + 1000,
    );
    final pace = routePace([
      [...a, ...b],
    ], run);
    expect(pace, isNotNull);
    for (final c in pace!.chunks) {
      if (c.t != null) {
        expect(c.t!.isFinite, isTrue);
        expect(c.t, inInclusiveRange(0, 1));
      }
    }
    expect(pace.chunks.first.t, 0);
    expect(pace.chunks.last.t, 1);
  });

  test('auto-pause stop is not slow', () {
    // 500 m fast, 10 minutes standing at the same place, 500 m fast, 1 km slow.
    final a = seg(leg(500, 4));
    final b = seg(
      [...leg(500, 4), ...leg(1000, 2)],
      fromNorthM: 500,
      startMs: a.last.timeMs + 600000,
    );
    final route = [...a, ...b];
    final pace = routePace([route], run)!;
    final around = pace.chunks.where((c) {
      return c.points.any((p) => _north(p) >= 400 && _north(p) <= 600);
    }).toList();
    expect(around, isNotEmpty);
    for (final c in around) {
      expect(c.t, 0);
    }
  });

  test('a long stop over a tiny step is capped, not slow', () {
    // 500 m fast, then 1 m covered over 10 minutes, 500 m fast, 1 km slow.
    final a = seg(leg(500, 4));
    final b = seg(
      [...leg(500, 4), ...leg(1000, 2)],
      fromNorthM: 501,
      startMs: a.last.timeMs + 600000,
    );
    final pace = routePace([
      [...a, ...b],
    ], run)!;
    final around = pace.chunks.where((c) {
      return c.points.any((p) => _north(p) >= 400 && _north(p) <= 600);
    }).toList();
    expect(around, isNotEmpty);
    for (final c in around) {
      expect(c.t, 0);
    }
  });

  test('many short segments never exceed 400 chunks', () {
    List<List<RouteFix>> pieces(int count) => [
      for (var i = 0; i < count; i++)
        seg(
          leg(50, i.isEven ? 4 : 2),
          fromNorthM: i * 100.0,
          startMs: i * 100000,
        ),
    ];
    final few = routePace(pieces(300), run);
    expect(few, isNotNull);
    expect(few!.chunks.length, lessThanOrEqualTo(400));
    // Every segment needs a chunk of its own, so 600 cannot fit: no colouring.
    final many = routePace(pieces(600), run);
    expect(many == null || many.chunks.length <= 400, isTrue);
  });

  test('long route is capped at 400 chunks', () {
    final speeds = <double>[];
    for (var i = 0; i < 100; i++) {
      speeds.addAll(leg(500, i.isEven ? 4 : 2));
    }
    final pace = routePace([seg(speeds)], run);
    expect(pace, isNotNull);
    expect(pace!.chunks.length, lessThanOrEqualTo(400));
  });

  test('neighbouring chunks in one step merge', () {
    final pace = routePace([seg(fastSlow)], run)!;
    for (var i = 1; i < pace.chunks.length; i++) {
      expect(pace.chunks[i].t, isNot(pace.chunks[i - 1].t));
    }
  });
}
