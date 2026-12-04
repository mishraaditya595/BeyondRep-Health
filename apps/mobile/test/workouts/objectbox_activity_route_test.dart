import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/features/workouts/data/activity_route_entities.dart';
import 'package:beyondrep/features/workouts/data/activity_route_store.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';

const run = '00000000-0000-4000-8000-000000000901';
final t0 = DateTime.utc(2026, 10, 25, 9);

RouteFix fix(double lat, double lon, int atMs, {double accuracy = 5}) =>
    RouteFix(
      latitude: lat,
      longitude: lon,
      timeMs: t0.millisecondsSinceEpoch + atMs,
      accuracyMeters: accuracy,
    );

RouteTrackerSnapshot snap(double meters, {int auto = 0, RouteFix? last}) =>
    RouteTrackerSnapshot(
      distanceMeters: meters,
      autoPausedMs: auto,
      lastAccepted: last,
    );

void main() {
  late Directory directory;
  late Store store;
  late ObjectBoxWorkoutOutbox outbox;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutRepository repository;
  late ObjectBoxActivityRouteStore routes;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-route-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    outbox = ObjectBoxWorkoutOutbox(store);
    engine = ObjectBoxLiveWorkoutEngine(store, outbox: outbox);
    repository = ObjectBoxWorkoutRepository(store);
    routes = ObjectBoxActivityRouteStore(store);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  WorkoutSessionRecord start({
    ActivityKind kind = ActivityKind.run,
    bool indoor = false,
  }) => engine.startActivity(
    sessionUuid: run,
    kind: kind,
    indoor: indoor,
    startedAtUtc: t0,
    originalOffsetMinutes: 330,
  );

  bool append(List<RoutePoint> points, RouteTrackerSnapshot snapshot) =>
      routes.appendCheckpoint(run, points: points, snapshot: snapshot);

  List<RoutePoint> twoPoints() => [
    RoutePoint(fix(12.9716, 77.5946, 0), startsSegment: true),
    RoutePoint(fix(12.9717, 77.5947, 5000)),
  ];

  test('route manifest offers the newest routes first', () {
    WorkoutSessionEntity outdoor(String id, int completedAtMs) =>
        WorkoutSessionEntity(
          uuid: id,
          name: 'Synthetic run',
          status: 'completed',
          origin: 'northstar_phone',
          startedAtMs: completedAtMs - 60000,
          completedAtMs: completedAtMs,
          originalOffsetMinutes: 0,
          updatedAtMs: completedAtMs,
          activityKind: 'run',
          activityIndoor: false,
        );
    final base = t0.millisecondsSinceEpoch;
    store.box<WorkoutSessionEntity>().putMany([
      // Uuid order is the reverse of time order.
      outdoor('00000000-0000-4000-8000-000000000a01', base + 3000000),
      outdoor('00000000-0000-4000-8000-000000000a02', base + 1000000),
      outdoor('00000000-0000-4000-8000-000000000a03', base + 2000000)
        ..deletedAtMs = base + 4000000,
    ]);
    expect(routes.routeManifest().map((s) => s.uuid), [
      '00000000-0000-4000-8000-000000000a03',
      '00000000-0000-4000-8000-000000000a01',
      '00000000-0000-4000-8000-000000000a02',
    ]);
  });

  test('deleted watch activities are listed newest deletion first', () {
    final base = t0.millisecondsSinceEpoch;
    WorkoutSessionEntity session(
      String id, {
      required String origin,
      String? kind = 'run',
      int? deletedAtMs,
    }) => WorkoutSessionEntity(
      uuid: id,
      name: 'Synthetic',
      status: 'completed',
      origin: origin,
      startedAtMs: base,
      completedAtMs: base + 60000,
      originalOffsetMinutes: 0,
      updatedAtMs: base + 60000,
      activityKind: kind,
      activityIndoor: kind == null ? null : false,
    )..deletedAtMs = deletedAtMs;
    store.box<WorkoutSessionEntity>().putMany([
      session(
        '00000000-0000-4000-8000-000000000b01',
        origin: 'beyondrep_watch',
        deletedAtMs: base + 1000,
      ),
      session(
        '00000000-0000-4000-8000-000000000b02',
        origin: 'beyondrep_watch',
        deletedAtMs: base + 3000,
      ),
      // Too old, phone origin or not deleted: left out. A tombstone without
      // activity fields (b05) is listed: real deletes clear them.
      session(
        '00000000-0000-4000-8000-000000000b03',
        origin: 'beyondrep_watch',
        deletedAtMs: base - 1,
      ),
      session(
        '00000000-0000-4000-8000-000000000b04',
        origin: 'northstar_phone',
        deletedAtMs: base + 2000,
      ),
      session(
        '00000000-0000-4000-8000-000000000b05',
        origin: 'beyondrep_watch',
        kind: null,
        deletedAtMs: base + 2000,
      ),
      session(
        '00000000-0000-4000-8000-000000000b06',
        origin: 'beyondrep_watch',
      ),
    ]);
    expect(routes.deletedWatchActivityIds(sinceMs: base), [
      '00000000-0000-4000-8000-000000000b02',
      '00000000-0000-4000-8000-000000000b05',
      '00000000-0000-4000-8000-000000000b01',
    ]);
    expect(routes.deletedWatchActivityIds(sinceMs: base, limit: 1), [
      '00000000-0000-4000-8000-000000000b02',
    ]);
  });

  test('a watch activity deleted through the outbox is listed', () {
    // The real delete clears the activity fields, so the list must not
    // depend on them.
    const id = '00000000-0000-4000-8000-000000000c01';
    final base = t0.millisecondsSinceEpoch;
    store.box<WorkoutSessionEntity>().put(
      WorkoutSessionEntity(
        uuid: id,
        name: 'Synthetic watch run',
        status: 'completed',
        origin: 'beyondrep_watch',
        startedAtMs: base,
        completedAtMs: base + 60000,
        originalOffsetMinutes: 0,
        updatedAtMs: base + 60000,
        activityKind: 'run',
        activityIndoor: false,
      ),
    );
    final revision = store
        .box<WorkoutSessionEntity>()
        .getAll()
        .singleWhere((s) => s.uuid == id)
        .revision;
    outbox.deleteCompletedWorkout(
      sessionUuid: id,
      expectedLocalRevision: revision,
      clock: () => DateTime.utc(2026, 10, 27),
    );
    expect(routes.deletedWatchActivityIds(sinceMs: base), [id]);
  });

  test('shared route packet preserves segments and rejects corruption', () {
    final fixture = jsonDecode(
      File('../../contracts/activity_route/v1/fixtures/route_packet.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final bytes = base64Decode(fixture['base64'] as String);
    final digest = fixture['sha256'] as String;
    final segments = ActivityRoutePacket.decode(
      bytes,
      sha256Hex: digest,
      maxElapsedDeciseconds: 600,
    );
    expect(segments.map((s) => s.length), [8, 4]);
    expect(segments.first, [100, -100, 0, 50, 200, -200, 10, 60]);
    expect(segments.last, [-300, 300, 500, 70]);
    expect(ActivityRoutePacket.encode(segments), bytes);
    expect(
      () => ActivityRoutePacket.decode(
        bytes,
        sha256Hex: digest,
        maxElapsedDeciseconds: 499,
      ),
      throwsFormatException,
    );
    expect(
      () => ActivityRoutePacket.decode(
        Uint8List.fromList([...bytes, 0]),
        sha256Hex: digest,
        maxElapsedDeciseconds: 600,
      ),
      throwsFormatException,
    );
    expect(
      () => ActivityRoutePacket.encode([
        Int32List.fromList([900000001, 0, 0, 50]),
      ]),
      throwsFormatException,
    );
  });

  test('codec round-trips within 1 cm, 100 ms and 0.1 m', () {
    final start = t0.millisecondsSinceEpoch;
    final fixes = [
      fix(12.97160123, 77.59460456, 0, accuracy: 4.9),
      fix(-33.8688197, 151.2092955, 123456, accuracy: 12.34),
      fix(0.0000001, -179.9999999, 3600000, accuracy: 0),
    ];
    final packed = RoutePointCodec.pack(fixes, start);
    expect(packed.length, 12);
    final back = RoutePointCodec.unpack(packed, start);
    for (var i = 0; i < fixes.length; i++) {
      expect((back[i].latitude - fixes[i].latitude).abs(), lessThan(1e-7));
      expect((back[i].longitude - fixes[i].longitude).abs(), lessThan(1e-7));
      expect((back[i].timeMs - fixes[i].timeMs).abs(), lessThan(100));
      expect(
        (back[i].accuracyMeters - fixes[i].accuracyMeters).abs(),
        lessThanOrEqualTo(0.1),
      );
    }
  });

  test(
    'append then readSnapshot returns distance, auto-pause and last fix',
    () {
      start();
      final last = fix(12.9717, 77.5947, 5000);
      expect(append(twoPoints(), snap(15.5, auto: 2000, last: last)), true);
      final read = routes.readSnapshot(run)!;
      expect(read.distanceMeters, 15.5);
      expect(read.autoPausedMs, 2000);
      expect(read.lastAccepted!.latitude, closeTo(12.9717, 1e-7));
      expect(read.lastAccepted!.longitude, closeTo(77.5947, 1e-7));
      expect(read.lastAccepted!.timeMs, last.timeMs);
      expect(read.lastAccepted!.accuracyMeters, closeTo(5, 0.1));
      expect(routes.readSnapshot('missing'), isNull);
    },
  );

  test('a header with no accepted fix reads back without a last fix', () {
    start();
    expect(append(const [], snap(0)), true);
    expect(routes.readSnapshot(run)!.lastAccepted, isNull);
  });

  test(
    'readSegments splits at startsSegment points in order across chunks',
    () {
      start();
      append([
        RoutePoint(fix(12.0, 77.0, 0), startsSegment: true),
        RoutePoint(fix(12.0001, 77.0, 1000)),
      ], snap(11));
      append([
        RoutePoint(fix(12.0002, 77.0, 2000)),
        RoutePoint(fix(12.5, 77.5, 9000), startsSegment: true),
        RoutePoint(fix(12.5001, 77.5, 10000)),
      ], snap(22));
      append([RoutePoint(fix(12.5002, 77.5, 11000))], snap(33));
      final segments = routes.readSegments(run);
      expect(segments.map((s) => s.length), [3, 3]);
      expect(segments[0].first.latitude, closeTo(12.0, 1e-7));
      expect(segments[1].first.latitude, closeTo(12.5, 1e-7));
      expect(segments[1].last.latitude, closeTo(12.5002, 1e-7));
      final chunks = store.box<ActivityRouteChunkEntity>().getAll()
        ..sort((a, b) => a.sequence.compareTo(b.sequence));
      expect(chunks.map((c) => c.sequence), [0, 1, 2, 3]);
      expect(chunks.map((c) => c.startsSegment), [true, false, true, false]);
      expect(store.box<ActivityRouteEntity>().getAll().single.chunkCount, 4);
      expect(routes.readSegments('missing'), isEmpty);
    },
  );

  test('a pause-length gap alone does not split a segment', () {
    start();
    append([RoutePoint(fix(12.0, 77.0, 0), startsSegment: true)], snap(0));
    append([RoutePoint(fix(12.0001, 77.0, 500000))], snap(11));
    expect(routes.readSegments(run), hasLength(1));
  });

  test('append is refused once the session is not in progress', () {
    final started = start();
    expect(append(twoPoints(), snap(10)), true);
    final finished = engine.finishActivity(
      run,
      expectedRevision: started.revision,
      finishedAtUtc: t0.add(const Duration(minutes: 30)),
    );
    final before = store.box<ActivityRouteEntity>().getAll().single;
    expect(append(twoPoints(), snap(99)), false);
    final after = store.box<ActivityRouteEntity>().getAll().single;
    expect(after.distanceMeters, before.distanceMeters);
    expect(after.chunkCount, before.chunkCount);
    expect(finished.status, WorkoutStatus.completed);
  });

  test('append is refused for an unknown, indoor or strength session', () {
    expect(append(twoPoints(), snap(10)), false);
    start(indoor: true);
    expect(append(twoPoints(), snap(10)), false);
    expect(store.box<ActivityRouteEntity>().count(), 0);
    expect(store.box<ActivityRouteChunkEntity>().count(), 0);
    store.box<WorkoutSessionEntity>().removeAll();
    store.box<WorkoutSessionStateEntity>().removeAll();
    engine.startWorkout(
      sessionUuid: run,
      quickName: 'Lift',
      startedAtUtc: t0,
      originalOffsetMinutes: 330,
    );
    expect(append(twoPoints(), snap(10)), false);
    expect(store.box<ActivityRouteEntity>().count(), 0);
  });

  test('append is accepted while paused and refused after discard', () {
    final started = start();
    final paused = engine.pauseWorkout(run, expectedRevision: started.revision);
    expect(append(twoPoints(), snap(10)), true);
    engine.discardWorkout(run, expectedRevision: paused.revision);
    expect(append(twoPoints(), snap(20)), false);
  });

  test(
    'finishing an outdoor run saves the GPS distance and subtracts auto-pause',
    () {
      final started = start();
      append(twoPoints(), snap(2412.6, auto: 60000));
      store.box<WorkoutSessionEntity>().put(
        store.box<WorkoutSessionEntity>().getAll().single
          ..activityPausedMs = 30000,
      );
      final finished = engine.finishActivity(
        run,
        expectedRevision: repository.getSession(run)!.revision,
        finishedAtUtc: t0.add(const Duration(minutes: 30)),
      );
      expect(started.revision, lessThan(finished.revision));
      final activity = finished.activity!;
      expect(activity.distanceMeters, 2413);
      expect(activity.distanceSource, DistanceSource.gps);
      expect(activity.movingSeconds, 1710);
      final payload = jsonDecode(
        outbox.pending().single.payloadJson,
      ) as Map<String, dynamic>;
      final a = payload['activity'] as Map<String, dynamic>;
      expect(a['distance_meters'], 2413);
      expect(a['distance_source'], 'gps');
      expect(a['indoor'], false);
      expect(a['moving_seconds'], 1710);
    },
  );

  test('a typed distance overrides the GPS distance', () {
    final started = start();
    append(twoPoints(), snap(2412.6, auto: 60000));
    final finished = engine.finishActivity(
      run,
      expectedRevision: started.revision,
      finishedAtUtc: t0.add(const Duration(minutes: 30)),
      distanceMeters: 5000,
    );
    expect(finished.activity!.distanceMeters, 5000);
    expect(finished.activity!.distanceSource, DistanceSource.typed);
    expect(finished.activity!.movingSeconds, 1740);
  });

  test('GPS distance is capped at the maximum', () {
    final started = start();
    append(twoPoints(), snap(maxActivityDistanceMeters + 5000.0));
    final finished = engine.finishActivity(
      run,
      expectedRevision: started.revision,
      finishedAtUtc: t0.add(const Duration(minutes: 30)),
    );
    expect(finished.activity!.distanceMeters, maxActivityDistanceMeters);
  });

  test('moving time is floored at zero', () {
    final started = start();
    append(twoPoints(), snap(10, auto: 3600000));
    final finished = engine.finishActivity(
      run,
      expectedRevision: started.revision,
      finishedAtUtc: t0.add(const Duration(minutes: 30)),
    );
    expect(finished.activity!.movingSeconds, 0);
  });

  test('an outdoor run with no accepted fix saves no distance', () {
    final started = start();
    final finished = engine.finishActivity(
      run,
      expectedRevision: started.revision,
      finishedAtUtc: t0.add(const Duration(minutes: 30)),
    );
    expect(finished.activity!.distanceMeters, isNull);
    expect(finished.activity!.distanceSource, isNull);
    expect(finished.activity!.movingSeconds, 1800);
  });

  test('a route under 1 m saves no distance', () {
    final started = start();
    append(twoPoints(), snap(0.4));
    final finished = engine.finishActivity(
      run,
      expectedRevision: started.revision,
      finishedAtUtc: t0.add(const Duration(minutes: 30)),
    );
    expect(finished.activity!.distanceMeters, isNull);
    expect(finished.activity!.distanceSource, isNull);
  });

  test('an indoor activity ignores any route header and subtracts nothing', () {
    final started = start(indoor: true);
    store.box<ActivityRouteEntity>().put(
      ActivityRouteEntity(
        sessionUuid: run,
        distanceMeters: 900,
        autoPausedMs: 60000,
        updatedAtMs: 1,
      ),
    );
    final finished = engine.finishActivity(
      run,
      expectedRevision: started.revision,
      finishedAtUtc: t0.add(const Duration(minutes: 30)),
    );
    expect(finished.activity!.distanceMeters, isNull);
    expect(finished.activity!.movingSeconds, 1800);
  });

  test('discarding an outdoor activity deletes its route', () {
    final started = start();
    append(twoPoints(), snap(10));
    engine.discardWorkout(run, expectedRevision: started.revision);
    expect(store.box<ActivityRouteEntity>().count(), 0);
    expect(store.box<ActivityRouteChunkEntity>().count(), 0);
  });

  test('deleting a completed outdoor activity deletes its route', () {
    final started = start();
    append(twoPoints(), snap(100));
    final finished = engine.finishActivity(
      run,
      expectedRevision: started.revision,
      finishedAtUtc: t0.add(const Duration(minutes: 30)),
    );
    expect(store.box<ActivityRouteEntity>().count(), 1);
    outbox.deleteCompletedWorkout(
      sessionUuid: run,
      expectedLocalRevision: finished.revision,
      clock: () => DateTime.utc(2026, 10, 27),
    );
    expect(store.box<ActivityRouteEntity>().count(), 0);
    expect(store.box<ActivityRouteChunkEntity>().count(), 0);
  });

  test('the route is never in the outbox payload', () {
    final started = start();
    append(twoPoints(), snap(100));
    engine.finishActivity(
      run,
      expectedRevision: started.revision,
      finishedAtUtc: t0.add(const Duration(minutes: 30)),
    );
    final json = outbox.pending().single.payloadJson;
    for (final word in ['lat', 'lon', 'point', 'route', 'chunk', '12.97']) {
      expect(json.contains(word), false, reason: word);
    }
  });
}
