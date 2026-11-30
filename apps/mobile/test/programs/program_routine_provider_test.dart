import 'dart:io';

import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Next is the workout after the last finished one of the active program.
void main() {
  late Directory directory;
  late Store store;
  late ProviderContainer container;
  var sessions = 0;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-routine-view-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    container = ProviderContainer(
      overrides: [objectBoxStoreProvider.overrideWithValue(store)],
    );
    sessions = 0;
  });

  tearDown(() {
    container.dispose();
    store.close();
    directory.deleteSync(recursive: true);
  });

  void seed(List<String> routine, {bool active = true}) {
    store.box<TrainingProgramEntity>().put(
      TrainingProgramEntity(
        uuid: 'prog',
        name: 'Synthetic program',
        sourceId: 'custom',
        sourceRelease: 0,
        firstDayWeekday: 1,
        routineVersion: 1,
        isActive: active,
        createdAtMs: 0,
        updatedAtMs: 0,
      ),
    );
    for (var i = 0; i < routine.length; i++) {
      store.box<WorkoutPlanEntity>().put(
        WorkoutPlanEntity(
          uuid: routine[i],
          name: 'Workout ${routine[i]}',
          createdAtMs: 0,
          updatedAtMs: 0,
          programUuid: 'prog',
        ),
      );
      store.box<ProgramDayEntity>().put(
        ProgramDayEntity(
          uuid: 'd$i',
          programUuid: 'prog',
          dayIndex: i,
          planUuid: routine[i],
        ),
      );
    }
  }

  /// A session of [plan] from the program, completed at an increasing time.
  void session(
    String plan, {
    String status = 'completed',
    int? deletedAtMs,
    String program = 'prog',
  }) {
    sessions++;
    store.box<WorkoutSessionEntity>().put(
      WorkoutSessionEntity(
        uuid: 's$sessions',
        name: plan,
        planUuid: plan,
        status: status,
        startedAtMs: sessions * 1000,
        completedAtMs: sessions * 1000 + 500,
        originalOffsetMinutes: 0,
        updatedAtMs: sessions,
        deletedAtMs: deletedAtMs,
        programUuid: program,
        programDayLocalDate: sessions.isEven ? null : '2026-11-2$sessions',
      ),
    );
  }

  String? next() {
    container.invalidate(programRoutineProvider);
    return container.read(programRoutineProvider)?.nextPlanUuid;
  }

  test('with no finished session Next is the first workout', () {
    seed(['a', 'b', 'c']);
    expect(next(), 'a');
    expect(container.read(programRoutineProvider)!.nextPlan!.name, 'Workout a');
  });

  test('after B of A, B, C Next is C, after C it is A again', () {
    seed(['a', 'b', 'c']);
    session('b');
    expect(next(), 'c');
    session('c');
    expect(next(), 'a');
  });

  test('the newest session decides, not the order they were written', () {
    seed(['a', 'b', 'c']);
    session('c');
    session('a');
    expect(next(), 'b');
  });

  test('a last workout that left the routine falls back to the first', () {
    seed(['a', 'b']);
    session('gone');
    expect(next(), 'a');
  });

  test('an empty routine has no Next', () {
    seed([]);
    expect(next(), isNull);
    expect(container.read(programRoutineProvider)!.plans, isEmpty);
  });

  test('a deleted or unfinished session is ignored', () {
    seed(['a', 'b', 'c']);
    session('a');
    session('b', deletedAtMs: 5);
    session('b', status: 'inProgress');
    expect(next(), 'b');
  });

  test('a session of another program is ignored', () {
    seed(['a', 'b']);
    session('a', program: 'other');
    expect(next(), 'a');
  });

  test('a watch-imported session without a day key counts', () {
    seed(['a', 'b', 'c']);
    session('a');
    session('b'); // an even session number: no programDayLocalDate
    expect(next(), 'c');
  });

  test('no active program means no routine view', () {
    seed(['a'], active: false);
    expect(next(), isNull);
  });

  test('programs repository sees the same order', () {
    seed(['a', 'b']);
    expect(ObjectBoxProgramRepository(store).activeProgram()!.routine, [
      'a',
      'b',
    ]);
  });
}
