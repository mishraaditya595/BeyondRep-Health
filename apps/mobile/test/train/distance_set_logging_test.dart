import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/progress/data/objectbox_workout_history_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';

const sessionId = 'session-carry';

/// Logging carries, sleds and loaded holds in the workout logger
/// (docs/superpowers/specs/2026-12-14-carry-sled-sprint-logging-design.md).
void main() {
  late Directory directory;
  late Store store;
  late GoRouter router;
  late ObjectBoxWorkoutRepository repository;
  var position = 0;

  setUp(() {
    position = 0;
    directory = Directory.systemTemp.createTempSync('beyondrep-carry-ui-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    repository = ObjectBoxWorkoutRepository(store);
    final library = ObjectBoxWorkoutLibraryRepository(store)
      ..ensureCatalogSeeded();
    library.saveCustomExercise(
      uuid: 'custom-farmer',
      name: 'Farmer carry',
      primaryMuscles: const ['forearms'],
      equipment: 'Dumbbell',
      mode: 'distance_load',
    );
    library.saveCustomExercise(
      uuid: 'custom-hold',
      name: 'Weighted plank',
      primaryMuscles: const ['abs'],
      equipment: 'Plate',
      mode: 'duration_load',
    );
    router = GoRouter(
      initialLocation: '/train/workout',
      routes: [
        GoRoute(
          path: '/train/workout',
          builder: (_, _) => const ActiveWorkoutPage(),
        ),
        GoRoute(path: '/train', builder: (_, _) => const Text('Train')),
      ],
    );
  });

  tearDown(() {
    router.dispose();
    store.close();
    directory.deleteSync(recursive: true);
  });

  void addExercise(String session, String id, String definition, String name) {
    repository.addExercise(
      WorkoutExerciseRecord(
        uuid: '$session-$id',
        sessionUuid: session,
        definitionUuid: definition,
        nameSnapshot: name,
        position: position++,
      ),
    );
  }

  /// A workout with one planned set of the [ids] exercises.
  void seed(List<String> ids) {
    ObjectBoxLiveWorkoutEngine(store).startWorkout(
      sessionUuid: sessionId,
      quickName: 'Carries',
      startedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
      originalOffsetMinutes: 0,
    );
    for (final id in ids) {
      addExercise(sessionId, id, 'custom-$id', id);
      repository.saveSet(
        sessionUuid: sessionId,
        expectedRevision: repository.getSession(sessionId)!.revision,
        set: WorkoutSetRecord(
          uuid: 'set-$id',
          exerciseUuid: '$sessionId-$id',
          position: 0,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.planned,
        ),
      );
    }
  }

  Future<void> show(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size size = const Size(800, 3000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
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

  WorkoutSetEntity saved(String uuid) => store
      .box<WorkoutSetEntity>()
      .query(WorkoutSetEntity_.uuid.equals(uuid))
      .build()
      .findFirst()!;

  testWidgets('a carry card logs load and metres', (tester) async {
    seed(['farmer']);
    await show(tester);
    expect(find.text('kg'), findsOneWidget);
    expect(find.text('m'), findsOneWidget);
    expect(find.text('Reps'), findsNothing);
    expect(find.text('Sec'), findsNothing);
    expect(find.byKey(const ValueKey('metres-set-farmer')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('metres-set-farmer')),
      '20',
    );
    await tester.enterText(
      find.byKey(const ValueKey('weight-set-farmer')),
      '60',
    );
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    final set = saved('set-farmer');
    expect(set.status, 'completed');
    expect(set.distanceMeters, 20);
    expect(set.loadGrams, 60000);
    expect(set.reps, isNull);
    expect(set.durationSeconds, isNull);
  });

  testWidgets('the m and Sec headers read as Metres and Seconds', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    seed(['farmer', 'hold']);
    await show(tester);
    // The header row merges into one label per card, a line per column.
    expect(
      tester.getSemantics(find.text('m')).label.split('\n'),
      allOf(contains('Metres'), isNot(contains('m'))),
    );
    expect(
      tester.getSemantics(find.text('Sec')).label.split('\n'),
      allOf(contains('Seconds'), isNot(contains('Sec'))),
    );
    semantics.dispose();
  });

  testWidgets('a loaded hold card logs load and seconds', (tester) async {
    seed(['hold']);
    await show(tester);
    expect(find.text('kg'), findsOneWidget);
    expect(find.text('Sec'), findsOneWidget);
    expect(find.text('Timer'), findsNothing);
    expect(find.text('Start timer'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('seconds-set-hold')),
      '45',
    );
    await tester.enterText(find.byKey(const ValueKey('weight-set-hold')), '20');
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    final set = saved('set-hold');
    expect(set.durationSeconds, 45);
    expect(set.loadGrams, 20000);
    expect(set.reps, isNull);
  });

  testWidgets('a restored carry with no definition still logs metres', (
    tester,
  ) async {
    ObjectBoxLiveWorkoutEngine(store).startWorkout(
      sessionUuid: sessionId,
      quickName: 'Carries',
      startedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
      originalOffsetMinutes: 0,
    );
    repository.addExercise(
      const WorkoutExerciseRecord(
        uuid: 'gone',
        sessionUuid: sessionId,
        nameSnapshot: 'Sled push',
        position: 0,
      ),
    );
    repository.saveSet(
      sessionUuid: sessionId,
      expectedRevision: repository.getSession(sessionId)!.revision,
      set: WorkoutSetRecord(
        uuid: 'set-gone',
        exerciseUuid: 'gone',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        distanceMeters: 30,
        loadGrams: 100000,
        completedAtUtc: DateTime.now().toUtc(),
      ),
    );
    await show(tester);
    expect(find.text('m'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('metres-set-gone')),
        matching: find.byType(TextField),
      ),
    );
    expect(field.controller!.text, '30');
  });

  /// Finishes a workout two days ago with one 60 kg farmer carry set.
  void finishPreviousCarry({required int metres, int? seconds}) {
    final engine = ObjectBoxLiveWorkoutEngine(store);
    engine.startWorkout(
      sessionUuid: 'old',
      quickName: 'Old',
      startedAtUtc: DateTime.now().toUtc().subtract(const Duration(days: 2)),
      originalOffsetMinutes: 0,
    );
    addExercise('old', 'farmer', 'custom-farmer', 'Farmer carry');
    repository.saveSet(
      sessionUuid: 'old',
      expectedRevision: repository.getSession('old')!.revision,
      set: WorkoutSetRecord(
        uuid: 'old-set',
        exerciseUuid: 'old-farmer',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        distanceMeters: metres,
        durationSeconds: seconds,
        loadGrams: 60000,
        completedAtUtc: DateTime.now().toUtc().subtract(
          const Duration(days: 2),
        ),
      ),
    );
    engine.finishWorkout(
      'old',
      expectedRevision: repository.getSession('old')!.revision,
      finishedAtUtc: DateTime.now().toUtc().subtract(
        const Duration(days: 2, minutes: -10),
      ),
    );
  }

  testWidgets('Use previous from a 60 kg 20 m carry fills both fields', (
    tester,
  ) async {
    finishPreviousCarry(metres: 20);
    seed(['farmer']);
    await show(tester);
    await tester.tap(find.byTooltip('Use previous 60kg · 20 m'));
    await tester.pump();
    String text(String key) => tester
        .widget<TextField>(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(TextField),
          ),
        )
        .controller!
        .text;
    expect(text('metres-set-farmer'), '20');
    expect(text('weight-set-farmer'), '60.0');
  });

  testWidgets('Previous reads a long carry in km and leads with distance', (
    tester,
  ) async {
    finishPreviousCarry(metres: 1500, seconds: 600);
    seed(['farmer']);
    await show(tester);
    expect(find.byTooltip('Use previous 60kg · 1.5 km'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('whole logger with carry and hold fits 2x text at 320x640, '
        '${brightness.name}', (tester) async {
      seed(['farmer', 'hold']);
      await show(
        tester,
        brightness: brightness,
        textScale: 2,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 10; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });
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
