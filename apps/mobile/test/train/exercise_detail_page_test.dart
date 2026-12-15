import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/exercise_image.dart';
import 'package:beyondrep/features/catalog/application/exercise_image_providers.dart';
import 'package:beyondrep/core/design/tabs.dart';
import 'package:beyondrep/features/train/favourite_star.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/catalog_providers.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/muscle_map.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/train/exercise_catalog_page.dart';
import 'package:beyondrep/features/train/exercise_detail_page.dart';
import 'package:beyondrep/features/train/train_library_state.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../catalog/catalog_fixtures.dart';

const rdl = CatalogExercise(
  id: 'builtin.v1.rdl',
  name: 'Romanian deadlift',
  aliases: ['RDL', 'Stiff-leg deadlift'],
  muscleGroup: 'Legs',
  primaryMuscles: ['hamstrings', 'glutes'],
  secondaryMuscles: ['lowerBack'],
  equipment: ['barbell'],
  category: 'hinge',
  mode: 'reps_load',
  cues: ['Push the hips back', 'Keep the bar close'],
  retired: false,
);

const plank = CatalogExercise(
  id: 'builtin.v1.plank',
  name: 'Plank',
  aliases: [],
  muscleGroup: 'Core',
  primaryMuscles: ['abs'],
  secondaryMuscles: [],
  equipment: ['bodyweight'],
  category: 'core',
  mode: 'duration',
  cues: [],
  retired: false,
);

const stretch = CatalogExercise(
  id: 'builtin.v1.hamstring-stretch',
  name: 'Hamstring stretch',
  aliases: [],
  muscleGroup: 'Legs',
  primaryMuscles: [],
  secondaryMuscles: [],
  targetMuscles: ['hamstrings'],
  equipment: ['bodyweight'],
  category: 'mobility',
  mode: 'duration',
  cues: [],
  retired: false,
);

const hold = CatalogExercise(
  id: 'builtin.v1.synthetic-hold',
  name: 'Synthetic loaded hold',
  aliases: [],
  muscleGroup: 'Core',
  primaryMuscles: ['abs'],
  secondaryMuscles: [],
  equipment: ['plate'],
  category: 'core',
  mode: 'duration_load',
  cues: [],
  retired: false,
);

const carry = CatalogExercise(
  id: 'builtin.v1.synthetic-carry',
  name: 'Synthetic carry',
  aliases: [],
  muscleGroup: 'Full body',
  primaryMuscles: ['forearms'],
  secondaryMuscles: [],
  equipment: ['dumbbell'],
  category: 'carry',
  mode: 'distance_load',
  cues: [],
  retired: false,
);

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-detail-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: 'custom-1',
        name: 'Sled push',
        muscleGroup: 'Legs',
        equipment: 'Sled',
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> open(
    WidgetTester tester,
    String id, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size size = const Size(390, 844),
    List<Override> overrides = const [],
    bool embedded = false,
    bool disableAnimations = false,
    double? paneWidth,
    WorkoutHistorySnapshot history = const WorkoutHistorySnapshot(sessions: []),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final catalog = CatalogState(
      snapshot: catalogSnapshotOf([rdl, plank, stretch, hold, carry]),
      status: CatalogStatus.ready,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          catalogRepositoryProvider.overrideWithValue(
            StubCatalogRepository(catalog, directory),
          ),
          completedWorkoutHistoryProvider.overrideWith((ref) async => history),
          ...overrides,
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: disableAnimations,
            ),
            child: child!,
          ),
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: paneWidth,
              child: ExerciseDetailPage(exerciseId: id, embedded: embedded),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a catalogue exercise shows muscles and details, no cues', (
    tester,
  ) async {
    await open(tester, rdl.id, size: const Size(390, 2400));

    expect(find.text('Romanian deadlift'), findsWidgets);
    expect(find.text('RDL · Stiff-leg deadlift'), findsOneWidget);
    expect(find.text('Primary'), findsOneWidget);
    expect(find.text('Secondary'), findsOneWidget);
    expect(find.text('Hamstrings'), findsOneWidget);
    expect(find.text('Glutes'), findsOneWidget);
    expect(find.text('Lower back'), findsOneWidget);
    expect(find.text('Barbell'), findsOneWidget);
    expect(find.text('Hinge'), findsOneWidget);
    expect(find.text('Reps and weight'), findsOneWidget);
    expect(find.text('Push the hips back'), findsNothing);
    expect(find.text('Keep the bar close'), findsNothing);
    expect(find.text('Technique'), findsNothing);
    expect(find.byType(MuscleMap), findsNWidgets(2));
  });

  testWidgets('a drawing shows large above the name with its credit', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('detail-img');
    addTearDown(() => dir.deleteSync(recursive: true));
    final frames = [
      for (var i = 0; i < 2; i++)
        File('${dir.path}/$i.webp')..writeAsBytesSync([0]),
    ];
    await open(
      tester,
      rdl.id,
      size: const Size(390, 2400),
      // The crossfade repeats forever, so pumpAndSettle needs it off.
      disableAnimations: true,
      overrides: [
        exerciseImageFramesProvider.overrideWith(
          (ref, id) async => id == rdl.id ? frames : <File>[],
        ),
      ],
    );
    expect(find.byType(NsExerciseImage), findsOneWidget);
    expect(
      find.text('Exercise drawings: Free Exercise DB, public domain'),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.byType(NsExerciseImage)).dy,
      lessThan(tester.getTopLeft(find.text('Romanian deadlift').first).dy),
    );
  });

  testWidgets('no drawing means no image area and no credit', (tester) async {
    await open(tester, rdl.id, size: const Size(390, 2400));
    expect(find.byType(NsExerciseImage), findsNothing);
    expect(find.textContaining('Free Exercise DB'), findsNothing);
  });

  testWidgets('the page has Summary and History tabs and no How to', (
    tester,
  ) async {
    await open(tester, rdl.id, size: const Size(390, 2400));
    expect(find.byType(NsTabs), findsOneWidget);
    expect(find.text('Summary'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('How to'), findsNothing);
    // Starts on Summary.
    expect(find.text('Primary'), findsOneWidget);
    expect(find.text('No sets logged yet.'), findsOneWidget);
    expect(find.byType(FavouriteStar), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Primary'), findsNothing);
    expect(find.byType(FavouriteStar), findsOneWidget);

    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();
    expect(find.text('Primary'), findsOneWidget);
  });

  testWidgets('a load error is an InsightCard and Try again re-reads', (
    tester,
  ) async {
    var reads = 0;
    await open(
      tester,
      rdl.id,
      overrides: [
        trainLibraryProvider.overrideWith((ref) async {
          reads++;
          if (reads == 1) throw StateError('synthetic');
          return const WorkoutLibrarySnapshot(exercises: [], plans: []);
        }),
      ],
    );
    expect(find.byType(InsightCard), findsOneWidget);
    expect(find.text("Couldn't load this exercise."), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text("Couldn't load this exercise."), findsNothing);
  });

  testWidgets('the body maps have one label and the name is a header', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, rdl.id, size: const Size(390, 2400));
    expect(
      find.bySemanticsLabel(
        'Body map: Hamstrings, Glutes; secondary Lower back',
      ),
      findsOneWidget,
    );
    final heading = tester.getSemantics(find.text('Romanian deadlift').last);
    expect(heading.flagsCollection.isHeader, isTrue);
    handle.dispose();
  });

  testWidgets('the body maps draw primary at full and secondary at half', (
    tester,
  ) async {
    await open(tester, rdl.id);
    for (final map in tester.widgetList<MuscleMap>(find.byType(MuscleMap))) {
      expect(map.recovery.loadOf(Muscle.hamstrings), 1);
      expect(map.recovery.loadOf(Muscle.glutes), 1);
      expect(map.recovery.loadOf(Muscle.lowerBack), 0.5);
      expect(map.recovery.loadOf(Muscle.quads), 0);
    }
  });

  for (final (exercise, label) in [
    (hold, 'Weight and time'),
    (carry, 'Distance'),
  ]) {
    testWidgets('a ${exercise.mode} exercise says $label', (tester) async {
      // A local copy makes it pickable whatever this build logs.
      store.box<ExerciseDefinitionEntity>().put(
        ExerciseDefinitionEntity(
          uuid: exercise.id,
          name: exercise.name,
          inputMode: exercise.mode,
          isBuiltIn: true,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      await open(tester, exercise.id, size: const Size(390, 2400));
      expect(find.text(label), findsOneWidget);
    });
  }

  testWidgets('a timed exercise says Time and shows no secondary list', (
    tester,
  ) async {
    await open(tester, plank.id);
    expect(find.text('Time'), findsOneWidget);
    expect(find.text('Primary'), findsOneWidget);
    expect(find.text('Secondary'), findsNothing);
    expect(find.text('Abs'), findsOneWidget);
  });

  testWidgets('a custom exercise shows the custom text and no maps', (
    tester,
  ) async {
    await open(tester, 'custom-1');
    expect(find.text('Sled push'), findsWidgets);
    expect(
      find.text('Custom exercise. Edit it to choose its muscles.'),
      findsOneWidget,
    );
    expect(find.text('Legs'), findsOneWidget);
    expect(find.text('Sled'), findsOneWidget);
    expect(find.byType(MuscleMap), findsNothing);
    expect(find.text('Primary'), findsNothing);
  });

  testWidgets('the embedded pane of a wide window shows one column', (
    tester,
  ) async {
    final history = WorkoutHistorySnapshot(
      sessions: [
        WorkoutSessionRecord(
          uuid: 's',
          name: 'Legs',
          status: WorkoutStatus.completed,
          startedAtUtc: DateTime.utc(2026, 12, 1, 11),
          completedAtUtc: DateTime.utc(2026, 12, 1, 12),
          originalOffsetMinutes: 0,
          revision: 1,
          exercises: [
            WorkoutExerciseRecord(
              uuid: 'e',
              sessionUuid: 's',
              definitionUuid: rdl.id,
              nameSnapshot: 'Romanian deadlift',
              position: 0,
            ),
          ],
          sets: [
            WorkoutSetRecord(
              uuid: 'a',
              exerciseUuid: 'e',
              position: 0,
              kind: WorkoutSetKind.working,
              status: WorkoutSetStatus.completed,
              reps: 5,
              loadGrams: 100000,
              completedAtUtc: DateTime.utc(2026, 12, 1, 12),
            ),
          ],
        ),
      ],
    );
    await open(
      tester,
      rdl.id,
      size: const Size(1000, 2400),
      embedded: true,
      paneWidth: 450,
      history: history,
    );
    final records = tester.getTopLeft(find.text('Personal records')).dx;
    final primary = tester.getTopLeft(find.text('Primary')).dx;
    // Same column: left edges differ only by the card padding.
    expect(records - primary, lessThan(40));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unknown id says it is not available', (tester) async {
    await open(tester, 'builtin.v1.nope');
    expect(find.text("This exercise isn't available."), findsOneWidget);
    expect(find.byType(MuscleMap), findsNothing);
  });

  for (final brightness in Brightness.values) {
    for (final id in [rdl.id, 'custom-1']) {
      testWidgets('no overflow at 390x844, text scale 2.0, '
          '${brightness.name}, $id', (tester) async {
        await open(tester, id, brightness: brightness, textScale: 2.0);
        expect(tester.takeException(), isNull);
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the Exercises page opens the detail', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ExerciseCatalogPage()),
        GoRoute(
          path: '/train/exercises/:id',
          builder: (_, state) =>
              ExerciseDetailPage(exerciseId: state.pathParameters['id']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => const WorkoutHistorySnapshot(sessions: []),
          ),
          catalogRepositoryProvider.overrideWithValue(
            StubCatalogRepository(
              CatalogState(
                snapshot: catalogSnapshotOf([rdl, plank, stretch]),
                status: CatalogStatus.ready,
              ),
              directory,
            ),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Romanian deadlift'));
    await tester.pumpAndSettle();

    expect(find.text('Primary'), findsOneWidget);
    expect(find.text('Summary'), findsOneWidget);
    expect(find.text('Push the hips back'), findsNothing);
  });

  group('non-training exercises', () {
    const notCounted =
        "Doesn't count toward recovery, training load or volume.";
    final at = DateTime.utc(2026, 12, 1, 12);
    WorkoutHistorySnapshot stretched() => WorkoutHistorySnapshot(
      sessions: [
        WorkoutSessionRecord(
          uuid: 'wk',
          name: 'Mobility day',
          status: WorkoutStatus.completed,
          startedAtUtc: at.subtract(const Duration(minutes: 20)),
          completedAtUtc: at,
          originalOffsetMinutes: 0,
          revision: 1,
          exercises: [
            WorkoutExerciseRecord(
              uuid: 'e1',
              sessionUuid: 'wk',
              definitionUuid: stretch.id,
              nameSnapshot: stretch.name,
              position: 0,
            ),
          ],
          sets: [
            for (var i = 0; i < 2; i++)
              WorkoutSetRecord(
                uuid: 's$i',
                exerciseUuid: 'e1',
                position: i,
                kind: WorkoutSetKind.warmup,
                status: WorkoutSetStatus.completed,
                durationSeconds: 45,
                completedAtUtc: at,
              ),
          ],
        ),
      ],
    );

    testWidgets('names its target muscles and that it does not count', (
      tester,
    ) async {
      await open(
        tester,
        stretch.id,
        size: const Size(390, 2400),
        history: stretched(),
      );
      expect(find.text('Targets: Hamstrings'), findsOneWidget);
      expect(find.textContaining('Stretches'), findsNothing);
      expect(find.text(notCounted), findsOneWidget);
      expect(find.text('Mobility'), findsOneWidget);
      expect(find.text('Time'), findsOneWidget);
      expect(find.text('Primary'), findsNothing);
      expect(find.text("Muscles aren't mapped yet."), findsNothing);
      expect(find.byType(MuscleMap), findsNothing);
      expect(find.text('Personal records'), findsNothing);
      expect(find.text('Set records'), findsNothing);
      expect(find.text('Best time'), findsNothing);
    });

    testWidgets('its History tab numbers the sets, never Warm-up', (
      tester,
    ) async {
      await open(
        tester,
        stretch.id,
        size: const Size(390, 2400),
        history: stretched(),
      );
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Mobility day'), findsOneWidget);
      expect(find.text('Warm-up'), findsNothing);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('45 s'), findsNWidgets(2));
      expect(find.text('Weight & reps'), findsNothing);
    });

    for (final brightness in Brightness.values) {
      testWidgets('no overflow at text scale 2.0, ${brightness.name}', (
        tester,
      ) async {
        await open(
          tester,
          stretch.id,
          brightness: brightness,
          textScale: 2,
          history: stretched(),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
