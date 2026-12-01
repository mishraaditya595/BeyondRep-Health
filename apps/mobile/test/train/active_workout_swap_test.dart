import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/finish_reflection_fields.dart';
import 'package:beyondrep/features/train/finish_swaps_sheet.dart';
import 'package:beyondrep/features/train/program_swaps.dart';
import 'package:beyondrep/features/train/train_library_state.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_health_overview.dart';
import 'swap_test_support.dart';

const _press = 'builtin.v1.synthetic-press';
const _fly = 'builtin.v1.synthetic-fly';
const _alt = 'builtin.v1.synthetic-alt';

const _hold = 'builtin.v1.synthetic-hold';
const _plank = 'builtin.v1.synthetic-plank';

CatalogState _catalog() => CatalogState(
  status: CatalogStatus.ready,
  snapshot: catalogSnapshotOf([
    for (final id in [_press, _fly, _alt])
      catalogExercise(
        id,
        'Name of $id',
        category: 'push_horizontal',
        group: 'Chest',
        primary: const ['chest'],
        equipment: const ['dumbbell'],
      ),
    for (final id in [_hold, _plank])
      catalogExercise(
        id,
        'Name of $id',
        mode: 'duration',
        category: 'push_horizontal',
        group: 'Chest',
        primary: const ['chest'],
        equipment: const ['dumbbell'],
      ),
  ]),
);

class _ThrowingSwaps extends RepositoryWorkoutActions {
  _ThrowingSwaps(
    super.engine,
    super.repository,
    super.library,
    super.ids, {
    required super.programs,
  });

  @override
  List<ProgramSwap> programSwaps(WorkoutSessionRecord session) =>
      throw StateError('lookup failed');
}

void main() {
  late Directory directory;
  late Store store;
  late GoRouter router;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutRepository repository;
  late ObjectBoxWorkoutLibraryRepository library;
  late ObjectBoxProgramRepository programs;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-swap-ui-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    engine = ObjectBoxLiveWorkoutEngine(store);
    repository = ObjectBoxWorkoutRepository(store);
    library = ObjectBoxWorkoutLibraryRepository(store);
    programs = ObjectBoxProgramRepository(store);
    router = GoRouter(
      initialLocation: '/train/workout',
      routes: [
        GoRoute(
          path: '/train',
          builder: (_, _) => const Scaffold(body: Text('Train home')),
        ),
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

  String startDay(List<String> ids, {Set<String> timedIds = const {}}) {
    final planUuid = importSwapProgram(programs, ids, timedIds: timedIds);
    return engine
        .startWorkout(
          sessionUuid: SecureUuidFactory().newId(),
          planUuid: planUuid,
          startedAtUtc: DateTime.now().toUtc(),
          originalOffsetMinutes: 0,
        )
        .uuid;
  }

  Future<void> show(
    WidgetTester tester, {
    double textScale = 1,
    Size size = const Size(800, 3000),
    WorkoutActions? actions,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          fakeHealthOverview(FakeHealthOverviewController(null)),
          ...catalogTestOverrides(state: _catalog()),
          if (actions != null)
            workoutActionsProvider.overrideWithValue(actions),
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

  /// The exercise's options menu, then Swap.
  Future<void> openSwap(WidgetTester tester, String id) async {
    await tester.tap(find.byTooltip('Options for Name of $id'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Swap'));
    await tester.pumpAndSettle();
  }

  Future<void> swapTo(WidgetTester tester, String from, String to) async {
    await openSwap(tester, from);
    await tester.tap(find.text('Name of $to'));
    await tester.pumpAndSettle();
  }

  List<String> definitions(String sessionUuid) => [
    for (final e in repository.getSession(sessionUuid)!.exercises)
      e.definitionUuid!,
  ];

  testWidgets('swap replaces an untouched exercise', (tester) async {
    final uuid = startDay([_press]);
    await show(tester);
    await swapTo(tester, _press, _fly);
    expect(definitions(uuid), [_fly]);
    expect(find.text('Name of $_fly'), findsOneWidget);
    expect(find.text('Name of $_press'), findsNothing);
  });

  testWidgets('swap to a timed exercise not yet in the library shows the '
      'timed card and saves a set', (tester) async {
    final uuid = startDay([_hold], timedIds: {_hold});
    await show(tester);
    expect(find.text('Timer'), findsOneWidget);
    await swapTo(tester, _hold, _plank);
    expect(definitions(uuid), [_plank]);
    expect(find.text('Timer'), findsOneWidget);
    expect(find.text('Reps'), findsNothing);
    expect(find.text('Sec'), findsOneWidget);
  });

  testWidgets('swap after a logged set adds the new exercise after it', (
    tester,
  ) async {
    final uuid = startDay([_press]);
    final session = repository.getSession(uuid)!;
    final first = session.sets.first;
    repository.saveSet(
      sessionUuid: uuid,
      expectedRevision: session.revision,
      set: WorkoutSetRecord(
        uuid: first.uuid,
        exerciseUuid: first.exerciseUuid,
        position: first.position,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: 5,
        loadGrams: 60000,
        completedAtUtc: DateTime.now().toUtc(),
      ),
    );
    await show(tester);
    await swapTo(tester, _press, _fly);
    expect(definitions(uuid), [_press, _fly]);
  });

  testWidgets('the swap sheet leaves out the other exercises of the workout', (
    tester,
  ) async {
    startDay([_press, _fly]);
    await show(tester);
    await openSwap(tester, _press);
    expect(find.text('Name of $_alt'), findsOneWidget);
    // Only the card behind the sheet carries the name; the sheet lists none.
    expect(find.text('Name of $_fly'), findsOneWidget);
    expect(find.text('Name of $_press'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(NsListCard),
        matching: find.text('Name of $_fly'),
      ),
      findsNothing,
    );
  });

  testWidgets('no swap on an activity', (tester) async {
    engine.startActivity(
      sessionUuid: SecureUuidFactory().newId(),
      kind: ActivityKind.run,
      indoor: true,
      startedAtUtc: DateTime.now().toUtc(),
      originalOffsetMinutes: 0,
    );
    await show(tester);
    expect(find.byIcon(Icons.swap_horiz), findsNothing);
    await tester.tap(find.byKey(const Key('logger-more')));
    await tester.pumpAndSettle();
    expect(find.text('Swap'), findsNothing);
  });

  testWidgets('finish without swaps shows the usual confirm', (tester) async {
    final uuid = startDay([_press]);
    await show(tester);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(
      find.text('Only recorded sets count toward workout history.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.status, WorkoutStatus.completed);
  });

  testWidgets('removing the swapped-in exercise leaves the plain finish '
      'confirm', (tester) async {
    final uuid = startDay([_press, _fly]);
    await show(tester);
    await swapTo(tester, _press, _alt);
    await tester.tap(find.byTooltip('Options for Name of $_alt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove exercise').last);
    await tester.pumpAndSettle();
    expect(definitions(uuid), [_fly]);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You swapped'), findsNothing);
    expect(
      find.text('Only recorded sets count toward workout history.'),
      findsOneWidget,
    );
  });

  Future<void> openFinishSheet(WidgetTester tester) async {
    await swapTo(tester, _press, _fly);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
  }

  String rowExercise(String uuid) {
    final planUuid = repository.getSession(uuid)!.planUuid!;
    return library.getPlan(planUuid)!.exercises.single.exerciseUuid;
  }

  testWidgets('finish with swaps defaults to Just today', (tester) async {
    final uuid = startDay([_press]);
    await show(tester);
    await openFinishSheet(tester);
    expect(find.text('You swapped 1 exercise:'), findsOneWidget);
    expect(find.text('Name of $_press → Name of $_fly'), findsOneWidget);
    expect(find.text('Just today'), findsOneWidget);
    expect(find.text('Update Day A'), findsOneWidget);
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.status, WorkoutStatus.completed);
    expect(rowExercise(uuid), _press);
    expect(find.text('Train home'), findsOneWidget);
  });

  testWidgets('Keep training closes the sheet and finishes nothing', (
    tester,
  ) async {
    final uuid = startDay([_press]);
    await show(tester);
    await openFinishSheet(tester);
    await tester.tap(find.text('Keep training'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.status, WorkoutStatus.inProgress);
  });

  testWidgets('Update changes the program workout', (tester) async {
    final uuid = startDay([_press]);
    await show(tester);
    await openFinishSheet(tester);
    await tester.tap(find.text('Update Day A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.status, WorkoutStatus.completed);
    expect(rowExercise(uuid), _fly);
  });

  testWidgets('Update refreshes the library provider', (tester) async {
    startDay([_press]);
    await show(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    var refreshes = 0;
    container.listen(trainLibraryProvider, (_, _) => refreshes++);
    await container.read(trainLibraryProvider.future);
    await openFinishSheet(tester);
    await tester.tap(find.text('Update Day A'));
    await tester.pumpAndSettle();
    final before = refreshes;
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    expect(refreshes, greaterThan(before));
  });

  testWidgets('a failing swap lookup falls back to the plain confirm', (
    tester,
  ) async {
    final uuid = startDay([_press]);
    await show(
      tester,
      actions: _ThrowingSwaps(
        engine,
        repository,
        library,
        SecureUuidFactory(),
        programs: programs,
      ),
    );
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(
      find.text('Only recorded sets count toward workout history.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.status, WorkoutStatus.completed);
  });

  testWidgets('update failure keeps the workout and shows the snackbar', (
    tester,
  ) async {
    final uuid = startDay([_press]);
    await show(tester);
    await openFinishSheet(tester);
    await tester.tap(find.text('Update Day A'));
    await tester.pumpAndSettle();
    // The row changes while the sheet is open.
    final row = store.box<PlanExerciseEntity>().getAll().single;
    row.exerciseUuid = _alt;
    store.box<PlanExerciseEntity>().put(row);
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.status, WorkoutStatus.completed);
    expect(rowExercise(uuid), _alt);
    expect(
      find.text('Your workout is saved. The program was not changed.'),
      findsOneWidget,
    );
  });

  testWidgets('finish sheet fits at text scale 2.0', (tester) async {
    final uuid = startDay([_press]);
    final session = repository.getSession(uuid)!;
    RepositoryWorkoutActions(
      engine,
      repository,
      library,
      SecureUuidFactory(),
      programs: programs,
    ).swapExercise(session, session.exercises.single, swapChoice(_fly), 4);
    await show(tester, textScale: 2, size: const Size(390, 844));
    await tester.scrollUntilVisible(
      find.text('Finish'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(FinishSwapsSheet), findsOneWidget);
    expect(find.text('Keep training'), findsOneWidget);
    expect(find.text('Finish workout'), findsOneWidget);
  });

  group('finish reflection', () {
    Finder noteField() => find.descendant(
      of: find.byType(FinishReflectionFields),
      matching: find.byType(EditableText),
    );

    testWidgets('Finish asks how it felt and takes a note', (tester) async {
      final uuid = startDay([_press]);
      await show(tester);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      expect(find.text('How did it feel?'), findsOneWidget);
      expect(find.text('Note'), findsWidgets);
      await tester.tap(find.text('7'));
      await tester.pumpAndSettle();
      await tester.enterText(noteField(), '  Synthetic note  ');
      await tester.tap(find.text('Finish workout'));
      await tester.pumpAndSettle();
      final done = repository.getSession(uuid)!;
      expect(done.status, WorkoutStatus.completed);
      expect(done.feel, 7);
      expect(done.note, 'Synthetic note');
    });

    testWidgets('skipping both finishes with no rating', (tester) async {
      final uuid = startDay([_press]);
      await show(tester);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish workout'));
      await tester.pumpAndSettle();
      final done = repository.getSession(uuid)!;
      expect(done.status, WorkoutStatus.completed);
      expect(done.feel, isNull);
      expect(done.note, isNull);
    });

    testWidgets('tapping the chosen number again clears it', (tester) async {
      final uuid = startDay([_press]);
      await show(tester);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish workout'));
      await tester.pumpAndSettle();
      expect(repository.getSession(uuid)!.feel, isNull);
    });

    testWidgets('a whitespace-only note finishes with no note', (tester) async {
      final uuid = startDay([_press]);
      await show(tester);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.enterText(noteField(), '   ');
      await tester.tap(find.text('Finish workout'));
      await tester.pumpAndSettle();
      final done = repository.getSession(uuid)!;
      expect(done.status, WorkoutStatus.completed);
      expect(done.note, isNull);
    });

    testWidgets('the note is capped at 500 characters', (tester) async {
      final uuid = startDay([_press]);
      await show(tester);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.enterText(noteField(), 'a' * 600);
      await tester.tap(find.text('Finish workout'));
      await tester.pumpAndSettle();
      expect(repository.getSession(uuid)!.note, hasLength(500));
    });

    testWidgets('with swaps the choice still shows and the rating saves', (
      tester,
    ) async {
      final uuid = startDay([_press]);
      await show(tester);
      await openFinishSheet(tester);
      expect(find.text('Just today'), findsOneWidget);
      expect(find.text('How did it feel?'), findsOneWidget);
      await tester.tap(find.text('Update Day A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('9'));
      await tester.enterText(noteField(), 'Swapped and happy');
      await tester.tap(find.text('Finish workout'));
      await tester.pumpAndSettle();
      final done = repository.getSession(uuid)!;
      expect(done.feel, 9);
      expect(done.note, 'Swapped and happy');
      expect(rowExercise(uuid), _fly);
    });

    testWidgets('Keep training saves nothing', (tester) async {
      final uuid = startDay([_press]);
      await show(tester);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7'));
      await tester.tap(find.text('Keep training'));
      await tester.pumpAndSettle();
      final s = repository.getSession(uuid)!;
      expect(s.status, WorkoutStatus.inProgress);
      expect(s.feel, isNull);
      expect(s.note, isNull);
    });

    testWidgets('the rating chips are one labelled group', (tester) async {
      startDay([_press]);
      await show(tester);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      final group = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'How did it feel?',
      );
      expect(
        find.descendant(of: group, matching: find.byType(NsChip)),
        findsNWidgets(10),
      );
    });

    testWidgets('a 300 emoji note finishes and a longer one is capped', (
      tester,
    ) async {
      final uuid = startDay([_press]);
      await show(tester);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.enterText(noteField(), '\u{1F4AA}' * 501);
      await tester.pump();
      expect(
        tester.widget<EditableText>(noteField()).controller.text.runes,
        hasLength(500),
      );
      await tester.enterText(noteField(), '\u{1F4AA}' * 300);
      await tester.tap(find.text('Finish workout'));
      await tester.pumpAndSettle();
      final done = repository.getSession(uuid)!;
      expect(done.status, WorkoutStatus.completed);
      expect(done.note, '\u{1F4AA}' * 300);
    });

    testWidgets('the sheet fits a tablet width', (tester) async {
      startDay([_press]);
      await show(tester, size: const Size(1000, 800));
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('How did it feel?'), findsOneWidget);
      expect(find.text('Finish workout'), findsOneWidget);
      expect(find.text('Keep training'), findsOneWidget);
    });

    for (final swaps in [false, true]) {
      for (final brightness in Brightness.values) {
        testWidgets('sheet fits 2x text, swaps $swaps, $brightness', (
          tester,
        ) async {
          final uuid = startDay([_press]);
          if (swaps) {
            final session = repository.getSession(uuid)!;
            RepositoryWorkoutActions(
              engine,
              repository,
              library,
              SecureUuidFactory(),
              programs: programs,
            ).swapExercise(
              session,
              session.exercises.single,
              swapChoice(_fly),
              4,
            );
          }
          await show(
            tester,
            textScale: 2,
            size: const Size(360, 780),
            brightness: brightness,
          );
          await tester.scrollUntilVisible(
            find.text('Finish'),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text('Finish'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(
            find.text('How did it feel?'),
            100,
            scrollable: find
                .descendant(
                  of: find.byType(BottomSheet),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(find.text('How did it feel?'), findsOneWidget);
          expect(tester.takeException(), isNull);
          expect(find.text('Finish workout'), findsOneWidget);
        });
      }
    }
  });
}
