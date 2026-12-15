import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/catalog_providers.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/catalog/domain/exercise_swap.dart';
import 'package:beyondrep/features/train/data/training_preferences.dart';
import 'package:beyondrep/features/train/swap_exercise_sheet.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../catalog/catalog_fixtures.dart';

const _subject = SwapSubject(
  mode: 'reps_load',
  category: 'squat',
  primaryMuscles: ['quads'],
  muscleGroup: 'Legs',
);

/// Twelve close matches: odd numbers use a cable, even numbers a barbell.
CatalogSnapshot _snapshot({bool onlyCable = false}) => catalogSnapshotOf([
  for (var i = 1; i <= 12; i++)
    if (!onlyCable || i.isOdd)
      catalogExercise(
        'builtin.v1.ex-$i',
        'Ex ${i.toString().padLeft(2, '0')}',
        category: 'squat',
        primary: const ['quads'],
        equipment: [i.isOdd ? 'cable' : 'barbell'],
      ),
  catalogExercise(
    'builtin.v1.plank',
    'Plank',
    mode: 'duration',
    category: 'core',
    group: 'Core',
    primary: const ['abs'],
    equipment: const ['bodyweight'],
  ),
]);

class _ThrowingPreferences implements TrainingPreferences {
  @override
  Set<String> equipment() => <String>{};

  @override
  void setEquipment(Set<String> ids) => throw StateError('disk full');

  @override
  Set<String> favouriteExercises() => <String>{};

  @override
  void setFavourite(String exerciseId, bool favourite) =>
      throw StateError('disk full');
}

void main() {
  late Directory directory;
  late Store store;
  CatalogExercise? result;
  var calls = 0;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-swap-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    result = null;
    calls = 0;
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> pump(
    WidgetTester tester, {
    CatalogSnapshot? snapshot,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size size = const Size(800, 4000),
    Set<String> excludeIds = const {},
    TrainingPreferences? preferences,
    SwapSubject subject = _subject,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = StubCatalogRepository(
      CatalogState(
        snapshot: snapshot ?? _snapshot(),
        status: CatalogStatus.ready,
      ),
      directory,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          catalogRepositoryProvider.overrideWithValue(repository),
          if (preferences != null)
            trainingPreferencesProvider.overrideWithValue(preferences),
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
                  result = await showSwapExerciseSheet(
                    context,
                    ref,
                    exerciseName: 'Back squat',
                    subject: subject,
                    excludeIds: excludeIds,
                  );
                  calls++;
                },
                child: const Text('Open swap'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('Open swap'));
    await tester.pumpAndSettle();
  }

  int rows() => find.byType(NsListCard).evaluate().length;

  testWidgets('shows 5 then 10 after Show more', (tester) async {
    await pump(tester);
    await open(tester);

    expect(find.text('Swap Back squat'), findsOneWidget);
    expect(find.text('Equipment I have'), findsOneWidget);
    expect(find.text('Bodyweight always counts.'), findsOneWidget);
    expect(rows(), 5);
    expect(find.text('Ex 01'), findsOneWidget);
    expect(find.text('Ex 06'), findsNothing);

    await tester.tap(find.text('Show more'));
    await tester.pumpAndSettle();
    expect(rows(), 10);
    expect(find.text('Ex 06'), findsOneWidget);
    expect(find.text('Ex 11'), findsNothing);
    expect(find.text('Show more'), findsOneWidget);

    await tester.tap(find.text('Show more'));
    await tester.pumpAndSettle();
    expect(rows(), 12);
    expect(find.text('Show more'), findsNothing);
  });

  testWidgets('rows show equipment and main muscles', (tester) async {
    await pump(tester);
    await open(tester);

    expect(find.text('Cable · Quads'), findsWidgets);
    expect(find.text('Barbell · Quads'), findsWidgets);
  });

  testWidgets('chip change re-ranks and is remembered', (tester) async {
    await pump(tester);
    await open(tester);
    expect(find.text('Ex 02'), findsOneWidget);

    await tester.tap(find.widgetWithText(NsChip, 'Cable'));
    await tester.pumpAndSettle();
    expect(find.text('Ex 02'), findsNothing);
    expect(find.text('Ex 01'), findsOneWidget);
    expect(find.text('Ex 03'), findsOneWidget);
    expect(ObjectBoxTrainingPreferences(store).equipment(), {'cable'});

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await open(tester);
    final chip = tester.widget<NsChip>(find.widgetWithText(NsChip, 'Cable'));
    expect(chip.selected, isTrue);
    expect(find.text('Ex 02'), findsNothing);
  });

  testWidgets('empty state offers Pick any exercise', (tester) async {
    ObjectBoxTrainingPreferences(store).setEquipment({'kettlebell'});
    await pump(tester);
    await open(tester);

    expect(find.text('No close match with this equipment.'), findsOneWidget);
    expect(find.text('Pick any exercise'), findsOneWidget);
    expect(find.text('Show more'), findsNothing);
  });

  testWidgets('Pick any exercise returns a same-mode catalogue exercise', (
    tester,
  ) async {
    ObjectBoxTrainingPreferences(store).setEquipment({'kettlebell'});
    await pump(tester);
    await open(tester);
    await tester.tap(find.text('Pick any exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ex 04'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(result?.id, 'builtin.v1.ex-4');
  });

  testWidgets('Pick any exercise rejects another mode', (tester) async {
    ObjectBoxTrainingPreferences(store).setEquipment({'kettlebell'});
    await pump(tester);
    await open(tester);
    await tester.tap(find.text('Pick any exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plank'));
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(result, isNull);
    expect(find.text('Pick an exercise logged the same way.'), findsOneWidget);
    expect(find.text('Pick any exercise'), findsOneWidget);
  });

  group('non-training exercises', () {
    const plankSubject = SwapSubject(
      mode: 'duration',
      category: 'core',
      primaryMuscles: ['abs'],
      muscleGroup: 'Core',
    );
    const stretchSubject = SwapSubject(
      mode: 'duration',
      category: 'mobility',
      muscleGroup: 'Legs',
      nonTraining: true,
      targetMuscles: ['hamstrings'],
    );
    final snapshot = catalogSnapshotOf([
      catalogExercise(
        'builtin.v1.plank',
        'Plank',
        mode: 'duration',
        category: 'core',
        group: 'Core',
        primary: const ['abs'],
        equipment: const ['bodyweight'],
      ),
      catalogStretch('builtin.v1.hamstring-stretch', 'Hamstring stretch'),
    ]);

    Future<void> pickAny(WidgetTester tester, String name) async {
      await open(tester);
      await tester.tap(find.text('Pick any exercise'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    testWidgets('Pick any exercise will not swap a plank for a stretch', (
      tester,
    ) async {
      ObjectBoxTrainingPreferences(store).setEquipment({'kettlebell'});
      await pump(
        tester,
        snapshot: snapshot,
        subject: plankSubject,
        excludeIds: {'builtin.v1.plank'},
      );
      await pickAny(tester, 'Hamstring stretch');

      expect(calls, 0);
      expect(result, isNull);
      expect(
        find.text('Warm-ups and stretches swap only with each other.'),
        findsOneWidget,
      );
    });

    testWidgets('Pick any exercise will not swap a stretch for a plank', (
      tester,
    ) async {
      ObjectBoxTrainingPreferences(store).setEquipment({'kettlebell'});
      await pump(
        tester,
        snapshot: snapshot,
        subject: stretchSubject,
        excludeIds: {'builtin.v1.hamstring-stretch'},
      );
      await pickAny(tester, 'Plank');

      expect(calls, 0);
      expect(result, isNull);
      expect(
        find.text('Warm-ups and stretches swap only with each other.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('Pick any exercise rejects one already in the workout', (
    tester,
  ) async {
    ObjectBoxTrainingPreferences(store).setEquipment({'kettlebell'});
    await pump(tester, excludeIds: {'builtin.v1.ex-4'});
    await open(tester);
    await tester.tap(find.text('Pick any exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ex 04'));
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(result, isNull);
    expect(
      find.text('Pick an exercise that is not already in this workout.'),
      findsOneWidget,
    );
    expect(find.text('Pick any exercise'), findsOneWidget);
  });

  testWidgets('a failing equipment save keeps the in-memory choice', (
    tester,
  ) async {
    await pump(tester, preferences: _ThrowingPreferences());
    await open(tester);
    expect(find.text('Ex 02'), findsOneWidget);
    await tester.tap(find.widgetWithText(NsChip, 'Cable'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Ex 02'), findsNothing);
    expect(find.text('Ex 01'), findsOneWidget);
  });

  testWidgets('returns the tapped candidate', (tester) async {
    await pump(tester);
    await open(tester);
    await tester.tap(find.text('Ex 03'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(result?.id, 'builtin.v1.ex-3');
  });

  testWidgets('button hidden when subject is null', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            SwapExerciseButton(
              exerciseName: 'Back squat',
              subject: null,
              onPressed: () {},
            ),
            SwapExerciseButton(
              exerciseName: 'Bench',
              subject: _subject,
              onPressed: () => calls++,
            ),
          ],
        ),
      ),
    );

    expect(find.byTooltip('Swap Back squat'), findsNothing);
    await tester.tap(find.byTooltip('Swap Bench'));
    expect(calls, 1);
    expect(find.byIcon(Icons.swap_horiz), findsOneWidget);
  });

  testWidgets('no overflow at text scale 2.0 on a 320x640 window', (
    tester,
  ) async {
    await pump(tester, textScale: 2, size: const Size(320, 640));
    await open(tester);

    expect(find.text('Swap Back squat'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('renders in ${brightness.name}', (tester) async {
      await pump(tester, brightness: brightness);
      await open(tester);

      expect(rows(), 5);
      expect(tester.takeException(), isNull);
    });
  }
}
