import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_health_overview.dart';

/// Records every set the page asks to save, then saves it.
class _RecordingActions extends RepositoryWorkoutActions {
  _RecordingActions(Ref ref, this.saved)
    : super(
        ref.read(liveWorkoutEngineProvider),
        ref.read(workoutRepositoryProvider),
        ref.read(workoutLibraryRepositoryProvider),
        SecureUuidFactory(),
        programs: ref.read(programRepositoryProvider),
      );

  final List<WorkoutSetRecord> saved;

  @override
  void saveSet(
    WorkoutSessionRecord session,
    WorkoutSetRecord set, {
    int? restSeconds,
  }) {
    saved.add(set);
    super.saveSet(session, set, restSeconds: restSeconds);
  }
}

void main() {
  late Directory directory;
  late Store store;
  late GoRouter router;
  late List<WorkoutSetRecord> saved;
  const sessionUuid = 'session-stretch';
  const question = 'How hard was that? (optional)';

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-stretch-ui-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    saved = [];
    router = GoRouter(
      initialLocation: '/train/workout',
      routes: [
        GoRoute(
          path: '/train/workout',
          builder: (_, _) => const ActiveWorkoutPage(),
        ),
      ],
    );
  });

  tearDown(() {
    router.dispose();
    store.close();
    directory.deleteSync(recursive: true);
  });

  /// A workout with one hamstring stretch of two planned sets.
  void seed() {
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: 'builtin.v1.hamstring-stretch',
        name: 'Hamstring stretch',
        muscleGroup: 'Legs',
        movementCategory: 'Mobility',
        inputMode: 'duration',
        isBuiltIn: true,
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
    final engine = ObjectBoxLiveWorkoutEngine(store);
    final repo = ObjectBoxWorkoutRepository(store);
    engine.startWorkout(
      sessionUuid: sessionUuid,
      quickName: 'Stretch',
      startedAtUtc: DateTime.now().toUtc(),
      originalOffsetMinutes: 0,
    );
    repo.addExercise(
      WorkoutExerciseRecord(
        uuid: 'exercise-a',
        sessionUuid: sessionUuid,
        definitionUuid: 'builtin.v1.hamstring-stretch',
        nameSnapshot: 'Hamstring stretch',
        muscleSnapshot: '',
        position: 0,
      ),
    );
    for (var i = 0; i < 2; i++) {
      repo.saveSet(
        sessionUuid: sessionUuid,
        expectedRevision: repo.getSession(sessionUuid)!.revision,
        set: WorkoutSetRecord(
          uuid: 'set-$i',
          exerciseUuid: 'exercise-a',
          position: i,
          kind: WorkoutSetKind.warmup,
          status: WorkoutSetStatus.planned,
        ),
      );
    }
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          fakeHealthOverview(FakeHealthOverviewController(null)),
          workoutActionsProvider.overrideWith(
            (ref) => _RecordingActions(ref, saved),
          ),
          ...catalogTestOverrides(
            state: const CatalogState(status: CatalogStatus.unavailable),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String badge(WidgetTester tester, int n) => tester
      .widget<Text>(
        find.descendant(
          of: find.byTooltip('Set $n options'),
          matching: find.byType(Text),
        ),
      )
      .data!;

  testWidgets('a timer and seconds only, sets numbered 1 and 2', (
    tester,
  ) async {
    seed();
    await open(tester);
    expect(find.text('Timer'), findsOneWidget);
    expect(find.text('Sec'), findsOneWidget);
    expect(find.text('Reps'), findsNothing);
    expect(find.byKey(const ValueKey('seconds-set-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('weight-set-0')), findsNothing);
    expect([badge(tester, 1), badge(tester, 2)], ['1', '2']);
    expect(find.text('W'), findsNothing);
  });

  testWidgets('the options sheet has no Set type, Load unit, Effort or '
      'drop', (tester) async {
    seed();
    await open(tester);
    await tester.tap(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    expect(find.text('Set 1 options'), findsWidgets);
    expect(find.text('Set type'), findsNothing);
    expect(find.text('Load unit'), findsNothing);
    expect(find.text('Effort (RPE, optional)'), findsNothing);
    expect(find.text('Add a drop'), findsNothing);
    expect(find.text('Remove set'), findsOneWidget);
  });

  testWidgets('completing a set saves a warm-up and asks no effort', (
    tester,
  ) async {
    seed();
    await open(tester);
    await tester.enterText(find.byKey(const ValueKey('seconds-set-0')), '45');
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    expect(saved.single.kind, WorkoutSetKind.warmup);
    expect(saved.single.durationSeconds, 45);
    expect(saved.single.rpe, isNull);
    expect(saved.single.loadGrams, isNull);
    final stored = ObjectBoxWorkoutRepository(store)
        .getSession(sessionUuid)!
        .sets
        .firstWhere((s) => s.uuid == 'set-0');
    expect(stored.kind, WorkoutSetKind.warmup);
    expect(stored.durationSeconds, 45);
    expect(find.text(question), findsNothing);
    expect(find.text('Easy'), findsNothing);
    expect(badge(tester, 1), '1');
  });

  testWidgets('a live exercise with no definition keeps its set type', (
    tester,
  ) async {
    final engine = ObjectBoxLiveWorkoutEngine(store);
    final repo = ObjectBoxWorkoutRepository(store);
    engine.startWorkout(
      sessionUuid: sessionUuid,
      quickName: 'Lift',
      startedAtUtc: DateTime.now().toUtc(),
      originalOffsetMinutes: 0,
    );
    repo.addExercise(
      const WorkoutExerciseRecord(
        uuid: 'exercise-a',
        sessionUuid: sessionUuid,
        nameSnapshot: 'Lift',
        position: 0,
      ),
    );
    repo.saveSet(
      sessionUuid: sessionUuid,
      expectedRevision: repo.getSession(sessionUuid)!.revision,
      set: const WorkoutSetRecord(
        uuid: 'set-0',
        exerciseUuid: 'exercise-a',
        position: 0,
        kind: WorkoutSetKind.warmup,
        status: WorkoutSetStatus.planned,
      ),
    );
    await open(tester);
    expect(badge(tester, 1), 'W');
    await tester.tap(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    expect(find.text('Set type'), findsOneWidget);
  });

  testWidgets('no overflow at text scale 2.0 on a phone', (tester) async {
    seed();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          fakeHealthOverview(FakeHealthOverviewController(null)),
          ...catalogTestOverrides(),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.dark),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
