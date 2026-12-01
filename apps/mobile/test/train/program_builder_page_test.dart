import 'dart:io';

import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/catalog_providers.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/programs/domain/program_payload.dart';
import 'package:beyondrep/features/train/program_builder_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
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

class _TooBigProgramRepository extends ObjectBoxProgramRepository {
  _TooBigProgramRepository(super.store);

  @override
  TrainingProgramRecord saveRoutine({
    required String programUuid,
    required bool isNew,
    required String name,
    required String description,
    required List<RoutineWorkoutDraft> workouts,
    int? expectedUpdatedAtMs,
    required DateTime localToday,
  }) => throw const ProgramTooLargeToBackUp();
}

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
    directory = Directory.systemTemp.createTempSync('beyondrep-builder-');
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

  RoutineWorkoutDraft workout(int n, String name, {bool rows = true}) =>
      RoutineWorkoutDraft(
        planUuid: _id(n),
        name: name,
        description: '',
        rows: [
          if (rows)
            PlanExerciseRecord(
              uuid: _id(100 + n),
              exerciseUuid: 'builtin.v1.synthetic-move-1',
              position: 0,
              targetSets: 3,
              targetRepsMin: 8,
              targetRepsMax: 12,
              restSeconds: 90,
            ),
        ],
      );

  void seed({List<RoutineWorkoutDraft>? workouts, String name = 'Push Pull'}) {
    repo().saveRoutine(
      programUuid: _programId,
      isNew: true,
      name: name,
      description: '',
      workouts: workouts ?? [workout(1, 'Pull'), workout(2, 'Legs')],
      localToday: DateTime(2026, 11, 30),
    );
  }

  Future<GoRouter> pump(
    WidgetTester tester, {
    String? edit,
    List<Override> overrides = const [],
    Size size = const Size(390, 1600),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => context.push(edit == null ? '/b' : '/b/$edit'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(path: '/b', builder: (_, _) => const ProgramBuilderPage()),
        GoRoute(
          path: '/b/:uuid',
          builder: (_, s) =>
              ProgramBuilderPage(programUuid: s.pathParameters['uuid']),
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

  testWidgets('new program: name, workout, two exercises, Save', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('New program'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Push Pull Legs');
    await tapText(tester, 'Add workout');
    await tapText(tester, 'Add exercises');
    await tapText(tester, 'Lat pulldown');
    await tapText(tester, 'Leg press');
    await tapText(tester, 'Add 2');
    expect(find.text('Leg press'), findsOneWidget);
    expect(find.text('3 sets × 8–12 reps · rest 1:30'), findsNWidgets(2));

    await tapText(tester, 'Save');

    final programs = repo().listPrograms();
    expect(programs.single.name, 'Push Pull Legs');
    expect(programs.single.isActive, isTrue);
    final plans = repo().programPlans(programs.single.uuid);
    expect(plans.single.name, 'Workout 1');
    expect(plans.single.exercises.map((e) => e.exerciseUuid), [
      'builtin.v1.lat-pulldown',
      'builtin.v1.leg-press',
    ]);
    expect(find.text('open'), findsOneWidget, reason: 'back on the list');
  });

  testWidgets('an empty name blocks Save', (tester) async {
    await pump(tester);
    await tapText(tester, 'Save');
    expect(find.text('Give the program a name'), findsOneWidget);
    expect(repo().listPrograms(), isEmpty);
  });

  testWidgets('Add workout is disabled at 30 workouts', (tester) async {
    seed(workouts: [for (var i = 1; i <= 30; i++) workout(i, 'W$i')]);
    await pump(tester, edit: _programId, size: const Size(390, 20000));
    expect(find.text('Up to 30 workouts'), findsOneWidget);
    expect(find.text('Add workout'), findsNothing);
  });

  testWidgets('Save is blocked while a workout has no exercises', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId);
    await tapText(tester, 'Add workout');
    await tapText(tester, 'Save');
    expect(
      find.text('Add an exercise to Workout 3, or remove it'),
      findsOneWidget,
    );
    expect(repo().programPlans(_programId), hasLength(2));
  });

  testWidgets('the targets sheet steppers change 3 × 8–12 to 4 × 6–8', (
    tester,
  ) async {
    seed(workouts: [workout(1, 'Pull')]);
    await pump(tester, edit: _programId);
    expect(find.text('3 sets × 8–12 reps · rest 1:30'), findsOneWidget);
    await tapText(tester, 'Synthetic move 1');
    await tapTip(tester, 'Increase Sets');
    for (var i = 0; i < 2; i++) {
      await tapTip(tester, 'Decrease Fewest reps');
    }
    for (var i = 0; i < 4; i++) {
      await tapTip(tester, 'Decrease Most reps');
    }
    await tapText(tester, 'Apply');
    expect(find.text('4 sets × 6–8 reps · rest 1:30'), findsOneWidget);
  });

  testWidgets('swap replaces the exercise', (tester) async {
    seed(workouts: [workout(1, 'Pull')]);
    await pump(tester, edit: _programId);
    await tester.tap(find.byTooltip('Exercise options for Synthetic move 1'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Swap');
    await tapText(tester, 'Synthetic move 3');
    expect(find.text('Synthetic move 3'), findsOneWidget);
    expect(find.text('Synthetic move 1'), findsNothing);
  });

  testWidgets('long-press drag reorders workouts and Save keeps the order', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId);
    final from = tester.getCenter(find.text('2  Legs'));
    final gesture = await tester.startGesture(from);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('1  Legs'), findsOneWidget);
    expect(find.text('2  Pull'), findsOneWidget);

    await tapText(tester, 'Save');
    expect(repo().programPlans(_programId).map((p) => p.name), [
      'Legs',
      'Pull',
    ]);
  });

  testWidgets('the drag handle reorders without a long press', (tester) async {
    final semantics = tester.ensureSemantics();
    seed();
    await pump(tester, edit: _programId);
    final handle = find.bySemanticsLabel('Reorder Legs');
    expect(handle, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('1  Legs'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('back with changes asks once, Keep editing stays', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField).first, 'Draft');
    await tester.pump();
    await tester.tap(
      find.byType(BackButton).evaluate().isEmpty
          ? find.byTooltip('Back')
          : find.byType(BackButton),
    );
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tapText(tester, 'Keep editing');
    expect(find.text('New program'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Discard');
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('open'), findsOneWidget);
    expect(repo().listPrograms(), isEmpty);
  });

  testWidgets('back without changes leaves without asking', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a changed program shows the message and keeps the draft', (
    tester,
  ) async {
    seed();
    await pump(
      tester,
      edit: _programId,
      overrides: [
        programRepositoryProvider.overrideWithValue(
          _StaleProgramRepository(store),
        ),
      ],
    );
    await tester.enterText(find.byType(TextField).first, 'Renamed');
    await tapText(tester, 'Save');
    expect(
      find.text('This program changed on another phone. Reopen it to edit.'),
      findsOneWidget,
    );
    expect(find.text('Renamed'), findsOneWidget);
  });

  testWidgets('Make active shows for an inactive program only', (tester) async {
    seed();
    repo().setActive(_programId, false, DateTime(2026, 11, 30));
    await pump(tester, edit: _programId);
    await tester.tap(find.byTooltip('Program options'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Make active');
    expect(repo().activeProgram()?.uuid, _programId);
    await tester.tap(find.byTooltip('Program options'));
    await tester.pumpAndSettle();
    expect(find.text('Make active'), findsNothing);
    expect(find.text('Add description'), findsOneWidget);
  });

  testWidgets('Delete program asks first, then archives', (tester) async {
    seed();
    await pump(tester, edit: _programId);
    await tester.tap(find.byTooltip('Program options'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Delete program');
    expect(find.text('Delete this program?'), findsOneWidget);
    expect(repo().getProgram(_programId)?.archivedAtMs, isNull);
    await tapText(tester, 'Delete');
    expect(repo().getProgram(_programId)?.archivedAtMs, isNotNull);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('workout menu duplicates and removes', (tester) async {
    seed(workouts: [workout(1, 'Pull')]);
    await pump(tester, edit: _programId);
    await tester.tap(find.byTooltip('Workout options for Pull'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Duplicate');
    expect(find.text('2  Pull copy'), findsOneWidget);
    await tester.tap(find.byTooltip('Workout options for Pull copy'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Remove');
    expect(find.text('2  Pull copy'), findsNothing);
  });

  testWidgets('a ready-made template becomes a workout with its rows', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField).first, 'Mine');
    await tapText(tester, 'Use a ready-made workout');
    await tapText(tester, 'Workout templates');
    await tapText(tester, 'Synthetic push');
    expect(find.text('1  Synthetic push'), findsOneWidget);
    expect(find.text('4 sets × 6–8 reps · rest 2:30'), findsOneWidget);
    await tapText(tester, 'Save');
    final plans = repo().programPlans(repo().listPrograms().single.uuid);
    expect(plans.single.name, 'Synthetic push');
    expect(plans.single.exercises, hasLength(2));
  });

  testWidgets('works at 2x text and on a tablet width', (tester) async {
    seed();
    await pump(tester, edit: _programId, textScale: 2);
    expect(tester.takeException(), isNull);
    expect(find.text('1  Pull'), findsOneWidget);
  });

  testWidgets('tablet width keeps the content centred and readable', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId, size: const Size(1024, 900));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('1  Pull')).width, lessThan(900));
  });

  testWidgets('a program too big to back up says so and keeps the draft', (
    tester,
  ) async {
    seed();
    await pump(
      tester,
      edit: _programId,
      overrides: [
        programRepositoryProvider.overrideWithValue(
          _TooBigProgramRepository(store),
        ),
      ],
    );
    await tester.enterText(find.byType(TextField).first, 'Renamed');
    await tapText(tester, 'Save');
    expect(find.text(programTooBigMessage), findsOneWidget);
    expect(find.text('Renamed'), findsOneWidget);
  });

  testWidgets('each workout offers Move up and Move down to a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    seed();
    await pump(tester, edit: _programId);
    final labels = <String>{};
    for (final text in ['1  Pull', '2  Legs']) {
      var node = tester.getSemantics(find.text(text));
      for (;;) {
        for (final id
            in node.getSemanticsData().customSemanticsActionIds ??
                const <int>[]) {
          labels.add(CustomSemanticsAction.getAction(id)!.label ?? '');
        }
        final parent = node.parent;
        if (parent == null) break;
        node = parent;
      }
    }
    expect(labels, containsAll(['Move up', 'Move down']));
    semantics.dispose();
  });

  testWidgets('a missing program is not available', (tester) async {
    await pump(tester, edit: '44444444-4444-4444-8444-444444444444');
    expect(find.text("This program isn't available."), findsOneWidget);
  });
}
