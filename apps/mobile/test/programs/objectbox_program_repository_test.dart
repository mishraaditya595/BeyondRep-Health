import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/data/program_sync_entities.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/objectbox.g.dart';

class _CountingIds implements UuidFactory {
  var next = 0;
  @override
  String newId() =>
      '00000000-0000-4000-8000-${(next++).toRadixString(16).padLeft(12, '0')}';
}

CatalogDefinitionInput def(String id, {String mode = 'reps_load'}) => (
  id: id,
  name: 'Name of $id',
  muscleGroup: 'Chest',
  equipment: 'Barbell',
  category: 'push_horizontal',
  mode: mode,
  primaryMuscles: const ['chest'],
  secondaryMuscles: const ['triceps'],
);

TemplateRowInput row(String id, {String mode = 'reps_load'}) => (
  exercise: def(id, mode: mode),
  sets: 3,
  repsMin: mode == 'reps_load' ? 6 : null,
  repsMax: mode == 'reps_load' ? 8 : null,
  durationSeconds: mode == 'duration' || mode == 'duration_load' ? 45 : null,
  restSeconds: 150,
  note: 'Slow',
);

CatalogProgram catalogProgram(String id, List<String> workouts) =>
    CatalogProgram(
      id: id,
      name: 'Synthetic split',
      description: 'Synthetic description.',
      goals: const ['general'],
      level: 'beginner',
      daysPerWeek: 3,
      estimatedMinutes: 45,
      equipment: const ['barbell'],
      workouts: workouts,
    );

const _a = '00000000-0000-4000-8000-0000000000a1';
const _b = '00000000-0000-4000-8000-0000000000b1';

void main() {
  late Directory directory;
  late Store store;
  late ObjectBoxWorkoutLibraryRepository library;
  late ObjectBoxProgramRepository programs;

  final workouts = <String>['tpl.a', 'tpl.b'];
  final today = DateTime(2026, 11, 25);

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-programs-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    library = ObjectBoxWorkoutLibraryRepository(store);
    programs = ObjectBoxProgramRepository(store, uuidFactory: _CountingIds());
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  TrainingProgramRecord import(
    String request, {
    List<String>? ids,
    bool makeActive = false,
    int release = 4,
  }) => programs.importProgram(
    requestUuid: request,
    program: catalogProgram('prog.synthetic', ids ?? workouts),
    templateRows: {
      'tpl.a': [
        row('builtin.v1.synthetic-press'),
        row('builtin.v1.synthetic-plank', mode: 'duration'),
      ],
      'tpl.b': [row('builtin.v1.synthetic-row')],
    },
    templateNames: const {'tpl.a': 'Day A', 'tpl.b': 'Day B'},
    templateDescriptions: const {'tpl.a': 'About day A.'},
    release: release,
    makeActive: makeActive,
    localToday: today,
  );

  int count<T>() => store.box<T>().count();

  group('importProgram', () {
    test('one plan per template, in catalogue order', () {
      final p = import('prog-1');
      expect(p.uuid, 'prog-1');
      expect(p.routine, hasLength(2));
      expect(p.routine.toSet(), hasLength(2));
      expect(
        [for (final w in programs.programPlans('prog-1')) w.name],
        ['Day A', 'Day B'],
      );
      expect(count<WorkoutPlanEntity>(), 2);
      expect(count<ProgramDayEntity>(), 2);
      expect(store.box<ProgramDayEntity>().getAll().map((d) => d.dayIndex), [
        0,
        1,
      ]);
      expect(p.sourceId, 'prog.synthetic');
      expect(p.sourceRelease, 4);
      expect(p.isActive, isFalse);
      expect(
        store.box<TrainingProgramEntity>().getAll().single.routineVersion,
        1,
      );
    });

    test('plan rows carry targets, rest and program ownership', () {
      final p = import('prog-1');
      final plan = library.getPlan(p.routine[0])!;
      expect(plan.name, 'Day A');
      expect(plan.programUuid, 'prog-1');
      expect(plan.exercises, hasLength(2));
      final first = plan.exercises[0];
      expect(
        [first.targetSets, first.targetRepsMin, first.targetRepsMax],
        [3, 6, 8],
      );
      expect(first.restSeconds, 150);
      expect(first.notes, 'Slow');
      expect(plan.exercises[1].targetDurationSeconds, 45);
      expect(
        library.listExercises().map((e) => e.uuid),
        containsAll([
          'builtin.v1.synthetic-press',
          'builtin.v1.synthetic-plank',
          'builtin.v1.synthetic-row',
        ]),
      );
    });

    test('replay returns the same program; a new request gets (2)', () {
      final first = import('prog-1');
      final again = import('prog-1');
      expect(again.uuid, first.uuid);
      expect(count<TrainingProgramEntity>(), 1);
      expect(count<WorkoutPlanEntity>(), 2);
      final second = import('prog-2');
      expect(second.name, 'Synthetic split (2)');
      expect(count<TrainingProgramEntity>(), 2);
      expect(count<WorkoutPlanEntity>(), 4);
    });

    for (final step in ['exercises', 'plans', 'rows', 'program', 'days']) {
      test('a failure after "$step" leaves nothing behind', () {
        programs.debugImportHook = (s) {
          if (s == step) throw StateError('boom');
        };
        expect(() => import('prog-1', makeActive: true), throwsStateError);
        expect(count<TrainingProgramEntity>(), 0);
        expect(count<ProgramDayEntity>(), 0);
        expect(count<WorkoutPlanEntity>(), 0);
        expect(count<PlanExerciseEntity>(), 0);
        expect(count<ExerciseDefinitionEntity>(), 0);
        programs.debugImportHook = null;
        expect(import('prog-1').uuid, 'prog-1');
      });
    }

    test('a program naming a template without rows writes nothing', () {
      expect(() => import('prog-1', ids: ['tpl.zzz']), throwsArgumentError);
      expect(count<WorkoutPlanEntity>(), 0);
      expect(count<ExerciseDefinitionEntity>(), 0);
    });

    test('makeActive sets the activation date', () {
      final p = import('prog-1', makeActive: true);
      expect(p.isActive, isTrue);
      expect(programs.activeProgram()?.uuid, 'prog-1');
    });
  });

  group('activation', () {
    test('activating B deactivates A in the same call', () {
      import('a', makeActive: true);
      import('b', makeActive: true);
      expect(programs.activeProgram()?.uuid, 'b');
      expect(
        store.box<TrainingProgramEntity>().getAll().where((p) => p.isActive),
        hasLength(1),
      );
      programs.setActive('a', true, DateTime(2026, 11, 27));
      expect(programs.activeProgram()!.uuid, 'a');
      programs.setActive('a', false, today);
      expect(programs.activeProgram(), isNull);
    });

    test('an archived program cannot be activated', () {
      import('a');
      programs.archiveProgram('a', 5);
      expect(() => programs.setActive('a', true, today), throwsStateError);
    });
  });

  group('routine edits', () {
    PlanExerciseRecord item(String exercise) => PlanExerciseRecord(
      uuid: 'edit-row-$exercise',
      exerciseUuid: exercise,
      position: 0,
      targetSets: 3,
      targetRepsMin: 6,
      targetRepsMax: 8,
      restSeconds: 90,
    );

    DraftWorkoutSource draft(String name) => DraftWorkoutSource(
      name: name,
      description: '',
      rows: [item('builtin.v1.synthetic-press')],
    );

    setUp(() {
      final e = def('builtin.v1.synthetic-press');
      library.materializeCatalogExercise(
        id: e.id,
        name: e.name,
        muscleGroup: e.muscleGroup,
        equipment: e.equipment,
        category: e.category,
        mode: e.mode,
        release: 4,
        primaryMuscles: e.primaryMuscles,
        secondaryMuscles: e.secondaryMuscles,
      );
    });

    int outboxCount() => store.box<ProgramSyncOutboxEntity>().count();

    test('addWorkout appends and the 31st throws', () {
      final p = import(_a);
      final added = programs.addWorkout(
        p.uuid,
        draft('Legs'),
        requestUuid: 'add-1',
      );
      expect(programs.getProgram(_a)!.routine.last, added);
      expect(programs.getProgram(_a)!.routine, hasLength(3));
      for (var i = 0; i < 27; i++) {
        programs.addWorkout(p.uuid, draft('W$i'), requestUuid: 'n-$i');
      }
      expect(programs.getProgram(_a)!.routine, hasLength(30));
      expect(
        () => programs.addWorkout(p.uuid, draft('Over'), requestUuid: 'over'),
        throwsA(isA<ProgramWorkoutLimit>()),
      );
      expect(programs.getProgram(_a)!.routine, hasLength(30));
    });

    test('a repeated requestUuid changes nothing', () {
      final p = import(_a);
      final first = programs.addWorkout(
        p.uuid,
        draft('Legs'),
        requestUuid: 'add-1',
      );
      final entries = outboxCount();
      final again = programs.addWorkout(
        p.uuid,
        draft('Legs'),
        requestUuid: 'add-1',
      );
      expect(again, first);
      expect(programs.getProgram(_a)!.routine, hasLength(3));
      expect(outboxCount(), entries);
    });

    test('moveWorkout 2 to 0 reorders and queues one entry', () {
      final p = import(_a);
      final c = programs.addWorkout(
        p.uuid,
        draft('C'),
        requestUuid: '00000000-0000-4000-8000-0000000000c1',
      );
      final before = programs.getProgram(_a)!.routine;
      programs.moveWorkout(_a, 2, 0);
      expect(programs.getProgram(_a)!.routine, [c, before[0], before[1]]);
      expect(
        store.box<ProgramDayEntity>().getAll().map((d) => d.dayIndex).toSet(),
        {0, 1, 2},
      );
      expect(
        store.box<ProgramSyncOutboxEntity>().getAll().where(
          (e) => e.state == 'pending',
        ),
        hasLength(1),
      );
      expect(() => programs.moveWorkout(_a, 3, 0), throwsArgumentError);
    });

    test('removeWorkout archives the plan and queues one entry', () {
      final p = import(_a);
      final gone = p.routine[0];
      programs.removeWorkout(_a, gone);
      expect(programs.getProgram(_a)!.routine, [p.routine[1]]);
      expect(
        store
            .box<WorkoutPlanEntity>()
            .getAll()
            .firstWhere((e) => e.uuid == gone)
            .archivedAtMs,
        isNotNull,
      );
      expect(programs.programPlans(_a).map((e) => e.uuid), [p.routine[1]]);
      expect(() => programs.removeWorkout(_a, gone), throwsArgumentError);
      expect(
        store.box<ProgramSyncOutboxEntity>().getAll().where(
          (e) => e.state == 'pending',
        ),
        hasLength(1),
      );
    });

    test('replaceWorkout swaps the slot and archives the old workout', () {
      final p = import(_a);
      // A program-owned plan the routine does not list yet.
      library.savePlan(
        uuid: 'spare',
        name: 'Spare',
        description: '',
        exercises: const [],
      );
      final spare = store.box<WorkoutPlanEntity>().getAll().firstWhere(
        (e) => e.uuid == 'spare',
      )..programUuid = _a;
      store.box<WorkoutPlanEntity>().put(spare);
      final old = p.routine[0];
      programs.replaceWorkout(_a, 0, 'spare');
      expect(programs.getProgram(_a)!.routine, ['spare', p.routine[1]]);
      expect(
        store
            .box<WorkoutPlanEntity>()
            .getAll()
            .firstWhere((e) => e.uuid == old)
            .archivedAtMs,
        isNotNull,
      );
    });

    test('replaceWorkout refuses a plan already in the routine or foreign', () {
      final p = import(_a);
      expect(
        () => programs.replaceWorkout(_a, 0, p.routine[1]),
        throwsArgumentError,
      );
      library.savePlan(
        uuid: 'own',
        name: 'Mine',
        description: '',
        exercises: const [],
      );
      expect(() => programs.replaceWorkout(_a, 0, 'own'), throwsArgumentError);
      expect(() => programs.replaceWorkout(_a, 5, 'own'), throwsArgumentError);
      expect(programs.getProgram(_a)!.routine, p.routine);
    });

    test('programPlans lists the routine in order, never an archived one', () {
      final p = import(_a);
      programs.moveWorkout(_a, 1, 0);
      expect(programs.programPlans(_a).map((e) => e.name), ['Day B', 'Day A']);
      programs.removeWorkout(_a, p.routine[0]);
      expect(programs.programPlans(_a).map((e) => e.name), ['Day B']);
      import(_b);
      expect(programs.programPlans(_a), hasLength(1));
      programs.archiveProgram(_a, 5);
      expect(programs.programPlans(_a), isEmpty);
    });

    test('programPlans lists only the routine, never a stray owned plan', () {
      final p = import(_a);
      store.box<WorkoutPlanEntity>().put(
        WorkoutPlanEntity(
          uuid: 'stray-plan',
          name: 'Stray',
          createdAtMs: 1,
          updatedAtMs: 1,
          programUuid: _a,
        ),
      );
      expect(programs.programPlans(_a).map((e) => e.uuid), p.routine);
    });

    test('a program may become empty', () {
      final p = import(_a);
      for (final plan in p.routine) {
        programs.removeWorkout(_a, plan);
      }
      expect(programs.getProgram(_a)!.routine, isEmpty);
    });
  });

  group('archive', () {
    test('archives program and plans, leaves sessions alone', () {
      final p = import('a', makeActive: true);
      store.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: 's1',
          name: 'Day A',
          planUuid: p.routine[0],
          startedAtMs: 1,
          originalOffsetMinutes: 0,
          updatedAtMs: 1,
          programUuid: 'a',
          programDayLocalDate: '2026-11-25',
        ),
      );
      programs.archiveProgram('a', 99);
      final archived = store.box<TrainingProgramEntity>().getAll().single;
      expect(archived.archivedAtMs, 99);
      expect(archived.isActive, isFalse);
      expect(
        store.box<WorkoutPlanEntity>().getAll().map((e) => e.archivedAtMs),
        everyElement(99),
      );
      final session = store.box<WorkoutSessionEntity>().getAll().single;
      expect(session.programUuid, 'a');
      expect(session.programDayLocalDate, '2026-11-25');
      expect(session.status, 'inProgress');
      expect(programs.activeProgram(), isNull);
    });

    test('watchPrograms excludes archived programs', () async {
      import('a');
      import('b');
      programs.archiveProgram('a', 1);
      final list = await programs.watchPrograms().first;
      expect(list.map((p) => p.uuid), ['b']);
    });
  });

  group('plans', () {
    test('Your plans excludes program plans; editing keeps programUuid', () {
      final p = import('a');
      library.savePlan(
        uuid: 'own',
        name: 'Mine',
        description: '',
        exercises: const [],
      );
      expect(library.listPlans().map((e) => e.uuid), ['own']);
      final plan = library.getPlan(p.routine[0])!;
      final saved = library.savePlan(
        uuid: plan.uuid,
        name: 'Renamed',
        description: plan.description,
        exercises: plan.exercises,
        expectedUpdatedAtMs: plan.updatedAtMs,
      );
      expect(saved.programUuid, 'a');
      expect(library.getPlan(plan.uuid)!.programUuid, 'a');
      expect(library.listPlans().map((e) => e.uuid), ['own']);
    });

    test('program plans carry the template description', () {
      final p = import('a');
      expect(library.getPlan(p.routine[0])!.description, 'About day A.');
      expect(library.getPlan(p.routine[1])!.description, '');
    });

    test('a catalogue sync to a newer release leaves imported plans', () {
      final p = import('a');
      final before = library.getPlan(p.routine[0])!;
      library.syncCatalogDefinitions([def('builtin.v1.synthetic-press')], 5);
      final after = library.getPlan(before.uuid)!;
      expect(after.updatedAtMs, before.updatedAtMs);
      expect(
        after.exercises.map(
          (e) => [e.targetSets, e.targetRepsMax, e.restSeconds],
        ),
        before.exercises.map(
          (e) => [e.targetSets, e.targetRepsMax, e.restSeconds],
        ),
      );
      expect(count<TrainingProgramEntity>(), 1);
    });
  });

  group('createProgram and addWorkout', () {
    PlanExerciseRecord item(String exercise, int position, {int sets = 3}) =>
        PlanExerciseRecord(
          uuid: 'draft-row-$exercise-$position',
          exerciseUuid: exercise,
          position: position,
          targetSets: sets,
          targetRepsMin: 6,
          targetRepsMax: 8,
          restSeconds: 90,
          notes: ' Slow ',
        );

    DraftWorkoutSource draft(String name, {List<String>? exercises}) {
      final ids = exercises ?? ['builtin.v1.synthetic-press'];
      return DraftWorkoutSource(
        name: name,
        description: 'About $name.',
        rows: [for (var i = 0; i < ids.length; i++) item(ids[i], i)],
      );
    }

    setUp(() {
      for (final id in [
        'builtin.v1.synthetic-press',
        'builtin.v1.synthetic-row',
      ]) {
        final e = def(id);
        library.materializeCatalogExercise(
          id: e.id,
          name: e.name,
          muscleGroup: e.muscleGroup,
          equipment: e.equipment,
          category: e.category,
          mode: e.mode,
          release: 4,
          primaryMuscles: e.primaryMuscles,
          secondaryMuscles: e.secondaryMuscles,
        );
      }
    });

    TrainingProgramRecord create(
      String request, {
      String name = 'My split',
      String description = 'Mine.',
      List<ProgramWorkoutSource>? workouts,
      bool makeActive = false,
    }) => programs.createProgram(
      requestUuid: request,
      name: name,
      description: description,
      workouts: workouts ?? [draft('Push'), draft('Pull')],
      makeActive: makeActive,
      localToday: today,
    );

    test('createProgram builds the routine and owned workouts', () {
      final before = library.listPlans().length;
      final p = create('c-1');
      expect(p.sourceId, customProgramSourceId);
      expect(p.sourceRelease, 0);
      expect(p.routine, hasLength(2));
      expect(p.routine[0], isNot(p.routine[1]));
      final owned = programs.programPlans(p.uuid);
      expect(owned, hasLength(2));
      expect(owned.map((o) => o.programUuid), everyElement('c-1'));
      expect(owned.map((o) => o.name), ['Push', 'Pull']);
      expect(owned.first.exercises.single.notes, 'Slow');
      expect(library.listPlans(), hasLength(before));
    });

    test('createProgram repeat returns the same program', () {
      final first = create('c-1');
      final again = create('c-1');
      expect(again.uuid, first.uuid);
      expect(programs.listPrograms(), hasLength(1));
      expect(count<WorkoutPlanEntity>(), 2);
    });

    test('createProgram with no workouts is allowed', () {
      final p = create('c-0', workouts: const []);
      expect(p.routine, isEmpty);
      expect(count<ProgramDayEntity>(), 0);
      expect(count<ProgramSyncOutboxEntity>(), 1);
    });

    test('createProgram rejects a bad name and writes nothing', () {
      for (final run in <Object Function()>[
        () => create('x', name: '   '),
        () => create('x', name: 'a' * 101),
      ]) {
        expect(run, throwsArgumentError);
      }
      expect(programs.listPrograms(), isEmpty);
      expect(count<WorkoutPlanEntity>(), 0);
    });

    test(
      'createProgram with makeActive deactivates the old active program',
      () {
        import('old', makeActive: true);
        final p = create('c-1', makeActive: true);
        expect(programs.activeProgram()?.uuid, p.uuid);
        expect(programs.getProgram('old')!.isActive, isFalse);
      },
    );

    test('createProgram from a template materializes its exercises', () {
      final p = create(
        'c-1',
        workouts: [
          TemplateWorkoutSource(
            name: 'Template day',
            description: 'From the catalogue.',
            rows: [row('builtin.v1.synthetic-fly')],
            release: 4,
          ),
        ],
      );
      final plan = programs.programPlans(p.uuid).single;
      expect(plan.name, 'Template day');
      expect(plan.exercises.single.exerciseUuid, 'builtin.v1.synthetic-fly');
      expect(
        library.listExercises().map((e) => e.uuid),
        contains('builtin.v1.synthetic-fly'),
      );
    });

    test('template rows fit the weighted hold and carry measures', () {
      final p = create(
        'c-1',
        workouts: [
          TemplateWorkoutSource(
            name: 'Strongman day',
            description: '',
            rows: [
              row('builtin.v1.synthetic-hold', mode: 'duration_load'),
              row('builtin.v1.synthetic-carry', mode: 'distance_load'),
            ],
            release: 8,
          ),
        ],
      );
      final rows = programs.programPlans(p.uuid).single.exercises;
      expect(rows.map((r) => r.targetDurationSeconds), [45, null]);
      expect(rows.map((r) => r.targetRepsMin), [null, null]);
    });

    test('a template carry row with seconds or reps is refused', () {
      final timed = row('builtin.v1.synthetic-carry', mode: 'distance_load');
      for (final bad in <TemplateRowInput>[
        (
          exercise: timed.exercise,
          sets: 3,
          repsMin: null,
          repsMax: null,
          durationSeconds: 30,
          restSeconds: 90,
          note: '',
        ),
        (
          exercise: timed.exercise,
          sets: 3,
          repsMin: 8,
          repsMax: 8,
          durationSeconds: null,
          restSeconds: 90,
          note: '',
        ),
      ]) {
        expect(
          () => create(
            'c-bad',
            workouts: [
              TemplateWorkoutSource(
                name: 'Bad',
                description: '',
                rows: [bad],
                release: 8,
              ),
            ],
          ),
          throwsArgumentError,
        );
      }
    });

    test('createProgram unique name adds (2)', () {
      create('c-1');
      final second = create('c-2');
      expect(second.name, 'My split (2)');
    });

    test(
      'CopyWorkoutSource copies rows with new row UUIDs and leaves source',
      () {
        final source = import('src');
        final sourcePlan = programs.programPlans(source.uuid).first;
        final p = create('c-1', workouts: [CopyWorkoutSource(sourcePlan.uuid)]);
        final copy = programs.programPlans(p.uuid).single;
        expect(copy.uuid, isNot(sourcePlan.uuid));
        expect(copy.name, sourcePlan.name);
        expect(copy.programUuid, p.uuid);
        expect(copy.exercises.length, sourcePlan.exercises.length);
        expect(
          copy.exercises
              .map((e) => e.uuid)
              .toSet()
              .intersection(sourcePlan.exercises.map((e) => e.uuid).toSet()),
          isEmpty,
        );
        expect(library.getPlan(sourcePlan.uuid)!.programUuid, source.uuid);
        expect(
          library.getPlan(sourcePlan.uuid)!.updatedAtMs,
          sourcePlan.updatedAtMs,
        );
      },
    );

    test('CopyWorkoutSource of a missing plan throws and writes nothing', () {
      expect(
        () => create('c-1', workouts: [const CopyWorkoutSource('nope')]),
        throwsArgumentError,
      );
      expect(programs.listPrograms(), isEmpty);
    });

    group('copying a saved workout', () {
      void materialize(String id, String mode) {
        final e = def(id, mode: mode);
        library.materializeCatalogExercise(
          id: e.id,
          name: e.name,
          muscleGroup: e.muscleGroup,
          equipment: e.equipment,
          category: e.category,
          mode: e.mode,
          release: 4,
          primaryMuscles: e.primaryMuscles,
          secondaryMuscles: e.secondaryMuscles,
        );
      }

      void saved(
        String uuid,
        String exercise, {
        int? reps,
        int? seconds,
        int sets = 3,
      }) {
        store.box<WorkoutPlanEntity>().put(
          WorkoutPlanEntity(
            uuid: uuid,
            name: 'Saved $uuid',
            description: '',
            createdAtMs: 0,
            updatedAtMs: 0,
          ),
        );
        store.box<PlanExerciseEntity>().put(
          PlanExerciseEntity(
            uuid: '$uuid-row',
            planUuid: uuid,
            exerciseUuid: exercise,
            position: 0,
            targetSets: sets,
            targetRepsMin: reps,
            targetRepsMax: reps,
            targetDurationSeconds: seconds,
          ),
        );
      }

      test('a legacy timed row with rep targets becomes 30 seconds', () {
        materialize('builtin.v1.synthetic-plank', 'duration');
        saved('legacy', 'builtin.v1.synthetic-plank', reps: 10);
        final p = create('c-1');
        final copy = programs.addWorkout(
          p.uuid,
          const CopyWorkoutSource('legacy'),
          requestUuid: 'copy-1',
        );
        final row = programs
            .programPlans(p.uuid)
            .firstWhere((w) => w.uuid == copy)
            .exercises
            .single;
        expect(row.targetDurationSeconds, 30);
        expect(row.targetRepsMin, isNull);
        expect(row.targetRepsMax, isNull);
      });

      test('a rep exercise with a seconds target is refused', () {
        saved('bad', 'builtin.v1.synthetic-press', seconds: 30);
        final p = create('c-1');
        expect(
          () => programs.addWorkout(
            p.uuid,
            const CopyWorkoutSource('bad'),
            requestUuid: 'copy-1',
          ),
          throwsArgumentError,
        );
        expect(programs.getProgram(p.uuid)!.routine, hasLength(2));
      });

      test('a weighted hold row keeps its seconds; a carry row its sets', () {
        materialize('builtin.v1.synthetic-hold', 'duration_load');
        materialize('builtin.v1.synthetic-carry', 'distance_load');
        saved('hold', 'builtin.v1.synthetic-hold', seconds: 40);
        saved('carry', 'builtin.v1.synthetic-carry', sets: 4);
        final p = create('c-1');
        final hold = programs.addWorkout(
          p.uuid,
          const CopyWorkoutSource('hold'),
          requestUuid: 'copy-1',
        );
        final carry = programs.addWorkout(
          p.uuid,
          const CopyWorkoutSource('carry'),
          requestUuid: 'copy-2',
        );
        final plans = programs.programPlans(p.uuid);
        final holdRow = plans
            .firstWhere((w) => w.uuid == hold)
            .exercises
            .single;
        final carryRow = plans
            .firstWhere((w) => w.uuid == carry)
            .exercises
            .single;
        expect(holdRow.targetDurationSeconds, 40);
        expect(carryRow.targetSets, 4);
        expect(carryRow.targetDurationSeconds, isNull);
        expect(carryRow.targetRepsMin, isNull);
      });

      test('a carry row with a seconds or reps target is refused', () {
        materialize('builtin.v1.synthetic-carry', 'distance_load');
        saved('timed-carry', 'builtin.v1.synthetic-carry', seconds: 30);
        saved('rep-carry', 'builtin.v1.synthetic-carry', reps: 8);
        final p = create('c-1');
        for (final source in ['timed-carry', 'rep-carry']) {
          expect(
            () => programs.addWorkout(
              p.uuid,
              CopyWorkoutSource(source),
              requestUuid: 'copy-$source',
            ),
            throwsArgumentError,
            reason: source,
          );
        }
        expect(programs.getProgram(p.uuid)!.routine, hasLength(2));
      });

      test('a row whose exercise is missing is refused', () {
        saved('gone', 'builtin.v1.no-such-exercise');
        final p = create('c-1');
        expect(
          () => programs.addWorkout(
            p.uuid,
            const CopyWorkoutSource('gone'),
            requestUuid: 'copy-1',
          ),
          throwsStateError,
        );
      });

      test('an invalid row is refused by validate', () {
        saved('zero', 'builtin.v1.synthetic-press', reps: 8, sets: 0);
        final p = create('c-1');
        expect(
          () => programs.addWorkout(
            p.uuid,
            const CopyWorkoutSource('zero'),
            requestUuid: 'copy-1',
          ),
          throwsArgumentError,
        );
      });
    });

    test('a failed add leaves the routine as it was', () {
      final p = create('c-1');
      expect(
        () => programs.addWorkout(
          p.uuid,
          DraftWorkoutSource(name: '', description: '', rows: const []),
          requestUuid: 'bad',
        ),
        throwsArgumentError,
      );
      expect(programs.getProgram(p.uuid)!.routine, hasLength(2));
      expect(programs.programPlans(p.uuid), hasLength(2));
    });

    test('createProgram with 31 workouts throws ProgramWorkoutLimit', () {
      expect(
        () => create(
          'c-1',
          workouts: [for (var i = 0; i < 31; i++) draft('W$i')],
        ),
        throwsA(isA<ProgramWorkoutLimit>()),
      );
      expect(programs.listPrograms(), isEmpty);
    });

    test('updateDetails trims and renames; empty name throws', () {
      final p = create('c-1');
      programs.updateDetails(
        p.uuid,
        name: '  Renamed  ',
        description: ' New. ',
      );
      final after = programs.getProgram(p.uuid)!;
      expect(after.name, 'Renamed');
      expect(after.description, 'New.');
      expect(
        () => programs.updateDetails(p.uuid, name: ' ', description: ''),
        throwsArgumentError,
      );
      expect(programs.getProgram(p.uuid)!.name, 'Renamed');
    });

    test('updateDetails never duplicates another live program name', () {
      final a = create('c-1', name: 'Alpha');
      final b = create('c-2', name: 'Beta');
      programs.updateDetails(b.uuid, name: ' alpha ', description: '');
      expect(programs.getProgram(b.uuid)!.name, 'alpha (2)');
      // Keeping its own name (even in other case) is not a clash.
      programs.updateDetails(a.uuid, name: 'ALPHA', description: '');
      expect(programs.getProgram(a.uuid)!.name, 'ALPHA');
    });

    for (final step in ['exercises', 'plans', 'rows', 'program', 'days']) {
      test('a throw after "$step" during create leaves nothing', () {
        programs.debugImportHook = (s) {
          if (s == step) throw StateError('boom');
        };
        expect(
          () => create(
            'c-1',
            makeActive: true,
            workouts: [
              TemplateWorkoutSource(
                name: 'T',
                description: '',
                rows: [row('builtin.v1.synthetic-fly')],
                release: 4,
              ),
              draft('D'),
            ],
          ),
          throwsStateError,
        );
        expect(count<TrainingProgramEntity>(), 0);
        expect(count<ProgramDayEntity>(), 0);
        expect(count<WorkoutPlanEntity>(), 0);
        expect(count<PlanExerciseEntity>(), 0);
        expect(
          library.listExercises().map((e) => e.uuid),
          isNot(contains('builtin.v1.synthetic-fly')),
        );
      });
    }
  });

  group('saveRoutine', () {
    const prog = '00000000-0000-4000-8000-0000000000f1';
    const w1 = '00000000-0000-4000-8000-0000000000f2';
    const w2 = '00000000-0000-4000-8000-0000000000f3';
    const w3 = '00000000-0000-4000-8000-0000000000f4';

    setUp(() {
      for (final id in [
        'builtin.v1.synthetic-press',
        'builtin.v1.synthetic-row',
      ]) {
        final e = def(id);
        library.materializeCatalogExercise(
          id: e.id,
          name: e.name,
          muscleGroup: e.muscleGroup,
          equipment: e.equipment,
          category: e.category,
          mode: e.mode,
          release: 4,
          primaryMuscles: e.primaryMuscles,
          secondaryMuscles: e.secondaryMuscles,
        );
      }
    });

    RoutineWorkoutDraft draft(
      String plan,
      String name, {
      List<String> exercises = const ['builtin.v1.synthetic-press'],
    }) => RoutineWorkoutDraft(
      planUuid: plan,
      name: name,
      description: 'About $name.',
      rows: [
        for (var i = 0; i < exercises.length; i++)
          PlanExerciseRecord(
            uuid: '00000000-0000-4000-9000-${plan.substring(25, 36)}$i',
            exerciseUuid: exercises[i],
            position: i,
            targetSets: 3,
            targetRepsMin: 8,
            targetRepsMax: 12,
            restSeconds: 90,
          ),
      ],
    );

    TrainingProgramRecord save({
      bool isNew = true,
      String name = 'Built here',
      List<RoutineWorkoutDraft>? workouts,
      int? expected,
    }) => programs.saveRoutine(
      programUuid: prog,
      isNew: isNew,
      name: name,
      description: 'Mine.',
      workouts: workouts ?? [draft(w1, 'Push'), draft(w2, 'Pull')],
      expectedUpdatedAtMs: expected,
      localToday: today,
    );

    int pendingEntries() => store
        .box<ProgramSyncOutboxEntity>()
        .getAll()
        .where((e) => e.state == 'pending')
        .length;

    test('creates program, workouts, order and one outbox entry', () {
      final p = save();
      expect(p.uuid, prog);
      expect(p.sourceId, customProgramSourceId);
      expect(p.routine, [w1, w2]);
      expect(programs.programPlans(prog).map((w) => w.name), ['Push', 'Pull']);
      expect(
        programs.programPlans(prog).first.exercises.single.targetRepsMax,
        12,
      );
      expect(programs.programPlans(prog).first.programUuid, prog);
      expect(pendingEntries(), 1);
      expect(
        store.box<TrainingProgramEntity>().getAll().single.routineVersion,
        1,
      );
      // A repeated create returns the same program and writes nothing.
      final again = save();
      expect(again.uuid, prog);
      expect(count<WorkoutPlanEntity>(), 2);
      expect(pendingEntries(), 1);
    });

    test('edit reorders, renames and archives a removed workout', () {
      final first = save();
      final edited = save(
        isNew: false,
        name: 'Renamed',
        expected: first.updatedAtMs,
        workouts: [draft(w3, 'Legs'), draft(w1, 'Push day')],
      );
      expect(edited.name, 'Renamed');
      expect(edited.routine, [w3, w1]);
      expect(programs.programPlans(prog).map((w) => w.name), [
        'Legs',
        'Push day',
      ]);
      final removed = store.box<WorkoutPlanEntity>().getAll().firstWhere(
        (e) => e.uuid == w2,
      );
      expect(removed.archivedAtMs, isNotNull);
      expect(pendingEntries(), 1, reason: 'one entry replaces the pending one');
      expect(
        store.box<ProgramDayEntity>().getAll().map((d) => d.dayIndex).toList()
          ..sort(),
        [0, 1],
      );
    });

    test(
      'stale expectedUpdatedAtMs throws ProgramChanged and writes nothing',
      () {
        final first = save();
        programs.updateDetails(
          prog,
          name: 'Changed elsewhere',
          description: '',
        );
        final before = store.box<ProgramSyncOutboxEntity>().getAll().length;
        expect(
          () => save(
            isNew: false,
            expected: first.updatedAtMs - 1,
            workouts: [draft(w1, 'Edited')],
          ),
          throwsA(isA<ProgramChanged>()),
        );
        expect(programs.getProgram(prog)!.name, 'Changed elsewhere');
        expect(programs.getProgram(prog)!.routine, [w1, w2]);
        expect(programs.programPlans(prog).map((w) => w.name), [
          'Push',
          'Pull',
        ]);
        expect(store.box<ProgramSyncOutboxEntity>().getAll().length, before);
      },
    );

    test('a new program becomes active only when none is active', () {
      final p = save();
      expect(p.isActive, isTrue);
      expect(programs.activeProgram()!.uuid, prog);
      final other = programs.saveRoutine(
        programUuid: '00000000-0000-4000-8000-0000000000f9',
        isNew: true,
        name: 'Second',
        description: '',
        workouts: [draft('00000000-0000-4000-8000-0000000000fa', 'X')],
        localToday: today,
      );
      expect(other.isActive, isFalse);
      expect(programs.activeProgram()!.uuid, prog);
    });

    test('a workout with no exercises is refused and nothing is written', () {
      expect(
        () => save(
          workouts: [
            draft(w1, 'Push'),
            draft(w2, 'Pull', exercises: []),
          ],
        ),
        throwsArgumentError,
      );
      expect(programs.getProgram(prog), isNull);
      expect(pendingEntries(), 0);
    });

    test('31 workouts throws, duplicates and an empty name are refused', () {
      expect(
        () => save(
          workouts: [
            for (var i = 0; i < 31; i++)
              draft(
                '00000000-0000-4000-8000-${(0x1000 + i).toRadixString(16).padLeft(12, '0')}',
                'W$i',
              ),
          ],
        ),
        throwsA(isA<ProgramWorkoutLimit>()),
      );
      expect(
        () => save(workouts: [draft(w1, 'A'), draft(w1, 'B')]),
        throwsArgumentError,
      );
      expect(() => save(name: '  '), throwsArgumentError);
      expect(count<TrainingProgramEntity>(), 0);
      expect(count<WorkoutPlanEntity>(), 0);
    });

    test('an empty routine can be saved', () {
      final p = save(workouts: const []);
      expect(p.routine, isEmpty);
    });

    test('crash inside the transaction leaves nothing', () {
      expect(
        () => save(
          workouts: [
            draft(w1, 'Push'),
            draft(w2, 'Pull', exercises: const ['builtin.v1.no-such-move']),
          ],
        ),
        throwsStateError,
      );
      expect(count<TrainingProgramEntity>(), 0);
      expect(count<WorkoutPlanEntity>(), 0);
      expect(count<PlanExerciseEntity>(), 0);
      expect(count<ProgramDayEntity>(), 0);
      expect(count<ProgramSyncOutboxEntity>(), 0);
    });

    test('a workout id that belongs to another program is refused', () {
      save();
      expect(
        () => programs.saveRoutine(
          programUuid: '00000000-0000-4000-8000-0000000000f8',
          isNew: true,
          name: 'Thief',
          description: '',
          workouts: [draft(w1, 'Stolen')],
          localToday: today,
        ),
        throwsArgumentError,
      );
      expect(programs.programPlans(prog).first.name, 'Push');
    });
  });
}
