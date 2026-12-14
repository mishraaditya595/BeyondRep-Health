import 'dart:io';

import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/progress/data/objectbox_workout_history_repository.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_test/flutter_test.dart';

import 'swap_test_support.dart';

final _notEditable = isA<StateError>().having(
  (e) => e.message,
  'message',
  'Workout is not editable',
);

void main() {
  late Directory directory;
  late Store store;
  late RepositoryWorkoutActions actions;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutRepository repository;
  late ObjectBoxProgramRepository programs;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-reorder-act-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    engine = ObjectBoxLiveWorkoutEngine(store);
    repository = ObjectBoxWorkoutRepository(store);
    programs = ObjectBoxProgramRepository(store);
    actions = RepositoryWorkoutActions(
      engine,
      repository,
      ObjectBoxWorkoutLibraryRepository(store),
      SecureUuidFactory(),
      programs: programs,
    );
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  WorkoutSessionRecord startThree() => engine.startWorkout(
    sessionUuid: SecureUuidFactory().newId(),
    planUuid: importSwapProgram(programs, ['a', 'b', 'c']),
    startedAtUtc: DateTime.now().toUtc(),
    originalOffsetMinutes: 0,
  );

  List<String> thirdFirst(WorkoutSessionRecord session) {
    final ids = [for (final e in session.exercises) e.uuid];
    return [ids[2], ids[0], ids[1]];
  }

  test('reorderExercises stores the new order', () {
    final session = startThree();
    final order = thirdFirst(session);
    actions.reorderExercises(session, order);
    final after = repository.getSession(session.uuid)!;
    expect(after.exercises.map((e) => e.uuid), order);
    expect(after.exercises.map((e) => e.position), [0, 1, 2]);
  });

  test('an activity session cannot reorder', () {
    final session = actions.startActivity(ActivityKind.run, indoor: true);
    expect(
      () => actions.reorderExercises(session, const []),
      throwsA(_notEditable),
    );
  });

  test('a finished session cannot reorder', () {
    final session = startThree();
    final done = engine.finishWorkout(
      session.uuid,
      expectedRevision: session.revision,
      finishedAtUtc: DateTime.now().toUtc(),
    );
    expect(
      () => actions.reorderExercises(done, thirdFirst(done)),
      throwsA(_notEditable),
    );
  });

  test('a finished workout keeps the new order in its history', () {
    final session = startThree();
    final order = thirdFirst(session);
    actions.reorderExercises(session, order);
    final reordered = repository.getSession(session.uuid)!;
    engine.finishWorkout(
      session.uuid,
      expectedRevision: reordered.revision,
      finishedAtUtc: DateTime.now().toUtc(),
    );
    final history = ObjectBoxWorkoutHistoryRepository(store).readCompleted();
    expect(history.sessions.single.exercises.map((e) => e.uuid), order);
  });
}
