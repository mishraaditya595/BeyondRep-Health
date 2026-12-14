import 'dart:io';

import 'package:beyondrep/core/design/exercise_image.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/catalog_providers.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/train/data/training_preferences.dart';
import 'package:beyondrep/features/train/exercise_catalog_page.dart';
import 'package:beyondrep/features/train/train_library_state.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../catalog/catalog_fixtures.dart';

CatalogSnapshot snapshot() => catalogSnapshotOf([
  catalogExercise(
    'builtin.v1.hip-thrust',
    'Hip thrust',
    aliases: ['Hip bridge'],
  ),
  catalogExercise('builtin.v1.row', 'Barbell row'),
]);

CatalogState ready() =>
    CatalogState(snapshot: snapshot(), status: CatalogStatus.ready);

const noCacheFailureCopy =
    "Couldn't download the exercise library. Check your connection and try again.";
const failureCopy =
    "Couldn't update the exercise library. Showing the saved copy.";

// The list's own scrollable, not the horizontal chip row above it.
final listScrollable = find
    .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
    .first;

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-catalog-page-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: 'custom-1',
        name: 'Sled push',
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<StubCatalogRepository> open(
    WidgetTester tester,
    CatalogState state, {
    CatalogRefreshOutcome outcome = CatalogRefreshOutcome.updated,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size size = const Size(800, 1000),
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = StubCatalogRepository(
      state,
      directory,
      outcome: outcome,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          catalogRepositoryProvider.overrideWithValue(repository),
          ...overrides,
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const ExerciseCatalogPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('shows catalogue exercises with Built-in tag', (tester) async {
    await open(tester, ready(), size: const Size(800, 2000));

    expect(find.text('Hip thrust'), findsOneWidget);
    expect(find.text('Barbell row'), findsOneWidget);
    expect(find.text('Sled push'), findsOneWidget);
    expect(find.text('Barbell bench press'), findsOneWidget);
    final hipThrustCard = find.ancestor(
      of: find.text('Hip thrust'),
      matching: find.byType(NsListCard),
    );
    expect(
      find.descendant(of: hipThrustCard, matching: find.byType(NsTag)),
      findsOneWidget,
    );
    final sledCard = find.ancestor(
      of: find.text('Sled push'),
      matching: find.byType(NsListCard),
    );
    expect(
      find.descendant(of: sledCard, matching: find.byType(NsTag)),
      findsNothing,
    );
    expect(find.text('Built-in'), findsWidgets);
  });

  testWidgets('alias search', (tester) async {
    await open(tester, ready());

    await tester.enterText(find.byType(TextField), 'hip bridge');
    await tester.pumpAndSettle();

    expect(find.text('Hip thrust'), findsOneWidget);
    expect(find.text('Barbell row'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text('No matching exercises.'), findsOneWidget);
  });

  testWidgets('Favourites chip with none shows the empty state', (
    tester,
  ) async {
    await open(tester, ready());
    await tester.tap(find.widgetWithText(NsChip, 'Favourites'));
    await tester.pumpAndSettle();
    expect(
      find.text('No favourites yet. Tap the star on an exercise to add it.'),
      findsOneWidget,
    );
    expect(find.text('Hip thrust'), findsNothing);
  });

  testWidgets('Favourites chip on the Exercises page filters without '
      're-sorting', (tester) async {
    final prefs = ObjectBoxTrainingPreferences(store);
    prefs.setFavourite('builtin.v1.row', true);
    prefs.setFavourite('builtin.v1.hip-thrust', true);
    await open(tester, ready(), size: const Size(800, 2000));
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    // Stars never move rows: catalogue order, Barbell row before Hip thrust.
    expect(top('Barbell row'), lessThan(top('Hip thrust')));
    await tester.tap(find.widgetWithText(NsChip, 'Favourites'));
    await tester.pumpAndSettle();
    expect(find.text('Sled push'), findsNothing);
    expect(find.text('Barbell bench press'), findsNothing);
    expect(top('Barbell row'), lessThan(top('Hip thrust')));
  });

  testWidgets('custom exercise can be starred', (tester) async {
    await open(tester, ready(), size: const Size(800, 2000));
    await tester.tap(find.text('Custom only'));
    await tester.pumpAndSettle();
    final card = find.ancestor(
      of: find.text('Sled push'),
      matching: find.byType(NsListCard),
    );
    final star = find.descendant(
      of: card,
      matching: find.byTooltip('Add to favourites'),
    );
    await tester.tap(star);
    await tester.pumpAndSettle();
    expect(ObjectBoxTrainingPreferences(store).favouriteExercises(), {
      'custom-1',
    });
    await tester.tap(find.text('Custom only'));
    await tester.tap(find.widgetWithText(NsChip, 'Favourites'));
    await tester.pumpAndSettle();
    expect(find.text('Sled push'), findsOneWidget);
    expect(find.text('Hip thrust'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('stars have no overflow at text scale 2.0 in '
        '${brightness.name}', (tester) async {
      ObjectBoxTrainingPreferences(store).setFavourite('custom-1', true);
      await open(tester, ready(), brightness: brightness, textScale: 2);
      expect(tester.takeException(), isNull);
      await tester.drag(listScrollable, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('custom only still filters', (tester) async {
    await open(tester, ready());

    await tester.tap(find.text('Custom only'));
    await tester.pumpAndSettle();

    expect(find.text('Sled push'), findsOneWidget);
    expect(find.text('Hip thrust'), findsNothing);
    expect(find.text('Barbell bench press'), findsNothing);
  });

  testWidgets('custom exercises keep their edit and archive menu', (
    tester,
  ) async {
    await open(tester, ready(), size: const Size(800, 2000));
    final menu = find.byTooltip('Exercise actions for Sled push');
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Archive'), findsOneWidget);
  });

  testWidgets('custom exercise actions open the kit sheet', (tester) async {
    await open(tester, ready(), size: const Size(800, 2000));
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    final menu = find.byTooltip('Exercise actions for Sled push');
    expect(menu, findsOneWidget);
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(find.text('Archive exercise?'), findsOneWidget);
  });

  testWidgets('a library load failure is an InsightCard with Try again', (
    tester,
  ) async {
    var reads = 0;
    await open(
      tester,
      ready(),
      overrides: [
        trainLibraryProvider.overrideWith((ref) async {
          reads++;
          if (reads == 1) throw StateError('synthetic');
          return const WorkoutLibrarySnapshot(exercises: [], plans: []);
        }),
      ],
    );
    expect(find.byType(InsightCard), findsOneWidget);
    expect(find.text("Couldn't load exercises."), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.byType(InsightCard), findsNothing);
  });

  testWidgets('no results is a card', (tester) async {
    await open(tester, ready());
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    final card = find.ancestor(
      of: find.text('No matching exercises.'),
      matching: find.byType(Card),
    );
    expect(card, findsOneWidget);
    final padding = find.ancestor(
      of: find.text('No matching exercises.'),
      matching: find.byType(Padding),
    );
    expect(
      tester.widget<Padding>(padding.first).padding,
      const EdgeInsets.all(16),
    );
  });

  testWidgets('New exercise opens the input sheet and Save adds it', (
    tester,
  ) async {
    await open(tester, ready(), size: const Size(800, 2000));
    await tester.tap(find.text('Custom exercise'));
    await tester.pumpAndSettle();
    expect(find.byType(NsInputSheet), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    // The page behind has its own Equipment filter, so look inside the sheet.
    Finder inSheet(String text) => find.descendant(
      of: find.byType(NsInputSheet),
      matching: find.text(text),
    );
    expect(inSheet('Exercise name *'), findsOneWidget);
    expect(inSheet('Primary muscles *'), findsOneWidget);
    expect(inSheet('Secondary muscles'), findsOneWidget);
    expect(inSheet('Equipment'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Exercise name *'),
      'Synthetic curl',
    );
    await tester.tap(find.text('Primary muscles *'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Biceps'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.byType(NsInputSheet), findsNothing);
    expect(
      store.box<ExerciseDefinitionEntity>().getAll().map((e) => e.name),
      contains('Synthetic curl'),
    );
    final saved = store.box<ExerciseDefinitionEntity>().getAll().singleWhere(
      (e) => e.name == 'Synthetic curl',
    );
    expect(saved.primaryMuscles, ['biceps']);
    expect(saved.muscleGroup, 'Arms');
    // The full list is long; the custom filter brings the new one into view.
    await tester.tap(find.text('Custom only'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic curl'), findsOneWidget);
  });

  for (final (release, labels) in [
    (7, ['Reps and weight', 'Time']),
    (8, ['Reps and weight', 'Time', 'Weight and time', 'Distance']),
  ]) {
    testWidgets('with cached release $release Tracking offers '
        '${labels.length} ways to log', (tester) async {
      final state = CatalogState(
        snapshot: catalogSnapshotOf(snapshot().exercises, release: release),
        status: CatalogStatus.ready,
      );
      await open(tester, state, size: const Size(800, 2000));
      await tester.tap(find.text('Custom exercise'));
      await tester.pumpAndSettle();
      final tracking = find.byWidgetPredicate(
        (w) => w is NsDropdown<String> && w.label == 'Tracking',
      );
      expect(
        tester.widget<NsDropdown<String>>(tracking).options.map((o) => o.label),
        labels,
      );
    });
  }

  testWidgets('a failed save keeps the sheet and shows the error', (
    tester,
  ) async {
    await open(tester, ready(), size: const Size(800, 2000));
    await tester.tap(find.text('Custom exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Primary muscles *'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Biceps'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.byType(NsInputSheet), findsOneWidget);
    expect(
      find.text("Couldn't save. Check the name, duplicates or an older edit."),
      findsOneWidget,
    );
  });

  testWidgets('unavailable shows retry copy', (tester) async {
    final repository = await open(
      tester,
      const CatalogState(status: CatalogStatus.unavailable),
    );

    expect(
      find.text(
        "The exercise library hasn't downloaded yet. "
        'Your own exercises and the basics still work.',
      ),
      findsOneWidget,
    );
    expect(find.text('Barbell bench press'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(repository.forceCalls, [true]);
  });

  testWidgets('outdated app copy', (tester) async {
    await open(
      tester,
      CatalogState(snapshot: snapshot(), status: CatalogStatus.outdatedApp),
      size: const Size(800, 2000),
    );
    expect(
      find.text('Update BeyondRep to get the latest exercises.'),
      findsOneWidget,
    );
    expect(find.text('Hip thrust'), findsOneWidget);
  });

  testWidgets('no status copy when ready', (tester) async {
    await open(tester, ready());
    expect(find.textContaining("hasn't downloaded"), findsNothing);
    expect(find.textContaining('Update BeyondRep'), findsNothing);
  });

  for (final outcome in [
    CatalogRefreshOutcome.invalid,
    CatalogRefreshOutcome.failed,
    CatalogRefreshOutcome.notLive,
    CatalogRefreshOutcome.unauthorized,
  ]) {
    testWidgets('pull to refresh ${outcome.name} shows the message and keeps '
        'the list', (tester) async {
      final repository = await open(tester, ready(), outcome: outcome);

      await tester.fling(find.byType(ListView), const Offset(0, 500), 2000);
      await tester.pumpAndSettle();

      expect(repository.forceCalls, [true]);
      expect(find.text(failureCopy), findsOneWidget);
      expect(find.byType(NsListCard), findsWidgets);
    });
  }

  testWidgets(
    'pull to refresh failure with no cache says the download failed',
    (tester) async {
      await open(
        tester,
        const CatalogState(status: CatalogStatus.unavailable),
        outcome: CatalogRefreshOutcome.failed,
      );

      await tester.fling(find.byType(ListView), const Offset(0, 500), 2000);
      await tester.pumpAndSettle();

      expect(find.text(noCacheFailureCopy), findsOneWidget);
      expect(find.text(failureCopy), findsNothing);
      expect(find.text('Barbell bench press'), findsOneWidget);
    },
  );

  for (final outcome in [
    CatalogRefreshOutcome.updated,
    CatalogRefreshOutcome.upToDate,
    CatalogRefreshOutcome.noLiveRelease,
    CatalogRefreshOutcome.outdatedApp,
  ]) {
    testWidgets('pull to refresh ${outcome.name} shows no failure message', (
      tester,
    ) async {
      final repository = await open(tester, ready(), outcome: outcome);

      await tester.fling(find.byType(ListView), const Offset(0, 500), 2000);
      await tester.pumpAndSettle();

      expect(repository.forceCalls, [true]);
      expect(find.text(failureCopy), findsNothing);
    });
  }

  for (final brightness in Brightness.values) {
    for (final status in [CatalogStatus.unavailable, CatalogStatus.ready]) {
      testWidgets('no overflow at 390x844, text scale 2.0, ${brightness.name}, '
          '${status.name}', (tester) async {
        await open(
          tester,
          status == CatalogStatus.ready
              ? ready()
              : const CatalogState(status: CatalogStatus.unavailable),
          brightness: brightness,
          textScale: 2,
          size: const Size(390, 844),
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Custom only'),
          200,
          scrollable: listScrollable,
        );
        // Centre the chip so it is clear of the app bar and the button.
        await Scrollable.ensureVisible(
          tester.element(find.text('Custom only')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Custom only'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<NsChip>(find.widgetWithText(NsChip, 'Custom only'))
              .selected,
          isTrue,
        );
      });
    }
  }

  CatalogState many() => CatalogState(
    snapshot: manyExercisesSnapshot(),
    status: CatalogStatus.ready,
  );

  Future<void> pickLegsAndDumbbell(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(NsChip, 'Legs'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NsMenuChip, 'Equipment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dumbbell'));
    await tester.pumpAndSettle();
  }

  testWidgets('group chip and equipment dropdown filter 250 rows', (
    tester,
  ) async {
    await open(tester, many(), size: const Size(800, 4000));

    await pickLegsAndDumbbell(tester);

    expect(find.text('Synthetic 026 Legs dumbbell'), findsOneWidget);
    expect(find.text('Synthetic 056 Legs dumbbell'), findsOneWidget);
    expect(find.text('Synthetic 000 Chest barbell'), findsNothing);
    expect(find.text('Synthetic 002 Legs cable'), findsNothing);
    expect(find.text('Barbell bench press'), findsNothing);

    await tester.enterText(find.byType(TextField), '056');
    await tester.pumpAndSettle();
    expect(find.text('Synthetic 056 Legs dumbbell'), findsOneWidget);
    expect(find.text('Synthetic 026 Legs dumbbell'), findsNothing);

    await tester.tap(find.widgetWithText(NsChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic 056 Legs dumbbell'), findsOneWidget);
  });

  testWidgets('the list is lazy', (tester) async {
    await open(tester, many(), size: const Size(800, 1000));

    expect(find.text('Barbell bench press'), findsOneWidget);
    expect(find.text('Synthetic 249 Shoulders bodyweight'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Synthetic 249 Shoulders bodyweight'),
      800,
      scrollable: listScrollable,
    );
    expect(find.text('Synthetic 249 Shoulders bodyweight'), findsOneWidget);
  });

  testWidgets('custom exercises still show under All', (tester) async {
    await open(tester, many());
    await tester.enterText(find.byType(TextField), 'sled');
    await tester.pumpAndSettle();
    expect(find.text('Sled push'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('filters have no overflow at text scale 2.0, '
        '${brightness.name}', (tester) async {
      await open(
        tester,
        many(),
        brightness: brightness,
        textScale: 2,
        size: const Size(390, 844),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(NsChip, 'Legs'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(listScrollable, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a refresh keeps the rows and the scroll position', (
    tester,
  ) async {
    await open(tester, many(), size: const Size(800, 1000));
    await tester.drag(listScrollable, const Offset(0, -1500));
    await tester.pumpAndSettle();
    final before = tester
        .state<ScrollableState>(listScrollable)
        .position
        .pixels;
    expect(before, greaterThan(1000));

    ProviderScope.containerOf(tester.element(find.byType(ExerciseCatalogPage)))
        .invalidate(trainLibraryProvider);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(NsListCard), findsWidgets);
    await tester.pumpAndSettle();
    expect(
      tester.state<ScrollableState>(listScrollable).position.pixels,
      before,
    );
  });

  testWidgets('the search text survives scrolling the header away', (
    tester,
  ) async {
    await open(tester, many(), size: const Size(800, 1000));
    await tester.enterText(find.byType(TextField), 'synthetic');
    await tester.pumpAndSettle();

    await tester.drag(listScrollable, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.drag(listScrollable, const Offset(0, 6000));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'synthetic',
    );
  });

  testWidgets('every row carries an exercise picture slot', (tester) async {
    await open(tester, ready(), size: const Size(800, 2000));
    expect(find.byType(NsExerciseImage), findsWidgets);
    final card = find.ancestor(
      of: find.text('Hip thrust'),
      matching: find.byType(NsListCard),
    );
    expect(
      find.descendant(of: card, matching: find.byType(NsExerciseImage)),
      findsOneWidget,
    );
  });

  group('non-training exercises', () {
    Future<void> tapChip(WidgetTester tester, String label) async {
      final chip = find.widgetWithText(NsChip, label);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    CatalogState withStretch() => CatalogState(
      snapshot: catalogSnapshotOf([
        catalogExercise('builtin.v1.hip-thrust', 'Hip thrust'),
        catalogStretch('builtin.v1.hamstring-stretch', 'Hamstring stretch'),
      ]),
      status: CatalogStatus.ready,
    );

    testWidgets('Legs hides a stretch; Warm-up & mobility shows only it', (
      tester,
    ) async {
      await open(tester, withStretch(), size: const Size(800, 2000));
      expect(find.text('Hamstring stretch'), findsOneWidget);

      await tapChip(tester, 'Legs');
      expect(find.text('Hamstring stretch'), findsNothing);
      expect(find.text('Hip thrust'), findsOneWidget);

      await tapChip(tester, 'Warm-up & mobility');
      expect(find.text('Hamstring stretch'), findsOneWidget);
      expect(find.text('Hip thrust'), findsNothing);
      expect(find.text('Sled push'), findsNothing);
    });

    testWidgets('the row reads Mobility and Foam roller is in the menu', (
      tester,
    ) async {
      await open(tester, withStretch(), size: const Size(800, 2000));
      expect(find.text('Mobility · Foam roller'), findsOneWidget);
      expect(find.text('Legs · Foam roller'), findsNothing);

      await tester.tap(find.widgetWithText(NsMenuChip, 'Equipment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Foam roller'));
      await tester.pumpAndSettle();
      expect(find.text('Hamstring stretch'), findsOneWidget);
      expect(find.text('Hip thrust'), findsNothing);
    });

    for (final brightness in Brightness.values) {
      testWidgets('no overflow at text scale 2.0 with the chip on, '
          '${brightness.name}', (tester) async {
        await open(
          tester,
          withStretch(),
          brightness: brightness,
          textScale: 2,
          size: const Size(390, 844),
        );
        final chip = find.widgetWithText(NsChip, 'Warm-up & mobility');
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.widget<NsChip>(chip).selected, isTrue);
        await tester.scrollUntilVisible(
          find.text('Hamstring stretch'),
          200,
          scrollable: listScrollable,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
