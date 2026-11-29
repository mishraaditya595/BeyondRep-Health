import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/activity_format.dart';
import 'package:flutter_test/flutter_test.dart';

ActivitySummary _a(ActivityKind kind, {int? meters, int? moving}) =>
    ActivitySummary(
      kind: kind,
      indoor: true,
      distanceMeters: meters,
      movingSeconds: moving,
    );

void main() {
  test('distance in kilometres, a dash when missing', () {
    expect(formatDistanceKm(5200), '5.20 km');
    expect(formatDistanceKm(10), '0.01 km');
    expect(formatDistanceKm(null), '—');
  });

  test('run and walk pace per kilometre', () {
    expect(
      formatPace(_a(ActivityKind.run, meters: 5000, moving: 1800)),
      '6:00 /km',
    );
    expect(
      formatPace(_a(ActivityKind.walk, meters: 4000, moving: 1500)),
      '6:15 /km',
    );
  });

  test('cycle speed, swim pace per 100 m', () {
    expect(
      formatPace(_a(ActivityKind.cycle, meters: 24000, moving: 3600)),
      '24.0 km/h',
    );
    expect(
      formatPace(_a(ActivityKind.swim, meters: 1500, moving: 1875)),
      '2:05 /100 m',
    );
  });

  test('no pace without a distance or moving time, none for sports', () {
    expect(formatPace(_a(ActivityKind.run, moving: 1800)), isNull);
    expect(formatPace(_a(ActivityKind.run, meters: 5000)), isNull);
    expect(formatPace(_a(ActivityKind.run, meters: 5000, moving: 0)), isNull);
    expect(
      formatPace(_a(ActivityKind.football, meters: 5000, moving: 1800)),
      isNull,
    );
  });

  test('typed kilometres to metres', () {
    expect(parseDistanceKm('5.2'), 5200);
    expect(parseDistanceKm('5,2'), 5200);
    expect(parseDistanceKm(' 0.01 '), 10);
    expect(parseDistanceKm('0.009'), isNull);
    expect(parseDistanceKm('1000'), 1000000);
    expect(parseDistanceKm(''), isNull);
    expect(parseDistanceKm('abc'), isNull);
    expect(parseDistanceKm('0'), isNull);
    expect(parseDistanceKm('1000.001'), isNull);
    expect(parseDistanceKm('-3'), isNull);
  });
}
