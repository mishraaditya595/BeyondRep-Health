import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/catalog_providers.dart';
import 'package:beyondrep/features/catalog/application/exercise_choices_provider.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/catalog/domain/exercise_choices.dart';
import 'package:beyondrep/features/train/data/training_preferences.dart';
import 'package:beyondrep/features/train/exercise_detail_page.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../catalog/catalog_fixtures.dart';

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-fav-');
    store = Store(getObjectBoxModel(), directory: directory.path);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> openPage(WidgetTester tester, String id) async {
    final catalog = CatalogState(
      snapshot: catalogSnapshotOf([
        catalogExercise('builtin.v1.rdl', 'Romanian deadlift'),
      ]),
      status: CatalogStatus.ready,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => const WorkoutHistorySnapshot(sessions: []),
          ),
          catalogRepositoryProvider.overrideWithValue(
            StubCatalogRepository(catalog, directory),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: ExerciseDetailPage(exerciseId: id),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('star on the exercise page toggles', (tester) async {
    await openPage(tester, 'builtin.v1.rdl');
    final inBar = find.descendant(
      of: find.byType(AppBar),
      matching: find.byTooltip('Add to favourites'),
    );
    expect(inBar, findsOneWidget);
    expect(find.byIcon(Icons.star_border), findsOneWidget);

    await tester.tap(inBar);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove from favourites'), findsOneWidget);
    expect(find.byIcon(Icons.star), findsOneWidget);
    expect(ObjectBoxTrainingPreferences(store).favouriteExercises(), {
      'builtin.v1.rdl',
    });

    await tester.tap(find.byTooltip('Remove from favourites'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add to favourites'), findsOneWidget);
    expect(ObjectBoxTrainingPreferences(store).favouriteExercises(), isEmpty);
  });

  testWidgets('no star for an unknown exercise', (tester) async {
    await openPage(tester, 'builtin.v1.gone');
    expect(find.text("This exercise isn't available."), findsOneWidget);
    expect(find.byIcon(Icons.star_border), findsNothing);
    expect(find.byIcon(Icons.star), findsNothing);
  });

  testWidgets('no star while the exercise list is loading', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          exerciseChoicesProvider.overrideWith(
            (ref) => const AsyncLoading<List<ExerciseChoice>>(),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const ExerciseDetailPage(exerciseId: 'builtin.v1.rdl'),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.star_border), findsNothing);
  });
}
