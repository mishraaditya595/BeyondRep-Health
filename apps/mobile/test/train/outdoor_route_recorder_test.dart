import 'dart:async';
import 'dart:io';

import 'package:beyondrep/app/beyondrep_app.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/today/today_page.dart';
import 'package:beyondrep/features/train/outdoor_route_recorder.dart';
import 'package:beyondrep/features/workouts/data/activity_route_store.dart';
import 'package:beyondrep/features/workouts/data/location_feed.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_health_overview.dart';

const _session = '00000000-0000-4000-8000-000000000c01';
final _t0 = DateTime.utc(2026, 11, 29, 7);
const _metersPerDegreeLat = 111195.08;

/// A synthetic fix [northM] metres north of an arbitrary origin, [seconds]
/// after the session start.
RouteFix _at(double northM, int seconds, {double accuracy = 5}) => RouteFix(
  latitude: 10 + northM / _metersPerDegreeLat,
  longitude: 76,
  timeMs: _t0.millisecondsSinceEpoch + seconds * 1000,
  accuracyMeters: accuracy,
);

class _FakeFeed implements LocationFeed {
  StreamController<RouteFix>? controller;
  int subscriptions = 0;
  final kinds = <ActivityKind>[];

  bool get listening => controller?.hasListener ?? false;

  @override
  Stream<RouteFix> fixes(ActivityKind kind) {
    kinds.add(kind);
    subscriptions++;
    controller = StreamController<RouteFix>();
    return controller!.stream;
  }
}

/// The real store, except that a checkpoint write can be made to throw.
class _FlakyRouteStore extends ObjectBoxActivityRouteStore {
  _FlakyRouteStore(super.store);
  bool fail = false;

  @override
  bool appendCheckpoint(
    String sessionUuid, {
    required List<RoutePoint> points,
    required RouteTrackerSnapshot snapshot,
  }) {
    if (fail) throw StateError('disk full');
    return super.appendCheckpoint(
      sessionUuid,
      points: points,
      snapshot: snapshot,
    );
  }
}

class _Harness {
  _Harness(this.tester);
  final WidgetTester tester;
  late Directory directory;
  late Store store;
  late ObjectBoxLiveWorkoutEngine engine;
  late _FlakyRouteStore routes;
  final feed = _FakeFeed();
  DateTime now = _t0;
  ProviderContainer? _container;

  ProviderContainer get container => _container!;

  void open() {
    directory = Directory.systemTemp.createTempSync('beyondrep-recorder-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    engine = ObjectBoxLiveWorkoutEngine(
      store,
      outbox: ObjectBoxWorkoutOutbox(store),
    );
    routes = _FlakyRouteStore(store);
  }

  /// A container like the app's, with the recorder listened to (as the
  /// session page and Train do).
  void attach() {
    _container = ProviderContainer(
      overrides: [
        objectBoxStoreProvider.overrideWithValue(store),
        workoutClockProvider.overrideWith(
          (ref) =>
              () => now,
        ),
        locationFeedProvider.overrideWithValue(feed),
        activityRouteStoreProvider.overrideWithValue(routes),
      ],
    );
    container.listen(outdoorRecorderProvider, (_, _) {});
  }

  void detach() {
    _container?.dispose();
    _container = null;
  }

  void close() {
    detach();
    store.close();
    directory.deleteSync(recursive: true);
  }

  WorkoutSessionRecord startOutdoor({ActivityKind kind = ActivityKind.run}) =>
      engine.startActivity(
        sessionUuid: _session,
        kind: kind,
        indoor: false,
        startedAtUtc: _t0,
        originalOffsetMinutes: 330,
      );

  OutdoorLiveState? get live => container.read(outdoorRecorderProvider);
  OutdoorRouteRecorder get recorder =>
      container.read(outdoorRecorderProvider.notifier);
  WorkoutSessionRecord get session =>
      container.read(activeWorkoutProvider).value!.session;
  WorkoutActions get actions => container.read(workoutActionsProvider);

  /// What a screen does after an acknowledged local commit.
  Future<void> reload() async {
    container.invalidate(activeWorkoutProvider);
    container.read(activeWorkoutProvider);
    await tester.pump();
  }

  Future<void> deliver(RouteFix fix) async {
    feed.controller!.add(fix);
    await tester.pump();
  }

  Future<void> wait(Duration d) async {
    now = now.add(d);
    await tester.pump(d);
  }

  int storedPoints() =>
      [for (final s in routes.readSegments(_session)) ...s].length;
}

void main() {
  late _Harness h;

  Future<void> setUpHarness(WidgetTester tester) async {
    h = _Harness(tester)..open();
  }

  testWidgets('records only while an outdoor activity is in progress', (
    tester,
  ) async {
    await setUpHarness(tester);
    final indoor = h.engine.startActivity(
      sessionUuid: _session,
      kind: ActivityKind.walk,
      indoor: true,
      startedAtUtc: _t0,
      originalOffsetMinutes: 330,
    );
    h.attach();
    await tester.pump();
    expect(h.feed.subscriptions, 0);
    expect(h.live, isNull);

    h.engine.discardWorkout(_session, expectedRevision: indoor.revision);
    h.engine.startWorkout(
      sessionUuid: '00000000-0000-4000-8000-000000000c02',
      quickName: 'Strength',
      startedAtUtc: _t0,
      originalOffsetMinutes: 330,
    );
    await h.reload();
    expect(h.feed.subscriptions, 0);
    expect(h.live, isNull);
    h.close();
  });

  testWidgets('checkpoints every 15 s and every 20 points', (tester) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    expect(h.feed.subscriptions, 1);
    expect(h.feed.kinds, [ActivityKind.run]);

    for (var i = 0; i < 19; i++) {
      await h.deliver(_at(33.0 * i, 1 + 11 * i));
    }
    expect(h.storedPoints(), 0);
    await h.deliver(_at(33.0 * 19, 1 + 11 * 19));
    expect(h.storedPoints(), 20);
    expect(h.routes.readSnapshot(_session)!.distanceMeters, closeTo(627, 0.5));

    await h.deliver(_at(33.0 * 20, 1 + 11 * 20));
    expect(h.storedPoints(), 20);
    await h.wait(const Duration(seconds: 15));
    expect(h.storedPoints(), 21);
    expect(h.routes.readSnapshot(_session)!.distanceMeters, closeTo(660, 0.5));
    h.close();
  });

  testWidgets(
    'state shows waiting, then good with distance, then weak after 10 s of silence',
    (tester) async {
      await setUpHarness(tester);
      h.startOutdoor();
      h.attach();
      await tester.pump();
      expect(h.live!.signal, GpsSignal.waiting);
      expect(h.live!.distanceMeters, isNull);
      expect(h.live!.autoPaused, isFalse);

      await h.deliver(_at(0, 1));
      expect(h.live!.signal, GpsSignal.good);
      expect(h.live!.distanceMeters, 0);
      await h.wait(const Duration(seconds: 2));
      await h.deliver(_at(33, 12));
      expect(h.live!.distanceMeters, 33);

      await h.wait(const Duration(seconds: 9));
      expect(h.live!.signal, GpsSignal.good);
      await h.wait(const Duration(seconds: 2));
      expect(h.live!.signal, GpsSignal.weak);

      await h.deliver(_at(66, 23));
      expect(h.live!.signal, GpsSignal.good);
      await h.deliver(_at(99, 34, accuracy: 60));
      expect(h.live!.signal, GpsSignal.weak);
      expect(h.live!.distanceMeters, 66);
      h.close();
    },
  );

  testWidgets('manual pause stops the feed and resume starts a new segment', (
    tester,
  ) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.deliver(_at(0, 1));
    await h.deliver(_at(33, 12));

    h.actions.pause(h.session);
    await h.reload();
    expect(h.feed.listening, isFalse);
    expect(h.storedPoints(), 2);
    expect(h.live!.distanceMeters, 33);

    h.actions.resume(h.session);
    await h.reload();
    expect(h.feed.subscriptions, 2);
    expect(h.feed.listening, isTrue);
    // 200 m in 60 s is plausible, but nothing joins it across the pause.
    await h.deliver(_at(233, 72));
    expect(h.live!.distanceMeters, 33);
    await h.deliver(_at(266, 83));
    expect(h.live!.distanceMeters, 66);
    await h.recorder.flush();
    expect(h.routes.readSegments(_session), hasLength(2));
    h.close();
  });

  testWidgets('recorder restores after restart with a segment break', (
    tester,
  ) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.deliver(_at(0, 1));
    await h.deliver(_at(1000, 101));
    expect(h.live!.distanceMeters, 1000);
    await h.recorder.flush();
    h.detach();
    expect(h.feed.listening, isFalse);

    h.attach();
    await tester.pump();
    expect(h.feed.subscriptions, 2);
    expect(h.live!.distanceMeters, 1000);
    expect(h.live!.signal, GpsSignal.waiting);
    // 400 m in 100 s would count if it were joined to the old fix.
    await h.deliver(_at(1400, 201));
    expect(h.live!.distanceMeters, 1000);
    await h.deliver(_at(1433, 212));
    expect(h.live!.distanceMeters, 1033);
    await h.recorder.flush();
    expect(h.routes.readSegments(_session), hasLength(2));
    expect(h.routes.readSnapshot(_session)!.distanceMeters, closeTo(1033, 1));
    h.close();
  });

  testWidgets('hold drops fixes after the finish tap', (tester) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.deliver(_at(0, 1));
    await h.deliver(_at(33, 12));
    // Stamped after the tap but delivered before hold runs.
    await h.deliver(_at(66, 23));
    expect(h.live!.distanceMeters, 66);

    await h.recorder.hold(_t0.add(const Duration(seconds: 20)));
    expect(h.live!.distanceMeters, 33);
    await h.deliver(_at(99, 34));
    expect(h.live!.distanceMeters, 33);
    expect(h.routes.readSnapshot(_session)!.distanceMeters, closeTo(33, 0.5));
    expect(h.storedPoints(), 2);
    h.close();
  });

  testWidgets(
    'hold settles the tail when only a late jitter fix follows the tap',
    (tester) async {
      await setUpHarness(tester);
      h.startOutdoor(kind: ActivityKind.walk);
      h.attach();
      await tester.pump();
      await h.deliver(_at(0, 1));
      await h.deliver(_at(20, 20));
      final before = h.live!.distanceMeters!;
      // Stamped after the tap, too small to be a point of its own.
      await h.deliver(_at(26, 28));
      expect(h.live!.distanceMeters, before);

      await h.recorder.hold(_t0.add(const Duration(seconds: 25)));
      expect(h.live!.distanceMeters, greaterThan(before));
      expect(
        h.routes.readSnapshot(_session)!.distanceMeters,
        closeTo(h.live!.distanceMeters!, 0.5),
      );
      h.close();
    },
  );

  testWidgets('a cached fix from before the start is ignored', (tester) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    // Delivered at the start, stamped 20 minutes earlier and 5 km away.
    await h.deliver(_at(5000, -1200));
    expect(h.live!.distanceMeters, isNull);
    expect(h.live!.signal, GpsSignal.waiting);
    await h.deliver(_at(0, 1));
    await h.deliver(_at(33, 12));
    expect(h.live!.distanceMeters, 33);
    h.close();
  });

  testWidgets('a fix older than 10 s on arrival is ignored', (tester) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.wait(const Duration(seconds: 60));
    await h.deliver(_at(5000, 20));
    expect(h.live!.distanceMeters, isNull);
    await h.deliver(_at(0, 55));
    await h.deliver(_at(33, 60));
    expect(h.live!.distanceMeters, closeTo(17, 1));
    h.close();
  });

  testWidgets('disposing the container cancels the feed subscription', (
    tester,
  ) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    expect(h.feed.listening, isTrue);
    h.detach();
    expect(h.feed.listening, isFalse);
    h.close();
  });

  testWidgets('a hold whose checkpoint throws is released', (tester) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.deliver(_at(0, 1));
    await h.deliver(_at(33, 12));
    h.routes.fail = true;
    await expectLater(
      h.recorder.hold(_t0.add(const Duration(seconds: 13))),
      throwsStateError,
    );
    h.routes.fail = false;
    // Not held: fixes count again, from a new segment.
    await h.deliver(_at(233, 73));
    await h.deliver(_at(266, 84));
    expect(h.live!.distanceMeters, 66);
    h.close();
  });

  testWidgets('release after cancel resumes without bridging', (tester) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.deliver(_at(0, 1));
    await h.deliver(_at(33, 12));
    await h.recorder.hold(_t0.add(const Duration(seconds: 13)));
    await h.deliver(_at(66, 23));
    expect(h.live!.distanceMeters, 33);

    h.recorder.release();
    expect(h.feed.listening, isTrue);
    await h.deliver(_at(233, 73));
    expect(h.live!.distanceMeters, 33);
    await h.deliver(_at(266, 84));
    expect(h.live!.distanceMeters, 66);
    await h.recorder.flush();
    expect(h.routes.readSegments(_session), hasLength(2));
    h.close();
  });

  testWidgets('feed error marks unavailable and retries on resume', (
    tester,
  ) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.deliver(_at(0, 1));
    expect(h.live!.signal, GpsSignal.good);

    h.feed.controller!.addError(StateError('location off'));
    await tester.pump();
    expect(h.live!.signal, GpsSignal.unavailable);
    expect(h.feed.listening, isFalse);
    expect(h.live!.distanceMeters, 0);

    // Backgrounded and brought back, one step at a time as on a phone.
    for (final step in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(step);
    }
    await tester.pump();
    expect(h.feed.subscriptions, 1);
    for (final step in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(step);
    }
    await tester.pump();
    expect(h.feed.subscriptions, 2);
    expect(h.feed.listening, isTrue);
    expect(h.live!.signal, isNot(GpsSignal.unavailable));
    await h.deliver(_at(33, 12));
    expect(h.live!.signal, GpsSignal.good);
    h.close();
  });

  testWidgets('feed ending while recording marks unavailable and retries', (
    tester,
  ) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.deliver(_at(0, 1));
    expect(h.live!.signal, GpsSignal.good);

    await h.feed.controller!.close();
    await tester.pump();
    expect(h.live!.signal, GpsSignal.unavailable);
    expect(h.live!.distanceMeters, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(h.feed.subscriptions, 2);
    expect(h.feed.listening, isTrue);
    await h.deliver(_at(33, 12));
    expect(h.live!.signal, GpsSignal.good);
    expect(h.live!.distanceMeters, 33);
    h.close();
  });

  testWidgets('restart with no route header starts fresh', (tester) async {
    await setUpHarness(tester);
    h.startOutdoor();
    // The app died before the first checkpoint: no header was written.
    expect(h.routes.readSnapshot(_session), isNull);
    h.attach();
    await tester.pump();
    expect(h.feed.subscriptions, 1);
    expect(h.live!.signal, GpsSignal.waiting);
    expect(h.live!.distanceMeters, isNull);
    expect(h.live!.autoPausedMs, 0);

    await h.deliver(_at(0, 1));
    expect(h.live!.distanceMeters, 0);
    await h.deliver(_at(33, 12));
    expect(h.live!.distanceMeters, 33);
    h.close();
  });

  testWidgets('the signed-in app records a restored activity on Today', (
    tester,
  ) async {
    await setUpHarness(tester);
    h.startOutdoor();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(h.store),
          workoutClockProvider.overrideWith(
            (ref) =>
                () => h.now,
          ),
          locationFeedProvider.overrideWithValue(h.feed),
          fakeHealthOverview(FakeHealthOverviewController(null)),
          ...catalogTestOverrides(
            state: const CatalogState(status: CatalogStatus.unavailable),
          ),
        ],
        child: const BeyondRepApp(),
      ),
    );
    await tester.pump();
    expect(find.byType(TodayPage), findsOneWidget);
    expect(h.feed.subscriptions, 1);
    expect(h.feed.listening, isTrue);
    // Unmount the app so the recorder's timers stop.
    await tester.pumpWidget(const SizedBox());
    h.close();
  });

  testWidgets('stops when appendCheckpoint is refused', (tester) async {
    await setUpHarness(tester);
    final started = h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.deliver(_at(0, 1));
    // Discarded elsewhere without this container hearing of it.
    h.engine.discardWorkout(_session, expectedRevision: started.revision);
    await h.deliver(_at(33, 12));
    await h.wait(const Duration(seconds: 15));
    expect(h.feed.listening, isFalse);
    expect(h.live, isNull);
    expect(h.routes.readSnapshot(_session), isNull);
    h.close();
  });

  testWidgets('finishing through the actions saves the recorded GPS distance', (
    tester,
  ) async {
    await setUpHarness(tester);
    h.startOutdoor();
    h.attach();
    await tester.pump();
    await h.deliver(_at(0, 1));
    await h.deliver(_at(33, 12));
    await h.deliver(_at(66, 23));
    await h.wait(const Duration(seconds: 25));

    final tap = h.now;
    await h.recorder.hold(tap);
    final done = h.actions.finishActivity(h.session, finishedAtUtc: tap);
    await h.reload();
    expect(done.activity!.distanceMeters, 66);
    expect(done.activity!.distanceSource, DistanceSource.gps);
    expect(h.live, isNull);
    expect(h.feed.listening, isFalse);
    h.close();
  });
}
