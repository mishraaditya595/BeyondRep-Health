import 'dart:io';

import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/catalog_providers.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/programs/domain/program_payload.dart';
import 'package:beyondrep/features/train/program_edit_page.dart';
import 'package:beyondrep/features/train/workout_edit_page.dart';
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
    directory = Directory.systemTemp.createTempSync('beyondrep-program-edit-');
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

  RoutineWorkoutDraft workout(int n, String name, {bool two = false}) =>
      RoutineWorkoutDraft(
        planUuid: _id(n),
        name: name,
        description: '',
        rows: [
          for (var k = 0; k < (two ? 2 : 1); k++)
            PlanExerciseRecord(
              uuid: _id(100 * (k + 1) + n),
              exerciseUuid: 'builtin.v1.synthetic-move-${k + 1}',
              position: k,
              targetSets: 3,
              targetRepsMin: 8,
              targetRepsMax: 12,
              restSeconds: 90,
            ),
        ],
      );

  void seed({
    List<RoutineWorkoutDraft>? workouts,
    String name = 'Push Pull',
    String description = '',
  }) {
    repo().saveRoutine(
      programUuid: _programId,
      isNew: true,
      name: name,
      description: description,
      workouts: workouts ?? [workout(1, 'Pull', two: true), workout(2, 'Legs')],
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
                onPressed: () => context.push(
                  edit == null
                      ? '/train/programs/new'
                      : '/train/programs/$edit/edit',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/train/programs/new',
          builder: (_, _) => const ProgramEditPage(),
        ),
        GoRoute(
          path: '/train/programs/:uuid/edit',
          builder: (_, s) =>
              ProgramEditPage(programUuid: s.pathParameters['uuid']),
        ),
        GoRoute(
          path: '/train/programs/:uuid/workouts/new',
          builder: (_, s) =>
              WorkoutEditPage(programUuid: s.pathParameters['uuid']!),
        ),
        GoRoute(
          path: '/train/programs/:uuid/workouts/:planUuid',
          builder: (_, s) => WorkoutEditPage(
            programUuid: s.pathParameters['uuid']!,
            planUuid: s.pathParameters['planUuid'],
          ),
        ),
        GoRoute(
          path: '/train/programs',
          builder: (_, _) => const Scaffold(body: Text('PROGRAMS')),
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

  List<String> names() =>
      repo().programPlans(_programId).map((p) => p.name).toList();

  testWidgets('new program: name, Create, lands on the empty program', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('New program'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Push Pull Legs');
    await tapText(tester, 'Create');

    final programs = repo().listPrograms();
    expect(programs.single.name, 'Push Pull Legs');
    expect(programs.single.isActive, isTrue);
    expect(repo().programPlans(programs.single.uuid), isEmpty);
    expect(find.text('Push Pull Legs'), findsOneWidget);
    expect(
      find.text('Add the workouts you want to do, in order.'),
      findsOneWidget,
    );
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('an empty name blocks Create', (tester) async {
    await pump(tester);
    await tapText(tester, 'Create');
    expect(find.text('Give the program a name'), findsOneWidget);
    expect(repo().listPrograms(), isEmpty);
  });

  testWidgets('lists each workout with its exercise count and Next', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId);
    expect(find.text('Pull'), findsOneWidget);
    expect(find.text('Legs'), findsOneWidget);
    expect(find.text('2 exercises'), findsOneWidget);
    expect(find.text('1 exercise'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
  });

  testWidgets('the Next tag sits on the Next row and rows are NsListRows', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId);
    expect(find.byType(ListTile), findsNothing);
    final next = find.ancestor(
      of: find.text('Next'),
      matching: find.byType(NsListRow),
    );
    expect(next, findsOneWidget);
    expect(find.descendant(of: next, matching: find.text('Pull')), findsOne);
  });

  testWidgets('no exercise rows or per-workout buttons', (tester) async {
    seed();
    await pump(tester, edit: _programId);
    expect(find.byType(NsMoreButton), findsOneWidget);
    expect(find.text('Synthetic move 1'), findsNothing);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
  });

  testWidgets('tapping a workout opens its page; edits show on return', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId);
    await tapText(tester, 'Legs');
    expect(find.byType(WorkoutEditPage), findsOneWidget);
    await tapText(tester, 'Add exercises');
    await tapText(tester, 'Lat pulldown');
    await tapText(tester, 'Add 1');
    await tapText(tester, 'Save');
    expect(find.byType(WorkoutEditPage), findsNothing);
    expect(find.text('2 exercises'), findsNWidgets(2));
  });

  testWidgets('long-press drag reorders and saves straight away', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Legs')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(names(), ['Legs', 'Pull']);
  });

  testWidgets('Move up and Move down are offered to a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    seed();
    await pump(tester, edit: _programId);
    final labels = <String>{};
    for (final text in ['Pull', 'Legs']) {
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

  testWidgets('Add workout > Empty workout opens a new workout page', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId);
    await tapText(tester, 'Add workout');
    await tapText(tester, 'Empty workout');
    expect(find.byType(WorkoutEditPage), findsOneWidget);
    expect(find.text('Workout 3'), findsOneWidget);
  });

  testWidgets('a ready-made template becomes a workout and is saved', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId);
    await tapText(tester, 'Add workout');
    await tapText(tester, 'Use a ready-made workout');
    await tapText(tester, 'Workout templates');
    await tapText(tester, 'Synthetic push');
    expect(names(), ['Pull', 'Legs', 'Synthetic push']);
    expect(repo().programPlans(_programId).last.exercises, hasLength(2));
    expect(find.text('Synthetic push'), findsOneWidget);
  });

  testWidgets('Add workout is disabled at 30 workouts', (tester) async {
    seed(workouts: [for (var i = 1; i <= 30; i++) workout(i, 'W$i')]);
    await pump(tester, edit: _programId, size: const Size(390, 20000));
    expect(find.text('Up to 30 workouts'), findsOneWidget);
    expect(find.text('Add workout'), findsNothing);
    final add = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Up to 30 workouts'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(add.onPressed, isNull);
  });

  testWidgets('rename saves straight away and changes the title', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId);
    await tapTip(tester, 'Program options');
    await tapText(tester, 'Rename');
    expect(find.text('Rename program'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Upper Lower');
    await tapText(tester, 'Rename');
    expect(repo().getProgram(_programId)?.name, 'Upper Lower');
    expect(find.text('Upper Lower'), findsOneWidget);
  });

  testWidgets('rename opens the input sheet', (tester) async {
    seed();
    await pump(tester, edit: _programId);
    await tapTip(tester, 'Program options');
    await tapText(tester, 'Rename');
    expect(find.byType(NsInputSheet), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('description can be cleared', (tester) async {
    seed(description: 'Synthetic note');
    await pump(tester, edit: _programId);
    await tapTip(tester, 'Program options');
    await tapText(tester, 'Edit description');
    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    await tapText(tester, 'Save');
    expect(repo().getProgram(_programId)?.description, '');
  });

  testWidgets('Make active shows for an inactive program only', (tester) async {
    seed();
    repo().setActive(_programId, false, DateTime(2026, 11, 30));
    await pump(tester, edit: _programId);
    await tapTip(tester, 'Program options');
    await tapText(tester, 'Make active');
    expect(repo().activeProgram()?.uuid, _programId);
    await tapTip(tester, 'Program options');
    expect(find.text('Make active'), findsNothing);
    expect(find.text('Add description'), findsOneWidget);
  });

  testWidgets('Delete program asks first, then archives', (tester) async {
    seed();
    await pump(tester, edit: _programId);
    await tapTip(tester, 'Program options');
    await tapText(tester, 'Delete program');
    expect(find.text('Delete this program?'), findsOneWidget);
    expect(repo().getProgram(_programId)?.archivedAtMs, isNull);
    await tapText(tester, 'Delete');
    expect(repo().getProgram(_programId)?.archivedAtMs, isNotNull);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a changed program shows the message and reloads', (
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
    repo().saveRoutine(
      programUuid: _programId,
      isNew: false,
      name: 'Renamed elsewhere',
      description: '',
      workouts: [workout(1, 'Pull', two: true), workout(2, 'Legs')],
      localToday: DateTime(2026, 11, 30),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Legs')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.text('This program changed on another phone. It has been reloaded.'),
      findsOneWidget,
    );
    expect(names(), ['Pull', 'Legs']);
    expect(find.text('Renamed elsewhere'), findsOneWidget);
    final pull = tester.getTopLeft(find.text('Pull')).dy;
    final legs = tester.getTopLeft(find.text('Legs')).dy;
    expect(pull, lessThan(legs), reason: 'reloaded from the store');
  });

  testWidgets('a program too big to back up says so', (tester) async {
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
    await tapText(tester, 'Add workout');
    await tapText(tester, 'Use a ready-made workout');
    await tapText(tester, 'Workout templates');
    await tapText(tester, 'Synthetic push');
    expect(find.text(programTooBigMessage), findsOneWidget);
    expect(names(), ['Pull', 'Legs']);
  });

  testWidgets('back never asks', (tester) async {
    seed();
    await pump(tester, edit: _programId);
    await tapTip(tester, 'Back');
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('works at 2x text and on a tablet width', (tester) async {
    seed();
    await pump(tester, edit: _programId, textScale: 2);
    expect(tester.takeException(), isNull);
    expect(find.text('Pull'), findsOneWidget);
  });

  testWidgets('tablet width keeps the content centred and readable', (
    tester,
  ) async {
    seed();
    await pump(tester, edit: _programId, size: const Size(1024, 900));
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(Card).first).width,
      lessThanOrEqualTo(900),
    );
  });

  testWidgets('a missing program is not available', (tester) async {
    await pump(tester, edit: '44444444-4444-4444-8444-444444444444');
    expect(find.text("This program isn't available."), findsOneWidget);
  });
}
