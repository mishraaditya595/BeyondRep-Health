import 'dart:io';

import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_test/flutter_test.dart';

import 'swap_test_support.dart';

void main() {
  late Directory directory;
  late Store store;
  late RepositoryWorkoutActions actions;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutRepository repository;
  late ObjectBoxWorkoutLibraryRepository library;
  late ObjectBoxProgramRepository programs;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-add-act-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    engine = ObjectBoxLiveWorkoutEngine(store);
    repository = ObjectBoxWorkoutRepository(store);
    library = ObjectBoxWorkoutLibraryRepository(store);
    programs = ObjectBoxProgramRepository(store);
    actions = RepositoryWorkoutActions(
      engine,
      repository,
      library,
      SecureUuidFactory(),
      programs: programs,
    );
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  ExerciseRecord custom(String uuid) => library.saveCustomExercise(
    uuid: uuid,
    name: 'Custom $uuid',
    primaryMuscles: ['chest'],
    equipment: 'Barbell',
  );

  /// Four-row session with the middle two removed: positions 0 and 3.
  WorkoutSessionRecord gappedSession() {
    final planUuid = importSwapProgram(programs, ['a', 'b', 'c', 'd']);
    final started = engine.startWorkout(
      sessionUuid: SecureUuidFactory().newId(),
      planUuid: planUuid,
      startedAtUtc: DateTime.now().toUtc(),
      originalOffsetMinutes: 0,
    );
    final byPosition = [...started.exercises]
      ..sort((x, y) => x.position.compareTo(y.position));
    actions.removeExercise(started, byPosition[1]);
    final once = repository.getSession(started.uuid)!;
    actions.removeExercise(once, byPosition[2]);
    return repository.getSession(started.uuid)!;
  }

  test('addExercises gives distinct increasing positions after existing '
      'ones', () {
    final session = gappedSession();
    expect(session.exercises.map((e) => e.position).toList()..sort(), [0, 3]);
    final picked = [custom('n1'), custom('n2'), custom('n3')];
    actions.addExercises(session, picked);
    final after = [...repository.getSession(session.uuid)!.exercises]
      ..sort((x, y) => x.position.compareTo(y.position));
    expect(after.map((e) => e.position), [0, 3, 4, 5, 6]);
    expect(after.skip(2).map((e) => e.definitionUuid), ['n1', 'n2', 'n3']);
  });

  test('addExercises writes nothing when one exercise is archived', () {
    final session = gappedSession();
    final ok = custom('n1');
    final gone = custom('n2');
    library.archiveCustomExercise('n2');
    expect(() => actions.addExercises(session, [ok, gone]), throwsStateError);
    expect(repository.getSession(session.uuid)!.exercises, hasLength(2));
  });
}
