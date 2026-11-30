import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';

class _Ids implements UuidFactory {
  var next = 0;
  @override
  String newId() =>
      '00000000-0000-4000-8000-${(next++).toString().padLeft(12, '0')}';
}

void main() {
  late Directory directory;
  late Store store;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutLibraryRepository library;
  late RepositoryWorkoutActions actions;
  var clock = DateTime(2026, 11, 25, 10);

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-start-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    engine = ObjectBoxLiveWorkoutEngine(store);
    library = ObjectBoxWorkoutLibraryRepository(store)..ensureCatalogSeeded();
    actions = RepositoryWorkoutActions(
      engine,
      ObjectBoxWorkoutRepository(store),
      library,
      _Ids(),
      programs: ObjectBoxProgramRepository(store, backup: false),
      clock: () => clock,
    );
    for (final (uuid, program) in [
      ('plan-a', 'prog-1'),
      ('plan-b', 'prog-1'),
      ('own', null),
    ]) {
      library.savePlan(
        uuid: uuid,
        name: uuid,
        description: '',
        exercises: const [],
      );
      final entity = store.box<WorkoutPlanEntity>().getAll().firstWhere(
        (p) => p.uuid == uuid,
      );
      entity.programUuid = program;
      store.box<WorkoutPlanEntity>().put(entity);
    }
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  /// Stores `prog-1` with the routine [plan-a, plan-b].
  void seedProgram({
    bool isActive = true,
    int? archivedAtMs,
    List<String> routine = const ['plan-a', 'plan-b'],
  }) {
    final programs = store.box<TrainingProgramEntity>();
    final days = store.box<ProgramDayEntity>();
    programs.removeAll();
    days.removeAll();
    programs.put(
      TrainingProgramEntity(
        uuid: 'prog-1',
        name: 'P',
        sourceId: 'prog.x',
        sourceRelease: 4,
        firstDayWeekday: 1,
        routineVersion: 1,
        isActive: isActive,
        createdAtMs: 0,
        updatedAtMs: 0,
        archivedAtMs: archivedAtMs,
      ),
    );
    for (var i = 0; i < routine.length; i++) {
      days.put(
        ProgramDayEntity(
          uuid: 'd$i',
          programUuid: 'prog-1',
          dayIndex: i,
          planUuid: routine[i],
        ),
      );
    }
  }

  setUp(seedProgram);

  void expectNothingWritten() =>
      expect(store.box<WorkoutSessionEntity>().count(), 0);

  test('starting any routine workout stores the program and today\'s key', () {
    clock = DateTime(2026, 11, 25, 23, 50);
    final session = actions.startProgramWorkout(
      programUuid: 'prog-1',
      planUuid: 'plan-b',
    );
    expect(session.programUuid, 'prog-1');
    expect(session.programDayLocalDate, '2026-11-25');
    expect(session.planUuid, 'plan-b');
    expect(session.startedAtUtc, clock.toUtc());
    final stored = store.box<WorkoutSessionEntity>().getAll().single;
    expect(stored.programUuid, 'prog-1');
    expect(stored.programDayLocalDate, '2026-11-25');
  });

  test('an explicit now decides the recorded date', () {
    clock = DateTime(2026, 11, 25, 10);
    final session = actions.startProgramWorkout(
      programUuid: 'prog-1',
      planUuid: 'plan-a',
      now: DateTime(2026, 12, 1, 8),
    );
    expect(session.programDayLocalDate, '2026-12-01');
  });

  test('a plain start of the same plan stores nulls', () {
    final session = actions.startPlan('plan-a');
    expect(session.programUuid, isNull);
    expect(session.programDayLocalDate, isNull);
  });

  test('a plan outside the routine throws ProgramWorkoutChanged', () {
    for (final plan in ['own', 'nope']) {
      expect(
        () =>
            actions.startProgramWorkout(programUuid: 'prog-1', planUuid: plan),
        throwsA(isA<ProgramWorkoutChanged>()),
      );
    }
    expectNothingWritten();
  });

  test('a workout removed after the screen was built does not start', () {
    seedProgram(routine: const ['plan-a']);
    expect(
      () => actions.startProgramWorkout(
        programUuid: 'prog-1',
        planUuid: 'plan-b',
      ),
      throwsA(isA<ProgramWorkoutChanged>()),
    );
    expectNothingWritten();
  });

  test('an inactive, archived or unknown program throws StateError', () {
    seedProgram(isActive: false);
    expect(
      () => actions.startProgramWorkout(
        programUuid: 'prog-1',
        planUuid: 'plan-a',
      ),
      throwsStateError,
    );
    seedProgram(archivedAtMs: 5);
    expect(
      () => actions.startProgramWorkout(
        programUuid: 'prog-1',
        planUuid: 'plan-a',
      ),
      throwsStateError,
    );
    expect(
      () =>
          actions.startProgramWorkout(programUuid: 'never', planUuid: 'plan-a'),
      throwsStateError,
    );
    expectNothingWritten();
  });

  test('another unfinished workout blocks the start (a double tap starts '
      'once)', () {
    actions.startProgramWorkout(programUuid: 'prog-1', planUuid: 'plan-a');
    expect(
      () => actions.startProgramWorkout(
        programUuid: 'prog-1',
        planUuid: 'plan-a',
      ),
      throwsStateError,
    );
    expect(store.box<WorkoutSessionEntity>().count(), 1);
    final other = RepositoryWorkoutActions(
      engine,
      ObjectBoxWorkoutRepository(store),
      library,
      _Ids(),
      programs: ObjectBoxProgramRepository(store, backup: false),
    );
    expect(() => other.startQuick('Quick'), throwsStateError);
  });

  test('a mismatched program throws and writes nothing', () {
    for (final planUuid in ['plan-a', 'own']) {
      expect(
        () => engine.startWorkout(
          sessionUuid: 's1',
          planUuid: planUuid,
          programDay: (programUuid: 'other', localDate: '2026-11-25'),
          startedAtUtc: DateTime.utc(2026, 11, 25),
          originalOffsetMinutes: 0,
        ),
        throwsArgumentError,
      );
    }
    expect(
      () => engine.startWorkout(
        sessionUuid: 's1',
        quickName: 'Quick',
        programDay: (programUuid: 'prog-1', localDate: '2026-11-25'),
        startedAtUtc: DateTime.utc(2026, 11, 25),
        originalOffsetMinutes: 0,
      ),
      throwsArgumentError,
    );
    expectNothingWritten();
  });

  test('replay is idempotent and a changed program day conflicts', () {
    final at = DateTime.utc(2026, 11, 25, 9);
    for (var i = 0; i < 2; i++) {
      engine.startWorkout(
        sessionUuid: 's1',
        planUuid: 'plan-a',
        programDay: (programUuid: 'prog-1', localDate: '2026-11-25'),
        startedAtUtc: at,
        originalOffsetMinutes: 0,
      );
    }
    expect(store.box<WorkoutSessionEntity>().count(), 1);
    expect(
      () => engine.startWorkout(
        sessionUuid: 's1',
        planUuid: 'plan-a',
        programDay: (programUuid: 'prog-1', localDate: '2026-11-24'),
        startedAtUtc: at,
        originalOffsetMinutes: 0,
      ),
      throwsStateError,
    );
    expect(
      () => engine.startWorkout(
        sessionUuid: 's1',
        planUuid: 'plan-a',
        startedAtUtc: at,
        originalOffsetMinutes: 0,
      ),
      throwsStateError,
    );
  });
}
