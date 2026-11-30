import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/catalog/domain/exercise_swap.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';

CatalogExercise exercise(
  String id, {
  String category = 'push_horizontal',
  List<String> primary = const ['chest'],
  List<String> secondary = const [],
  List<String> equipment = const ['bodyweight'],
  String group = 'Chest',
  String mode = 'reps_load',
  bool retired = false,
}) => CatalogExercise(
  id: id,
  name: id,
  aliases: const [],
  muscleGroup: group,
  primaryMuscles: primary,
  secondaryMuscles: secondary,
  equipment: equipment,
  category: category,
  mode: mode,
  cues: const [],
  retired: retired,
);

const subject = SwapSubject(
  mode: 'reps_load',
  category: 'push_horizontal',
  primaryMuscles: ['chest'],
  muscleGroup: 'Chest',
);

List<String> ids(List<CatalogExercise> list) => [for (final e in list) e.id];

CatalogSnapshot snapshotOf(List<CatalogExercise> exercises) => CatalogSnapshot(
  release: 1,
  schemaVersion: 1,
  minAppCatalogSchema: 1,
  publishedAt: '',
  sha256: '',
  exercises: exercises,
  templates: const [],
  programs: const [],
);

ExerciseRecord record(
  String uuid, {
  String group = 'Back',
  List<String> primary = const [],
}) => ExerciseRecord(
  uuid: uuid,
  name: uuid,
  muscleGroup: group,
  equipment: '',
  movementCategory: '',
  inputMode: 'duration',
  isBuiltIn: false,
  updatedAtMs: 0,
  primaryMuscles: primary,
  secondaryMuscles: const ['lats'],
);

void main() {
  test('tier 1 beats tier 2 beats tier 3', () {
    final result = swapCandidates(
      subject,
      [
        exercise('C', category: 'push_vertical', primary: ['front_delts']),
        exercise('B', category: 'isolation'),
        exercise('A'),
      ],
      const {},
      const {},
    );
    expect(ids(result), ['A', 'B', 'C']);
  });

  test('drops retired, other mode, excluded and needs-missing-equipment', () {
    final result = swapCandidates(
      subject,
      [
        exercise('ok-db', equipment: ['dumbbell']),
        exercise('ok-bw', equipment: ['bodyweight']),
        exercise('retired', retired: true),
        exercise('timed', mode: 'duration'),
        exercise('excluded'),
        exercise('barbell', equipment: ['barbell']),
        exercise('needs-bench', equipment: ['dumbbell', 'bench']),
      ],
      const {'dumbbell'},
      const {'excluded'},
    );
    expect(ids(result), ['ok-bw', 'ok-db']);
  });

  test('empty equipment means everything', () {
    final result = swapCandidates(
      subject,
      [
        exercise('barbell', equipment: ['barbell']),
        exercise('both', equipment: ['dumbbell', 'bench']),
      ],
      const {},
      const {},
    );
    expect(ids(result), ['barbell', 'both']);
  });

  test('ranks by overlap within a tier', () {
    const current = SwapSubject(
      mode: 'reps_load',
      category: 'push_horizontal',
      primaryMuscles: ['chest', 'triceps'],
      secondaryMuscles: ['front_delts'],
      muscleGroup: 'Chest',
    );
    final result = swapCandidates(
      current,
      [
        exercise('d-secondary', secondary: ['front_delts']),
        exercise('c-tie', secondary: ['front_delts']),
        exercise('a-cross', secondary: ['triceps']),
        exercise('b-both', primary: ['chest', 'triceps']),
      ],
      const {},
      const {},
    );
    // Scores: b-both 4, a-cross 3, c-tie and d-secondary 2.5 (by name).
    expect(ids(result), ['b-both', 'a-cross', 'c-tie', 'd-secondary']);
  });

  test('custom subject starts at tier 3', () {
    const custom = SwapSubject(mode: 'reps_load', muscleGroup: 'Chest');
    final result = swapCandidates(
      custom,
      [
        exercise('same-group'),
        exercise('other-group', group: 'Legs', primary: ['quads']),
      ],
      const {},
      const {},
    );
    expect(ids(result), ['same-group']);
  });

  test('subject is never its own candidate', () {
    final result = swapCandidates(
      subject,
      [exercise('self'), exercise('other')],
      const {},
      const {'self'},
    );
    expect(ids(result), ['other']);
  });

  group('swapSubjectFor', () {
    test('prefers catalogue, falls back to local, null when unknown', () {
      final catalog = snapshotOf([
        exercise('x', secondary: ['triceps']),
      ]);
      final local = [record('x', group: 'Legs'), record('y')];

      final fromCatalog = swapSubjectFor(
        definitionUuid: 'x',
        local: local,
        catalog: catalog,
      )!;
      expect(fromCatalog.category, 'push_horizontal');
      expect(fromCatalog.muscleGroup, 'Chest');
      expect(fromCatalog.primaryMuscles, ['chest']);
      expect(fromCatalog.secondaryMuscles, ['triceps']);

      final fromLocal = swapSubjectFor(
        definitionUuid: 'y',
        local: local,
        catalog: catalog,
      )!;
      expect(fromLocal.category, isNull);
      expect(fromLocal.mode, 'duration');
      expect(fromLocal.muscleGroup, 'Back');
      expect(fromLocal.secondaryMuscles, ['lats']);

      expect(
        swapSubjectFor(definitionUuid: 'z', local: local, catalog: catalog),
        isNull,
      );
      expect(
        swapSubjectFor(definitionUuid: null, local: local, catalog: catalog),
        isNull,
      );
      expect(
        swapSubjectFor(
          definitionUuid: 'g',
          local: [record('g', group: '')],
          catalog: null,
        ),
        isNull,
      );
    });
  });
}
