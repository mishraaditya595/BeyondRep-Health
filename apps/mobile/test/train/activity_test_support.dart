import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/progress/data/objectbox_workout_history_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/progress_page.dart';
import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/outdoor_route_recorder.dart';
import 'package:beyondrep/features/train/train_page.dart';
import 'package:beyondrep/features/today/today_page.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_health_overview.dart';

/// A real ObjectBox store, a router with Train, the logger and Progress, and a
/// clock the test moves.
class ActivityHarness {
  late Directory directory;
  late Store store;
  late GoRouter router;
  DateTime now = DateTime.utc(2026, 11, 29, 10);
  late ObjectBoxLiveWorkoutEngine engine;

  void setUp({String initialLocation = '/train'}) {
    now = DateTime.utc(2026, 11, 29, 10);
    directory = Directory.systemTemp.createTempSync('beyondrep-activity-ui-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    engine = ObjectBoxLiveWorkoutEngine(store);
    router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/train',
          builder: (_, _) => const Scaffold(body: TrainPage()),
        ),
        GoRoute(
          path: '/train/workout',
          builder: (_, _) => const ActiveWorkoutPage(),
        ),
        GoRoute(
          path: '/today',
          builder: (_, _) => const Scaffold(body: TodayPage()),
        ),
        GoRoute(
          path: '/progress',
          builder: (_, _) => const Scaffold(body: ProgressPage()),
        ),
        GoRoute(
          path: '/progress/workouts/:id',
          builder: (_, state) => WorkoutHistoryDetailPage(
            sessionUuid: state.pathParameters['id']!,
          ),
        ),
      ],
    );
  }

  WorkoutHistorySnapshot history() =>
      ObjectBoxWorkoutHistoryRepository(store).readCompleted();

  void tearDown() {
    router.dispose();
    store.close();
    directory.deleteSync(recursive: true);
  }

  Future<void> show(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size? size,
    List<Override> overrides = const [],
  }) async {
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          ...overrides,
          workoutClockProvider.overrideWith(
            (ref) =>
                () => now,
          ),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
          ),
          fakeHealthOverview(FakeHealthOverviewController(null)),
          ...catalogTestOverrides(
            state: const CatalogState(status: CatalogStatus.unavailable),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(brightness),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Starts an activity straight on the engine, [startedAgo] before [now].
  WorkoutSessionRecord startActivity({
    String uuid = '00000000-0000-4000-8000-0000000000a1',
    ActivityKind kind = ActivityKind.run,
    Duration startedAgo = Duration.zero,
    String? name,
  }) => engine.startActivity(
    sessionUuid: uuid,
    kind: kind,
    indoor: true,
    name: name,
    startedAtUtc: now.subtract(startedAgo),
    originalOffsetMinutes: 330,
  );

  /// Starts an outdoor activity straight on the engine.
  WorkoutSessionRecord startOutdoor({
    String uuid = '00000000-0000-4000-8000-0000000000a2',
    ActivityKind kind = ActivityKind.run,
    Duration startedAgo = Duration.zero,
    String? name,
  }) => engine.startActivity(
    sessionUuid: uuid,
    kind: kind,
    indoor: false,
    name: name,
    startedAtUtc: now.subtract(startedAgo),
    originalOffsetMinutes: 330,
  );

  /// A finished activity [minutes] long that ended at [now].
  WorkoutSessionRecord finishedActivity({
    String uuid = '00000000-0000-4000-8000-0000000000b1',
    ActivityKind kind = ActivityKind.run,
    int minutes = 30,
    Duration? length,
    int? meters,
    int? effort,
  }) {
    final started = engine.startActivity(
      sessionUuid: uuid,
      kind: kind,
      indoor: true,
      startedAtUtc: now.subtract(length ?? Duration(minutes: minutes)),
      originalOffsetMinutes: 330,
    );
    return engine.finishActivity(
      uuid,
      expectedRevision: started.revision,
      finishedAtUtc: now,
      distanceMeters: meters,
      effort: effort,
    );
  }
}

class _ImmediateHistoryRepository implements WorkoutHistoryRepository {
  _ImmediateHistoryRepository(Store store)
    : _native = ObjectBoxWorkoutHistoryRepository(store);
  final ObjectBoxWorkoutHistoryRepository _native;
  @override
  WorkoutHistorySnapshot readCompleted() => _native.readCompleted();
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() async => readCompleted();
}

/// Stands in for the GPS recorder: publishes the state a test sets and
/// records hold and release calls.
class FakeOutdoorRecorder extends OutdoorRouteRecorder {
  FakeOutdoorRecorder(this._initial);
  final OutdoorLiveState? _initial;
  final holds = <DateTime>[];
  var releases = 0;

  Override get asOverride => outdoorRecorderProvider.overrideWith(() => this);

  @override
  OutdoorLiveState? build() => _initial;

  void emit(OutdoorLiveState? value) => state = value;

  /// Thrown by [hold] when set, after recording the call.
  Object? holdError;

  @override
  Future<void> hold(DateTime finishTappedAtUtc) async {
    holds.add(finishTappedAtUtc);
    if (holdError != null) throw holdError!;
  }

  @override
  void release() => releases++;
}

OutdoorLiveState outdoorLive({
  GpsSignal signal = GpsSignal.good,
  int? distanceMeters,
  bool autoPaused = false,
  int autoPausedMs = 0,
  double? currentSpeedMps,
}) => OutdoorLiveState(
  signal: signal,
  distanceMeters: distanceMeters,
  autoPaused: autoPaused,
  autoPausedMs: autoPausedMs,
  currentSpeedMps: currentSpeedMps,
);
