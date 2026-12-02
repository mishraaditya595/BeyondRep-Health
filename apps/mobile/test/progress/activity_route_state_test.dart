import 'dart:io';

import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/progress/activity_route_state.dart';
import 'package:beyondrep/features/workouts/data/activity_route_store.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../workouts/route_track_fixtures.dart';

const run = '00000000-0000-4000-8000-000000000a01';
final t0 = DateTime.utc(2026, 10, 25, 9);

void main() {
  late Directory directory;
  late Store store;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxActivityRouteStore routes;
  late ProviderContainer container;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-route-state-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    engine = ObjectBoxLiveWorkoutEngine(
      store,
      outbox: ObjectBoxWorkoutOutbox(store),
    );
    routes = ObjectBoxActivityRouteStore(store);
    container = ProviderContainer(
      overrides: [objectBoxStoreProvider.overrideWithValue(store)],
    );
  });

  tearDown(() {
    container.dispose();
    store.close();
    directory.deleteSync(recursive: true);
  });

  final args = (sessionUuid: run, kind: ActivityKind.run);

  void startRun() => engine.startActivity(
    sessionUuid: run,
    kind: ActivityKind.run,
    indoor: false,
    startedAtUtc: t0,
    originalOffsetMinutes: 330,
  );

  List<RoutePoint> points(int count) {
    final fixes = straightWalk(
      meters: 2500,
      speedMps: 2.5,
      startMs: t0.millisecondsSinceEpoch,
    ).take(count).toList();
    return [
      for (var i = 0; i < fixes.length; i++)
        RoutePoint(fixes[i], startsSegment: i == 0),
    ];
  }

  void append(List<RoutePoint> pts) => routes.appendCheckpoint(
    run,
    points: pts,
    snapshot: RouteTrackerSnapshot(
      distanceMeters: 2500,
      autoPausedMs: 0,
      lastAccepted: pts.last.fix,
    ),
  );

  test('reads the stored route and its splits', () {
    startRun();
    final pts = points(10000);
    append(pts);
    final view = container.read(activityRouteProvider(args))!;
    expect(view.pointCount, pts.length);
    expect(view.splits, hasLength(3));
  });

  test('pace is set for a fast then slow route, null for an even one', () {
    startRun();
    final t = t0.millisecondsSinceEpoch;
    final fast = straightWalk(meters: 1000, speedMps: 4, startMs: t);
    final slow = straightWalk(
      meters: 1000,
      speedMps: 2,
      startMs: fast.last.timeMs + 1000,
      fromNorthM: 1000,
    );
    final pts = [
      for (final f in [...fast, ...slow]) RoutePoint(f),
    ];
    append(pts);
    expect(container.read(activityRouteProvider(args))!.pace, isNotNull);
  });

  test('an even route has no pace', () {
    startRun();
    append(points(10000));
    expect(container.read(activityRouteProvider(args))!.pace, isNull);
  });

  test('a session without a route is null', () {
    startRun();
    expect(container.read(activityRouteProvider(args)), isNull);
  });

  test('one stored point is null', () {
    startRun();
    append(points(1));
    expect(container.read(activityRouteProvider(args)), isNull);
  });

  test('a route deleted with its workout reads null after invalidation', () {
    startRun();
    append(points(10000));
    expect(container.read(activityRouteProvider(args)), isNotNull);
    store.runInTransaction(
      TxMode.write,
      () => deleteActivityRouteInTransaction(store, run),
    );
    container.invalidate(activityRouteProvider(args));
    expect(container.read(activityRouteProvider(args)), isNull);
  });

  test('a kind without a route is null instead of throwing', () {
    final football = (sessionUuid: run, kind: ActivityKind.football);
    expect(container.read(activityRouteProvider(football)), isNull);
  });
}
