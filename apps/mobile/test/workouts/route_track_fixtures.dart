import 'dart:math';

import 'package:beyondrep/features/workouts/domain/route_tracking.dart';

const _originLat = 51.5;
const _metersPerDegreeLat = 111195.08;
final _metersPerDegreeLon = _metersPerDegreeLat * cos(_originLat * pi / 180);

RouteFix _fix(double northM, double eastM, int timeMs, double accuracy) {
  return RouteFix(
    latitude: _originLat + northM / _metersPerDegreeLat,
    longitude: eastM / _metersPerDegreeLon,
    timeMs: timeMs,
    accuracyMeters: accuracy,
  );
}

/// Time-correlated error like a real GPS: an AR(1) walk with uniform
/// innovations, so successive fixes drift together instead of zig-zagging.
class _Noise {
  _Noise(this.meters, int seed) : _random = Random(seed);
  final double meters;
  final Random _random;
  double _n = 0;
  double _e = 0;

  (double, double) next() {
    if (meters == 0) return (0, 0);
    const phi = 0.9;
    double step(double v) =>
        phi * v + (_random.nextDouble() * 2 - 1) * meters * 0.5;
    _n = step(_n);
    _e = step(_e);
    return (_n, _e);
  }
}

/// Position on a 400 m track (two 100 m straights, two semicircles of radius
/// 100 / pi) after `s` metres, as (north, east) metres from the start.
(double, double) _trackPosition(double s) {
  const r = 100 / pi;
  final m = s % 400;
  if (m < 100) return (0, m);
  if (m < 200) {
    final a = (m - 100) / r - pi / 2;
    return (r + r * sin(a), 100 + r * cos(a));
  }
  if (m < 300) return (2 * r, 100 - (m - 200));
  final a = (m - 300) / r + pi / 2;
  return (r + r * sin(a), r * cos(a));
}

/// One fix per second around a 400 m track.
List<RouteFix> trackLoop({
  required int laps,
  required double speedMps,
  required double accuracy,
  required double noiseMeters,
  required int seed,
  required int startMs,
}) {
  final noise = _Noise(noiseMeters, seed);
  final seconds = (laps * 400 / speedMps).round();
  return [
    for (var i = 0; i <= seconds; i++)
      () {
        final (n, e) = _trackPosition(speedMps * i);
        final (dn, de) = noise.next();
        return _fix(n + dn, e + de, startMs + i * 1000, accuracy);
      }(),
  ];
}

/// One fix per second at the origin with only GPS error.
List<RouteFix> standStill({
  required int seconds,
  required double noiseMeters,
  required double accuracy,
  required int seed,
  required int startMs,
  double northM = 0,
}) {
  final noise = _Noise(noiseMeters, seed);
  return [
    for (var i = 0; i < seconds; i++)
      () {
        final (dn, de) = noise.next();
        return _fix(northM + dn, de, startMs + i * 1000, accuracy);
      }(),
  ];
}

/// One fix per second walking north from the origin; no fixes arrive from
/// `gapFromSecond` for `gapSeconds` (a tunnel).
List<RouteFix> straightWalk({
  required double meters,
  required double speedMps,
  int gapFromSecond = -1,
  int gapSeconds = 0,
  required int startMs,
  double accuracy = 5,
  double fromNorthM = 0,
}) {
  final seconds = (meters / speedMps).ceil();
  return [
    for (var i = 0; i <= seconds; i++)
      if (i < gapFromSecond || i >= gapFromSecond + gapSeconds)
        _fix(
          fromNorthM + min(meters, speedMps * i),
          0,
          startMs + i * 1000,
          accuracy,
        ),
  ];
}

/// A single fix `northM` metres north of the origin.
RouteFix fixAt({
  required double northM,
  required int timeMs,
  double accuracy = 5,
}) => _fix(northM, 0, timeMs, accuracy);
