import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/core/units/weight_unit_setting.dart';
import 'package:beyondrep/features/progress/data/objectbox_workout_history_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';

const sessionId = 'session-bodyweight';

class _Pounds extends WeightUnitSetting {
  @override
  LoadUnit build() => LoadUnit.lb;
}

void main() {
  late Directory directory;
  late Store store;
  late GoRouter router;
  late ObjectBoxWorkoutRepository repository;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-timed-ui-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    repository = ObjectBoxWorkoutRepository(store);
    ObjectBoxWorkoutLibraryRepository(store).ensureCatalogSeeded();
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

  void seed() {
    ObjectBoxLiveWorkoutEngine(store).startWorkout(
      sessionUuid: sessionId,
      quickName: 'Pull',
      startedAtUtc: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
      originalOffsetMinutes: 0,
    );
    var position = 0;
    void add(String id, String definition, String name, String equipment) {
      repository.addExercise(
        WorkoutExerciseRecord(
          uuid: 'exercise-$id',
          sessionUuid: sessionId,
          definitionUuid: definition,
          nameSnapshot: name,
          equipmentSnapshot: equipment,
          position: position++,
        ),
      );
      repository.saveSet(
        sessionUuid: sessionId,
        expectedRevision: repository.getSession(sessionId)!.revision,
        set: WorkoutSetRecord(
          uuid: 'set-$id',
          exerciseUuid: 'exercise-$id',
          position: 0,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.planned,
        ),
      );
    }

    add('pullup', 'builtin.v1.pull-up', 'Pull-up', 'Bodyweight, Pull-up bar');
    add('squat', 'builtin.v1.squat', 'Squat', 'Barbell');
  }

  Future<void> show(WidgetTester tester, {bool pounds = false}) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
          ),
          if (pounds) weightUnitProvider.overrideWith(_Pounds.new),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a bodyweight exercise says added weight is optional', (
    tester,
  ) async {
    seed();
    await show(tester);
    expect(
      find.byKey(const ValueKey('added-weight-note-exercise-pullup')),
      findsOneWidget,
    );
    expect(find.text('+kg'), findsOneWidget);
    // The field stays available, and empty is a valid bodyweight set.
    expect(find.byKey(const ValueKey('weight-set-pullup')), findsOneWidget);
  });

  testWidgets('a loaded exercise has no added weight wording', (tester) async {
    seed();
    await show(tester);
    expect(
      find.byKey(const ValueKey('added-weight-note-exercise-squat')),
      findsNothing,
    );
    expect(find.text('kg'), findsOneWidget);
  });

  testWidgets('empty sets follow the pounds setting in the column header', (
    tester,
  ) async {
    seed();
    await show(tester, pounds: true);
    expect(find.text('+lb'), findsOneWidget);
    expect(find.text('lb'), findsOneWidget);
    expect(find.text('kg'), findsNothing);
  });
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
