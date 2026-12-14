import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/catalog/application/exercise_choices_provider.dart';
import 'package:beyondrep/features/catalog/application/exercise_image_providers.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/catalog/domain/exercise_choices.dart';
import 'package:beyondrep/features/train/data/training_preferences.dart';
import 'package:beyondrep/features/train/exercise_catalog_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../catalog/catalog_fixtures.dart';

class _NoFavourites extends FavouriteExercises {
  @override
  Set<String> build() => const {};
}

void main() {
  // Where people choose exercises the catch-all Other stays: it says the
  // exercise needs equipment outside the list (docs/CATALOG.md, Equipment).
  testWidgets('a library row keeps the catch-all Other equipment', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dip = catalogExercise(
      'builtin.v1.parallel-bar-dip',
      'Parallel bar dip',
      group: 'Chest',
      equipment: const ['bodyweight', 'other'],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...catalogTestOverrides(
            state: CatalogState(
              snapshot: catalogSnapshotOf([dip]),
              status: CatalogStatus.ready,
            ),
          ),
          exerciseChoicesProvider.overrideWithValue(
            AsyncValue.data(
              buildExerciseChoices(
                local: const [],
                catalog: catalogSnapshotOf([dip]),
              ),
            ),
          ),
          favouriteExercisesProvider.overrideWith(_NoFavourites.new),
          exerciseImageFramesProvider.overrideWith(
            (ref, id) async => const <File>[],
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const ExerciseCatalogPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Parallel bar dip'), findsOneWidget);
    expect(find.text('Chest · Bodyweight, Other'), findsOneWidget);
  });
}
