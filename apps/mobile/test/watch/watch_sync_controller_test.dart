import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/account/account_auth_controller.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/data/health_export_repository.dart';
import 'package:beyondrep/features/health/data/watch_workout_lookup.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/train/train_library_state.dart';
import 'package:beyondrep/features/watch/application/watch_sync_controller.dart';
import 'package:beyondrep/features/watch/application/watch_route_sync.dart';
import 'package:beyondrep/features/watch/application/watch_workout_health_inbox.dart';
import 'package:beyondrep/features/watch/application/watch_status_provider.dart';
import 'package:beyondrep/features/watch/data/objectbox_watch_workout_importer.dart';
import 'package:beyondrep/features/watch/data/watch_link.dart';
import 'package:beyondrep/features/watch/data/watch_workout_receipt_entity.dart';
import 'package:beyondrep/features/watch/data/watch_status_store.dart';
import 'package:beyondrep/features/watch/data/watch_wipe_queue.dart';
import 'package:beyondrep/features/watch/domain/watch_account_key.dart';
import 'package:beyondrep/features/watch/domain/watch_message.dart';
import 'package:beyondrep/features/watch/domain/watch_status.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/data/activity_route_store.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_account_auth.dart';
import '../support/fake_health_overview.dart';
import '../support/fake_health_workout_writer.dart';
import '../support/health_overview_fixtures.dart';

class _Call {
  _Call(this.kind, this.payload);
  final String kind;
  final Object? payload;
}

class _FakeLink implements KeepingWatchLink {
  _FakeLink({this.reachable = true});
  bool reachable;
  final calls = <_Call>[];

  /// When set, `updateContext` records its call and then waits for it.
  Completer<void>? holdContext;
  final stateChanges = StreamController<void>.broadcast();

  @override
  Stream<void> get watchStateChanges => stateChanges.stream;

  /// What the watch sent back; tests add acks here.
  int messageListens = 0;
  late final incoming = StreamController<String>.broadcast(
    onListen: () => messageListens++,
  );

  final reachabilityChanges = StreamController<void>.broadcast();

  @override
  Stream<void> get watchReachabilityChanges => reachabilityChanges.stream;

  @override
  Stream<String> get messages => incoming.stream;

  /// `startMessages` calls, and whether a listener was subscribed at each.
  final startedWithListener = <bool>[];

  @override
  Future<void> startMessages() async =>
      startedWithListener.add(incoming.hasListener);

  /// Replaces the status derived from [reachable].
  WatchDeviceStatus? deviceOverride;

  @override
  Future<WatchDeviceStatus> status() async =>
      deviceOverride ??
      WatchDeviceStatus(
        supported: true,
        paired: true,
        installed: reachable,
        reachable: reachable,
      );

  @override
  Future<bool> isReachableForUpdates() async => reachable;

  /// For each context sent, the types the bridge was asked to keep (null:
  /// a plain `updateContext`).
  final keeps = <Set<String>?>[];

  @override
  Future<void> updateContext(Map<String, String> latestByType) async {
    keeps.add(null);
    calls.add(_Call('context', Map<String, String>.of(latestByType)));
    await holdContext?.future;
  }

  @override
  Future<void> updateContextKeeping(
    Map<String, String> latestByType,
    Set<String> keep,
  ) async {
    keeps.add(Set.of(keep));
    calls.add(_Call('context', Map<String, String>.of(latestByType)));
    await holdContext?.future;
  }

  @override
  Future<void> transfer(String json) async =>
      calls.add(_Call('transfer', json));

  List<_Call> get contexts => [
    for (final c in calls)
      if (c.kind == 'context') c,
  ];

  Map<String, Object?> bodyOf(_Call call, String type) =>
      (jsonDecode((call.payload! as Map<String, String>)[type]!)
              as Map<String, Object?>)['body']!
          as Map<String, Object?>;

  WatchMessage transferred(int index) => WatchMessage.fromJson(
    jsonDecode(
      calls.where((c) => c.kind == 'transfer').toList()[index].payload!
          as String,
    ) as Map<String, Object?>,
  );
}

class _Ids implements UuidFactory {
  int n = 0;
  @override
  String newId() =>
      '77777777-3333-4333-8333-${(n++).toString().padLeft(12, '0')}';
}

final _library = WorkoutLibrarySnapshot(
  exercises: const [],
  plans: [
    WorkoutPlanRecord(
      uuid: 'plan-1',
      name: 'Synthetic push day',
      description: '',
      updatedAtMs: 0,
      exercises: const [],
    ),
  ],
);

final _programRoutine = ProgramRoutineView(
  program: TrainingProgramRecord(
    uuid: 'program-1',
    name: 'Synthetic program',
    description: '',
    sourceId: 'custom',
    sourceRelease: 0,
    isActive: true,
    updatedAtMs: 0,
    routine: [for (final p in _library.plans) p.uuid],
  ),
  plans: _library.plans,
  nextPlanUuid: _library.plans.first.uuid,
);

class _Harness {
  _Harness(
    WidgetTester tester, {
    bool reachable = true,
    bool signedIn = true,
    Store? store,
    List<WorkoutSessionRecord> sessions = const [],
    List<Override> extraOverrides = const [],
    bool healthReadToday = true,
  }) {
    link = _FakeLink(reachable: reachable);
    api = FakeAuthApi()..sessionId = signedIn ? accountA : null;
    bound = FakeBoundAccountStore()..saved = signedIn ? accountA : null;
    auth = controller(api, bound);
    health = FakeHealthOverviewController(
      overview(
        ownerId: accountA,
        readAt: healthReadToday
            ? DateTime(2026, 11, 24, 7, 42)
            : DateTime(2026, 11, 23, 22, 10),
      ),
    );
    container = ProviderContainer(
      overrides: [
        accountAuthControllerProvider.overrideWithValue(auth),
        watchLinkProvider.overrideWithValue(link),
        watchMessageIdsProvider.overrideWithValue(_Ids()),
        wallClockProvider.overrideWithValue(() => DateTime(2026, 11, 24, 8)),
        localNowProvider.overrideWithValue(DateTime(2026, 11, 24, 8)),
        trainLibraryProvider.overrideWith((ref) async => _library),
        programRoutineProvider.overrideWithValue(_programRoutine),
        completedWorkoutHistoryProvider.overrideWith(
          (ref) async => WorkoutHistorySnapshot(sessions: sessions),
        ),
        // Derived from the history and the wall clock; a fixed value keeps
        // the send debounce independent of its recomputation.
        muscleRecoveryProvider.overrideWithValue(const MuscleRecovery({})),
        fakeHealthOverview(health),
        if (store != null)
          watchWorkoutImporterProvider.overrideWithValue(
            (id, active) => ObjectBoxWatchWorkoutImporter(
              store,
              accountId: id,
              activeAccountId: active,
            ),
          ),
        ...extraOverrides,
      ],
    );
    addTearDown(() async {
      container.dispose();
      auth.dispose();
      await api.dispose();
    });
  }

  late final _FakeLink link;
  late final FakeAuthApi api;
  late final FakeBoundAccountStore bound;
  late final AccountAuthController auth;
  late final FakeHealthOverviewController health;
  late final ProviderContainer container;

  Future<void> start() async {
    await auth.restore();
    container.read(watchSyncControllerProvider);
    await container.read(trainLibraryProvider.future);
    await container.read(completedWorkoutHistoryProvider.future);
    await container.read(healthOverviewProvider.future);
  }
}

Future<void> _elapse(WidgetTester tester, Duration d) async {
  await tester.pump(d);
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
}

String _ack(String acked, {String? key, String result = 'stored'}) =>
    jsonEncode(
      Ack(
        messageId: '77777777-3333-4333-8333-00000000aaaa',
        sentAtUtc: '2026-11-24T02:31:00Z',
        accountKey: key ?? watchAccountKey(accountA),
        ackedMessageId: acked,
        result: result,
      ).toJson(),
    );

String _idOf(_Call context, String type) =>
    (jsonDecode((context.payload! as Map<String, String>)[type]!)
            as Map<String, Object?>)['message_id']!
        as String;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'paired routes follow the saved choice, reconcile, receipt and purge on sign-out',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final directory = Directory.systemTemp.createTempSync('route-link-test');
      final store = Store(getObjectBoxModel(), directory: directory.path);
      final routes = ObjectBoxActivityRouteStore(store);
      const a = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
      const b = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
      const start = 1790000000000;
      const end = start + 60000;
      final packet = ActivityRoutePacket.encode([
        Int32List.fromList([100, -100, 0, 50, 200, -200, 10, 50]),
      ]);
      final sessions = store.box<WorkoutSessionEntity>();
      for (final id in [a, b]) {
        sessions.put(
          WorkoutSessionEntity(
            uuid: id,
            name: 'Synthetic run',
            status: 'completed',
            origin: 'beyondrep_watch',
            startedAtMs: start,
            completedAtMs: end,
            originalOffsetMinutes: 0,
            updatedAtMs: end,
            activityKind: 'run',
            activityIndoor: false,
            activityDistanceSource: 'platform_measured',
            activityDistanceMeters: 10,
          ),
        );
      }
      expect(
        store.runInTransaction(
          TxMode.write,
          () => routes.importCompletedWatchRouteInTransaction(
            sessionUuid: b,
            startedAtMs: start,
            completedAtMs: end,
            packet: packet,
            sha256Hex: ActivityRoutePacket.digest(packet),
            nowMs: end,
          ),
        ),
        CompletedRouteImport.stored,
      );

      const channel = MethodChannel('beyondrep/watch_routes');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final controls = <RouteWire>[];
      final receipts = <String>{};
      var files = 0;
      var pendingCleanup = false;
      // This account turned transfer off earlier.
      var saved = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'transferPreference':
            expect(call.arguments, watchAccountKey(accountA));
            return saved;
          case 'setTransferPreference':
            final args = call.arguments as Map;
            expect(args['account_key'], watchAccountKey(accountA));
            saved = args['enabled'] as bool;
            return true;
          case 'configure':
          case 'stop':
            return true;
          case 'receiptIds':
            return receipts.toList();
          case 'pendingCleanup':
            return pendingCleanup;
          case 'beginCleanup':
            pendingCleanup = true;
            return true;
          case 'finishCleanup':
            pendingCleanup = false;
            return true;
          case 'control':
            final wire = RouteWire.parse(call.arguments as String);
            if (wire.type == 'receipt') {
              expect(receipts, contains(wire.workoutId));
              expect(routes.readSegments(wire.workoutId), isNotEmpty);
            }
            controls.add(wire);
            return true;
          case 'file':
            files++;
            return true;
          case 'markReceipt':
            receipts.add((call.arguments as Map)['id'] as String);
            return true;
          case 'forgetReceipt':
            receipts.remove((call.arguments as Map)['id']);
            return true;
        }
        return null;
      });
      final h = _Harness(
        tester,
        store: store,
        extraOverrides: [activityRouteStoreProvider.overrideWithValue(routes)],
      );
      await h.start();
      final controller = h.container.read(watchRouteSyncProvider)!;
      try {
        await _elapse(tester, const Duration(seconds: 1));
        expect(controls.where((w) => w.type == 'manifest'), isEmpty);
        expect(h.container.read(routeTransferEnabledProvider), isFalse);

        expect(
          await h.container
              .read(routeTransferEnabledProvider.notifier)
              .setEnabled(true),
          isTrue,
        );
        expect(saved, isTrue);
        await _elapse(tester, const Duration(seconds: 1));
        final offered = controls.lastWhere(
          (w) => w.type == 'manifest' && w.workoutId == a,
        );
        final outgoing = controls.lastWhere(
          (w) => w.type == 'manifest' && w.workoutId == b,
        );
        expect(offered.digest, isNull);
        expect(outgoing.digest, ActivityRoutePacket.digest(packet));

        Future<void> receive(String method, Object arguments) async {
          await messenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(MethodCall(method, arguments)),
            (_) {},
          );
          await _elapse(tester, Duration.zero);
        }

        await receive('control', outgoing.reply('request').encode());
        expect(files, 1);
        final incoming = offered.reply('file', packet: packet);
        final stale = RouteWire.parse(
          jsonEncode({
            ...incoming.fields,
            'epoch': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
          }),
        );
        await receive('file', {'metadata': stale.encode(), 'packet': packet});
        expect(routes.readSegments(a), isEmpty);
        await receive('file', {
          'metadata': incoming.encode(),
          'packet': Uint8List.fromList([...packet, 0]),
        });
        expect(routes.readSegments(a), isEmpty);
        await receive('file', {
          'metadata': incoming.encode(),
          'packet': packet,
        });
        expect(routes.readSegments(a), isNotEmpty);
        expect(receipts, {a});
        expect(
          controls.any((w) => w.type == 'receipt' && w.workoutId == a),
          isTrue,
        );
        expect(store.box<WorkoutSyncOutboxEntity>().count(), 0);

        // A new pairing invalidates previous offer/receipt identities.
        h.link.stateChanges.add(null);
        await _elapse(tester, const Duration(seconds: 1));
        final refreshed = controls.lastWhere(
          (w) => w.type == 'manifest' && w.workoutId == a,
        );
        expect(refreshed.epoch, isNot(offered.epoch));
        await receive('control', outgoing.reply('receipt').encode());
        expect(receipts, {a});

        // Sign-out purges only the acknowledged route, retaining the summary
        // and the unacknowledged route in the original account partition.
        await h.auth.signOut();
        await _elapse(tester, Duration.zero);
        expect(routes.readSegments(a), isEmpty);
        expect(routes.readSegments(b), isNotEmpty);
        expect(sessions.count(), 2);
        expect(receipts, isEmpty);
        // Sign-out stops exchange but keeps the person's saved choice.
        expect(saved, isTrue);
      } finally {
        controller.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
        store.close();
        directory.deleteSync(recursive: true);
      }
    },
  );

  testWidgets('paired routes are on by default and wait for the saved choice', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final directory = Directory.systemTemp.createTempSync('route-default');
    final store = Store(getObjectBoxModel(), directory: directory.path);
    final routes = ObjectBoxActivityRouteStore(store);
    const id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
    const start = 1790000000000;
    const end = start + 60000;
    final packet = ActivityRoutePacket.encode([
      Int32List.fromList([100, -100, 0, 50, 200, -200, 10, 50]),
    ]);
    store.box<WorkoutSessionEntity>().put(
      WorkoutSessionEntity(
        uuid: id,
        name: 'Synthetic run',
        status: 'completed',
        origin: 'beyondrep_watch',
        startedAtMs: start,
        completedAtMs: end,
        originalOffsetMinutes: 0,
        updatedAtMs: end,
        activityKind: 'run',
        activityIndoor: false,
        activityDistanceSource: 'platform_measured',
        activityDistanceMeters: 10,
      ),
    );
    store.runInTransaction(
      TxMode.write,
      () => routes.importCompletedWatchRouteInTransaction(
        sessionUuid: id,
        startedAtMs: start,
        completedAtMs: end,
        packet: packet,
        sha256Hex: ActivityRoutePacket.digest(packet),
        nowMs: end,
      ),
    );
    const channel = MethodChannel('beyondrep/watch_routes');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final controls = <RouteWire>[];
    final preference = Completer<bool>();
    final configured = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'transferPreference':
          return preference.future;
        case 'configure':
          configured.add((call.arguments as Map)['enabled'] as bool);
          return true;
        case 'stop':
        case 'finishCleanup':
          return true;
        case 'receiptIds':
          return <String>[];
        case 'pendingCleanup':
          return false;
        case 'control':
          controls.add(RouteWire.parse(call.arguments as String));
          return true;
      }
      return null;
    });
    final h = _Harness(
      tester,
      store: store,
      extraOverrides: [activityRouteStoreProvider.overrideWithValue(routes)],
    );
    await h.start();
    final controller = h.container.read(watchRouteSyncProvider)!;
    try {
      // Still loading: nothing is configured or announced.
      await _elapse(tester, const Duration(seconds: 31));
      expect(h.container.read(routeTransferEnabledProvider), isNull);
      expect(configured, isEmpty);
      expect(controls, isEmpty);

      // Never turned off: on, and the route is offered without a tap.
      preference.complete(true);
      await _elapse(tester, const Duration(seconds: 1));
      expect(h.container.read(routeTransferEnabledProvider), isTrue);
      expect(configured.last, isTrue);
      expect(
        controls.where((w) => w.type == 'manifest' && w.workoutId == id),
        isNotEmpty,
      );
    } finally {
      controller.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
      store.close();
      directory.deleteSync(recursive: true);
    }
  });

  testWidgets('background inbox waits for summary without live reachability', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final directory = Directory.systemTemp.createTempSync('route-background');
    final store = Store(getObjectBoxModel(), directory: directory.path);
    final routes = ObjectBoxActivityRouteStore(store);
    const id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
    const transfer = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    const grant = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
    // An hour before the harness clock: well inside the 7-day wait.
    final start = DateTime(2026, 11, 24, 7).millisecondsSinceEpoch;
    final end = start + 60000;
    final packet = ActivityRoutePacket.encode([
      Int32List.fromList([100, -100, 0, 50, 200, -200, 10, 50]),
    ]);
    final wire = RouteWire.parse(
      jsonEncode({
        'v': 1,
        'type': 'file',
        'account_key': watchAccountKey(accountA),
        'epoch': grant,
        'transfer_id': transfer,
        'workout_id': id,
        'origin': 'beyondrep_watch',
        'kind': 'run',
        'start_ms': start,
        'end_ms': end,
        'sha256': ActivityRoutePacket.digest(packet),
        'size': packet.length,
      }),
    );
    const channel = MethodChannel('beyondrep/watch_routes');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final receipts = <String>{};
    final controls = <RouteWire>[];
    var staged = true;
    var revoked = false;
    var receiptAfterCommit = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'transferPreference':
        case 'configure':
        case 'stop':
        case 'beginCleanup':
        case 'finishCleanup':
          return true;
        case 'receiptIds':
          return receipts.toList();
        case 'pendingCleanup':
        case 'backgroundCharging':
          return false;
        case 'backgroundConfigure':
          return grant;
        case 'backgroundAckIds':
          return <String>[];
        case 'backgroundInbox':
          return staged ? <String>[transfer] : <String>[];
        case 'backgroundRead':
          return {'metadata': wire.encode(), 'packet': packet};
        case 'backgroundFinish':
          staged = false;
          return true;
        case 'markReceipt':
          receipts.add((call.arguments as Map)['id'] as String);
          return true;
        case 'backgroundMarkAck':
          return true;
        case 'backgroundControl':
          final message = RouteWire.parse(call.arguments as String);
          // No expect() here: it is guarded and throws while a pump runs.
          if (message.type == 'receipt') {
            receiptAfterCommit =
                receipts.contains(id) && routes.readSegments(id).isNotEmpty;
          }
          controls.add(message);
          return true;
        case 'backgroundRevoke':
          revoked = true;
          return true;
        case 'forgetReceipt':
          receipts.remove((call.arguments as Map)['id']);
          return true;
      }
      return null;
    });
    final h = _Harness(
      tester,
      store: store,
      extraOverrides: [activityRouteStoreProvider.overrideWithValue(routes)],
    );
    h.link.deviceOverride = const WatchDeviceStatus(
      supported: true,
      paired: true,
      installed: true,
      reachable: false,
    );
    await h.start();
    final controller = h.container.read(watchRouteSyncProvider)!;
    try {
      await _elapse(tester, const Duration(seconds: 1));
      expect(staged, isTrue);
      expect(controls, isEmpty);
      expect(routes.readSegments(id), isEmpty);
      store.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: id,
          name: 'Synthetic run',
          status: 'completed',
          origin: 'beyondrep_watch',
          startedAtMs: start,
          completedAtMs: end,
          originalOffsetMinutes: 0,
          updatedAtMs: end,
          activityKind: 'run',
          activityIndoor: false,
          activityDistanceSource: 'platform_measured',
          activityDistanceMeters: 10,
        ),
      );
      h.container.invalidate(completedWorkoutHistoryProvider);
      // The history rebuild (which schedules the retry) runs in a frame.
      await _elapse(tester, const Duration(seconds: 1));
      await _elapse(tester, const Duration(seconds: 1));
      expect(staged, isFalse);
      expect(receipts, {id});
      expect(controls.single.type, 'receipt');
      expect(receiptAfterCommit, isTrue);
      expect(routes.readSegments(id), isNotEmpty);
      expect(store.box<WorkoutSyncOutboxEntity>().count(), 0);
      await h.auth.signOut();
      expect(revoked, isTrue);
      expect(routes.readSegments(id), isEmpty);
    } finally {
      controller.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
      store.close();
      directory.deleteSync(recursive: true);
    }
  });

  testWidgets('a staged route waits at most 7 days for its summary', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final directory = Directory.systemTemp.createTempSync('route-expiry');
    final store = Store(getObjectBoxModel(), directory: directory.path);
    final routes = ObjectBoxActivityRouteStore(store);
    const transfer = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    const grant = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
    final packet = ActivityRoutePacket.encode([
      Int32List.fromList([100, -100, 0, 50, 200, -200, 10, 50]),
    ]);
    RouteWire staged(String id, int endMs) => RouteWire.parse(
      jsonEncode({
        'v': 1,
        'type': 'file',
        'account_key': watchAccountKey(accountA),
        'epoch': grant,
        'transfer_id': transfer,
        'workout_id': id,
        'origin': 'beyondrep_watch',
        'kind': 'run',
        'start_ms': endMs - 60000,
        'end_ms': endMs,
        'sha256': ActivityRoutePacket.digest(packet),
        'size': packet.length,
      }),
    );
    final clock = DateTime(2026, 11, 24, 8).millisecondsSinceEpoch;
    const day = 86400000;
    for (final (endMs, expired) in [
      (clock - 6 * day, false),
      (clock - 8 * day, true),
    ]) {
      final wire = staged('dddddddd-dddd-4ddd-8ddd-dddddddddddd', endMs);
      const channel = MethodChannel('beyondrep/watch_routes');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var inbox = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'transferPreference':
          case 'configure':
          case 'stop':
          case 'beginCleanup':
          case 'finishCleanup':
          case 'backgroundRevoke':
            return true;
          case 'receiptIds':
          case 'backgroundAckIds':
            return <String>[];
          case 'pendingCleanup':
          case 'backgroundCharging':
            return false;
          case 'backgroundConfigure':
            return grant;
          case 'backgroundInbox':
            return inbox ? <String>[transfer] : <String>[];
          case 'backgroundRead':
            return {'metadata': wire.encode(), 'packet': packet};
          case 'backgroundFinish':
            inbox = false;
            return true;
        }
        return null;
      });
      final container = _Harness(
        tester,
        store: store,
        extraOverrides: [activityRouteStoreProvider.overrideWithValue(routes)],
      );
      container.link.deviceOverride = const WatchDeviceStatus(
        supported: true,
        paired: true,
        installed: true,
        reachable: false,
      );
      await container.start();
      final controller = container.container.read(watchRouteSyncProvider)!;
      try {
        await _elapse(tester, const Duration(seconds: 1));
        expect(
          inbox,
          !expired,
          reason: 'ended ${(clock - endMs) ~/ day} days ago',
        );
      } finally {
        controller.dispose();
        container.container.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      }
    }
    debugDefaultTargetPlatformOverride = null;
    store.close();
    directory.deleteSync(recursive: true);
  });

  testWidgets('signed in sends binding, plans and health in one context', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(milliseconds: 1900));
    expect(h.link.calls, isEmpty, reason: 'debounced for 2 s');
    await _elapse(tester, const Duration(milliseconds: 200));
    expect(h.link.contexts, hasLength(1));
    final ctx = h.link.contexts.single.payload! as Map<String, String>;
    expect(ctx.keys.toSet(), {
      'account_binding',
      'plans_snapshot',
      'health_snapshot',
      'deleted_workouts',
    });
    for (final json in ctx.values) {
      final m = WatchMessage.fromJson(jsonDecode(json) as Map<String, Object?>);
      expect(m.accountKey, watchAccountKey(accountA));
    }
    expect(
      h.link.bodyOf(h.link.contexts.single, 'plans_snapshot')['plans'],
      hasLength(1),
    );
  });

  testWidgets('the plans context carries training', (tester) async {
    // Sunday 22 and Monday 23 Nov 2026 are in the week of Tuesday 24 Nov.
    final sessions = [
      for (final (i, day) in [22, 23].indexed)
        WorkoutSessionRecord(
          uuid: 'done-$i',
          name: 'Synthetic session $i',
          status: WorkoutStatus.completed,
          startedAtUtc: DateTime.utc(2026, 11, day, 9),
          originalOffsetMinutes: 0,
          revision: 1,
          completedAtUtc: DateTime.utc(2026, 11, day, 10),
          exercises: const [],
          sets: const [],
        ),
    ];
    final h = _Harness(tester, sessions: sessions);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    final body = h.link.bodyOf(h.link.contexts.single, 'plans_snapshot');
    final training = body['training']! as Map<String, Object?>;
    expect(training['local_date'], '2026-11-24');
    expect((training['week']! as Map)['workouts_done'], 2);
    expect(training['next_position'], 1);
  });

  testWidgets('an Apple Watch gets no deleted_workouts list', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      final ctx = h.link.contexts.single.payload! as Map<String, String>;
      expect(ctx.containsKey('deleted_workouts'), isFalse);
      expect(ctx.containsKey('account_binding'), isTrue);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('the context lists watch activities deleted in 30 days', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('deleted-ctx-test');
    final store = Store(getObjectBoxModel(), directory: directory.path);
    addTearDown(() {
      store.close();
      directory.deleteSync(recursive: true);
    });
    final now = DateTime(2026, 11, 24, 8).millisecondsSinceEpoch;
    const recent = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1';
    const old = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2';
    for (final (id, deletedAt) in [
      (recent, now - const Duration(days: 1).inMilliseconds),
      (old, now - const Duration(days: 31).inMilliseconds),
    ]) {
      store.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: id,
          name: 'Synthetic run',
          status: 'completed',
          origin: 'beyondrep_watch',
          startedAtMs: deletedAt - 60000,
          completedAtMs: deletedAt - 1000,
          deletedAtMs: deletedAt,
          originalOffsetMinutes: 0,
          updatedAtMs: deletedAt,
          activityKind: 'run',
          activityIndoor: false,
        ),
      );
    }
    final h = _Harness(
      tester,
      extraOverrides: [
        activityRouteStoreProvider.overrideWithValue(
          ObjectBoxActivityRouteStore(store),
        ),
      ],
    );
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    final body = h.link.bodyOf(h.link.contexts.single, 'deleted_workouts');
    expect(body['workout_ids'], [recent]);
  });

  group('Wear OS keeps the health item the phone refreshes', () {
    Override connected(bool value) =>
        watchHealthConnectedProvider.overrideWithValue((owner) => value);

    testWidgets('connected with no health read today keeps health_snapshot', (
      tester,
    ) async {
      final h = _Harness(
        tester,
        healthReadToday: false,
        extraOverrides: [connected(true)],
      );
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      final ctx = h.link.contexts.single.payload! as Map<String, String>;
      expect(ctx.containsKey('health_snapshot'), isFalse);
      expect(ctx.containsKey('account_binding'), isTrue);
      expect(h.link.keeps.single, {'health_snapshot'});
    });

    testWidgets('health off in the app keeps nothing', (tester) async {
      final h = _Harness(
        tester,
        healthReadToday: false,
        extraOverrides: [connected(false)],
      );
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.link.contexts, hasLength(1));
      expect(h.link.keeps.single, isNull);
    });

    testWidgets('a health read today is sent, not kept', (tester) async {
      final h = _Harness(tester, extraOverrides: [connected(true)]);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      final ctx = h.link.contexts.single.payload! as Map<String, String>;
      expect(ctx.containsKey('health_snapshot'), isTrue);
      expect(h.link.keeps.single, isNull);
    });

    testWidgets('an Apple Watch keeps nothing', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final h = _Harness(
          tester,
          healthReadToday: false,
          extraOverrides: [connected(true)],
        );
        await h.start();
        await _elapse(tester, const Duration(seconds: 3));
        expect(h.link.keeps.single, isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('without a health store nothing is kept and nothing throws', (
      tester,
    ) async {
      final h = _Harness(tester, healthReadToday: false);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.link.keeps.single, isNull);
    });
  });

  testWidgets('identical rebuild does not resend', (tester) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.contexts, hasLength(1));
    // Same content again (a provider rebuild): a new object, equal value.
    h.health.replace(
      overview(ownerId: accountA, readAt: DateTime(2026, 11, 24, 7, 42)),
    );
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.contexts, hasLength(1));
  });

  testWidgets('health refresh resends only after 2 s', (tester) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.contexts, hasLength(1));
    h.health.replace(
      overview(
        ownerId: accountA,
        readAt: DateTime(2026, 11, 24, 7, 55),
        activity: SectionData(
          ActivityOverview(
            stepsToday: 9000,
            stepsDaily: const [],
            activeEnergyToday: null,
            activeEnergyDaily: const [],
            stepsWeekAverage: null,
          ),
        ),
      ),
    );
    await _elapse(tester, const Duration(milliseconds: 1900));
    expect(h.link.contexts, hasLength(1));
    await _elapse(tester, const Duration(milliseconds: 200));
    expect(h.link.contexts, hasLength(2));
    expect(
      h.link.bodyOf(h.link.contexts.last, 'health_snapshot')['steps'],
      9000,
    );
  });

  testWidgets('sign out sends account_cleared for the old key first', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    h.link.calls.clear();
    await h.auth.signOut();
    await _elapse(tester, const Duration(milliseconds: 10));
    expect(h.link.calls.first.kind, 'transfer');
    final cleared = h.link.transferred(0) as AccountCleared;
    expect(cleared.accountKey, watchAccountKey(accountA));
    expect(cleared.wipeUnsent, isFalse);
    // The context carries the same clear, so a replay of the old context on
    // the watch cannot bring the account back; nothing else is sent after.
    final ctx = h.link.contexts.single.payload! as Map<String, String>;
    expect(ctx.keys, ['account_cleared']);
    final inContext = WatchMessage.fromJson(
      jsonDecode(ctx['account_cleared']!) as Map<String, Object?>,
    );
    expect(inContext, isA<AccountCleared>());
    expect(inContext.accountKey, watchAccountKey(accountA));
    expect((inContext as AccountCleared).wipeUnsent, isFalse);
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.contexts, hasLength(1));
  });

  testWidgets('account switch A to B: cleared(A) then B binding', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    h.link.calls.clear();
    await h.auth.signOut();
    h.api.verifiedId = accountB;
    await h.auth.requestCode('b@example.invalid');
    await h.auth.verifyCode('123456');
    expect(h.auth.userId, accountB);
    await _elapse(tester, const Duration(seconds: 3));
    final kinds = [for (final c in h.link.calls) c.kind];
    expect(kinds.first, 'transfer');
    expect((h.link.transferred(0)).accountKey, watchAccountKey(accountA));
    final last = h.link.contexts.last.payload! as Map<String, String>;
    final binding = WatchMessage.fromJson(
      jsonDecode(last['account_binding']!) as Map<String, Object?>,
    );
    expect(binding.accountKey, watchAccountKey(accountB));
    // B's context never carries A's key.
    for (final json in last.values) {
      expect(json, isNot(contains(watchAccountKey(accountA))));
    }
  });

  testWidgets('disposing the scope clears the watch like a sign out', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    h.link.calls.clear();
    h.container.dispose();
    await _elapse(tester, const Duration(milliseconds: 10));
    final cleared = h.link.transferred(0) as AccountCleared;
    expect(cleared.accountKey, watchAccountKey(accountA));
    expect(cleared.wipeUnsent, isFalse);
  });

  testWidgets('account deletion sends wipe true', (tester) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    h.link.calls.clear();
    await h.container
        .read(watchSyncControllerProvider)
        .accountDeleted(accountA);
    final cleared = h.link.transferred(0) as AccountCleared;
    expect(cleared.wipeUnsent, isTrue);
    expect(cleared.accountKey, watchAccountKey(accountA));
    final ctx = h.link.contexts.single.payload! as Map<String, String>;
    final inContext = WatchMessage.fromJson(
      jsonDecode(ctx['account_cleared']!) as Map<String, Object?>,
    ) as AccountCleared;
    expect(inContext.wipeUnsent, isTrue);
    expect(ctx.keys, ['account_cleared']);
  });

  testWidgets('a deletion with no watch in reach is persisted for retry', (
    tester,
  ) async {
    final h = _Harness(tester, reachable: false);
    h.link.deviceOverride = const WatchDeviceStatus(
      supported: true,
      paired: true,
      installed: true,
      reachable: false,
    );
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    await h.container
        .read(watchSyncControllerProvider)
        .accountDeleted(accountA);
    expect(h.link.calls.where((c) => c.kind == 'transfer'), isEmpty);
    final queue = await WatchWipeQueue.open();
    final wipe = queue.pending().single;
    final message = WatchMessage.fromJson(
      jsonDecode(wipe.json) as Map<String, Object?>,
    ) as AccountCleared;
    expect(message.wipeUnsent, isTrue);
    expect(message.accountKey, watchAccountKey(accountA));
  });

  testWidgets('a sign out while the context is being sent still clears', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.start();
    h.link.holdContext = Completer<void>();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.contexts, hasLength(1), reason: 'send is in flight');
    h.link.calls.clear();
    await h.auth.signOut();
    await _elapse(tester, const Duration(milliseconds: 10));
    h.link.holdContext!.complete();
    await _elapse(tester, const Duration(milliseconds: 10));
    final cleared = h.link.calls.where((c) => c.kind == 'transfer').toList();
    expect(cleared, hasLength(1));
    expect(
      (h.link.transferred(0) as AccountCleared).accountKey,
      watchAccountKey(accountA),
    );
  });

  testWidgets('a change in the watch state resends without a resume', (
    tester,
  ) async {
    final h = _Harness(tester, reachable: false);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.calls, isEmpty);
    h.link.reachable = true;
    h.link.stateChanges.add(null);
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.contexts, hasLength(1));
    // An identical state is sent again after a change, because the watch may
    // be a new one.
    h.link.stateChanges.add(null);
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.contexts, hasLength(2));
  });

  testWidgets('the whole context stays under 60000 bytes', (tester) async {
    final h = _Harness(tester);
    final big = ProviderContainer(
      overrides: [
        accountAuthControllerProvider.overrideWithValue(h.auth),
        watchLinkProvider.overrideWithValue(h.link),
        watchMessageIdsProvider.overrideWithValue(_Ids()),
        wallClockProvider.overrideWithValue(() => DateTime(2026, 11, 24, 8)),
        localNowProvider.overrideWithValue(DateTime(2026, 11, 24, 8)),
        trainLibraryProvider.overrideWith(
          (ref) async => WorkoutLibrarySnapshot(
            exercises: const [],
            plans: [
              for (var i = 0; i < 150; i++)
                WorkoutPlanRecord(
                  uuid: 'plan-$i',
                  name: 'Synthetic plan ${i.toString().padLeft(3, '0')}',
                  description: '',
                  updatedAtMs: 0,
                  exercises: [
                    for (var e = 0; e < 40; e++)
                      PlanExerciseRecord(
                        uuid: 'pe-$i-$e',
                        exerciseUuid: 'ex-$e',
                        position: e,
                        targetSets: 3,
                        targetRepsMin: 8,
                        targetRepsMax: 12,
                        restSeconds: 90,
                      ),
                  ],
                ),
            ],
          ),
        ),
        programRoutineProvider.overrideWithValue(null),
        completedWorkoutHistoryProvider.overrideWith(
          (ref) async => const WorkoutHistorySnapshot(sessions: []),
        ),
        muscleRecoveryProvider.overrideWithValue(const MuscleRecovery({})),
        fakeHealthOverview(h.health),
      ],
    );
    addTearDown(big.dispose);
    await h.auth.restore();
    big.read(watchSyncControllerProvider);
    await big.read(trainLibraryProvider.future);
    await big.read(completedWorkoutHistoryProvider.future);
    await big.read(healthOverviewProvider.future);
    await _elapse(tester, const Duration(seconds: 3));
    final ctx = h.link.contexts.single.payload! as Map<String, String>;
    expect(ctx.keys.toSet(), {
      'account_binding',
      'plans_snapshot',
      'health_snapshot',
      'deleted_workouts',
    });
    final total = ctx.entries.fold<int>(
      0,
      (sum, e) => sum + utf8.encode(e.key).length + utf8.encode(e.value).length,
    );
    expect(total, lessThanOrEqualTo(60000));
  });

  testWidgets('not reachable sends nothing', (tester) async {
    final h = _Harness(tester, reachable: false);
    await h.start();
    await _elapse(tester, const Duration(seconds: 5));
    expect(h.link.calls, isEmpty);
    await h.auth.signOut();
    await _elapse(tester, const Duration(seconds: 5));
    expect(h.link.calls, isEmpty);
    await h.container
        .read(watchSyncControllerProvider)
        .accountDeleted(accountA);
    expect(h.link.calls, isEmpty);
  });

  testWidgets('becoming reachable sends on the next resume', (tester) async {
    final h = _Harness(tester, reachable: false);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.calls, isEmpty);
    h.link.reachable = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.link.contexts, hasLength(1));
  });

  testWidgets('noop link on Android sends nothing and throws nothing', (
    tester,
  ) async {
    final h = _Harness(tester);
    final noop = ProviderContainer(
      overrides: [
        accountAuthControllerProvider.overrideWithValue(h.auth),
        watchLinkProvider.overrideWithValue(const NoopWatchLink()),
        wallClockProvider.overrideWithValue(() => DateTime(2026, 11, 24, 8)),
        localNowProvider.overrideWithValue(DateTime(2026, 11, 24, 8)),
        trainLibraryProvider.overrideWith((ref) async => _library),
        programRoutineProvider.overrideWithValue(null),
        completedWorkoutHistoryProvider.overrideWith(
          (ref) async => const WorkoutHistorySnapshot(sessions: []),
        ),
        fakeHealthOverview(h.health),
      ],
    );
    addTearDown(noop.dispose);
    await h.auth.restore();
    final c = noop.read(watchSyncControllerProvider);
    await _elapse(tester, const Duration(seconds: 3));
    await c.accountDeleted(accountA);
    await h.auth.signOut();
    await _elapse(tester, const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  group('watch status', () {
    final confirmedNow = DateTime(2026, 11, 24, 8);

    testWidgets('stored ack for latest health marks synced', (tester) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.container.read(watchStatusProvider), isA<WatchWaiting>());
      final state = h.container.read(watchLinkStateProvider);
      expect(state.sentSummary, 'Health, 1 workout');
      expect(state.device.installed, isTrue);

      h.link.incoming.add(_ack(_idOf(h.link.contexts.last, 'health_snapshot')));
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), WatchSynced(confirmedNow));
      final store = await WatchStatusStore.open();
      expect(store.confirmedAt(watchAccountKey(accountA)), confirmedNow);
    });

    testWidgets('the watch build level drives the update status', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      String withRevision(Object? revision) {
        final json = jsonDecode(
          _ack(_idOf(h.link.contexts.last, 'health_snapshot')),
        ) as Map<String, Object?>;
        if (revision == null) {
          json.remove('link_revision');
        } else {
          json['link_revision'] = revision;
        }
        return jsonEncode(json);
      }

      // A build from before the field: the watch needs an update.
      h.link.incoming.add(withRevision(null));
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), isA<WatchUpdateRequired>());
      // A newer watch: even an unreadable message tells its level.
      final newer = jsonDecode(
        withRevision(watchLinkRevision + 1),
      ) as Map<String, Object?>;
      newer['future_field'] = true;
      h.link.incoming.add(jsonEncode(newer));
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), isA<PhoneUpdateRequired>());
      // The watch updated to this level: back to the normal status.
      h.link.incoming.add(withRevision(watchLinkRevision));
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), isA<WatchSynced>());
    });

    testWidgets('a duplicate ack for plans counts as confirmed', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.incoming.add(
        _ack(
          _idOf(h.link.contexts.last, 'plans_snapshot'),
          result: 'duplicate',
        ),
      );
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), isA<WatchSynced>());
    });

    testWidgets('an ack for the previous context still counts', (tester) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      final first = _idOf(h.link.contexts.last, 'health_snapshot');
      h.health.replace(
        overview(
          ownerId: accountA,
          readAt: DateTime(2026, 11, 24, 7, 55),
          activity: SectionData(
            ActivityOverview(
              stepsToday: 9000,
              stepsDaily: const [],
              activeEnergyToday: null,
              activeEnergyDaily: const [],
              stepsWeekAverage: null,
            ),
          ),
        ),
      );
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.link.contexts, hasLength(2));
      h.link.incoming.add(_ack(first));
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), isA<WatchSynced>());
    });

    testWidgets('ack for another account is ignored', (tester) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.incoming.add(
        _ack(
          _idOf(h.link.contexts.last, 'health_snapshot'),
          key: watchAccountKey(accountB),
        ),
      );
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), isA<WatchWaiting>());
      final store = await WatchStatusStore.open();
      expect(store.confirmedAt(watchAccountKey(accountA)), isNull);
      expect(store.confirmedAt(watchAccountKey(accountB)), isNull);
    });

    testWidgets('ack for an unknown message id is ignored', (tester) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.incoming.add(_ack('77777777-3333-4333-8333-00000000ffff'));
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), isA<WatchWaiting>());
    });

    testWidgets('a rejected ack and junk messages are ignored', (tester) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      final id = _idOf(h.link.contexts.last, 'health_snapshot');
      h.link.incoming.add(_ack(id, result: 'rejected'));
      h.link.incoming.add('not json');
      h.link.incoming.add('{"schema_version":1}');
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), isA<WatchWaiting>());
      expect(tester.takeException(), isNull);
    });

    testWidgets('a paired watch without the app is not installed', (
      tester,
    ) async {
      final h = _Harness(tester, reachable: false);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.container.read(watchStatusProvider), isA<WatchNotInstalled>());
      expect(h.link.calls, isEmpty);
    });

    testWidgets('unsupported device stays hidden and sends nothing', (
      tester,
    ) async {
      final h = _Harness(tester);
      h.link.deviceOverride = WatchDeviceStatus.unsupported;
      await h.start();
      await _elapse(tester, const Duration(seconds: 5));
      expect(h.link.calls, isEmpty);
      expect(h.container.read(watchStatusProvider), isA<WatchHidden>());
    });

    testWidgets('sign out clears confirmed time and status becomes hidden', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.incoming.add(_ack(_idOf(h.link.contexts.last, 'health_snapshot')));
      await _elapse(tester, const Duration(milliseconds: 10));
      final store = await WatchStatusStore.open();
      await store.dismissInstallHint();
      expect(h.container.read(watchStatusProvider), isA<WatchSynced>());

      await h.auth.signOut();
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), isA<WatchHidden>());
      expect(store.confirmedAt(watchAccountKey(accountA)), isNull);
      expect(store.installHintDismissed, isFalse);
    });

    testWidgets('a confirmed time from an earlier launch is picked up', (
      tester,
    ) async {
      final earlier = DateTime(2026, 11, 23, 9);
      final store = await WatchStatusStore.open();
      await store.setConfirmedAt(watchAccountKey(accountA), earlier);
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.container.read(watchStatusProvider), WatchSynced(earlier));
    });

    testWidgets('dismissing the install hint is remembered', (tester) async {
      final h = _Harness(tester, reachable: false);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      expect(
        h.container.read(watchLinkStateProvider).installHintDismissed,
        isFalse,
      );
      await h.container
          .read(watchLinkStateProvider.notifier)
          .dismissInstallHint();
      expect(
        h.container.read(watchLinkStateProvider).installHintDismissed,
        isTrue,
      );
      expect((await WatchStatusStore.open()).installHintDismissed, isTrue);
    });

    testWidgets('Not now stays hidden after a watch state change and resync', (
      tester,
    ) async {
      final h = _Harness(tester, reachable: false);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      await h.container
          .read(watchLinkStateProvider.notifier)
          .dismissInstallHint();
      h.link.stateChanges.add(null);
      await _elapse(tester, const Duration(seconds: 3));
      h.container.read(localNowProvider);
      expect(
        h.container.read(watchLinkStateProvider).installHintDismissed,
        isTrue,
      );
      h.health.replace(
        overview(ownerId: accountA, readAt: DateTime(2026, 11, 24, 7, 58)),
      );
      await _elapse(tester, const Duration(seconds: 3));
      expect(
        h.container.read(watchLinkStateProvider).installHintDismissed,
        isTrue,
      );
    });

    testWidgets(
      'the first send is remembered as unconfirmed, the oldest stays',
      (tester) async {
        final h = _Harness(tester);
        await h.start();
        await _elapse(tester, const Duration(seconds: 3));
        final store = await WatchStatusStore.open();
        final key = watchAccountKey(accountA);
        expect(store.unconfirmedSince(key), confirmedNow);
        h.health.replace(
          overview(ownerId: accountA, readAt: DateTime(2026, 11, 24, 7, 59)),
        );
        h.link.stateChanges.add(null);
        await _elapse(tester, const Duration(seconds: 3));
        expect(store.unconfirmedSince(key), confirmedNow);
      },
    );

    testWidgets('a confirming ack clears the unconfirmed time', (tester) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.incoming.add(_ack(_idOf(h.link.contexts.last, 'health_snapshot')));
      await _elapse(tester, const Duration(milliseconds: 10));
      final store = await WatchStatusStore.open();
      expect(store.unconfirmedSince(watchAccountKey(accountA)), isNull);
    });

    testWidgets('sign out clears the unconfirmed time', (tester) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      await h.auth.signOut();
      await _elapse(tester, const Duration(milliseconds: 10));
      final store = await WatchStatusStore.open();
      expect(store.unconfirmedSince(watchAccountKey(accountA)), isNull);
    });

    testWidgets('opening the app after 3 days away shows synced, not stale', (
      tester,
    ) async {
      final earlier = DateTime(2026, 11, 21, 9);
      final store = await WatchStatusStore.open();
      await store.setConfirmedAt(watchAccountKey(accountA), earlier);
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.container.read(watchStatusProvider), WatchSynced(earlier));
    });

    testWidgets('an unconfirmed send 48 hours old turns stale until an ack', (
      tester,
    ) async {
      final earlier = DateTime(2026, 11, 20, 9);
      final store = await WatchStatusStore.open();
      final key = watchAccountKey(accountA);
      await store.setConfirmedAt(key, earlier);
      await store.setUnconfirmedSince(key, DateTime(2026, 11, 22, 8));
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.container.read(watchStatusProvider), WatchStale(earlier));
      h.link.incoming.add(_ack(_idOf(h.link.contexts.last, 'health_snapshot')));
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(h.container.read(watchStatusProvider), WatchSynced(confirmedNow));
    });

    testWidgets('a reachability change refreshes status and resends nothing', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.link.contexts, hasLength(1));
      expect(h.container.read(watchLinkStateProvider).device.reachable, isTrue);
      h.link.deviceOverride = const WatchDeviceStatus(
        supported: true,
        paired: true,
        installed: true,
        reachable: false,
      );
      h.link.reachabilityChanges.add(null);
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.link.contexts, hasLength(1));
      expect(
        h.container.read(watchLinkStateProvider).device.reachable,
        isFalse,
      );
    });

    testWidgets('no message subscription while the device is unsupported', (
      tester,
    ) async {
      final h = _Harness(tester);
      h.link.deviceOverride = WatchDeviceStatus.unsupported;
      await h.start();
      await _elapse(tester, const Duration(seconds: 5));
      expect(h.link.messageListens, 0);
    });

    testWidgets('messages are subscribed once the device is supported', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.start();
      expect(h.link.messageListens, 0);
      await _elapse(tester, const Duration(seconds: 3));
      h.link.stateChanges.add(null);
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.link.messageListens, 1);
    });

    testWidgets('startMessages runs once, after the controller subscribes', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.stateChanges.add(null);
      await _elapse(tester, const Duration(seconds: 3));
      expect(h.link.startedWithListener, [true]);
    });

    testWidgets('no startMessages for an unsupported device', (tester) async {
      final h = _Harness(tester);
      h.link.deviceOverride = WatchDeviceStatus.unsupported;
      await h.start();
      await _elapse(tester, const Duration(seconds: 5));
      expect(h.link.startedWithListener, isEmpty);
    });
  });

  group('completed workouts from the watch', () {
    late Directory dir;
    late Store store;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('beyondrep-controller-');
      store = Store(getObjectBoxModel(), directory: dir.path);
    });
    tearDown(() {
      store.close();
      dir.deleteSync(recursive: true);
    });

    String completedJson({String? key}) {
      final json = jsonDecode(
        File(
          '../../contracts/watch_link/v1/fixtures/valid/'
          'completed_workout.json',
        ).readAsStringSync(),
      ) as Map<String, Object?>;
      json['account_key'] = key ?? watchAccountKey(accountA);
      return jsonEncode(json);
    }

    testWidgets('a completed_workout from the watch is imported and acked', (
      tester,
    ) async {
      final h = _Harness(tester, store: store);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.stateChanges.add(null);
      await _elapse(tester, const Duration(seconds: 3));
      final before = h.link.calls.where((c) => c.kind == 'transfer').length;
      h.link.incoming.add(completedJson());
      await _elapse(tester, const Duration(milliseconds: 50));
      expect(store.box<WorkoutSessionEntity>().count(), 1);
      final transfers = h.link.calls.where((c) => c.kind == 'transfer');
      expect(transfers.length, before + 1);
      final ack = h.link.transferred(before) as Ack;
      expect(ack.result, 'stored');
      expect(ack.accountKey, watchAccountKey(accountA));
      expect(ack.ackedMessageId, '77777777-3333-4333-8333-000000000009');
    });

    testWidgets("another account's completed_workout gets no ack", (
      tester,
    ) async {
      final h = _Harness(tester, store: store);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.stateChanges.add(null);
      await _elapse(tester, const Duration(seconds: 3));
      h.link.incoming.add(completedJson(key: watchAccountKey(accountB)));
      await _elapse(tester, const Duration(milliseconds: 50));
      expect(store.box<WorkoutSessionEntity>().count(), 0);
      expect(h.link.calls.where((c) => c.kind == 'transfer'), isEmpty);
    });

    testWidgets('a workout_link from the watch stores a receipt and is acked', (
      tester,
    ) async {
      store.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
          name: 'Phone workout',
          status: 'completed',
          startedAtMs: 1,
          completedAtMs: 2,
          originalOffsetMinutes: 0,
          updatedAtMs: 2,
        ),
      );
      final h = _Harness(tester, store: store);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.stateChanges.add(null);
      await _elapse(tester, const Duration(seconds: 3));
      final before = h.link.calls.where((c) => c.kind == 'transfer').length;
      final json = jsonDecode(
        File('../../contracts/watch_link/v1/fixtures/valid/workout_link.json')
            .readAsStringSync(),
      ) as Map<String, Object?>;
      json['account_key'] = watchAccountKey(accountA);
      h.link.incoming.add(jsonEncode(json));
      await _elapse(tester, const Duration(milliseconds: 50));
      expect(store.box<WatchWorkoutReceiptEntity>().count(), 1);
      final ack = h.link.transferred(before) as Ack;
      expect(ack.result, 'stored');
      expect(ack.ackedMessageId, '77777777-3333-4333-8333-000000000020');
    });

    testWidgets('a workout_health from the watch reaches the health inbox and '
        'is acked', (tester) async {
      final writer = FakeHealthWorkoutWriter(isIos: false);
      final repository = ObjectBoxHealthExportRepository(store)
        ..enable(accountA, DateTime.utc(2026, 10, 1));
      final h = _Harness(
        tester,
        store: store,
        extraOverrides: [
          watchWorkoutHealthInboxProvider.overrideWith(
            (ref) => WatchWorkoutHealthInbox(
              link: ref.read(watchLinkProvider),
              signedInUserId: () => accountA,
              ids: _Ids(),
              clock: () => DateTime.utc(2026, 11, 24, 8),
              workout: (uuid) => watchWorkoutCandidate(store, uuid),
              repository: repository,
              writer: writer,
            ),
          ),
        ],
      );
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.stateChanges.add(null);
      await _elapse(tester, const Duration(seconds: 3));
      h.link.incoming.add(completedJson());
      await _elapse(tester, const Duration(milliseconds: 50));
      final before = h.link.calls.where((c) => c.kind == 'transfer').length;
      final json = jsonDecode(
        File('../../contracts/watch_link/v1/fixtures/valid/workout_health.json')
            .readAsStringSync(),
      ) as Map<String, Object?>;
      json['account_key'] = watchAccountKey(accountA);
      h.link.incoming.add(jsonEncode(json));
      await _elapse(tester, const Duration(milliseconds: 50));
      expect(writer.writes, hasLength(1));
      final ack = h.link.transferred(before) as Ack;
      expect(ack.result, 'stored');
      expect(ack.ackedMessageId, '77777777-3333-4333-8333-000000000040');
    });

    testWidgets('an ack message is still handled as before', (tester) async {
      final h = _Harness(tester, store: store);
      await h.start();
      await _elapse(tester, const Duration(seconds: 3));
      h.link.stateChanges.add(null);
      await _elapse(tester, const Duration(seconds: 3));
      h.link.incoming.add(_ack(_idOf(h.link.contexts.last, 'health_snapshot')));
      await _elapse(tester, const Duration(milliseconds: 10));
      expect(
        h.container.read(watchStatusProvider),
        WatchSynced(DateTime(2026, 11, 24, 8)),
      );
      expect(store.box<WorkoutSessionEntity>().count(), 0);
    });
  });
}
