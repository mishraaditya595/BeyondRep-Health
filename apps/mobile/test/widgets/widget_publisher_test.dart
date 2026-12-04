import 'dart:async';
import 'dart:convert';

import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/features/account/account_auth_controller.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/train_library_state.dart';
import 'package:beyondrep/features/watch/application/live_watch_workout.dart';
import 'package:beyondrep/features/watch/domain/watch_account_key.dart';
import 'package:beyondrep/features/widgets/application/widget_publisher.dart';
import 'package:beyondrep/features/widgets/data/widget_store.dart';
import 'package:beyondrep/features/widgets/domain/widget_snapshot.dart';
import 'package:beyondrep/features/workouts/domain/live_workout_engine.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_account_auth.dart';
import '../support/fake_health_overview.dart';
import '../support/health_overview_fixtures.dart';

class _FakeStore implements WidgetStore {
  /// The calls in order: publish with the json after a colon, and clear.
  final events = <String>[];
  Completer<void>? holdPublish;
  int failPublishes = 0;

  List<String> get published => [
    for (final e in events)
      if (e.startsWith('publish:')) e.substring(8),
  ];
  int get clears => events.where((e) => e == 'clear').length;

  @override
  Future<void> publish(String json) async {
    events.add('publish:$json');
    await holdPublish?.future;
    if (failPublishes > 0) {
      failPublishes--;
      throw StateError('synthetic store failure');
    }
  }

  @override
  Future<void> clear() async => events.add('clear');

  @override
  Future<String?> takeLaunchLink() async => null;

  @override
  Stream<String> get links => const Stream.empty();
}

class _LiveWatch extends LiveWatchWorkoutController {
  @override
  LiveWatchState build() => const LiveWatchState();
}

const _lib = WorkoutLibrarySnapshot(exercises: [], plans: []);
final _now = DateTime(2026, 11, 24, 8);

class _Harness {
  _Harness(
    WidgetTester tester, {
    String user = accountA,
    this.historyLoading = false,
    bool historyError = false,
    bool healthLoading = false,
    bool noOverview = false,
    bool clockThrows = false,
    ActiveWorkoutView? phoneWorkout,
    List<Override> extra = const [],
  }) : store = _FakeStore() {
    api = FakeAuthApi()..sessionId = user;
    bound = FakeBoundAccountStore()..saved = user;
    auth = controller(api, bound);
    health = FakeHealthOverviewController(
      noOverview ? null : overview(ownerId: user, readAt: _now),
      pending: healthLoading,
    );
    container = ProviderContainer(
      overrides: [
        accountAuthControllerProvider.overrideWithValue(auth),
        widgetStoreProvider.overrideWithValue(store),
        wallClockProvider.overrideWithValue(
          clockThrows
              ? () => throw const FormatException('x')
              : () => clockNow ?? _now,
        ),
        localNowProvider.overrideWithValue(_now),
        trainLibraryProvider.overrideWith((ref) async => _lib),
        programRoutineProvider.overrideWithValue(null),
        muscleRecoveryProvider.overrideWithValue(const MuscleRecovery({})),
        activeWorkoutProvider.overrideWithValue(
          AsyncData<ActiveWorkoutView?>(phoneWorkout),
        ),
        liveWatchWorkoutProvider.overrideWith(_LiveWatch.new),
        completedWorkoutHistoryProvider.overrideWith((ref) {
          historyReads++;
          if (historyLoading) return Completer<WorkoutHistorySnapshot>().future;
          if (historyError) throw StateError('synthetic history failure');
          return Future.value(const WorkoutHistorySnapshot(sessions: []));
        }),
        fakeHealthOverview(health),
        ...extra,
      ],
    );
    addTearDown(() async {
      container.dispose();
      auth.dispose();
      await api.dispose();
    });
  }

  final _FakeStore store;

  /// When set, the wall clock reads this; assign it to move time forward.
  DateTime? clockNow;
  final bool historyLoading;
  int historyReads = 0;
  late final FakeAuthApi api;
  late final FakeBoundAccountStore bound;
  late final AccountAuthController auth;
  late final FakeHealthOverviewController health;
  late final ProviderContainer container;

  Future<void> start() async {
    await auth.restore();
    container.read(widgetPublisherProvider);
    // Load every input the publisher waits for.
    container.listen(completedWorkoutHistoryProvider, (_, _) {});
    if (!historyLoading) {
      try {
        await container.read(completedWorkoutHistoryProvider.future);
      } catch (_) {}
    }
    await container.read(trainLibraryProvider.future);
    container.listen(healthOverviewProvider, (_, _) {});
    if (!health.pending) await container.read(healthOverviewProvider.future);
  }
}

Future<void> _elapse(WidgetTester tester, Duration d) async {
  await tester.pump(d);
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
}

Map<String, Object?> _decode(String json) =>
    jsonDecode(json) as Map<String, Object?>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(resetWidgetPublisherForTest);

  testWidgets('publishes the snapshot once, after the debounce', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(milliseconds: 1900));
    expect(h.store.published, isEmpty);
    await _elapse(tester, const Duration(milliseconds: 200));
    expect(h.store.published, hasLength(1));
    final json = _decode(h.store.published.single);
    expect(json['account_key'], watchAccountKey(accountA));
    expect(json['schema_version'], 1);
  });

  testWidgets('an unchanged snapshot is not published again', (tester) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, hasLength(1));
    final changed = overview(
      ownerId: accountA,
      readAt: _now.add(const Duration(minutes: 1)),
      energy: null,
    );
    h.health.replace(changed);
    await _elapse(tester, const Duration(milliseconds: 500));
    h.container.invalidate(completedWorkoutHistoryProvider);
    await _elapse(tester, const Duration(milliseconds: 500));
    h.health.replace(changed);
    await _elapse(tester, const Duration(seconds: 3));
    // The snapshot did not change, so nothing more is written.
    expect(h.store.published, hasLength(1));
  });

  testWidgets('a clock that only moved is not published again', (tester) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, hasLength(1));
    h.clockNow = _now.add(const Duration(minutes: 5));
    h.container.invalidate(completedWorkoutHistoryProvider);
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, hasLength(1));
  });

  testWidgets('both times come from one clock reading across midnight', (
    tester,
  ) async {
    final h = _Harness(tester);
    // The cached local time says yesterday; the clock is already past midnight.
    h.clockNow = DateTime(2026, 11, 25, 0, 5);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    final json = _decode(h.store.published.single);
    expect(json['local_date'], '2026-11-25');
    WidgetSnapshot.fromJson(json);
  });

  testWidgets('a failed native write is retried on the next trigger', (
    tester,
  ) async {
    final h = _Harness(tester);
    h.store.failPublishes = 1;
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, hasLength(1));
    h.container.invalidate(completedWorkoutHistoryProvider);
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, hasLength(2));
  });

  testWidgets('a changed snapshot after the burst is published once', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, hasLength(1));
    // An active phone workout changes the snapshot; three triggers, one write.
    h.container.updateOverrides([
      accountAuthControllerProvider.overrideWithValue(h.auth),
      widgetStoreProvider.overrideWithValue(h.store),
      wallClockProvider.overrideWithValue(() => _now),
      localNowProvider.overrideWithValue(_now),
      trainLibraryProvider.overrideWith((ref) async => _lib),
      programRoutineProvider.overrideWithValue(null),
      muscleRecoveryProvider.overrideWithValue(const MuscleRecovery({})),
      activeWorkoutProvider.overrideWithValue(
        AsyncData<ActiveWorkoutView?>(_phoneView()),
      ),
      liveWatchWorkoutProvider.overrideWith(_LiveWatch.new),
      completedWorkoutHistoryProvider.overrideWith(
        (ref) async => const WorkoutHistorySnapshot(sessions: []),
      ),
      fakeHealthOverview(h.health),
    ]);
    for (var i = 0; i < 3; i++) {
      h.container.invalidate(completedWorkoutHistoryProvider);
      await _elapse(tester, const Duration(milliseconds: 300));
    }
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, hasLength(2));
    final active =
        (_decode(h.store.published.last)['training']! as Map)['active_session']
            as Map;
    expect(active['source'], 'phone');
  });

  testWidgets('skips while the history is loading', (tester) async {
    final h = _Harness(tester, historyLoading: true);
    await h.start();
    await _elapse(tester, const Duration(seconds: 5));
    expect(h.store.published, isEmpty);
  });

  testWidgets('skips when the history failed', (tester) async {
    final h = _Harness(tester, historyError: true);
    await h.start();
    await _elapse(tester, const Duration(seconds: 5));
    expect(h.store.published, isEmpty);
  });

  testWidgets('skips while the health overview is loading', (tester) async {
    final h = _Harness(tester, healthLoading: true);
    await h.start();
    await _elapse(tester, const Duration(seconds: 5));
    expect(h.store.published, isEmpty);
  });

  testWidgets('no overview means no health block', (tester) async {
    final h = _Harness(tester, noOverview: true);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, hasLength(1));
    expect(_decode(h.store.published.single).containsKey('health'), isFalse);
  });

  testWidgets('another account\'s overview is never published', (tester) async {
    final h = _Harness(tester);
    await h.start();
    h.health.replace(overview(ownerId: accountB, readAt: _now));
    await _elapse(tester, const Duration(seconds: 3));
    for (final json in h.store.published) {
      expect(_decode(json).containsKey('health'), isFalse);
    }
  });

  testWidgets('a user change before dispose cancels the pending publish', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.start();
    // The change arrives while the debounce is pending.
    await _elapse(tester, const Duration(milliseconds: 500));
    h.api.sessionId = null;
    await h.auth.signOut();
    await _elapse(tester, const Duration(seconds: 5));
    expect(h.store.published, isEmpty);
  });

  testWidgets('dispose cancels the timer and clears the store', (tester) async {
    final h = _Harness(tester);
    await h.start();
    h.container.dispose();
    await _elapse(tester, const Duration(seconds: 5));
    expect(h.store.published, isEmpty);
    expect(h.store.events, ['clear']);
  });

  testWidgets('publish after dispose is dropped', (tester) async {
    final h = _Harness(tester);
    h.store.holdPublish = Completer<void>();
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    // The first write is still in flight; a change queues the next one.
    expect(h.store.published, hasLength(1));
    h.health.replace(
      overview(
        ownerId: accountA,
        readAt: _now.add(const Duration(minutes: 5)),
        energy: null,
      ),
    );
    h.container.invalidate(completedWorkoutHistoryProvider);
    await _elapse(tester, const Duration(seconds: 3));
    h.container.dispose();
    h.store.holdPublish!.complete();
    await _elapse(tester, const Duration(seconds: 5));
    expect(h.store.events.last, 'clear');
    expect(h.store.published, hasLength(1));
  });

  testWidgets('a different account than last time clears before publishing', (
    tester,
  ) async {
    final first = _Harness(tester);
    await first.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(first.store.published, hasLength(1));

    final second = _Harness(tester, user: accountB);
    await second.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(second.store.events.first, 'clear');
    expect(second.store.published, hasLength(1));
    expect(
      second.store.events.indexOf('clear'),
      lessThan(second.store.events.indexWhere((e) => e.startsWith('publish'))),
    );
  });

  testWidgets('the same account again does not clear first', (tester) async {
    final first = _Harness(tester);
    await first.start();
    await _elapse(tester, const Duration(seconds: 3));
    final second = _Harness(tester);
    await second.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(second.store.events.first, startsWith('publish:'));
  });

  testWidgets('store errors are caught and logged by type only', (
    tester,
  ) async {
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    final h = _Harness(tester);
    h.store.failPublishes = 1;
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(logs, contains('widget publish failed: StateError'));
    expect(logs.join(), isNot(contains('synthetic')));
    // The failed write did not count as published: resume retries it.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, hasLength(2));
    // Restored in the body: the binding checks it before teardown runs.
    debugPrint = original;
  });

  testWidgets('a builder failure is caught', (tester) async {
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    final h = _Harness(tester, clockThrows: true);
    await h.start();
    await _elapse(tester, const Duration(seconds: 3));
    expect(h.store.published, isEmpty);
    expect(logs, contains('widget publish failed: FormatException'));
    debugPrint = original;
  });
}

ActiveWorkoutView _phoneView() => ActiveWorkoutView(
  WorkoutSessionRecord(
    uuid: '00000000-0000-4000-8000-000000000001',
    name: 'Synthetic push day',
    status: WorkoutStatus.inProgress,
    startedAtUtc: DateTime.utc(2026, 11, 24, 7),
    originalOffsetMinutes: 0,
    revision: 1,
  ),
  const WorkoutRecoveryCheckpoint(
    sessionUuid: '00000000-0000-4000-8000-000000000001',
    checkpointRevision: 1,
  ),
);
