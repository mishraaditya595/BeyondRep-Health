import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:beyondrep/core/design/exercise_image.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/catalog_providers.dart';
import 'package:beyondrep/features/catalog/application/exercise_choices_provider.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/catalog/domain/exercise_choices.dart';
import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/train/custom_exercise_sheet.dart';
import 'package:beyondrep/features/train/data/training_preferences.dart';
import 'package:beyondrep/features/train/exercise_picker_sheet.dart';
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
  catalogExercise('builtin.v1.squat', 'Back squat'),
]);

// The list's own scrollable, not the horizontal chip row above it.
final listScrollable = find
    .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
    .first;

void main() {
  late Directory directory;
  late Store store;
  ExerciseRecord? picked;
  List<ExerciseRecord>? pickedMany;
  var pickedCalls = 0;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-picker-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    picked = null;
    pickedCalls = 0;
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<StubCatalogRepository> open(
    WidgetTester tester,
    CatalogState state, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size size = const Size(800, 4000),
    bool many = false,
    List<Override> overrides = const [],
  }) async {
    // Tall enough that the lazy list builds every row.
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = StubCatalogRepository(state, directory);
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
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () async {
                  if (many) {
                    pickedMany = await showExercisesPicker(
                      context,
                      ref,
                      title: 'Add exercises',
                    );
                  } else {
                    picked = await showExercisePicker(
                      context,
                      ref,
                      title: 'Add exercise',
                    );
                  }
                  pickedCalls++;
                },
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    return repository;
  }

  CatalogState ready() =>
      CatalogState(snapshot: snapshot(), status: CatalogStatus.ready);

  int definitions() => store.box<ExerciseDefinitionEntity>().count();

  testWidgets('a library that fails to load shows a Try again card', (
    tester,
  ) async {
    await open(
      tester,
      ready(),
      overrides: [
        exerciseChoicesProvider.overrideWithValue(
          AsyncError<List<ExerciseChoice>>('x', StackTrace.empty),
        ),
      ],
    );
    expect(find.text("Couldn't load the exercise library."), findsOneWidget);
    expect(find.byType(InsightCard), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('could not'), findsNothing);
  });

  testWidgets('Try again on a library error reloads the library', (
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
    expect(find.text("Couldn't load the exercise library."), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text("Couldn't load the exercise library."), findsNothing);
    expect(find.text('Back squat'), findsOneWidget);
  });

  testWidgets('multi-select returns the ticked exercises in tick order', (
    tester,
  ) async {
    await open(tester, ready(), many: true);
    final before = definitions();
    final add = find.widgetWithText(FilledButton, 'Add');
    expect(tester.widget<FilledButton>(add).onPressed, isNull);

    await tester.tap(find.text('Hip thrust'));
    await tester.pump();
    await tester.tap(find.text('Back squat'));
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Add 2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.widgetWithText(FilledButton, 'Add 2'),
      ),
      findsOneWidget,
    );
    expect(find.text('Add exercises'), findsOneWidget, reason: 'page stays');

    await tester.tap(find.widgetWithText(FilledButton, 'Add 2'));
    await tester.pumpAndSettle();

    expect(pickedMany!.map((e) => e.uuid), [
      'builtin.v1.hip-thrust',
      'builtin.v1.squat',
    ]);
    expect(definitions(), before + 1, reason: "squat is already local");
  });

  testWidgets('a ticked row reports selected to screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, ready(), many: true);
    Tristate selectedOf(String name) => tester
        .getSemantics(find.widgetWithText(NsListRow, name))
        .getSemanticsData()
        .flagsCollection
        .isSelected;
    expect(selectedOf('Hip thrust'), Tristate.isFalse);
    await tester.tap(find.text('Hip thrust'));
    await tester.pump();
    expect(selectedOf('Hip thrust'), Tristate.isTrue);
    expect(selectedOf('Back squat'), Tristate.isFalse);
    handle.dispose();
  });

  testWidgets('unticking removes it; dismissing returns an empty list', (
    tester,
  ) async {
    await open(tester, ready(), many: true);
    final before = definitions();
    await tester.tap(find.text('Hip thrust'));
    await tester.pump();
    await tester.tap(find.text('Back squat'));
    await tester.pump();
    await tester.tap(find.text('Hip thrust'));
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Add 1'), findsOneWidget);
    await tester.tap(find.byType(NsBackButton));
    await tester.pumpAndSettle();
    expect(pickedMany, isEmpty);
    expect(definitions(), before, reason: 'nothing was copied');
  });

  Future<void> fillCustomSheet(
    WidgetTester tester, {
    String? name,
    bool timed = false,
  }) async {
    if (name != null) {
      await tester.enterText(find.byType(TextField).last, name);
    }
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is NsMultiSelectField && w.label == 'Primary muscles *',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Chest'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    if (timed) {
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is NsDropdown<String> && w.label == 'Tracking',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Time').last);
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('multi: create custom exercise saves it and ticks it', (
    tester,
  ) async {
    await open(tester, ready(), many: true);
    await tester.tap(find.text('Hip thrust'));
    await tester.pump();
    await tester.tap(find.text('Create custom exercise'));
    await tester.pumpAndSettle();
    await fillCustomSheet(tester, name: 'Dynamic stretching');

    expect(find.text('Dynamic stretching'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Add 2'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add 2'));
    await tester.pumpAndSettle();
    expect(pickedMany!.map((e) => e.name), [
      'Hip thrust',
      'Dynamic stretching',
    ]);
    expect(pickedMany!.last.isBuiltIn, isFalse);
  });

  testWidgets('single: create custom exercise picks it and closes', (
    tester,
  ) async {
    await open(tester, ready());
    await tester.tap(find.text('Create custom exercise'));
    await tester.pumpAndSettle();
    await fillCustomSheet(tester, name: 'Dynamic stretching');

    expect(pickedCalls, 1);
    expect(picked?.name, 'Dynamic stretching');
    expect(picked?.isBuiltIn, isFalse);
  });

  testWidgets('a timed custom exercise from the picker is stored as timed', (
    tester,
  ) async {
    await open(tester, ready());
    await tester.tap(find.text('Create custom exercise'));
    await tester.pumpAndSettle();
    await fillCustomSheet(tester, name: 'Dynamic stretching', timed: true);
    expect(picked?.inputMode, 'duration');
  });

  testWidgets('no match offers Create with the typed name prefilled', (
    tester,
  ) async {
    await open(tester, ready(), many: true);
    await tester.enterText(find.byType(TextField).first, 'Dynamic stretching');
    await tester.pumpAndSettle();
    expect(find.text('No matching exercises.'), findsOneWidget);
    await tester.tap(find.text('Create "Dynamic stretching"'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(CustomExerciseSheet),
        matching: find.text('Dynamic stretching'),
      ),
      findsOneWidget,
    );
    await fillCustomSheet(tester);
    expect(find.widgetWithText(FilledButton, 'Add 1'), findsOneWidget);
  });

  testWidgets('a duplicate custom name keeps the form open and ticks nothing', (
    tester,
  ) async {
    await open(tester, ready(), many: true);
    await tester.tap(find.text('Create custom exercise'));
    await tester.pumpAndSettle();
    await fillCustomSheet(tester, name: 'Dynamic stretching');
    final saved = definitions();
    expect(find.widgetWithText(FilledButton, 'Add 1'), findsOneWidget);

    await tester.tap(find.text('Create custom exercise'));
    await tester.pumpAndSettle();
    await fillCustomSheet(tester, name: 'Dynamic stretching');

    expect(find.textContaining("Couldn't save"), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Add 1'), findsOneWidget);
    expect(definitions(), saved);
  });

  testWidgets('cancelling the create sheet adds nothing', (tester) async {
    await open(tester, ready(), many: true);
    final before = definitions();
    await tester.tap(find.text('Create custom exercise'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Add'), findsOneWidget);
    expect(definitions(), before);
  });

  testWidgets('lists catalogue-only exercises when cache is ready', (
    tester,
  ) async {
    await open(tester, ready());

    expect(find.text('Hip thrust'), findsOneWidget);
    expect(find.text('Back squat'), findsOneWidget);
    expect(find.text('Barbell bench press'), findsOneWidget);
    expect(find.textContaining('hasn\'t downloaded'), findsNothing);
  });

  testWidgets('picking a catalogue-only exercise materializes it and returns '
      'the record', (tester) async {
    await open(tester, ready());
    final before = definitions();
    expect(
      store
          .box<ExerciseDefinitionEntity>()
          .query(ExerciseDefinitionEntity_.uuid.equals('builtin.v1.hip-thrust'))
          .build()
          .count(),
      0,
    );

    await tester.tap(find.text('Hip thrust'));
    await tester.pumpAndSettle();

    expect(pickedCalls, 1);
    expect(picked?.uuid, 'builtin.v1.hip-thrust');
    expect(picked?.name, 'Hip thrust');
    expect(picked?.equipment, 'Barbell, Bench');
    expect(definitions(), before + 1);
    final entity = store
        .box<ExerciseDefinitionEntity>()
        .query(ExerciseDefinitionEntity_.uuid.equals('builtin.v1.hip-thrust'))
        .build()
        .findFirst()!;
    expect(entity.catalogVersion, 4);
    expect(entity.isBuiltIn, isTrue);
  });

  ExerciseDefinitionEntity entity(String id) => store
      .box<ExerciseDefinitionEntity>()
      .query(ExerciseDefinitionEntity_.uuid.equals(id))
      .build()
      .findFirst()!;

  testWidgets('an exercise already copied from this release is not written', (
    tester,
  ) async {
    await open(tester, ready());
    final seeded = entity('builtin.v1.squat')
      ..name = 'Back squat'
      ..muscleGroup = 'Legs'
      ..equipment = 'Barbell, Bench'
      ..movementCategory = 'Hinge'
      ..catalogVersion = 4
      ..primaryMuscles = ['glutes']
      ..updatedAtMs = 42;
    store.box<ExerciseDefinitionEntity>().put(seeded);
    final before = definitions();

    await tester.tap(find.text('Back squat'));
    await tester.pumpAndSettle();

    expect(picked?.uuid, 'builtin.v1.squat');
    expect(definitions(), before);
    expect(entity('builtin.v1.squat').updatedAtMs, 42);
  });

  testWidgets('a renamed exercise in a newer release updates the local name', (
    tester,
  ) async {
    await open(tester, ready());
    expect(entity('builtin.v1.squat').name, 'Barbell back squat');
    expect(entity('builtin.v1.squat').catalogVersion, 1);

    await tester.tap(find.text('Back squat'));
    await tester.pumpAndSettle();

    expect(picked?.name, 'Back squat');
    expect(entity('builtin.v1.squat').name, 'Back squat');
    expect(entity('builtin.v1.squat').catalogVersion, 4);
    expect(entity('builtin.v1.squat').inputMode, 'reps_load');
  });

  testWidgets('a refresh while the sheet is open does not stamp a newer '
      'release on older data', (tester) async {
    final repository = await open(tester, ready());

    await tester.tap(find.text('Hip thrust'));
    await tester.pump();
    repository.emit(
      CatalogState(
        snapshot: catalogSnapshotOf([
          catalogExercise('builtin.v1.hip-thrust', 'Hip thrust v5'),
        ], release: 5),
        status: CatalogStatus.ready,
      ),
    );
    await tester.pumpAndSettle();

    expect(picked?.name, 'Hip thrust', reason: 'the data the user saw');
    expect(entity('builtin.v1.hip-thrust').catalogVersion, 4);
  });

  testWidgets('picking a local-only exercise writes nothing', (tester) async {
    await open(tester, ready());
    final box = store.box<ExerciseDefinitionEntity>();
    box.put(
      ExerciseDefinitionEntity(
        uuid: 'custom-1',
        name: 'Sled push',
        createdAtMs: 1,
        updatedAtMs: 7,
      ),
    );
    // Reopen so the new custom exercise is listed.
    await tester.pumpWidget(const SizedBox());
    await open(tester, ready());
    final before = definitions();
    final bench = entity('builtin.v1.bench-press').updatedAtMs;

    await tester.tap(find.text('Sled push'));
    await tester.pumpAndSettle();
    expect(picked?.uuid, 'custom-1');
    expect(entity('custom-1').updatedAtMs, 7);

    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barbell bench press'));
    await tester.pumpAndSettle();
    expect(picked?.uuid, 'builtin.v1.bench-press');
    expect(entity('builtin.v1.bench-press').updatedAtMs, bench);
    expect(definitions(), before);
  });

  for (final brightness in Brightness.values) {
    testWidgets('no overflow at text scale 2.0 in ${brightness.name}', (
      tester,
    ) async {
      await open(
        tester,
        const CatalogState(status: CatalogStatus.unavailable),
        brightness: brightness,
        textScale: 2,
        size: const Size(390, 844),
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Try again'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Try again'), findsOneWidget);
    });
  }

  Finder rowOf(String name) =>
      find.ancestor(of: find.text(name), matching: find.byType(NsListRow));

  testWidgets('star in the picker does not select the row', (tester) async {
    await open(tester, ready(), many: true);
    final star = find.descendant(
      of: rowOf('Hip thrust'),
      matching: find.byTooltip('Add to favourites'),
    );
    await tester.tap(star);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Add'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(ObjectBoxTrainingPreferences(store).favouriteExercises(), {
      'builtin.v1.hip-thrust',
    });

    await tester.tap(find.text('Hip thrust'));
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Add 1'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('picker shows favourites first with empty search', (
    tester,
  ) async {
    ObjectBoxTrainingPreferences(store)
        .setFavourite('builtin.v1.hip-thrust', true);
    await open(tester, ready());
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Hip thrust'), lessThan(top('Back squat')));

    await tester.enterText(find.byType(EditableText), ' ');
    await tester.pumpAndSettle();
    expect(top('Hip thrust'), lessThan(top('Back squat')));
  });

  testWidgets('after a query the picker keeps the search order', (
    tester,
  ) async {
    ObjectBoxTrainingPreferences(store)
        .setFavourite('builtin.v1.hip-thrust', true);
    await open(tester, ready());
    await tester.enterText(find.byType(EditableText), 'barbell');
    await tester.pumpAndSettle();
    final hip = find.text('Hip thrust');
    final squat = find.text('Back squat');
    expect(hip, findsOneWidget);
    expect(squat, findsOneWidget);
    expect(
      tester.getTopLeft(squat).dy,
      lessThan(tester.getTopLeft(hip).dy),
      reason: 'a query keeps the search order, not favourites first',
    );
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

  testWidgets('Favourites chip keeps only starred exercises', (tester) async {
    ObjectBoxTrainingPreferences(store)
        .setFavourite('builtin.v1.hip-thrust', true);
    await open(tester, ready());
    await tester.tap(find.widgetWithText(NsChip, 'Favourites'));
    await tester.pumpAndSettle();
    expect(find.text('Hip thrust'), findsOneWidget);
    expect(find.text('Back squat'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('stars have no overflow at text scale 2.0 in '
        '${brightness.name}', (tester) async {
      ObjectBoxTrainingPreferences(store)
          .setFavourite('builtin.v1.squat', true);
      await open(
        tester,
        ready(),
        brightness: brightness,
        textScale: 2,
        size: const Size(390, 844),
      );
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Remove from favourites'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove from favourites'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from favourites'), findsNothing);
      expect(ObjectBoxTrainingPreferences(store).favouriteExercises(), isEmpty);
    });
  }

  testWidgets('dismissing the sheet returns null and writes nothing', (
    tester,
  ) async {
    await open(tester, ready());
    final before = definitions();
    await tester.tap(find.byType(NsBackButton));
    await tester.pumpAndSettle();
    expect(pickedCalls, 1);
    expect(picked, isNull);
    expect(definitions(), before);
  });

  testWidgets('shows unavailable copy and Retry with no cache', (tester) async {
    await open(tester, const CatalogState(status: CatalogStatus.unavailable));

    expect(
      find.text(
        "The exercise library hasn't downloaded yet. "
        'Your own exercises and the basics still work.',
      ),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Barbell bench press'), findsOneWidget);
  });

  testWidgets('Retry forces a refresh', (tester) async {
    final repository = await open(
      tester,
      const CatalogState(status: CatalogStatus.unavailable),
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(repository.forceCalls, [true]);
  });

  testWidgets('search finds an exercise by alias and says when none match', (
    tester,
  ) async {
    await open(tester, ready());

    await tester.enterText(find.byType(TextField), 'hip bridge');
    await tester.pumpAndSettle();
    expect(find.text('Hip thrust'), findsOneWidget);
    expect(find.text('Back squat'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text('No matching exercises.'), findsOneWidget);
  });

  testWidgets('custom exercises appear and archived ones do not', (
    tester,
  ) async {
    final box = store.box<ExerciseDefinitionEntity>();
    box.put(
      ExerciseDefinitionEntity(
        uuid: 'custom-1',
        name: 'Sled push',
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
    box.put(
      ExerciseDefinitionEntity(
        uuid: 'custom-2',
        name: 'Hidden lift',
        createdAtMs: 1,
        updatedAtMs: 1,
        archivedAtMs: 2,
      ),
    );
    await open(tester, ready());
    expect(find.text('Sled push'), findsOneWidget);
    expect(find.text('Hidden lift'), findsNothing);
  });

  CatalogState many() => CatalogState(
    snapshot: manyExercisesSnapshot(),
    status: CatalogStatus.ready,
  );

  testWidgets('the picker is a full page over the tabs', (tester) async {
    await open(tester, ready(), many: true);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(NsListRow), findsWidgets);
    expect(find.byType(NsListCard), findsNothing);
  });

  Future<void> keyboardUp(
    WidgetTester tester, {
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    addTearDown(tester.view.resetViewInsets);
    await open(
      tester,
      many(),
      many: true,
      size: const Size(390, 844),
      textScale: textScale,
      brightness: brightness,
    );
  }

  testWidgets('shows at least 4 exercises with the keyboard up', (
    tester,
  ) async {
    await keyboardUp(tester);
    final listTop = tester.getTopLeft(find.byType(ListView)).dy;
    var visible = 0;
    for (final row in find.byType(NsListRow).evaluate()) {
      final rect = tester.getRect(find.byElementPredicate((e) => e == row));
      if (rect.top >= listTop && rect.bottom <= 844 - 336) visible++;
    }
    // The picture takes 52 dp of the text column; the test font is wider
    // than real fonts, so names wrap to two lines here (73 dp rows).
    expect(visible, greaterThanOrEqualTo(4));
  });

  for (final brightness in Brightness.values) {
    testWidgets('text scale 2 with the keyboard up has no overflow and '
        'scrolls, ${brightness.name}', (tester) async {
      await keyboardUp(tester, textScale: 2, brightness: brightness);
      expect(tester.takeException(), isNull);
      await tester.drag(listScrollable, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('back with ticks returns nothing and copies nothing', (
    tester,
  ) async {
    await open(tester, ready(), many: true);
    final before = definitions();
    await tester.tap(find.text('Hip thrust'));
    await tester.pump();
    await tester.tap(find.byType(NsBackButton));
    await tester.pumpAndSettle();
    expect(pickedMany, isEmpty);
    expect(definitions(), before);
  });

  testWidgets('a ticked exercise stays ticked when filtered out and is still '
      'added', (tester) async {
    await open(tester, ready(), many: true);
    await tester.tap(find.text('Hip thrust'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'squat');
    await tester.pumpAndSettle();
    expect(find.text('Hip thrust'), findsNothing);
    await tester.tap(find.text('Back squat'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 2'));
    await tester.pumpAndSettle();
    expect(pickedMany!.map((e) => e.uuid), [
      'builtin.v1.hip-thrust',
      'builtin.v1.squat',
    ]);
  });

  testWidgets('single mode has no Add button and a tap returns the exercise', (
    tester,
  ) async {
    await open(tester, ready());
    expect(find.widgetWithText(FilledButton, 'Add'), findsNothing);
    await tester.tap(find.text('Hip thrust'));
    await tester.pumpAndSettle();
    expect(picked?.uuid, 'builtin.v1.hip-thrust');
  });

  testWidgets('content is at most 640 wide on a tablet', (tester) async {
    await open(tester, ready(), size: const Size(1280, 900));
    expect(
      tester.getSize(find.byType(NsTextField)).width,
      lessThanOrEqualTo(640),
    );
  });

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
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Synthetic 249 Shoulders bodyweight'), findsOneWidget);
  });

  testWidgets('custom exercises still show under All', (tester) async {
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: 'custom-1',
        name: 'Sled push',
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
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

  testWidgets('picker rows show the exercise picture', (tester) async {
    await open(tester, ready());
    final row = find.ancestor(
      of: find.text('Hip thrust'),
      matching: find.byType(NsListRow),
    );
    expect(
      find.descendant(of: row, matching: find.byType(NsExerciseImage)),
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

    testWidgets('the chip filters and the row reads Mobility', (tester) async {
      await open(tester, withStretch());
      expect(find.text('Mobility · Foam roller'), findsOneWidget);

      await tapChip(tester, 'Legs');
      expect(find.text('Hamstring stretch'), findsNothing);
      expect(find.text('Hip thrust'), findsOneWidget);

      await tapChip(tester, 'Warm-up & mobility');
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
        expect(find.text('Hamstring stretch'), findsOneWidget);
      });
    }
  });
}
