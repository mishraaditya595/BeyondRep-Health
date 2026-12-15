import 'dart:io';

import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/exercise_image.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/catalog_providers.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/train/program_builder_state.dart';
import 'package:beyondrep/features/train/workout_edit_page.dart';
import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../catalog/catalog_fixtures.dart';
import 'template_test_support.dart';

const _programId = '11111111-1111-4111-8111-111111111111';

String _id(int n) => '22222222-2222-4222-8222-${n.toString().padLeft(12, '0')}';

class _StaleProgramRepository extends ObjectBoxProgramRepository {
  _StaleProgramRepository(super.store);

  @override
  TrainingProgramRecord saveRoutine({
    required String programUuid,
    required bool isNew,
    required String name,
    required String description,
    required List<RoutineWorkoutDraft> workouts,
    int? expectedUpdatedAtMs,
    required DateTime localToday,
  }) => throw const ProgramChanged();
}

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-workout-edit-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    final library = ObjectBoxWorkoutLibraryRepository(store);
    for (final e in templatesSnapshot().exercises.take(2)) {
      library.materializeCatalogExercise(
        id: e.id,
        name: e.name,
        muscleGroup: e.muscleGroup,
        equipment: 'Barbell',
        category: e.category,
        mode: e.mode,
        release: 3,
        primaryMuscles: e.primaryMuscles,
        secondaryMuscles: e.secondaryMuscles,
      );
    }
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  ObjectBoxProgramRepository repo() => ObjectBoxProgramRepository(store);

  PlanExerciseRecord row(int n, int position, {String move = '1'}) =>
      PlanExerciseRecord(
        uuid: _id(n),
        exerciseUuid: 'builtin.v1.synthetic-move-$move',
        position: position,
        targetSets: 3,
        targetRepsMin: 8,
        targetRepsMax: 12,
        restSeconds: 90,
      );

  RoutineWorkoutDraft workout(int n, String name, {bool two = false}) =>
      RoutineWorkoutDraft(
        planUuid: _id(n),
        name: name,
        description: '',
        rows: [
          row(100 + n, 0),
          if (two) row(200 + n, 1, move: '2'),
        ],
      );

  void seed({List<RoutineWorkoutDraft>? workouts}) {
    repo().saveRoutine(
      programUuid: _programId,
      isNew: true,
      name: 'Push Pull',
      description: '',
      workouts: workouts ?? [workout(1, 'Pull'), workout(2, 'Legs')],
      localToday: DateTime(2026, 11, 30),
    );
  }

  Future<GoRouter> pump(
    WidgetTester tester, {
    String? plan,
    String program = _programId,
    List<Override> overrides = const [],
    Size size = const Size(390, 1600),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final target = '/b/$program/${plan ?? 'new'}';
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => context.push(target),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/b/:uuid/new',
          builder: (_, s) =>
              WorkoutEditPage(programUuid: s.pathParameters['uuid']!),
        ),
        GoRoute(
          path: '/b/:uuid/:plan',
          builder: (_, s) => WorkoutEditPage(
            programUuid: s.pathParameters['uuid']!,
            planUuid: s.pathParameters['plan'],
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          localNowProvider.overrideWithValue(DateTime(2026, 11, 30, 10)),
          catalogRepositoryProvider.overrideWithValue(
            StubCatalogRepository(readyTemplates(), directory),
          ),
          ...overrides,
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> tapTip(WidgetTester tester, String tip) async {
    await tester.tap(find.byTooltip(tip));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) => tapTip(tester, 'Back');

  List<String> names() =>
      repo().programPlans(_programId).map((p) => p.name).toList();

  testWidgets('opens the workout it was given', (tester) async {
    seed();
    await pump(tester, plan: _id(2));
    expect(find.text('Legs'), findsOneWidget);
    expect(find.text('3 sets × 8–12 reps · rest 1:30'), findsOneWidget);
    expect(find.text('Pull'), findsNothing);
  });

  testWidgets('exercise rows are NsListRows with the position number', (
    tester,
  ) async {
    seed();
    await pump(tester, plan: _id(2));
    expect(find.byType(ListTile), findsNothing);
    final row = find.ancestor(
      of: find.text('Synthetic move 1'),
      matching: find.byType(NsListRow),
    );
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('1')), findsOneWidget);
    await tester.tap(find.text('Synthetic move 1'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('rows have no options button', (tester) async {
    seed();
    await pump(tester, plan: _id(2));
    expect(find.byType(NsMoreButton), findsOneWidget);
  });

  testWidgets('the sheet edits sets and Save writes them', (tester) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Synthetic move 1');
    await tapTip(tester, 'Increase Sets');
    await tapText(tester, 'Done');
    expect(find.text('4 sets × 8–12 reps · rest 1:30'), findsOneWidget);
    await tapText(tester, 'Save');
    expect(repo().programPlans(_programId)[1].exercises.single.targetSets, 4);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a distance row edits sets and rest only, loaded time seconds', (
    tester,
  ) async {
    final library = ObjectBoxWorkoutLibraryRepository(store);
    for (final (id, mode) in [
      ('custom-sled', 'distance_load'),
      ('custom-hold', 'duration_load'),
    ]) {
      library.saveCustomExercise(
        uuid: id,
        name: id == 'custom-sled' ? 'Sled push' : 'Weighted plank',
        primaryMuscles: const ['quads'],
        equipment: 'Other',
        mode: mode,
      );
    }
    seed(
      workouts: [
        RoutineWorkoutDraft(
          planUuid: _id(1),
          name: 'Conditioning',
          description: '',
          rows: [
            PlanExerciseRecord(
              uuid: _id(101),
              exerciseUuid: 'custom-sled',
              position: 0,
              targetSets: 3,
              restSeconds: 90,
            ),
            PlanExerciseRecord(
              uuid: _id(102),
              exerciseUuid: 'custom-hold',
              position: 1,
              targetSets: 3,
              targetDurationSeconds: 30,
              restSeconds: 90,
            ),
          ],
        ),
      ],
    );
    await pump(tester, plan: _id(1));
    expect(find.text('3 sets · rest 1:30'), findsOneWidget);
    expect(find.text('3 sets × 30 s · rest 1:30'), findsOneWidget);
    await tapText(tester, 'Sled push');
    expect(find.text('Fewest reps'), findsNothing);
    expect(find.text('Seconds'), findsNothing);
    await tapTip(tester, 'Increase Sets');
    await tapText(tester, 'Done');
    expect(find.text('4 sets · rest 1:30'), findsOneWidget);
    await tapText(tester, 'Weighted plank');
    expect(find.text('Seconds'), findsOneWidget);
    expect(find.text('Fewest reps'), findsNothing);
    await tapText(tester, 'Done');
    await tapText(tester, 'Save');
    final sled = repo().programPlans(_programId).single.exercises.first;
    expect(sled.targetSets, 4);
    expect(sled.targetRepsMin, isNull);
    expect(sled.targetDurationSeconds, isNull);
  });

  testWidgets('a row whose definition is missing and has sets only is not '
      'offered reps', (tester) async {
    ObjectBoxWorkoutLibraryRepository(store).saveCustomExercise(
      uuid: 'custom-sled',
      name: 'Sled push',
      primaryMuscles: const ['quads'],
      equipment: 'Other',
      mode: 'distance_load',
    );
    seed(
      workouts: [
        RoutineWorkoutDraft(
          planUuid: _id(1),
          name: 'Conditioning',
          description: '',
          rows: [
            PlanExerciseRecord(
              uuid: _id(101),
              exerciseUuid: 'custom-sled',
              position: 0,
              targetSets: 3,
              restSeconds: 90,
            ),
          ],
        ),
      ],
    );
    // The definition is gone from this device (as after a partial restore).
    store
        .box<ExerciseDefinitionEntity>()
        .query(ExerciseDefinitionEntity_.uuid.equals('custom-sled'))
        .build()
        .remove();
    await pump(tester, plan: _id(1));
    await tapText(tester, 'Exercise');
    expect(find.text('Fewest reps'), findsNothing);
    expect(find.text('Seconds'), findsNothing);
  });

  testWidgets('a dismissed sheet keeps its edit and Save writes it', (
    tester,
  ) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Synthetic move 1');
    await tapTip(tester, 'Increase Sets');
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(find.text('4 sets × 8–12 reps · rest 1:30'), findsOneWidget);
    await tapText(tester, 'Save');
    expect(repo().programPlans(_programId)[1].exercises.single.targetSets, 4);
  });

  testWidgets('system back with changes asks to discard', (tester) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Add exercises');
    await tapText(tester, 'Lat pulldown');
    await tapText(tester, 'Add 1');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
  });

  testWidgets('the sheet note is saved', (tester) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Synthetic move 1');
    await tester.enterText(find.byType(TextField).last, 'Slow down');
    await tapText(tester, 'Done');
    await tapText(tester, 'Save');
    expect(
      repo().programPlans(_programId)[1].exercises.single.notes,
      'Slow down',
    );
  });

  testWidgets('swap from the sheet replaces the exercise', (tester) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Synthetic move 1');
    await tapText(tester, 'Swap');
    await tapText(tester, 'Synthetic move 3');
    expect(find.text('Synthetic move 3'), findsOneWidget);
    expect(find.text('Synthetic move 1'), findsNothing);
  });

  testWidgets('remove from the sheet, then Save', (tester) async {
    seed(workouts: [workout(1, 'Pull'), workout(2, 'Legs', two: true)]);
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Synthetic move 1');
    await tapText(tester, 'Remove');
    expect(find.text('Synthetic move 1'), findsNothing);
    await tapText(tester, 'Save');
    expect(
      repo().programPlans(_programId)[1].exercises.map((e) => e.exerciseUuid),
      ['builtin.v1.synthetic-move-2'],
    );
  });

  testWidgets('add exercises appends them in order', (tester) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Add exercises');
    await tapText(tester, 'Lat pulldown');
    await tapText(tester, 'Leg press');
    await tapText(tester, 'Add 2');
    await tapText(tester, 'Save');
    expect(
      repo().programPlans(_programId)[1].exercises.map((e) => e.exerciseUuid),
      [
        'builtin.v1.synthetic-move-1',
        'builtin.v1.lat-pulldown',
        'builtin.v1.leg-press',
      ],
    );
  });

  testWidgets('long-press drag reorders exercises and Save keeps the order', (
    tester,
  ) async {
    seed(workouts: [workout(1, 'Pull'), workout(2, 'Legs', two: true)]);
    await pump(tester, plan: _id(2));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Synthetic move 2')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    await tapText(tester, 'Save');
    expect(
      repo().programPlans(_programId)[1].exercises.map((e) => e.exerciseUuid),
      ['builtin.v1.synthetic-move-2', 'builtin.v1.synthetic-move-1'],
    );
  });

  testWidgets('Move up and Move down are offered to a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    seed(workouts: [workout(1, 'Pull'), workout(2, 'Legs', two: true)]);
    await pump(tester, plan: _id(2));
    Set<String> actionsOf(String text) => {
      for (final id
          in tester
                  .getSemantics(find.text(text))
                  .getSemanticsData()
                  .customSemanticsActionIds ??
              const <int>[])
        CustomSemanticsAction.getAction(id)!.label ?? '',
    };
    expect(actionsOf('Synthetic move 1'), {'Move down'});
    expect(actionsOf('Synthetic move 2'), {'Move up'});
    semantics.dispose();
  });

  testWidgets('a new workout saves at the end of the routine', (tester) async {
    seed();
    await pump(tester);
    expect(find.text('Workout 3'), findsOneWidget);
    await tapText(tester, 'Add exercises');
    await tapText(tester, 'Lat pulldown');
    await tapText(tester, 'Add 1');
    await tapText(tester, 'Save');
    expect(names(), ['Pull', 'Legs', 'Workout 3']);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('an untouched new workout leaves without asking', (tester) async {
    seed();
    await pump(tester);
    await back(tester);
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('open'), findsOneWidget);
    expect(names(), ['Pull', 'Legs']);
  });

  testWidgets('a new workout without exercises cannot be saved', (
    tester,
  ) async {
    seed();
    await pump(tester);
    await tapText(tester, 'Save');
    expect(
      find.text('Add an exercise to Workout 3, or remove it'),
      findsOneWidget,
    );
    expect(names(), ['Pull', 'Legs']);
  });

  testWidgets('rename is saved with Save', (tester) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapTip(tester, 'Workout options');
    await tapText(tester, 'Rename');
    expect(find.byType(NsInputSheet), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'Quads');
    await tapText(tester, 'Rename');
    expect(find.text('Quads'), findsOneWidget);
    await tapText(tester, 'Save');
    expect(names(), ['Pull', 'Quads']);
  });

  testWidgets('back with changes asks; Keep editing stays; Discard leaves', (
    tester,
  ) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Add exercises');
    await tapText(tester, 'Lat pulldown');
    await tapText(tester, 'Add 1');
    await back(tester);
    expect(find.text('Discard changes?'), findsOneWidget);
    await tapText(tester, 'Keep editing');
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Legs'), findsOneWidget);
    await back(tester);
    await tapText(tester, 'Discard');
    expect(find.text('open'), findsOneWidget);
    expect(repo().programPlans(_programId)[1].exercises, hasLength(1));
  });

  testWidgets('back after Save does not ask', (tester) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Synthetic move 1');
    await tapTip(tester, 'Increase Sets');
    await tapText(tester, 'Done');
    await tapText(tester, 'Save');
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('duplicate saves a copy after it and returns', (tester) async {
    seed();
    await pump(tester, plan: _id(1));
    final copy = ProgramBuilderDraft.loaded(
      ids: SecureUuidFactory(),
      name: 'x',
      description: '',
      workouts: [
        BuilderWorkout(
          planUuid: 'a',
          name: 'Pull',
          description: '',
          rows: const [],
        ),
      ],
    ).duplicateWorkout(0).workouts[1].name;
    await tapTip(tester, 'Workout options');
    await tapText(tester, 'Duplicate');
    expect(names(), ['Pull', copy, 'Legs']);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('duplicate of an empty new workout asks for an exercise', (
    tester,
  ) async {
    seed();
    await pump(tester);
    await tapTip(tester, 'Workout options');
    await tapText(tester, 'Duplicate');
    expect(find.text('Add an exercise first'), findsOneWidget);
    expect(names(), ['Pull', 'Legs']);
  });

  testWidgets('remove workout asks, then removes it from the program', (
    tester,
  ) async {
    seed();
    await pump(tester, plan: _id(2));
    await tapTip(tester, 'Workout options');
    await tapText(tester, 'Remove workout');
    expect(find.text('Remove Legs?'), findsOneWidget);
    expect(names(), ['Pull', 'Legs']);
    await tapText(tester, 'Remove');
    expect(names(), ['Pull']);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a changed program shows the message and keeps the draft', (
    tester,
  ) async {
    seed();
    await pump(
      tester,
      plan: _id(2),
      overrides: [
        programRepositoryProvider.overrideWithValue(
          _StaleProgramRepository(store),
        ),
      ],
    );
    await tapText(tester, 'Synthetic move 1');
    await tapTip(tester, 'Increase Sets');
    await tapText(tester, 'Done');
    await tapText(tester, 'Save');
    expect(
      find.text('This program changed on another phone. Reopen it to edit.'),
      findsOneWidget,
    );
    expect(find.text('4 sets × 8–12 reps · rest 1:30'), findsOneWidget);
  });

  testWidgets('a workout not in the program is not available', (tester) async {
    seed();
    await pump(tester, plan: _id(9));
    expect(find.text("This workout isn't available."), findsOneWidget);
    await back(tester);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('Save without changes leaves and writes nothing', (tester) async {
    seed();
    final before = repo().getProgram(_programId)!.updatedAtMs;
    await pump(tester, plan: _id(2));
    await tapText(tester, 'Save');
    expect(repo().getProgram(_programId)!.updatedAtMs, before);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('the number circle grows with the text at 2x', (tester) async {
    seed(
      workouts: [
        RoutineWorkoutDraft(
          planUuid: _id(1),
          name: 'Big',
          description: '',
          rows: [for (var k = 0; k < 12; k++) row(300 + k, k)],
        ),
      ],
    );
    await pump(tester, plan: _id(1), textScale: 2, size: const Size(390, 4000));
    expect(tester.takeException(), isNull);
    final circle = find
        .ancestor(of: find.text('12'), matching: find.byType(DecoratedBox))
        .first;
    expect(tester.getSize(circle).width, greaterThan(28));
    expect(
      tester.getSize(circle).width,
      greaterThanOrEqualTo(tester.getSize(find.text('12')).width),
    );
  });

  testWidgets('a missing program is not available', (tester) async {
    await pump(tester, program: '44444444-4444-4444-8444-444444444444');
    expect(find.text("This workout isn't available."), findsOneWidget);
  });

  testWidgets('works at 2x text and on a tablet width', (tester) async {
    seed();
    await pump(tester, plan: _id(2), textScale: 2);
    expect(tester.takeException(), isNull);
    expect(find.text('Legs'), findsOneWidget);
  });

  testWidgets('tablet width keeps the content readable', (tester) async {
    seed();
    await pump(tester, plan: _id(2), size: const Size(1024, 900));
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(ReorderableListView)).width,
      lessThanOrEqualTo(900),
    );
  });

  testWidgets('exercise rows show the exercise picture after the number', (
    tester,
  ) async {
    seed();
    await pump(tester, plan: _id(2));
    final row = find.ancestor(
      of: find.text('Synthetic move 1'),
      matching: find.byType(NsListRow),
    );
    final image = find.descendant(
      of: row,
      matching: find.byType(NsExerciseImage),
    );
    expect(image, findsOneWidget);
    expect(
      tester.getTopLeft(find.descendant(of: row, matching: find.text('1'))).dx,
      lessThan(tester.getTopLeft(image).dx),
    );
  });
}
