import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/programs/domain/program_payload.dart';
import 'package:beyondrep/features/programs/domain/program_repository.dart';
import 'package:beyondrep/features/train/plan_editor_page.dart';
import 'package:beyondrep/features/train/train_page.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_repository.dart';

import '../catalog/catalog_fixtures.dart';

class FakeLibrary implements WorkoutLibraryRepository {
  final planRecords = <String, WorkoutPlanRecord>{};
  int archiveCalls = 0;
  bool rejectArchivedOnSave = false;
  bool tooBigToBackUp = false;
  final extraExercises = <ExerciseRecord>[];
  final materialized = <String>[];
  final exercise = const ExerciseRecord(
    uuid: 'builtin.v1.bench-press',
    name: 'Barbell bench press',
    muscleGroup: 'Chest',
    equipment: 'Barbell',
    movementCategory: 'Push',
    inputMode: 'reps_load',
    isBuiltIn: true,
    updatedAtMs: 1,
  );

  @override
  void ensureCatalogSeeded() {}

  @override
  List<ExerciseRecord> listExercises({bool includeArchived = false}) => [
    exercise,
    ...extraExercises.where((e) => includeArchived || e.archivedAtMs == null),
  ];

  @override
  ExerciseRecord saveCustomExercise({
    required String uuid,
    required String name,
    required String muscleGroup,
    required String equipment,
    int? expectedUpdatedAtMs,
  }) => throw UnimplementedError();

  @override
  void archiveCustomExercise(String uuid) => throw UnimplementedError();

  @override
  ExerciseRecord materializeCatalogExercise({
    required String id,
    required String name,
    required String muscleGroup,
    required String equipment,
    required String category,
    required String mode,
    required int release,
    required List<String> primaryMuscles,
    required List<String> secondaryMuscles,
  }) {
    materialized.add(id);
    final record = ExerciseRecord(
      uuid: id,
      name: name,
      muscleGroup: muscleGroup,
      equipment: equipment,
      movementCategory: category,
      inputMode: mode,
      isBuiltIn: true,
      updatedAtMs: 1,
    );
    extraExercises.add(record);
    return record;
  }

  @override
  int syncCatalogDefinitions(List<CatalogDefinitionInput> items, int release) =>
      throw UnimplementedError();

  @override
  WorkoutPlanRecord? getPlan(String uuid) {
    final plan = planRecords[uuid];
    return plan?.archivedAtMs == null ? plan : null;
  }

  @override
  List<WorkoutPlanRecord> listPlans() => planRecords.values.toList();

  @override
  WorkoutPlanRecord savePlan({
    required String uuid,
    required String name,
    required String description,
    required List<PlanExerciseRecord> exercises,
    int? expectedUpdatedAtMs,
  }) {
    final original = getPlan(uuid);
    if (rejectArchivedOnSave) {
      throw const ArchivedExercisePlanConflict();
    }
    final archivedDefinitions = listExercises(includeArchived: true)
        .where((e) => e.archivedAtMs != null)
        .map((e) => e.uuid)
        .toSet();
    for (final item in exercises) {
      if (archivedDefinitions.contains(item.exerciseUuid) &&
          !(original?.exercises.any(
                (saved) =>
                    saved.uuid == item.uuid &&
                    saved.exerciseUuid == item.exerciseUuid,
              ) ??
              false)) {
        throw const ArchivedExercisePlanConflict();
      }
    }
    if ((original == null && expectedUpdatedAtMs != null) ||
        (original != null && original.updatedAtMs != expectedUpdatedAtMs)) {
      throw const PlanEditConflict();
    }
    if (tooBigToBackUp) throw const ProgramTooLargeToBackUp();
    final record = WorkoutPlanRecord(
      uuid: uuid,
      name: name,
      description: description,
      updatedAtMs: (original?.updatedAtMs ?? 0) + 1,
      exercises: List.unmodifiable(exercises),
    );
    planRecords[uuid] = record;
    return record;
  }

  @override
  void archivePlan(String uuid, {required int expectedUpdatedAtMs}) {
    final original = planRecords[uuid];
    if (original == null || original.updatedAtMs != expectedUpdatedAtMs) {
      throw const PlanEditConflict();
    }
    archiveCalls++;
    planRecords.remove(uuid);
  }
}

class _FakePrograms implements ProgramRepository {
  final added = <(String, ProgramWorkoutSource, int, String)>[];
  bool full = false;
  bool tooBig = false;

  @override
  String addWorkout(
    String programUuid,
    ProgramWorkoutSource source, {
    required int dayIndex,
    required String requestUuid,
  }) {
    if (full) throw const ProgramWorkoutLimit();
    if (tooBig) throw const ProgramTooLargeToBackUp();
    added.add((programUuid, source, dayIndex, requestUuid));
    return requestUuid;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Opens [editor] from a home page and records what it pops.
Future<List<Object?>> pumpEditor(
  WidgetTester tester, {
  required FakeLibrary fake,
  required PlanEditorPage editor,
  ProgramRepository? programs,
}) async {
  final results = <Object?>[];
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async =>
                  results.add(await context.push<Object?>('/editor')),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(path: '/editor', builder: (_, _) => editor),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...catalogTestOverrides(),
        workoutLibraryRepositoryProvider.overrideWithValue(fake),
        if (programs != null)
          programRepositoryProvider.overrideWithValue(programs),
        activeWorkoutProvider.overrideWith(
          (ref) => const AsyncData<ActiveWorkoutView?>(null),
        ),
      ],
      child: MaterialApp.router(
        theme: BeyondRepTheme.build(Brightness.light),
        routerConfig: router,
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return results;
}

Future<void> fillAndSave(WidgetTester tester, {String? name}) async {
  if (name != null) await tester.enterText(find.byType(TextField).first, name);
  await tester.tap(find.text('Add'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Barbell bench press').last);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Save workout'));
  await tester.pumpAndSettle();
  await tester.drag(find.byType(ListView).last, const Offset(0, -160));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Save workout'));
  await tester.pumpAndSettle();
}

/// A start page for the editor tests: the editor opens from it.
class _HomeStub extends StatelessWidget {
  const _HomeStub();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        const Text('Home'),
        TextButton(
          onPressed: () => context.push('/train/draft'),
          child: const Text('Create workout'),
        ),
        TextButton(
          onPressed: () => context.push('/train/plans/existing/edit'),
          child: const Text('Upper A'),
        ),
      ],
    ),
  );
}

void main() {
  test('the editor refuses a standalone new workout', () {
    expect(() => PlanEditorPage(), throwsAssertionError);
    expect(() => PlanEditorPage(programUuid: 'p'), throwsAssertionError);
  });

  group('editor modes', () {
    testWidgets('program mode saves through addWorkout and pops the UUID', (
      tester,
    ) async {
      final fake = FakeLibrary();
      final programs = _FakePrograms();
      final results = await pumpEditor(
        tester,
        fake: fake,
        programs: programs,
        editor: const PlanEditorPage(programUuid: 'prog-1', programDay: 4),
      );
      expect(find.text('New workout'), findsOneWidget);
      await fillAndSave(tester, name: 'Push day');
      expect(results, [programs.added.single.$4]);
      expect(programs.added.single.$3, 4);
      expect(programs.added.single.$1, 'prog-1');
      final source = programs.added.single.$2 as DraftWorkoutSource;
      expect(source.name, 'Push day');
      expect(source.rows.single.exerciseUuid, 'builtin.v1.bench-press');
      expect(fake.planRecords, isEmpty);
    });

    testWidgets('draft mode pops a DraftWorkoutSource and writes nothing', (
      tester,
    ) async {
      final fake = FakeLibrary();
      final programs = _FakePrograms();
      final results = await pumpEditor(
        tester,
        fake: fake,
        programs: programs,
        editor: const PlanEditorPage(returnDraft: true),
      );
      await fillAndSave(tester, name: ' Pull day ');
      final draft = results.single as DraftWorkoutSource;
      expect(draft.name, 'Pull day');
      expect(draft.rows.single.exerciseUuid, 'builtin.v1.bench-press');
      expect(fake.planRecords, isEmpty);
      expect(programs.added, isEmpty);
    });

    testWidgets('draft mode prefills initialDraft', (tester) async {
      await pumpEditor(
        tester,
        fake: FakeLibrary(),
        editor: const PlanEditorPage(
          returnDraft: true,
          initialDraft: DraftWorkoutSource(
            name: 'Legs',
            description: 'Heavy.',
            rows: [
              PlanExerciseRecord(
                uuid: 'r1',
                exerciseUuid: 'builtin.v1.bench-press',
                position: 0,
                targetSets: 4,
                targetRepsMin: 5,
                targetRepsMax: 5,
              ),
            ],
          ),
        ),
      );
      expect(find.text('Legs'), findsOneWidget);
      expect(find.text('Heavy.'), findsOneWidget);
      expect(find.textContaining('4 sets'), findsOneWidget);
      expect(find.text('Edit workout'), findsOneWidget);
    });

    testWidgets('program mode at 30 workouts shows the limit message', (
      tester,
    ) async {
      final programs = _FakePrograms()..full = true;
      final results = await pumpEditor(
        tester,
        fake: FakeLibrary(),
        programs: programs,
        editor: const PlanEditorPage(programUuid: 'prog-1', programDay: 0),
      );
      await fillAndSave(tester, name: 'One too many');
      expect(
        find.text('A program can hold up to 30 workouts.'),
        findsOneWidget,
      );
      expect(results, isEmpty);
    });

    testWidgets('program mode over the backup size shows the size message', (
      tester,
    ) async {
      final programs = _FakePrograms()..tooBig = true;
      final results = await pumpEditor(
        tester,
        fake: FakeLibrary(),
        programs: programs,
        editor: const PlanEditorPage(programUuid: 'prog-1', programDay: 0),
      );
      await fillAndSave(tester, name: 'Too heavy');
      expect(
        find.text(
          'This program is too big to back up. Remove some notes or exercises.',
        ),
        findsOneWidget,
      );
      expect(results, isEmpty);
    });

    testWidgets('an empty name in draft mode shows the workout error', (
      tester,
    ) async {
      final results = await pumpEditor(
        tester,
        fake: FakeLibrary(),
        editor: const PlanEditorPage(returnDraft: true),
      );
      await fillAndSave(tester);
      expect(
        find.text('Enter a workout name and valid exercise targets.'),
        findsOneWidget,
      );
      expect(results, isEmpty);
    });

    testWidgets('discarding says the workout has not been saved', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        fake: FakeLibrary(),
        editor: const PlanEditorPage(returnDraft: true),
      );
      await tester.enterText(find.byType(TextField).first, 'x');
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        find.text('Changes to this workout have not been saved.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('Train shows the real date and week, not demo dates', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/train',
      routes: [GoRoute(path: '/train', builder: (_, _) => const TrainPage())],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(),
          localNowProvider.overrideWithValue(DateTime(2026, 11, 24, 9)),
          workoutLibraryRepositoryProvider.overrideWithValue(FakeLibrary()),
          activeWorkoutProvider.overrideWith(
            (ref) => const AsyncData<ActiveWorkoutView?>(null),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tuesday, 24 November'), findsOneWidget);
    expect(find.textContaining('23 October'), findsNothing);
    // Sunday 22 to Saturday 28 November, like Today and Progress.
    for (final day in ['22', '23', '24', '25', '26', '27', '28']) {
      expect(find.text(day), findsOneWidget);
    }
    expect(find.bySemanticsLabel(RegExp('Tuesday 24, today')), findsOneWidget);
    expect(find.textContaining('NO ACCOUNT REQUIRED'), findsNothing);
  });

  testWidgets('editor changes an existing plan without losing its exercises', (
    tester,
  ) async {
    final fake = FakeLibrary();
    fake.planRecords['existing'] = const WorkoutPlanRecord(
      uuid: 'existing',
      name: 'Upper A',
      description: '',
      updatedAtMs: 7,
      exercises: [
        PlanExerciseRecord(
          uuid: 'item-a',
          exerciseUuid: 'builtin.v1.bench-press',
          position: 0,
          targetSets: 3,
          targetRepsMax: 12,
        ),
      ],
    );
    final router = GoRouter(
      initialLocation: '/train/plans/existing/edit',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
        GoRoute(
          path: '/train/plans/:id/edit',
          builder: (_, _) => const PlanEditorPage(planUuid: 'existing'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(),
          workoutLibraryRepositoryProvider.overrideWithValue(fake),
          activeWorkoutProvider.overrideWith(
            (ref) => const AsyncData<ActiveWorkoutView?>(null),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('up to 12 reps'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Upper B');
    await tester.ensureVisible(find.text('Save workout'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save workout'));
    await tester.pumpAndSettle();
    expect(fake.planRecords['existing']!.name, 'Upper B');
    expect(fake.planRecords['existing']!.exercises.single.uuid, 'item-a');
    expect(fake.planRecords['existing']!.updatedAtMs, 8);
  });

  testWidgets(
    'conflict gives reload action and warns before discarding edits',
    (tester) async {
      final fake = FakeLibrary();
      fake.planRecords['existing'] = const WorkoutPlanRecord(
        uuid: 'existing',
        name: 'Version 1',
        description: '',
        updatedAtMs: 4,
        exercises: [],
      );
      final router = GoRouter(
        initialLocation: '/train/plans/existing/edit',
        routes: [
          GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
          GoRoute(
            path: '/train/plans/:id/edit',
            builder: (_, _) => const PlanEditorPage(planUuid: 'existing'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...catalogTestOverrides(),
            workoutLibraryRepositoryProvider.overrideWithValue(fake),
            activeWorkoutProvider.overrideWith(
              (ref) => const AsyncData<ActiveWorkoutView?>(null),
            ),
          ],
          child: MaterialApp.router(
            theme: BeyondRepTheme.build(Brightness.dark),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      fake.planRecords['existing'] = const WorkoutPlanRecord(
        uuid: 'existing',
        name: 'Newer version',
        description: '',
        updatedAtMs: 5,
        exercises: [],
      );
      await tester.enterText(find.byType(TextField).first, 'Stale edit');
      await tester.ensureVisible(find.text('Save workout'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -150));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save workout'));
      await tester.pumpAndSettle();
      expect(find.text('Reload latest workout'), findsOneWidget);
      expect(fake.planRecords['existing']!.name, 'Newer version');
      await tester.tap(find.text('Reload latest workout'));
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Reload latest workout'), findsOneWidget);
      await tester.tap(find.text('Reload latest workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(find.text('Newer version'), findsOneWidget);
      expect(find.text('Reload latest workout'), findsNothing);
    },
  );

  testWidgets('the editor never offers to archive a workout', (tester) async {
    final fake = FakeLibrary();
    fake.planRecords['existing'] = const WorkoutPlanRecord(
      uuid: 'existing',
      name: 'Original',
      description: '',
      updatedAtMs: 4,
      exercises: [],
    );
    await pumpEditor(
      tester,
      fake: fake,
      editor: const PlanEditorPage(planUuid: 'existing'),
    );
    expect(find.text('Edit workout'), findsOneWidget);
    expect(find.byIcon(Icons.archive_outlined), findsNothing);
    expect(find.byTooltip('Archive plan'), findsNothing);
    expect(find.byTooltip('Archive workout'), findsNothing);
  });

  testWidgets('unsaved back navigation requires explicit confirmation', (
    tester,
  ) async {
    final fake = FakeLibrary();
    final router = GoRouter(
      initialLocation: '/train',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
        GoRoute(
          path: '/train/draft',
          builder: (_, _) => const PlanEditorPage(returnDraft: true),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(),
          workoutLibraryRepositoryProvider.overrideWithValue(fake),
          activeWorkoutProvider.overrideWith(
            (ref) => const AsyncData<ActiveWorkoutView?>(null),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create workout'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Draft');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('BUILD THE WORKOUT'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard changes'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(fake.planRecords, isEmpty);
  });
  testWidgets('missing edit plan disables save and cannot create ghost', (
    tester,
  ) async {
    final fake = FakeLibrary();
    final router = GoRouter(
      initialLocation: '/train/plans/ghost/edit',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
        GoRoute(
          path: '/train/plans/:id/edit',
          builder: (_, _) => const PlanEditorPage(planUuid: 'ghost'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(),
          workoutLibraryRepositoryProvider.overrideWithValue(fake),
          activeWorkoutProvider.overrideWith(
            (ref) => const AsyncData<ActiveWorkoutView?>(null),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('This workout was archived or is unavailable.'),
      findsOneWidget,
    );
    final save = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Save workout'),
    );
    expect(save.onPressed, isNull);
    expect(fake.planRecords, isEmpty);
  });

  testWidgets('archived edit plan cannot be saved or re-created', (
    tester,
  ) async {
    final fake = FakeLibrary();
    fake.planRecords['old'] = const WorkoutPlanRecord(
      uuid: 'old',
      name: 'Old archived plan',
      description: '',
      updatedAtMs: 1,
      archivedAtMs: 2,
      exercises: [],
    );
    final router = GoRouter(
      initialLocation: '/train/plans/old/edit',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
        GoRoute(
          path: '/train/plans/:id/edit',
          builder: (_, _) => const PlanEditorPage(planUuid: 'old'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(),
          workoutLibraryRepositoryProvider.overrideWithValue(fake),
          activeWorkoutProvider.overrideWith(
            (ref) => const AsyncData<ActiveWorkoutView?>(null),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save workout'),
          )
          .onPressed,
      isNull,
    );
    expect(fake.planRecords['old']!.name, 'Old archived plan');
    expect(fake.archiveCalls, 0);
  });

  testWidgets('moving cursor only does not produce discard dialog', (
    tester,
  ) async {
    final fake = FakeLibrary();
    fake.planRecords['existing'] = const WorkoutPlanRecord(
      uuid: 'existing',
      name: 'Upper A',
      description: '',
      updatedAtMs: 1,
      exercises: [],
    );
    final router = GoRouter(
      initialLocation: '/train',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
        GoRoute(
          path: '/train/plans/:id/edit',
          builder: (_, _) => const PlanEditorPage(planUuid: 'existing'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(),
          workoutLibraryRepositoryProvider.overrideWithValue(fake),
          activeWorkoutProvider.overrideWith(
            (ref) => const AsyncData<ActiveWorkoutView?>(null),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upper A'));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField).first);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'Upper A',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('nested navigator back warns before discarding actual edits', (
    tester,
  ) async {
    final fake = FakeLibrary();
    final router = GoRouter(
      initialLocation: '/train',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
        GoRoute(
          path: '/train/draft',
          builder: (_, _) => const PlanEditorPage(returnDraft: true),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(),
          workoutLibraryRepositoryProvider.overrideWithValue(fake),
          activeWorkoutProvider.overrideWith(
            (ref) => const AsyncData<ActiveWorkoutView?>(null),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create workout'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Actual edit');
    // The platform's back dispatcher ultimately asks the active Navigator
    // to maybePop. Exercise that guard directly for this nested GoRouter route;
    // actual Android predictive-back gesture remains device QA.
    // Hide the test IME, then target the editor's enclosing Navigator.
    // Picking the last Navigator can hit an unrelated nested navigator.
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await Navigator.of(tester.element(find.byType(PlanEditorPage))).maybePop();
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('BUILD THE WORKOUT'), findsOneWidget);
    expect(fake.planRecords, isEmpty);
  });

  testWidgets('archived exercise save error is actionable', (tester) async {
    final fake = FakeLibrary()..rejectArchivedOnSave = true;
    fake.planRecords['existing'] = const WorkoutPlanRecord(
      uuid: 'existing',
      name: 'Upper A',
      description: '',
      updatedAtMs: 7,
      exercises: [
        PlanExerciseRecord(
          uuid: 'item-a',
          exerciseUuid: 'builtin.v1.bench-press',
          position: 0,
          targetSets: 3,
          targetRepsMax: 12,
        ),
      ],
    );
    final router = GoRouter(
      initialLocation: '/train/plans/existing/edit',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
        GoRoute(
          path: '/train/plans/:id/edit',
          builder: (_, _) => const PlanEditorPage(planUuid: 'existing'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(),
          workoutLibraryRepositoryProvider.overrideWithValue(fake),
          activeWorkoutProvider.overrideWith(
            (ref) => const AsyncData<ActiveWorkoutView?>(null),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Upper A');
    await tester.ensureVisible(find.text('Save workout'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save workout'));
    await tester.pumpAndSettle();
    expect(find.textContaining('archived'), findsWidgets);
    expect(fake.planRecords['existing']!.name, 'Upper A');
  });

  testWidgets('saving a program workout over the backup size says so', (
    tester,
  ) async {
    final fake = FakeLibrary()..tooBigToBackUp = true;
    fake.planRecords['existing'] = const WorkoutPlanRecord(
      uuid: 'existing',
      name: 'Upper A',
      description: '',
      updatedAtMs: 7,
      exercises: [
        PlanExerciseRecord(
          uuid: 'item-a',
          exerciseUuid: 'builtin.v1.bench-press',
          position: 0,
          targetSets: 3,
          targetRepsMax: 12,
        ),
      ],
    );
    final router = GoRouter(
      initialLocation: '/train/plans/existing/edit',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
        GoRoute(
          path: '/train/plans/:id/edit',
          builder: (_, _) => const PlanEditorPage(planUuid: 'existing'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(),
          workoutLibraryRepositoryProvider.overrideWithValue(fake),
          activeWorkoutProvider.overrideWith(
            (ref) => const AsyncData<ActiveWorkoutView?>(null),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Upper A');
    await tester.ensureVisible(find.text('Save workout'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save workout'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This program is too big to back up. Remove some notes or exercises.',
      ),
      findsOneWidget,
    );
    expect(fake.planRecords['existing']!.name, 'Upper A');
  });

  test('fake repository mirrors archived reference constraint', () {
    final fake = FakeLibrary();
    fake.extraExercises.add(
      const ExerciseRecord(
        uuid: 'custom.archived',
        name: 'Archived row',
        muscleGroup: 'Back',
        equipment: 'Cable',
        movementCategory: 'Pull',
        inputMode: 'reps_load',
        isBuiltIn: false,
        updatedAtMs: 1,
        archivedAtMs: 2,
      ),
    );
    expect(
      () => fake.savePlan(
        uuid: 'new',
        name: 'Bad plan',
        description: '',
        exercises: [
          const PlanExerciseRecord(
            uuid: 'row',
            exerciseUuid: 'custom.archived',
            position: 0,
            targetSets: 3,
          ),
        ],
      ),
      throwsA(isA<ArchivedExercisePlanConflict>()),
    );
    expect(fake.planRecords, isEmpty);
  });

  group('timed plan rows', () {
    const plank = ExerciseRecord(
      uuid: 'builtin.v1.plank',
      name: 'Plank',
      muscleGroup: 'Core',
      equipment: 'Bodyweight',
      movementCategory: 'Core',
      inputMode: 'duration',
      isBuiltIn: true,
      updatedAtMs: 1,
    );

    Future<FakeLibrary> openEditor(
      WidgetTester tester, {
      bool withPlankRow = true,
      PlanExerciseRecord plankRow = const PlanExerciseRecord(
        uuid: 'item-plank',
        exerciseUuid: 'builtin.v1.plank',
        position: 0,
        targetSets: 3,
        targetDurationSeconds: 30,
      ),
    }) async {
      final fake = FakeLibrary()..extraExercises.add(plank);
      fake.planRecords['existing'] = WorkoutPlanRecord(
        uuid: 'existing',
        name: 'Core A',
        description: '',
        updatedAtMs: 7,
        exercises: [
          if (withPlankRow) plankRow,
          PlanExerciseRecord(
            uuid: 'item-bench',
            exerciseUuid: 'builtin.v1.bench-press',
            position: withPlankRow ? 1 : 0,
            targetSets: 3,
            targetRepsMin: 8,
            targetRepsMax: 12,
          ),
        ],
      );
      final router = GoRouter(
        initialLocation: '/train/plans/existing/edit',
        routes: [
          GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
          GoRoute(
            path: '/train/plans/:id/edit',
            builder: (_, _) => const PlanEditorPage(planUuid: 'existing'),
          ),
        ],
      );
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...catalogTestOverrides(),
            workoutLibraryRepositoryProvider.overrideWithValue(fake),
            activeWorkoutProvider.overrideWith(
              (ref) => const AsyncData<ActiveWorkoutView?>(null),
            ),
          ],
          child: MaterialApp.router(
            theme: BeyondRepTheme.build(Brightness.light),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return fake;
    }

    testWidgets('a plank row reads in seconds and edits to 45 s', (
      tester,
    ) async {
      final fake = await openEditor(tester);
      expect(find.textContaining('3 sets · 30 s'), findsOneWidget);
      await tester.tap(find.text('Targets').first);
      await tester.pumpAndSettle();
      expect(find.text('Seconds per set (1–3600)'), findsOneWidget);
      expect(find.text('Minimum reps (optional)'), findsNothing);
      expect(find.text('Maximum reps (optional)'), findsNothing);
      final seconds = find.widgetWithText(
        TextField,
        'Seconds per set (1–3600)',
      );
      await tester.enterText(seconds, '45');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3 sets · 45 s'), findsOneWidget);
      await tester.ensureVisible(find.text('Save workout'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save workout'));
      await tester.pumpAndSettle();
      final row = fake.planRecords['existing']!.exercises.first;
      expect(row.targetDurationSeconds, 45);
      expect(row.targetRepsMin, isNull);
    });

    testWidgets('empty or zero seconds shows the validation error', (
      tester,
    ) async {
      await openEditor(tester);
      for (final bad in ['', '0']) {
        await tester.tap(find.text('Targets').first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Seconds per set (1–3600)'),
          bad,
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(
          find.text('Check your sets, seconds and rest time.'),
          findsOneWidget,
        );
        expect(
          find.text('Check your sets, rep range and rest time.'),
          findsNothing,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('3 sets · 30 s'), findsOneWidget);
    });

    testWidgets('an old plank row with rep targets opens, renames and saves', (
      tester,
    ) async {
      final fake = await openEditor(
        tester,
        plankRow: const PlanExerciseRecord(
          uuid: 'item-plank',
          exerciseUuid: 'builtin.v1.plank',
          position: 0,
          targetSets: 3,
          targetRepsMin: 8,
          targetRepsMax: 12,
        ),
      );
      expect(find.textContaining('reps'), findsOneWidget); // the bench row
      expect(find.textContaining('3 sets · 30 s'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Core B');
      await tester.ensureVisible(find.text('Save workout'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save workout'));
      await tester.pumpAndSettle();
      final saved = fake.planRecords['existing']!;
      expect(saved.name, 'Core B');
      final row = saved.exercises.first;
      expect(row.targetRepsMin, isNull);
      expect(row.targetRepsMax, isNull);
      expect(row.targetDurationSeconds, 30);
      expect(saved.exercises.last.targetRepsMax, 12);
    });

    testWidgets('a squat row still edits reps', (tester) async {
      await openEditor(tester);
      await tester.tap(find.text('Targets').last);
      await tester.pumpAndSettle();
      expect(find.text('Minimum reps (optional)'), findsOneWidget);
      expect(find.text('Seconds per set (1–3600)'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('adding a plank sets a 30 s target and no reps', (
      tester,
    ) async {
      final fake = await openEditor(tester, withPlankRow: false);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plank').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('3 sets · 30 s'), findsOneWidget);
      await tester.ensureVisible(find.text('Save workout'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save workout'));
      await tester.pumpAndSettle();
      final added = fake.planRecords['existing']!.exercises.last;
      expect(added.exerciseUuid, 'builtin.v1.plank');
      expect(added.targetDurationSeconds, 30);
      expect(added.targetRepsMin, isNull);
      expect(added.targetRepsMax, isNull);
    });
  });

  group('swap', () {
    const fly = ExerciseRecord(
      uuid: 'builtin.v1.synthetic-fly',
      name: 'Synthetic fly',
      muscleGroup: 'Chest',
      equipment: 'Dumbbell',
      movementCategory: 'Push',
      inputMode: 'reps_load',
      isBuiltIn: true,
      updatedAtMs: 1,
    );
    late Directory directory;
    late Store store;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('beyondrep-edit-swap-');
      store = Store(getObjectBoxModel(), directory: directory.path);
    });

    tearDown(() {
      store.close();
      directory.deleteSync(recursive: true);
    });

    Future<FakeLibrary> openEditor(WidgetTester tester) async {
      final fake = FakeLibrary()..extraExercises.add(fly);
      fake.planRecords['existing'] = const WorkoutPlanRecord(
        uuid: 'existing',
        name: 'Chest A',
        description: '',
        updatedAtMs: 7,
        exercises: [
          PlanExerciseRecord(
            uuid: 'item-bench',
            exerciseUuid: 'builtin.v1.bench-press',
            position: 0,
            targetSets: 4,
            targetRepsMin: 5,
            targetRepsMax: 6,
            restSeconds: 120,
            notes: 'Slow',
          ),
          PlanExerciseRecord(
            uuid: 'item-fly',
            exerciseUuid: 'builtin.v1.synthetic-fly',
            position: 1,
            targetSets: 3,
            targetRepsMin: 10,
            targetRepsMax: 12,
          ),
        ],
      );
      final catalogue = CatalogState(
        status: CatalogStatus.ready,
        snapshot: catalogSnapshotOf([
          for (final id in [
            'builtin.v1.bench-press',
            'builtin.v1.synthetic-fly',
            'builtin.v1.synthetic-alt',
          ])
            catalogExercise(
              id,
              'Name of $id',
              category: 'push_horizontal',
              group: 'Chest',
              primary: const ['chest'],
              equipment: const ['dumbbell'],
            ),
        ]),
      );
      final router = GoRouter(
        initialLocation: '/train/plans/existing/edit',
        routes: [
          GoRoute(path: '/train', builder: (_, _) => const _HomeStub()),
          GoRoute(
            path: '/train/plans/:id/edit',
            builder: (_, _) => const PlanEditorPage(planUuid: 'existing'),
          ),
        ],
      );
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            objectBoxStoreProvider.overrideWithValue(store),
            ...catalogTestOverrides(state: catalogue),
            workoutLibraryRepositoryProvider.overrideWithValue(fake),
            activeWorkoutProvider.overrideWith(
              (ref) => const AsyncData<ActiveWorkoutView?>(null),
            ),
          ],
          child: MaterialApp.router(
            theme: BeyondRepTheme.build(Brightness.light),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return fake;
    }

    Future<void> swapFirstRow(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Swap Barbell bench press'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Name of builtin.v1.synthetic-alt'));
      await tester.pumpAndSettle();
    }

    testWidgets('swap keeps targets and row position', (tester) async {
      final fake = await openEditor(tester);
      await swapFirstRow(tester);
      expect(fake.materialized, ['builtin.v1.synthetic-alt']);
      expect(find.text('Barbell bench press'), findsNothing);
      expect(find.text('Name of builtin.v1.synthetic-alt'), findsOneWidget);
      expect(find.textContaining('4 sets · 5–6 reps'), findsOneWidget);
      expect(find.textContaining('120s rest'), findsOneWidget);
      final alt = tester.getTopLeft(
        find.text('Name of builtin.v1.synthetic-alt'),
      );
      final flyRow = tester.getTopLeft(find.text('Synthetic fly'));
      expect(alt.dy, lessThan(flyRow.dy));
    });

    testWidgets('swapped row saves through savePlan', (tester) async {
      final fake = await openEditor(tester);
      await swapFirstRow(tester);
      await tester.ensureVisible(find.text('Save workout'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save workout'));
      await tester.pumpAndSettle();
      final saved = fake.planRecords['existing']!.exercises;
      expect(saved.map((e) => e.uuid), ['item-bench', 'item-fly']);
      expect(saved.first.exerciseUuid, 'builtin.v1.synthetic-alt');
      expect(saved.first.targetSets, 4);
      expect(saved.first.targetRepsMin, 5);
      expect(saved.first.targetRepsMax, 6);
      expect(saved.first.restSeconds, 120);
      expect(saved.first.notes, 'Slow');
      expect(saved.last.exerciseUuid, 'builtin.v1.synthetic-fly');
    });

    testWidgets('excludes exercises already in the workout', (tester) async {
      await openEditor(tester);
      await tester.tap(find.byTooltip('Swap Barbell bench press'));
      await tester.pumpAndSettle();
      expect(find.text('Name of builtin.v1.synthetic-alt'), findsOneWidget);
      expect(find.text('Name of builtin.v1.synthetic-fly'), findsNothing);
      expect(find.text('Name of builtin.v1.bench-press'), findsNothing);
    });
  });
}
