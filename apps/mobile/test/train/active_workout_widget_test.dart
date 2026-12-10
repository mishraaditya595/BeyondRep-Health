import 'dart:io';

import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/train/train_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/objectbox.g.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_health_overview.dart';

/// The options sheet scrolls above its pinned Done button; bring the Remove
/// action into view the way a user would, then tap it.
Future<void> tapRemoveInOptionsSheet(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).last, const Offset(0, -400));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Remove set'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Remove set'));
  await tester.pumpAndSettle();
}

class _RefusingActions extends RepositoryWorkoutActions {
  _RefusingActions(Ref ref)
    : super(
        ref.read(liveWorkoutEngineProvider),
        ref.read(workoutRepositoryProvider),
        ref.read(workoutLibraryRepositoryProvider),
        SecureUuidFactory(),
        programs: ref.read(programRepositoryProvider),
      );

  @override
  void saveSet(
    WorkoutSessionRecord session,
    WorkoutSetRecord set, {
    int? restSeconds,
  }) => throw Exception('disk refused');
}

class _BrokenRecovery extends ObjectBoxLiveWorkoutEngine {
  _BrokenRecovery(super.store, this.calls);
  final List<int> calls;

  @override
  WorkoutSessionRecord? recoverActiveWorkout() {
    calls.add(calls.length);
    throw StateError('unreadable');
  }
}

void main() {
  late Directory directory;
  late Store store;
  late GoRouter router;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-workout-ui-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    router = GoRouter(
      initialLocation: '/train',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const TrainPage()),
        GoRoute(
          path: '/train/workout',
          builder: (_, _) => const ActiveWorkoutPage(),
        ),
        GoRoute(
          path: '/train/exercises/:id',
          builder: (_, state) => Scaffold(
            body: Text('exercise page ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );
  });

  tearDown(() {
    router.dispose();
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> showApp(
    WidgetTester tester, {
    CatalogState? catalog,
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          fakeHealthOverview(FakeHealthOverviewController(null)),
          ...overrides,
          ...catalogTestOverrides(
            state:
                catalog ??
                const CatalogState(status: CatalogStatus.unavailable),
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

  testWidgets('Train without a program offers Pick a program', (tester) async {
    await showApp(tester);
    expect(find.byTooltip('Pick a program'), findsOneWidget);
  });

  testWidgets('picking a catalogue-only exercise adds it to the workout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await showApp(
      tester,
      catalog: CatalogState(
        snapshot: catalogSnapshotOf([
          catalogExercise('builtin.v1.hip-thrust', 'Hip thrust'),
        ]),
        status: CatalogStatus.ready,
      ),
    );
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hip thrust'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
    await tester.pumpAndSettle();

    expect(store.box<WorkoutExerciseEntity>().count(), 1);
    final added = store.box<WorkoutExerciseEntity>().getAll().single;
    expect(added.definitionUuid, 'builtin.v1.hip-thrust');
    expect(added.nameSnapshot, 'Hip thrust');
    expect(added.primaryMusclesSnapshot, ['glutes']);
    expect(added.secondaryMusclesSnapshot, isEmpty);
    expect(find.text('Hip thrust'), findsOneWidget);
    expect(find.text('Add set'), findsOneWidget);
    final definition = store
        .box<ExerciseDefinitionEntity>()
        .query(ExerciseDefinitionEntity_.uuid.equals('builtin.v1.hip-thrust'))
        .build()
        .findFirst();
    expect(definition?.catalogVersion, 4);
  });

  testWidgets('live workout adds two exercises in tick order', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await showApp(
      tester,
      catalog: CatalogState(
        snapshot: catalogSnapshotOf([
          catalogExercise('builtin.v1.hip-thrust', 'Hip thrust'),
          catalogExercise('builtin.v1.bench', 'Bench press'),
        ]),
        status: CatalogStatus.ready,
      ),
    );
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hip thrust'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bench press'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 2'));
    await tester.pumpAndSettle();

    final rows = store.box<WorkoutExerciseEntity>().getAll()
      ..sort((a, b) => a.position.compareTo(b.position));
    expect(
      [for (final r in rows) r.nameSnapshot],
      ['Hip thrust', 'Bench press'],
    );
  });

  testWidgets('user removes planned and recorded sets from a workout', (
    tester,
  ) async {
    await showApp(tester);
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barbell bench press').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
    await tester.pumpAndSettle();
    for (var n = 0; n < 2; n++) {
      await tester.ensureVisible(find.text('Add set'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add set'));
      await tester.pumpAndSettle();
    }
    expect(store.box<WorkoutSetEntity>().count(), 2);

    // A planned set holds no recorded data, so it goes without a question.
    await tester.ensureVisible(find.byTooltip('Set 2 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Set 2 options'));
    await tester.pumpAndSettle();
    await tapRemoveInOptionsSheet(tester);
    await tester.pumpAndSettle();
    expect(find.text('Remove this set?'), findsNothing);
    expect(store.box<WorkoutSetEntity>().count(), 1);

    // A recorded set is deleted only after the user confirms.
    final fields = find.descendant(
      of: find.byType(SetEditorTile),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '60'); // load
    await tester.enterText(fields.at(1), '5'); // reps
    await tester.ensureVisible(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    await tapRemoveInOptionsSheet(tester);
    await tester.pumpAndSettle();
    expect(find.text('Remove this set?'), findsOneWidget);
    await tester.tap(find.text('Keep set'));
    await tester.pumpAndSettle();
    expect(store.box<WorkoutSetEntity>().count(), 1);

    await tester.ensureVisible(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    await tapRemoveInOptionsSheet(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove set').last);
    await tester.pumpAndSettle();
    expect(store.box<WorkoutSetEntity>().count(), 0);
  });

  testWidgets('swiping a set away deletes it, asking first when recorded', (
    tester,
  ) async {
    await showApp(tester);
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barbell bench press').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
    await tester.pumpAndSettle();
    for (var n = 0; n < 2; n++) {
      await tester.ensureVisible(find.text('Add set'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add set'));
      await tester.pumpAndSettle();
    }
    expect(store.box<WorkoutSetEntity>().count(), 2);

    // Planned set: gone with no question.
    await tester.drag(find.byType(SetEditorTile).last, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Remove this set?'), findsNothing);
    expect(store.box<WorkoutSetEntity>().count(), 1);

    // Recorded set: asks, and Keep set leaves it in place.
    final fields = find.descendant(
      of: find.byType(SetEditorTile),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '60'); // load
    await tester.enterText(fields.at(1), '5'); // reps
    await tester.ensureVisible(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SetEditorTile).first, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Remove this set?'), findsOneWidget);
    await tester.tap(find.text('Keep set'));
    await tester.pumpAndSettle();
    expect(store.box<WorkoutSetEntity>().count(), 1);
    expect(find.byType(SetEditorTile), findsOneWidget);

    await tester.drag(find.byType(SetEditorTile).first, const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove set').last);
    await tester.pumpAndSettle();
    expect(store.box<WorkoutSetEntity>().count(), 0);
  });

  testWidgets(
    'tapping the exercise name opens its page and back keeps typing',
    (tester) async {
      final handle = tester.ensureSemantics();
      await showApp(tester);
      await tester.tap(find.text('Quick workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add exercise'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Barbell bench press').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add set'));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(SetEditorTile),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(1), '8');
      await tester.pumpAndSettle();

      final definition = store
          .box<WorkoutExerciseEntity>()
          .getAll()
          .single
          .definitionUuid!;
      expect(find.bySemanticsLabel('Open Barbell bench press'), findsOneWidget);
      final target = find.ancestor(
        of: find.text('Barbell bench press'),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(target.first).height, greaterThanOrEqualTo(48));

      await tester.tap(find.text('Barbell bench press'));
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/train/exercises/${Uri.encodeComponent(definition)}',
      );
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('logger-finish')), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      handle.dispose();
    },
  );

  testWidgets('warm-up sets do not shift the working-set numbers', (
    tester,
  ) async {
    await showApp(tester);
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barbell bench press').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
    await tester.pumpAndSettle();
    for (var n = 0; n < 3; n++) {
      await tester.ensureVisible(find.text('Add set'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add set'));
      await tester.pumpAndSettle();
    }
    List<String> badges() => [
      for (var n = 1; n <= 3; n++)
        tester
            .widget<Text>(
              find.descendant(
                of: find.byTooltip('Set $n options'),
                matching: find.byType(Text),
              ),
            )
            .data!,
    ];
    expect(badges(), ['1', '2', '3']);

    await tester.ensureVisible(find.byTooltip('Set 2 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Set 2 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<WorkoutSetKind>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warm-up').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Set 2 is now a warm-up and the working sets stay consecutive.
    expect(badges(), ['1', 'W', '2']);
  });

  testWidgets('running rest timer stays on screen while the page scrolls', (
    tester,
  ) async {
    await showApp(tester);
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barbell bench press').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
    await tester.pumpAndSettle();
    for (var n = 0; n < 3; n++) {
      await tester.ensureVisible(find.text('Add set'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add set'));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('rest-bar')), findsNothing);

    final fields = find.descendant(
      of: find.byType(SetEditorTile),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '60'); // load
    await tester.enterText(fields.at(1), '5'); // reps
    await tester.ensureVisible(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();

    final timer = find.byKey(const Key('rest-bar'));
    expect(timer, findsOneWidget);
    final viewport = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    final rect = tester.getRect(timer);
    expect(rect.top, greaterThan(0));
    expect(rect.bottom, lessThanOrEqualTo(viewport.height));
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets('quick workout records real sets and finishes locally', (
    tester,
  ) async {
    await showApp(tester);
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('logger-finish')), findsOneWidget);
    // A pushed route must provide a real back stack; navigating back does
    // not finish or discard the current offline workout.
    expect(router.canPop(), isTrue);
    router.pop();
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(PageHeader),
        matching: find.text('Train'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byTooltip('Resume Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Resume Quick workout'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('logger-finish')), findsOneWidget);

    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barbell bench press').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add set'));
    await tester.pumpAndSettle();

    final fields = find.descendant(
      of: find.byType(SetEditorTile),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '42.5'); // load
    await tester.enterText(fields.at(1), '8'); // reps
    // Set type and effort live in the set's options sheet.
    await tester.ensureVisible(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<WorkoutSetKind>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warm-up').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Effort (RPE, optional)'),
      '8.5',
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();

    final sessionUuid = store.box<WorkoutSessionEntity>().getAll().single.uuid;
    final repository = ObjectBoxWorkoutRepository(store);
    final recorded = repository.getSession(sessionUuid)!;
    expect(recorded.sets.single.status, WorkoutSetStatus.completed);
    expect(recorded.sets.single.reps, 8);
    expect(recorded.sets.single.kind, WorkoutSetKind.warmup);
    expect(recorded.sets.single.loadGrams, 42500);
    expect(recorded.sets.single.rpe, 8.5);
    expect(
      store.box<WorkoutSessionStateEntity>().getAll().single.restState,
      'running',
    );

    await tester.tap(find.byKey(const Key('logger-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(repository.getSession(sessionUuid)!.status, WorkoutStatus.paused);
    expect(
      store.box<WorkoutSessionStateEntity>().getAll().single.restState,
      'paused',
    );

    await tester.tap(find.byKey(const Key('logger-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(
      repository.getSession(sessionUuid)!.status,
      WorkoutStatus.inProgress,
    );

    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    expect(repository.getSession(sessionUuid)!.status, WorkoutStatus.completed);
    expect(store.box<WorkoutSessionStateEntity>().count(), 0);
  });

  Future<void> startQuickWithSet(WidgetTester tester) async {
    await showApp(tester);
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barbell bench press').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add set'));
    await tester.pumpAndSettle();
  }

  Future<void> saveSet(WidgetTester tester) async {
    final loadField = tester.widget<TextField>(setFields().at(0));
    if (loadField.controller!.text.trim().isEmpty) {
      await tester.enterText(setFields().at(0), '60');
    }
    await tester.ensureVisible(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
  }

  Finder setFields() => find.descendant(
    of: find.byType(SetEditorTile),
    matching: find.byType(TextField),
  );

  testWidgets('the logger shows no status line while running, Paused when '
      'paused and no stale footer', (tester) async {
    await startQuickWithSet(tester);
    expect(find.textContaining('RECORDING'), findsNothing);
    expect(find.textContaining('Recording'), findsNothing);
    expect(find.text('Paused'), findsNothing);
    expect(find.textContaining('Cloud backup is not enabled'), findsNothing);
    expect(find.textContaining('Saved sets survive'), findsNothing);
    await tester.tap(find.byKey(const Key('logger-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(find.text('Paused'), findsOneWidget);
  });

  testWidgets('blank reps say what is missing', (tester) async {
    await startQuickWithSet(tester);
    await saveSet(tester);
    expect(find.text('Enter the reps.'), findsOneWidget);
  });

  testWidgets('reps that are not a whole number say so', (tester) async {
    await startQuickWithSet(tester);
    await tester.enterText(setFields().at(1), 'abc');
    await saveSet(tester);
    expect(find.text('Reps must be a whole number.'), findsOneWidget);
  });

  testWidgets('a weight that is not a number says so', (tester) async {
    await startQuickWithSet(tester);
    await tester.enterText(setFields().at(0), 'x');
    await tester.enterText(setFields().at(1), '8');
    await saveSet(tester);
    expect(find.text('Weight must be a number.'), findsOneWidget);
  });

  testWidgets('an effort that is not a number says so', (tester) async {
    await startQuickWithSet(tester);
    await tester.enterText(setFields().at(1), '8');
    await tester.ensureVisible(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Effort (RPE, optional)'),
      'x',
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await saveSet(tester);
    expect(find.text('Effort (RPE) must be a number.'), findsOneWidget);
  });

  testWidgets('saving row A retains unsaved reps and load in row B', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final engine = ObjectBoxLiveWorkoutEngine(store);
    final repo = ObjectBoxWorkoutRepository(store);
    final start = engine.startWorkout(
      sessionUuid: 'session-rows',
      quickName: 'Two rows',
      startedAtUtc: DateTime.now().toUtc(),
      originalOffsetMinutes: 330,
    );
    repo.addExercise(
      const WorkoutExerciseRecord(
        uuid: 'exercise-rows',
        sessionUuid: 'session-rows',
        nameSnapshot: 'Squat',
        position: 0,
      ),
    );
    for (final (index, uuid) in [(0, 'set-a'), (1, 'set-b')]) {
      repo.saveSet(
        sessionUuid: start.uuid,
        expectedRevision: repo.getSession(start.uuid)!.revision,
        set: WorkoutSetRecord(
          uuid: uuid,
          exerciseUuid: 'exercise-rows',
          position: index,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.planned,
        ),
      );
    }
    await showApp(tester);
    router.go('/train/workout');
    await tester.pumpAndSettle();

    final draftReps = find.descendant(
      of: find.byKey(const ValueKey('reps-set-b')),
      matching: find.byType(TextField),
    );
    final draftWeight = find.descendant(
      of: find.byKey(const ValueKey('weight-set-b')),
      matching: find.byType(TextField),
    );
    expect(draftReps, findsOneWidget);
    expect(draftWeight, findsOneWidget);
    await tester.enterText(draftReps, '9');
    await tester.enterText(draftWeight, '75.75');
    await tester.enterText(find.byKey(const ValueKey('reps-set-a')), '8');
    await tester.enterText(find.byKey(const ValueKey('weight-set-a')), '55');
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();

    expect(
      repo
          .getSession(start.uuid)!
          .sets
          .singleWhere((record) => record.uuid == 'set-a')
          .status,
      WorkoutSetStatus.completed,
    );
    expect(
      repo
          .getSession(start.uuid)!
          .sets
          .singleWhere((record) => record.uuid == 'set-b')
          .status,
      WorkoutSetStatus.planned,
    );
    expect(tester.widget<TextField>(draftReps).controller!.text, '9');
    expect(tester.widget<TextField>(draftWeight).controller!.text, '75.75');
  });

  void seedLogger({
    List<WorkoutSetKind> kinds = const [WorkoutSetKind.working],
  }) {
    final engine = ObjectBoxLiveWorkoutEngine(store);
    final repo = ObjectBoxWorkoutRepository(store);
    final start = engine.startWorkout(
      sessionUuid: 'session-restyle',
      quickName: 'Restyle',
      startedAtUtc: DateTime.now().toUtc(),
      originalOffsetMinutes: 0,
    );
    for (final id in ['a', 'b']) {
      repo.addExercise(
        WorkoutExerciseRecord(
          uuid: 'exercise-$id',
          sessionUuid: 'session-restyle',
          nameSnapshot: 'Lift $id',
          position: id == 'a' ? 0 : 1,
        ),
      );
    }
    for (var i = 0; i < kinds.length; i++) {
      repo.saveSet(
        sessionUuid: start.uuid,
        expectedRevision: repo.getSession(start.uuid)!.revision,
        set: WorkoutSetRecord(
          uuid: 'set-$i',
          exerciseUuid: 'exercise-a',
          position: i,
          kind: kinds[i],
          status: WorkoutSetStatus.planned,
        ),
      );
    }
  }

  Future<void> openLogger(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(900, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await showApp(tester, overrides: overrides);
    router.go('/train/workout');
    await tester.pumpAndSettle();
  }

  testWidgets('Add set is the kit AddSetButton (outlined)', (tester) async {
    seedLogger();
    await openLogger(tester);
    expect(find.byType(AddSetButton), findsNWidgets(2));
    for (final button in find.byType(AddSetButton).evaluate()) {
      expect(
        find.descendant(
          of: find.byWidget(button.widget),
          matching: find.byType(OutlinedButton),
        ),
        findsOneWidget,
      );
    }
    expect(find.text('Add set'), findsNWidgets(2));
  });

  testWidgets('a warm-up badge uses the caution colour', (tester) async {
    seedLogger(kinds: [WorkoutSetKind.warmup]);
    await openLogger(tester);
    final theme = BeyondRepTheme.build(Brightness.light);
    final badge = tester.widget<Text>(
      find.descendant(
        of: find.byTooltip('Set 1 options'),
        matching: find.text('W'),
      ),
    );
    expect(badge.style?.color, theme.cautionColor);
  });

  testWidgets('weight and reps are tabular', (tester) async {
    seedLogger();
    await openLogger(tester);
    for (final key in ['weight-set-0', 'reps-set-0']) {
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(TextField),
        ),
      );
      expect(
        field.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
        reason: key,
      );
    }
  });

  testWidgets('a recovery failure is an InsightCard with Try again', (
    tester,
  ) async {
    final calls = <int>[];
    await openLogger(
      tester,
      overrides: [
        liveWorkoutEngineProvider.overrideWithValue(
          _BrokenRecovery(store, calls),
        ),
      ],
    );
    expect(find.byType(InsightCard), findsOneWidget);
    expect(
      find.text(
        "Couldn't recover your workout. No local data was deleted.",
        findRichText: true,
      ),
      findsOneWidget,
    );
    final before = calls.length;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(calls.length, greaterThan(before));
  });

  testWidgets('no unfinished workout is a card with Return to Train', (
    tester,
  ) async {
    await openLogger(tester);
    expect(find.text('No unfinished workout.'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Return to Train'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('No unfinished workout.'),
        matching: find.byType(Card),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a refused save leaves the row unfilled and unticked', (
    tester,
  ) async {
    seedLogger();
    await openLogger(
      tester,
      overrides: [workoutActionsProvider.overrideWith(_RefusingActions.new)],
    );
    await tester.enterText(find.byKey(const ValueKey('weight-set-0')), '60');
    await tester.enterText(find.byKey(const ValueKey('reps-set-0')), '5');
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NsCheckButton>(find.byType(NsCheckButton).first).checked,
      isFalse,
    );
    final row = tester.widget<Container>(
      find
          .ancestor(
            of: find.byType(NsCheckButton).first,
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.decoration is BoxDecoration,
            ),
          )
          .first,
    );
    expect((row.decoration! as BoxDecoration).color, isNull);
    expect(
      find.textContaining("Couldn't confirm the local save"),
      findsOneWidget,
    );
    expect(find.byType(InsightCard), findsOneWidget);
    expect(find.text('Reload latest'), findsOneWidget);
  });

  testWidgets('a committed set fills its row with the soft accent', (
    tester,
  ) async {
    seedLogger();
    await openLogger(tester);
    await tester.enterText(find.byKey(const ValueKey('weight-set-0')), '60');
    await tester.enterText(find.byKey(const ValueKey('reps-set-0')), '5');
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NsCheckButton>(find.byType(NsCheckButton).first).checked,
      isTrue,
    );
    final row = tester.widget<Container>(
      find
          .ancestor(
            of: find.byType(NsCheckButton).first,
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.decoration is BoxDecoration,
            ),
          )
          .first,
    );
    expect(
      (row.decoration! as BoxDecoration).color,
      Theme.of(tester.element(find.byType(NsCheckButton).first))
          .accentSoftColor,
    );
  });

  testWidgets(
    'Train offers an unfinished workout after app and Store restart',
    (tester) async {
      await showApp(tester);
      await tester.tap(find.text('Quick workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start workout'));
      await tester.pumpAndSettle();
      final id = store.box<WorkoutSessionEntity>().getAll().single.uuid;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      router.dispose();
      store.close();

      store = Store(getObjectBoxModel(), directory: directory.path);
      router = GoRouter(
        initialLocation: '/train',
        routes: [
          GoRoute(path: '/train', builder: (_, _) => const TrainPage()),
          GoRoute(
            path: '/train/workout',
            builder: (_, _) => const ActiveWorkoutPage(),
          ),
        ],
      );
      await showApp(tester);
      expect(find.byTooltip('Resume Quick workout'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Resume Quick workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Resume Quick workout'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('logger-finish')), findsOneWidget);
      expect(
        ObjectBoxWorkoutRepository(store).getSession(id)!.status,
        WorkoutStatus.inProgress,
      );
    },
  );

  group('quick effort under the ticked set', () {
    const question = 'How hard was that? (optional)';

    Future<void> tick(WidgetTester tester, int index) async {
      await tester.enterText(
        find.byKey(ValueKey('weight-set-$index')),
        '60',
      );
      await tester.enterText(find.byKey(ValueKey('reps-set-$index')), '5');
      await tester.ensureVisible(find.byTooltip('Save set ${index + 1}'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save set ${index + 1}'));
      await tester.pumpAndSettle();
    }

    WorkoutSetRecord stored(String uuid) =>
        ObjectBoxWorkoutRepository(store)
            .getSession('session-restyle')!
            .sets
            .firstWhere((s) => s.uuid == uuid);

    testWidgets('ticking a set asks, a tap saves RPE 9 and shows the tag', (
      tester,
    ) async {
      seedLogger();
      await openLogger(tester);
      expect(find.text(question), findsNothing);
      await tick(tester, 0);
      expect(find.text(question), findsOneWidget);
      await tester.tap(find.text('Hard'));
      await tester.pumpAndSettle();
      expect(stored('set-0').rpe, 9);
      expect(stored('set-0').reps, 5);
      expect(find.text(question), findsNothing);
      expect(find.text('Hard · 1 left'), findsOneWidget);
    });

    testWidgets('ticking the next set moves the question', (tester) async {
      seedLogger(kinds: [WorkoutSetKind.working, WorkoutSetKind.working]);
      await openLogger(tester);
      await tick(tester, 0);
      await tick(tester, 1);
      expect(find.text(question), findsOneWidget);
      expect(find.text('Easy'), findsOneWidget);
      final asked = tester.getTopLeft(find.text(question)).dy;
      expect(
        asked,
        greaterThan(tester.getTopLeft(find.byTooltip('Update set 2')).dy),
      );
      expect(stored('set-0').rpe, isNull);
    });

    testWidgets('warm-up sets are never asked', (tester) async {
      seedLogger(kinds: [WorkoutSetKind.warmup]);
      await openLogger(tester);
      await tick(tester, 0);
      expect(find.text(question), findsNothing);
    });

    testWidgets('a chip tap commits the saved record, not an unsaved edit', (
      tester,
    ) async {
      seedLogger();
      await openLogger(tester);
      await tick(tester, 0);
      await tester.enterText(find.byKey(const ValueKey('reps-set-0')), '9');
      await tester.tap(find.text('Hard'));
      await tester.pumpAndSettle();
      expect(stored('set-0').reps, 5);
      expect(stored('set-0').rpe, 9);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('reps-set-0')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, '5');
    });

    testWidgets('re-ticking a rated set keeps its RPE', (tester) async {
      seedLogger();
      await openLogger(tester);
      await tick(tester, 0);
      await tester.tap(find.text('Hard'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('reps-set-0')), '6');
      await tester.tap(find.byTooltip('Update set 1'));
      await tester.pumpAndSettle();
      expect(stored('set-0').reps, 6);
      expect(stored('set-0').rpe, 9);
    });

    testWidgets('a paused workout disables the chips', (tester) async {
      seedLogger();
      await openLogger(tester);
      await tick(tester, 0);
      await tester.tap(find.byKey(const Key('logger-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pause'));
      await tester.pumpAndSettle();
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text(question), findsOneWidget);
      expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .every((chip) => chip.onSelected == null),
        isTrue,
      );
      expect(stored('set-0').rpe, isNull);
    });
  });
}
