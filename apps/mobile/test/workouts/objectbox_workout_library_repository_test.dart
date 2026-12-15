import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/objectbox.g.dart';

void main() {
  late Directory directory;
  late Store store;
  late ObjectBoxWorkoutLibraryRepository library;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-library-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    library = ObjectBoxWorkoutLibraryRepository(store);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  PlanExerciseRecord part(String uuid, String exerciseId, int position) =>
      PlanExerciseRecord(
        uuid: uuid,
        exerciseUuid: exerciseId,
        position: position,
        targetSets: 3,
        targetRepsMin: 8,
        targetRepsMax: 12,
        restSeconds: 90,
      );

  test(
    'seeding is idempotent across reopen and never duplicates definitions',
    () {
      library.ensureCatalogSeeded();
      final names = library.listExercises();
      expect(names, hasLength(18));
      expect(names.every((e) => e.isBuiltIn), isTrue);
      expect(names.map((e) => e.uuid).toSet(), hasLength(names.length));
      library.ensureCatalogSeeded();
      expect(library.listExercises(), hasLength(18));
      store.close();
      store = Store(getObjectBoxModel(), directory: directory.path);
      library = ObjectBoxWorkoutLibraryRepository(store);
      library.ensureCatalogSeeded();
      expect(library.listExercises(), hasLength(18));
      expect(
        () => library.archiveCustomExercise('builtin.v1.squat'),
        throwsStateError,
      );
    },
  );

  group('custom exercise muscles', () {
    ExerciseRecord save({
      List<String> primary = const ['quads'],
      List<String> secondary = const [],
      String equipment = 'Barbell',
      String uuid = 'custom-m',
      String name = 'Synthetic squat',
      int? expectedUpdatedAtMs,
    }) => library.saveCustomExercise(
      uuid: uuid,
      name: name,
      primaryMuscles: primary,
      secondaryMuscles: secondary,
      equipment: equipment,
      expectedUpdatedAtMs: expectedUpdatedAtMs,
    );

    test('stores both lists and derives the group from the first primary', () {
      final saved = save(
        primary: ['glutes', 'quads'],
        secondary: ['lowerBack'],
      );
      expect(saved.primaryMuscles, ['glutes', 'quads']);
      expect(saved.secondaryMuscles, ['lowerBack']);
      expect(saved.muscleGroup, 'Legs');
      expect(saved.equipment, 'Barbell');
      final reread = library.listExercises().singleWhere(
        (e) => e.uuid == 'custom-m',
      );
      expect(reread.primaryMuscles, ['glutes', 'quads']);
      expect(reread.secondaryMuscles, ['lowerBack']);
    });

    test('an update rewrites muscles and keeps the compare-and-set', () {
      final created = save();
      final updated = save(
        primary: ['chest'],
        secondary: ['triceps'],
        expectedUpdatedAtMs: created.updatedAtMs,
      );
      expect(updated.muscleGroup, 'Chest');
      expect(updated.primaryMuscles, ['chest']);
      expect(updated.updatedAtMs, greaterThan(created.updatedAtMs));
      expect(
        () => save(primary: ['lats'], expectedUpdatedAtMs: created.updatedAtMs),
        throwsStateError,
      );
    });

    test('invalid muscle input is rejected and writes nothing', () {
      final bad = <List<List<String>>>[
        [<String>[], <String>[]], // no primary
        [
          ['chest', 'lats', 'traps', 'quads'],
          <String>[],
        ], // 4 primary
        [
          ['chest'],
          ['lats', 'traps', 'quads', 'abs'],
        ], // 4 secondary
        [
          ['wings'],
          <String>[],
        ], // unknown
        [
          ['chest', 'chest'],
          <String>[],
        ], // duplicate
        [
          ['chest'],
          ['chest'],
        ], // overlap
      ];
      for (final pair in bad) {
        expect(
          () => save(primary: pair[0], secondary: pair[1]),
          throwsArgumentError,
          reason: '$pair',
        );
      }
      expect(
        library.listExercises().where((e) => e.uuid == 'custom-m'),
        isEmpty,
      );
    });
  });

  test('a custom exercise can be timed and its mode never changes', () {
    library.ensureCatalogSeeded();
    final created = library.saveCustomExercise(
      uuid: 'custom-timed',
      name: 'Dynamic stretching',
      primaryMuscles: ['abs'],
      equipment: '',
      mode: 'duration',
    );
    expect(created.inputMode, 'duration');
    final edited = library.saveCustomExercise(
      uuid: 'custom-timed',
      name: 'Dynamic stretching 2',
      primaryMuscles: ['abs'],
      equipment: '',
      mode: 'reps_load',
      expectedUpdatedAtMs: created.updatedAtMs,
    );
    expect(edited.inputMode, 'duration');
    final plain = library.saveCustomExercise(
      uuid: 'custom-plain',
      name: 'Plain press',
      primaryMuscles: ['chest'],
      equipment: '',
    );
    expect(plain.inputMode, 'reps_load');
    expect(
      () => library.saveCustomExercise(
        uuid: 'custom-bad',
        name: 'Bad mode',
        primaryMuscles: ['chest'],
        equipment: '',
        mode: 'timed',
      ),
      throwsArgumentError,
    );
  });

  test('a custom exercise takes the four loggable modes only', () {
    library.ensureCatalogSeeded();
    for (final mode in ['duration_load', 'distance_load']) {
      final created = library.saveCustomExercise(
        uuid: 'custom-$mode',
        name: 'Custom $mode',
        primaryMuscles: ['forearms'],
        equipment: 'Dumbbell',
        mode: mode,
      );
      expect(created.inputMode, mode);
    }
    for (final mode in ['reps', 'timed', 'Distance_load', '']) {
      expect(
        () => library.saveCustomExercise(
          uuid: 'custom-bad-$mode',
          name: 'Bad $mode',
          primaryMuscles: ['chest'],
          equipment: '',
          mode: mode,
        ),
        throwsArgumentError,
        reason: mode,
      );
    }
  });

  test(
    'custom definition persists after edit/reopen and archive is soft only',
    () {
      library.ensureCatalogSeeded();
      final created = library.saveCustomExercise(
        uuid: 'custom-1',
        name: 'Machine chest press',
        primaryMuscles: ['chest'],
        equipment: 'Machine',
      );
      expect(created.isBuiltIn, isFalse);
      expect(
        () => library.saveCustomExercise(
          uuid: 'custom-2',
          name: 'machine CHEST press',
          primaryMuscles: ['chest'],
          equipment: 'Machine',
        ),
        throwsStateError,
      );
      final updated = library.saveCustomExercise(
        uuid: 'custom-1',
        name: 'Machine incline press',
        primaryMuscles: ['chest'],
        equipment: 'Machine',
        expectedUpdatedAtMs: created.updatedAtMs,
      );
      expect(updated.updatedAtMs, greaterThan(created.updatedAtMs));
      expect(
        () => library.saveCustomExercise(
          uuid: 'custom-1',
          name: 'Older update',
          primaryMuscles: ['chest'],
          equipment: 'Machine',
          expectedUpdatedAtMs: created.updatedAtMs,
        ),
        throwsStateError,
      );
      store.close();
      store = Store(getObjectBoxModel(), directory: directory.path);
      library = ObjectBoxWorkoutLibraryRepository(store);
      expect(
        library.listExercises().singleWhere((e) => e.uuid == 'custom-1').name,
        'Machine incline press',
      );
      library.archiveCustomExercise('custom-1');
      expect(
        library.listExercises().where((e) => e.uuid == 'custom-1'),
        isEmpty,
      );
      expect(
        library
            .listExercises(includeArchived: true)
            .singleWhere((e) => e.uuid == 'custom-1')
            .archivedAtMs,
        isNotNull,
      );
    },
  );

  test(
    'plan template keeps contiguous ordered instructions after edit and reopen',
    () {
      library.ensureCatalogSeeded();
      final created = library.savePlan(
        uuid: 'plan-a',
        name: 'Full body A',
        description: 'Strength training',
        exercises: [
          part('item-a', 'builtin.v1.squat', 0),
          part('item-b', 'builtin.v1.bench-press', 1),
        ],
      );
      expect(created.exercises.map((e) => e.position), [0, 1]);
      final revised = library.savePlan(
        uuid: 'plan-a',
        name: 'Full body A — revised',
        description: '',
        expectedUpdatedAtMs: created.updatedAtMs,
        exercises: [
          part('item-b', 'builtin.v1.bench-press', 0),
          part('item-a', 'builtin.v1.squat', 1),
        ],
      );
      expect(revised.updatedAtMs, greaterThan(created.updatedAtMs));
      store.close();
      store = Store(getObjectBoxModel(), directory: directory.path);
      library = ObjectBoxWorkoutLibraryRepository(store);
      final loaded = library.getPlan('plan-a')!;
      expect(loaded.name, 'Full body A — revised');
      expect(loaded.exercises.map((e) => e.uuid), ['item-b', 'item-a']);
      expect(loaded.exercises.first.targetRepsMin, 8);
      expect(library.listPlans(), hasLength(1));
    },
  );

  test(
    'stale plan editor and validation errors cannot partially edit template',
    () {
      library.ensureCatalogSeeded();
      final created = library.savePlan(
        uuid: 'plan-a',
        name: 'Original',
        description: '',
        exercises: [part('item-a', 'builtin.v1.squat', 0)],
      );
      final newer = library.savePlan(
        uuid: 'plan-a',
        name: 'Changed',
        description: '',
        expectedUpdatedAtMs: created.updatedAtMs,
        exercises: [part('item-a', 'builtin.v1.squat', 0)],
      );
      expect(
        () => library.savePlan(
          uuid: 'plan-a',
          name: 'Late write',
          description: '',
          expectedUpdatedAtMs: created.updatedAtMs,
          exercises: [],
        ),
        throwsA(isA<PlanEditConflict>()),
      );
      expect(
        () => library.savePlan(
          uuid: 'plan-a',
          name: 'Invalid position',
          description: '',
          expectedUpdatedAtMs: newer.updatedAtMs,
          exercises: [part('item-x', 'builtin.v1.squat', 5)],
        ),
        throwsArgumentError,
      );
      final stable = library.getPlan('plan-a')!;
      expect(stable.name, 'Changed');
      expect(stable.exercises.single.uuid, 'item-a');
    },
  );

  test(
    'uniqueness violation after writing a plan header rolls back transaction',
    () {
      library.ensureCatalogSeeded();
      library.savePlan(
        uuid: 'plan-a',
        name: 'A',
        description: '',
        exercises: [part('shared-uuid', 'builtin.v1.squat', 0)],
      );
      expect(
        () => library.savePlan(
          uuid: 'plan-b',
          name: 'B should roll back',
          description: '',
          exercises: [
            part('different-uuid', 'builtin.v1.bench-press', 0),
            part('shared-uuid', 'builtin.v1.squat', 1),
          ],
        ),
        throwsA(isA<UniqueViolationException>()),
      );
      expect(library.getPlan('plan-b'), isNull);
      expect(store.box<PlanExerciseEntity>().count(), 1);
      expect(library.getPlan('plan-a')!.exercises.single.uuid, 'shared-uuid');
    },
  );

  test(
    'archived custom exercise remains available to existing plan snapshots',
    () {
      library.ensureCatalogSeeded();
      library.saveCustomExercise(
        uuid: 'custom-1',
        name: 'My home cable row',
        primaryMuscles: ['lats'],
        equipment: 'Cable',
      );
      library.savePlan(
        uuid: 'plan-a',
        name: 'Upper',
        description: '',
        exercises: [part('item-a', 'custom-1', 0)],
      );
      library.archiveCustomExercise('custom-1');
      expect(
        library.getPlan('plan-a')!.exercises.single.exerciseUuid,
        'custom-1',
      );
      expect(
        library
            .listExercises(includeArchived: true)
            .singleWhere((e) => e.uuid == 'custom-1')
            .name,
        'My home cable row',
      );
      library.archivePlan(
        'plan-a',
        expectedUpdatedAtMs: library.getPlan('plan-a')!.updatedAtMs,
      );
      expect(library.listPlans(), isEmpty);
      expect(library.getPlan('plan-a'), isNull);
      expect(store.box<PlanExerciseEntity>().count(), 1);
    },
  );

  test(
    'rejects missing exercise, duplicate item UUIDs and bad prescriptions',
    () {
      library.ensureCatalogSeeded();
      expect(
        () => library.savePlan(
          uuid: 'bad',
          name: 'Bad',
          description: '',
          exercises: [part('item-a', 'missing', 0)],
        ),
        throwsStateError,
      );
      expect(
        () => library.savePlan(
          uuid: 'bad',
          name: 'Bad',
          description: '',
          exercises: [
            part('item-a', 'builtin.v1.squat', 0),
            part('item-a', 'builtin.v1.squat', 1),
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => library.savePlan(
          uuid: 'bad',
          name: 'Bad',
          description: '',
          exercises: [
            const PlanExerciseRecord(
              uuid: 'item-a',
              exerciseUuid: 'builtin.v1.squat',
              position: 0,
              targetSets: 3,
              targetRepsMin: 12,
              targetRepsMax: 8,
            ),
          ],
        ),
        throwsArgumentError,
      );
      expect(library.listPlans(), isEmpty);
    },
  );

  test('archived exercise may be retained but never newly attached', () {
    library.ensureCatalogSeeded();
    library.saveCustomExercise(
      uuid: 'custom-row',
      name: 'Cable row custom',
      primaryMuscles: ['lats'],
      equipment: 'Cable',
    );
    final existing = library.savePlan(
      uuid: 'old-plan',
      name: 'Old',
      description: '',
      exercises: [part('original-row', 'custom-row', 0)],
    );
    library.archiveCustomExercise('custom-row');
    final retained = library.savePlan(
      uuid: 'old-plan',
      name: 'Retained',
      description: '',
      expectedUpdatedAtMs: existing.updatedAtMs,
      exercises: [part('original-row', 'custom-row', 0)],
    );
    expect(retained.exercises.single.uuid, 'original-row');

    expect(
      () => library.savePlan(
        uuid: 'new-plan',
        name: 'Bad',
        description: '',
        exercises: [part('new-row', 'custom-row', 0)],
      ),
      throwsA(isA<ArchivedExercisePlanConflict>()),
    );
    expect(library.getPlan('new-plan'), isNull);
    expect(
      () => library.savePlan(
        uuid: 'old-plan',
        name: 'Should roll back',
        description: '',
        expectedUpdatedAtMs: retained.updatedAtMs,
        exercises: [
          part('original-row', 'custom-row', 0),
          part('added-row', 'custom-row', 1),
        ],
      ),
      throwsA(isA<ArchivedExercisePlanConflict>()),
    );
    expect(library.getPlan('old-plan')!.name, 'Retained');
    expect(library.getPlan('old-plan')!.exercises, hasLength(1));
  });

  test('removing a plan exercise never removes another plan row', () {
    library.ensureCatalogSeeded();
    final a = library.savePlan(
      uuid: 'plan-a',
      name: 'A',
      description: '',
      exercises: [
        part('a-1', 'builtin.v1.squat', 0),
        part('a-2', 'builtin.v1.bench-press', 1),
      ],
    );
    library.savePlan(
      uuid: 'plan-b',
      name: 'B',
      description: '',
      exercises: [part('b-1', 'builtin.v1.squat', 0)],
    );
    library.savePlan(
      uuid: 'plan-a',
      name: 'A',
      description: '',
      expectedUpdatedAtMs: a.updatedAtMs,
      exercises: [part('a-1', 'builtin.v1.squat', 0)],
    );
    expect(library.getPlan('plan-a')!.exercises.map((e) => e.uuid), ['a-1']);
    expect(library.getPlan('plan-b')!.exercises.map((e) => e.uuid), ['b-1']);
    expect(store.box<PlanExerciseEntity>().count(), 2);
  });

  test('stale archive rejects updates and does not hide the edited plan', () {
    library.ensureCatalogSeeded();
    final original = library.savePlan(
      uuid: 'plan-a',
      name: 'First',
      description: '',
      exercises: [part('a-1', 'builtin.v1.squat', 0)],
    );
    final edited = library.savePlan(
      uuid: 'plan-a',
      name: 'Updated',
      description: '',
      exercises: [part('a-1', 'builtin.v1.squat', 0)],
      expectedUpdatedAtMs: original.updatedAtMs,
    );
    expect(
      () => library.archivePlan(
        'plan-a',
        expectedUpdatedAtMs: original.updatedAtMs,
      ),
      throwsA(isA<PlanEditConflict>()),
    );
    expect(library.getPlan('plan-a')!.name, 'Updated');
    library.archivePlan('plan-a', expectedUpdatedAtMs: edited.updatedAtMs);
    expect(library.getPlan('plan-a'), isNull);
  });

  group('materializeCatalogExercise', () {
    ExerciseRecord materialize({
      String id = 'builtin.v1.row',
      String name = 'Barbell row',
      String muscleGroup = 'Back',
      String equipment = 'Barbell',
      String category = 'pull_horizontal',
      String mode = 'reps_load',
      int release = 1,
      List<String> primaryMuscles = const [],
      List<String> secondaryMuscles = const [],
    }) => library.materializeCatalogExercise(
      id: id,
      name: name,
      muscleGroup: muscleGroup,
      equipment: equipment,
      category: category,
      mode: mode,
      release: release,
      primaryMuscles: primaryMuscles,
      secondaryMuscles: secondaryMuscles,
    );

    ExerciseDefinitionEntity stored(String id) => store
        .box<ExerciseDefinitionEntity>()
        .query(ExerciseDefinitionEntity_.uuid.equals(id))
        .build()
        .findFirst()!;

    test('inserts a new catalogue exercise', () {
      final record = materialize(release: 3);
      expect(record.uuid, 'builtin.v1.row');
      expect(record.name, 'Barbell row');
      expect(record.muscleGroup, 'Back');
      expect(record.equipment, 'Barbell');
      expect(record.movementCategory, 'pull_horizontal');
      expect(record.inputMode, 'reps_load');
      expect(record.isBuiltIn, isTrue);
      expect(stored('builtin.v1.row').catalogVersion, 3);
      expect(library.listExercises().map((e) => e.uuid), contains(record.uuid));
    });

    test('catalogue text never exceeds what the outbox accepts (1-160)', () {
      // 159 BMP characters then an emoji: a cut at 160 units would split it.
      final long = '${'a' * 159}\u{1F4AA}${'b' * 40}';
      final record = materialize(
        id: 'builtin.v1.long',
        name: long,
        muscleGroup: 'g' * 300,
        equipment: 'e' * 300,
      );
      for (final value in [record.name, record.muscleGroup, record.equipment]) {
        expect(value.runes.length, lessThanOrEqualTo(160));
        expect(value, isNotEmpty);
        // No lone surrogate: re-encoding is lossless.
        expect(String.fromCharCodes(value.runes), value);
      }
      expect(record.name.runes.length, 160);
    });

    test('a blank catalogue name is refused and writes nothing', () {
      final before = store.box<ExerciseDefinitionEntity>().count();
      expect(
        () => materialize(id: 'builtin.v1.blank', name: '  '),
        throwsArgumentError,
      );
      expect(store.box<ExerciseDefinitionEntity>().count(), before);
    });

    test('a newer release refreshes with the same limits', () {
      materialize(id: 'builtin.v1.later', release: 1);
      final record = materialize(
        id: 'builtin.v1.later',
        name: 'n' * 400,
        equipment: 'e' * 400,
        release: 2,
      );
      expect(record.name.runes.length, 160);
      expect(record.equipment.runes.length, 160);
      expect(stored('builtin.v1.later').catalogVersion, 2);
    });

    test('is idempotent for the same release', () {
      final first = materialize(release: 2);
      final again = materialize(release: 2, name: 'Renamed but same release');
      expect(again.updatedAtMs, first.updatedAtMs);
      expect(again.name, 'Barbell row');
      expect(store.box<ExerciseDefinitionEntity>().count(), 1);
    });

    test('updates display fields for a newer release', () {
      final first = materialize(release: 1);
      final next = materialize(
        release: 2,
        name: 'Bent-over row',
        muscleGroup: 'Arms',
        equipment: 'Cable',
        category: 'isolation',
      );
      expect(next.name, 'Bent-over row');
      expect(next.muscleGroup, 'Arms');
      expect(next.equipment, 'Cable');
      expect(next.movementCategory, 'isolation');
      expect(next.updatedAtMs, greaterThanOrEqualTo(first.updatedAtMs));
      expect(stored('builtin.v1.row').catalogVersion, 2);
    });

    test('ignores an older release', () {
      materialize(release: 5);
      final again = materialize(release: 4, name: 'Old name');
      expect(again.name, 'Barbell row');
      expect(stored('builtin.v1.row').catalogVersion, 5);
    });

    test('never changes mode', () {
      materialize(release: 1);
      expect(
        () => materialize(release: 2, mode: 'duration', name: 'Changed'),
        throwsStateError,
      );
      final after = stored('builtin.v1.row');
      expect(after.inputMode, 'reps_load');
      expect(after.name, 'Barbell row');
      expect(after.catalogVersion, 1);
    });

    test('rejects a non-catalogue id', () {
      expect(() => materialize(id: 'custom-1'), throwsArgumentError);
      expect(() => materialize(id: 'builtin.v2.row'), throwsArgumentError);
      expect(store.box<ExerciseDefinitionEntity>().count(), 0);
    });

    test('rejects a catalogue id held by a custom exercise', () {
      store.box<ExerciseDefinitionEntity>().put(
        ExerciseDefinitionEntity(
          uuid: 'builtin.v1.row',
          name: 'Mine',
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      expect(() => materialize(release: 2), throwsStateError);
      expect(stored('builtin.v1.row').name, 'Mine');
    });

    test('legacy seeded squat is upgraded from catalogVersion 1 only by a '
        'newer release', () {
      library.ensureCatalogSeeded();
      final seeded = library.listExercises().firstWhere(
        (e) => e.uuid == 'builtin.v1.squat',
      );
      final same = materialize(
        id: 'builtin.v1.squat',
        name: 'Back squat',
        muscleGroup: seeded.muscleGroup,
        equipment: seeded.equipment,
        category: seeded.movementCategory,
        mode: seeded.inputMode,
        release: 1,
        primaryMuscles: const ['quads'],
        secondaryMuscles: const ['glutes'],
      );
      expect(same.name, seeded.name);
      final newer = materialize(
        id: 'builtin.v1.squat',
        name: 'Back squat',
        muscleGroup: seeded.muscleGroup,
        equipment: seeded.equipment,
        category: seeded.movementCategory,
        mode: seeded.inputMode,
        release: 2,
        primaryMuscles: const ['quads'],
        secondaryMuscles: const ['glutes'],
      );
      expect(newer.name, 'Back squat');
      expect(stored('builtin.v1.squat').catalogVersion, 2);
      expect(library.listExercises(), hasLength(18));
    });

    test('fills muscles on a seeded squat at the same release', () {
      library.ensureCatalogSeeded();
      expect(stored('builtin.v1.squat').primaryMuscles, isEmpty);
      final record = materialize(
        id: 'builtin.v1.squat',
        name: 'Squat',
        muscleGroup: 'Legs',
        category: 'Squat',
        release: 1,
        primaryMuscles: const ['quads', 'glutes'],
        secondaryMuscles: const ['hamstrings'],
      );
      expect(record.primaryMuscles, ['quads', 'glutes']);
      expect(record.secondaryMuscles, ['hamstrings']);
      expect(stored('builtin.v1.squat').primaryMuscles, ['quads', 'glutes']);
      expect(stored('builtin.v1.squat').catalogVersion, 1);
    });

    test('same release with muscles already set writes nothing', () {
      final first = materialize(
        release: 2,
        primaryMuscles: const ['lats'],
        secondaryMuscles: const ['biceps'],
      );
      final again = materialize(
        release: 2,
        name: 'Renamed',
        primaryMuscles: const ['lats', 'traps'],
      );
      expect(again.updatedAtMs, first.updatedAtMs);
      expect(again.primaryMuscles, ['lats']);
      expect(again.name, 'Barbell row');
    });

    test('invalid catalogue muscles are stored as empty lists', () {
      for (final (primary, secondary) in [
        (['wings'], <String>[]),
        (['quads', 'quads'], <String>[]),
        (['quads'], ['quads']),
        (<String>[], ['glutes']),
      ]) {
        final record = materialize(
          id: 'builtin.v1.bad-${primary.join()}-${secondary.join()}',
          primaryMuscles: primary,
          secondaryMuscles: secondary,
        );
        expect(record.primaryMuscles, isEmpty, reason: '$primary/$secondary');
        expect(record.secondaryMuscles, isEmpty);
      }
    });

    test('the three newest muscles are stored', () {
      final record = materialize(
        primaryMuscles: const ['adductors', 'hipFlexors'],
        secondaryMuscles: const ['neck'],
      );
      expect(record.primaryMuscles, ['adductors', 'hipFlexors']);
      expect(record.secondaryMuscles, ['neck']);
    });

    test('a newer release replaces the muscles', () {
      materialize(release: 1, primaryMuscles: const ['lats']);
      final next = materialize(
        release: 2,
        primaryMuscles: const ['lats', 'traps'],
        secondaryMuscles: const ['biceps'],
      );
      expect(next.primaryMuscles, ['lats', 'traps']);
      expect(next.secondaryMuscles, ['biceps']);
    });

    test('plans referencing the exercise are untouched', () {
      materialize(release: 1);
      final plan = library.savePlan(
        uuid: 'plan-a',
        name: 'Pull',
        description: '',
        exercises: [part('part-1', 'builtin.v1.row', 0)],
      );
      materialize(release: 2, name: 'Bent-over row');
      final after = library.getPlan('plan-a')!;
      expect(after.updatedAtMs, plan.updatedAtMs);
      expect(after.exercises.single.exerciseUuid, 'builtin.v1.row');
      expect(after.exercises.single.targetSets, 3);
    });
  });
  group('syncCatalogDefinitions', () {
    CatalogDefinitionInput item(
      String id, {
      String mode = 'reps_load',
      List<String> primary = const ['quads'],
      List<String> secondary = const ['glutes'],
    }) => (
      id: id,
      name: 'Name of $id',
      muscleGroup: 'Legs',
      equipment: 'Barbell',
      category: 'Squat',
      mode: mode,
      primaryMuscles: primary,
      secondaryMuscles: secondary,
    );

    ExerciseDefinitionEntity stored(String id) => store
        .box<ExerciseDefinitionEntity>()
        .query(ExerciseDefinitionEntity_.uuid.equals(id))
        .build()
        .findFirst()!;

    test('a long catalogue name is clamped on a release update', () {
      library.ensureCatalogSeeded();
      final long = item('builtin.v1.squat');
      library.syncCatalogDefinitions([
        (
          id: long.id,
          name: 'n' * 400,
          muscleGroup: 'g' * 400,
          equipment: 'e' * 400,
          category: long.category,
          mode: long.mode,
          primaryMuscles: long.primaryMuscles,
          secondaryMuscles: long.secondaryMuscles,
        ),
      ], 9);
      final row = stored('builtin.v1.squat');
      expect(row.name.runes.length, 160);
      expect(row.muscleGroup.runes.length, 160);
      expect(row.equipment.runes.length, 160);
    });

    test('a blank catalogue name leaves the stored row alone', () {
      library.ensureCatalogSeeded();
      final before = stored('builtin.v1.squat').name;
      final blank = item('builtin.v1.squat');
      library.syncCatalogDefinitions([
        (
          id: blank.id,
          name: '   ',
          muscleGroup: blank.muscleGroup,
          equipment: blank.equipment,
          category: blank.category,
          mode: blank.mode,
          primaryMuscles: blank.primaryMuscles,
          secondaryMuscles: blank.secondaryMuscles,
        ),
      ], 9);
      expect(stored('builtin.v1.squat').name, before);
    });

    test('updates seeded rows only', () {
      library.ensureCatalogSeeded();
      final count = library.syncCatalogDefinitions([
        item('builtin.v1.squat'),
        item('builtin.v1.not-local'),
      ], 1);
      expect(count, 1);
      expect(stored('builtin.v1.squat').primaryMuscles, ['quads']);
      expect(stored('builtin.v1.squat').secondaryMuscles, ['glutes']);
      expect(library.listExercises(), hasLength(18), reason: 'no inserts');
    });

    test('ignores custom rows even when the id looks like a catalogue id', () {
      store.box<ExerciseDefinitionEntity>().put(
        ExerciseDefinitionEntity(
          uuid: 'builtin.v1.mine',
          name: 'Mine',
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      store.box<ExerciseDefinitionEntity>().put(
        ExerciseDefinitionEntity(
          uuid: 'custom-1',
          name: 'Custom',
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      final count = library.syncCatalogDefinitions([
        item('builtin.v1.mine'),
        item('custom-1'),
      ], 1);
      expect(count, 0);
      expect(stored('builtin.v1.mine').primaryMuscles, isEmpty);
      expect(stored('builtin.v1.mine').name, 'Mine');
      expect(stored('custom-1').primaryMuscles, isEmpty);
    });

    test('skips a row whose mode differs and changes no mode', () {
      library.ensureCatalogSeeded();
      final count = library.syncCatalogDefinitions([
        item('builtin.v1.squat', mode: 'duration'),
      ], 2);
      expect(count, 0);
      expect(stored('builtin.v1.squat').inputMode, 'reps_load');
      expect(stored('builtin.v1.squat').primaryMuscles, isEmpty);
      expect(stored('builtin.v1.squat').catalogVersion, 1);
    });

    test('is idempotent', () {
      library.ensureCatalogSeeded();
      final items = [item('builtin.v1.squat'), item('builtin.v1.deadlift')];
      expect(library.syncCatalogDefinitions(items, 1), 2);
      final before = stored('builtin.v1.squat').updatedAtMs;
      expect(library.syncCatalogDefinitions(items, 1), 0);
      expect(stored('builtin.v1.squat').updatedAtMs, before);
    });

    test('invalid muscles update display fields but store empty lists', () {
      library.ensureCatalogSeeded();
      final count = library.syncCatalogDefinitions([
        item('builtin.v1.squat', primary: const ['wings']),
      ], 2);
      expect(count, 1, reason: 'newer release still refreshes the row');
      expect(stored('builtin.v1.squat').primaryMuscles, isEmpty);
      expect(stored('builtin.v1.squat').secondaryMuscles, isEmpty);
      expect(
        library.syncCatalogDefinitions([
          item('builtin.v1.deadlift', primary: const ['wings']),
        ], 1),
        0,
        reason: 'same release, nothing valid to fill',
      );
    });

    test('items without muscles never write', () {
      library.ensureCatalogSeeded();
      expect(
        library.syncCatalogDefinitions([
          item('builtin.v1.squat', primary: const [], secondary: const []),
        ], 1),
        0,
      );
    });

    test('a newer release refreshes display fields and muscles', () {
      library.ensureCatalogSeeded();
      library.syncCatalogDefinitions([item('builtin.v1.squat')], 1);
      expect(
        library.syncCatalogDefinitions([
          item(
            'builtin.v1.squat',
            primary: const ['glutes'],
            secondary: const [],
          ),
        ], 2),
        1,
      );
      final row = stored('builtin.v1.squat');
      expect(row.primaryMuscles, ['glutes']);
      expect(row.name, 'Name of builtin.v1.squat');
      expect(row.catalogVersion, 2);
    });
  });

  group('timed plan rows', () {
    PlanExerciseRecord row(String exerciseId, {int? seconds, int? reps}) =>
        PlanExerciseRecord(
          uuid: 'item-a',
          exerciseUuid: exerciseId,
          position: 0,
          targetSets: 3,
          targetRepsMin: reps,
          targetRepsMax: reps,
          targetDurationSeconds: seconds,
        );

    test('a plank row targeting seconds saves', () {
      library.ensureCatalogSeeded();
      final plan = library.savePlan(
        uuid: 'plan-a',
        name: 'Core',
        description: '',
        exercises: [row('builtin.v1.plank', seconds: 45)],
      );
      expect(plan.exercises.single.targetDurationSeconds, 45);
      expect(
        library.getPlan('plan-a')!.exercises.single.targetDurationSeconds,
        45,
      );
    });

    test('a plank row with reps targets throws and writes nothing', () {
      library.ensureCatalogSeeded();
      expect(
        () => library.savePlan(
          uuid: 'plan-a',
          name: 'Core',
          description: '',
          exercises: [row('builtin.v1.plank', reps: 8)],
        ),
        throwsArgumentError,
      );
      expect(library.getPlan('plan-a'), isNull);
    });

    void custom(String uuid, String mode) => library.saveCustomExercise(
      uuid: uuid,
      name: 'Custom $uuid',
      primaryMuscles: ['forearms'],
      equipment: 'Dumbbell',
      mode: mode,
    );

    test('a weighted hold row targets seconds, never reps', () {
      library.ensureCatalogSeeded();
      custom('custom-hold', 'duration_load');
      expect(
        () => library.savePlan(
          uuid: 'plan-a',
          name: 'Holds',
          description: '',
          exercises: [row('custom-hold', reps: 8)],
        ),
        throwsArgumentError,
      );
      final plan = library.savePlan(
        uuid: 'plan-a',
        name: 'Holds',
        description: '',
        exercises: [row('custom-hold', seconds: 30)],
      );
      expect(plan.exercises.single.targetDurationSeconds, 30);
    });

    test('a carry row carries sets and rest only', () {
      library.ensureCatalogSeeded();
      custom('custom-carry', 'distance_load');
      for (final bad in [
        row('custom-carry', reps: 8),
        row('custom-carry', seconds: 30),
      ]) {
        expect(
          () => library.savePlan(
            uuid: 'plan-a',
            name: 'Carries',
            description: '',
            exercises: [bad],
          ),
          throwsArgumentError,
        );
      }
      expect(library.getPlan('plan-a'), isNull);
      final plan = library.savePlan(
        uuid: 'plan-a',
        name: 'Carries',
        description: '',
        exercises: [row('custom-carry')],
      );
      expect(plan.exercises.single.targetSets, 3);
      expect(plan.exercises.single.targetDurationSeconds, isNull);
      expect(plan.exercises.single.targetRepsMin, isNull);
    });

    test('a squat row with seconds throws', () {
      library.ensureCatalogSeeded();
      expect(
        () => library.savePlan(
          uuid: 'plan-a',
          name: 'Legs',
          description: '',
          exercises: [row('builtin.v1.squat', seconds: 45)],
        ),
        throwsArgumentError,
      );
      expect(library.getPlan('plan-a'), isNull);
    });
  });
}
