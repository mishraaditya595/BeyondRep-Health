import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/health/data/health_export_repository.dart';
import 'package:beyondrep/features/health/data/workout_health_exporter.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_repository.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_health_workout_writer.dart';

const workoutId = '00000000-0000-4000-8000-000000000101';
const exerciseId = '00000000-0000-4000-8000-000000000201';
const setId = '00000000-0000-4000-8000-000000000301';

class CountingUuid implements UuidFactory {
  var n = 500;
  @override
  String newId() =>
      '00000000-0000-4000-8000-${(n++).toString().padLeft(12, '0')}';
}

void main() {
  late Directory directory;
  late Store store;
  late ObjectBoxWorkoutOutbox outbox;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutRepository repository;
  final at = DateTime.utc(2026, 10, 25, 9).millisecondsSinceEpoch;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-reflect-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    outbox = ObjectBoxWorkoutOutbox(store, uuidFactory: CountingUuid());
    engine = ObjectBoxLiveWorkoutEngine(store, outbox: outbox);
    repository = ObjectBoxWorkoutRepository(store, outbox: outbox);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  WorkoutSessionRecord finishedStrength() {
    final started = engine.startWorkout(
      sessionUuid: workoutId,
      quickName: 'Morning training',
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 330,
    );
    repository.addExercise(
      WorkoutExerciseRecord(
        uuid: exerciseId,
        sessionUuid: workoutId,
        nameSnapshot: 'Seated row',
        position: 0,
      ),
    );
    final active = repository.getSession(started.uuid)!;
    engine.finishWorkout(
      workoutId,
      expectedRevision: active.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
      feel: 4,
      note: 'Tired',
    );
    return repository.getSession(workoutId)!;
  }

  void seedWatch() {
    store.box<WorkoutSessionEntity>().put(
      WorkoutSessionEntity(
        uuid: workoutId,
        name: 'Watch session',
        status: 'completed',
        origin: 'beyondrep_watch',
        revision: 1,
        startedAtMs: at,
        completedAtMs: at + 3600000,
        originalOffsetMinutes: 330,
        updatedAtMs: at + 3600000,
      ),
    );
    store.box<WorkoutExerciseEntity>().put(
      WorkoutExerciseEntity(
        uuid: exerciseId,
        sessionUuid: workoutId,
        position: 0,
        nameSnapshot: 'Seated row',
      ),
    );
    store.box<WorkoutSetEntity>().put(
      WorkoutSetEntity(
        uuid: setId,
        exerciseUuid: exerciseId,
        position: 0,
        kind: 'working',
        status: 'completed',
        reps: 8,
        loadGrams: 60000,
        completedAtMs: at + 60000,
        updatedAtMs: at + 60000,
      ),
    );
  }

  test('update writes fields, bumps revision and enqueues', () {
    final done = finishedStrength();
    final updated = repository.updateWorkoutReflection(
      sessionUuid: workoutId,
      expectedRevision: done.revision,
      feel: 8,
      note: '  Felt strong  ',
    );
    expect(updated.feel, 8);
    expect(updated.note, 'Felt strong');
    expect(updated.revision, done.revision + 1);
    final ops = outbox.pending();
    expect(ops.last.localRevision, done.revision + 1);
    final dto = jsonDecode(ops.last.payloadJson) as Map;
    expect(dto['feel'], 8);
    expect(dto['note'], 'Felt strong');
    expect(ops, hasLength(2));
  });

  test('clearing both removes the keys from the new payload', () {
    final done = finishedStrength();
    final updated = repository.updateWorkoutReflection(
      sessionUuid: workoutId,
      expectedRevision: done.revision,
    );
    expect(updated.feel, isNull);
    expect(updated.note, isNull);
    final dto = jsonDecode(outbox.pending().last.payloadJson) as Map;
    expect(dto.containsKey('feel'), isFalse);
    expect(dto.containsKey('note'), isFalse);
  });

  group('Health export', () {
    const account = '11111111-1111-4111-8111-111111111111';

    WorkoutHealthExporter exporterFor(FakeHealthWorkoutWriter writer) {
      final health = ObjectBoxHealthExportRepository(store);
      health.enable(account, DateTime.utc(2026, 10, 25));
      return WorkoutHealthExporter(
        store: store,
        accountId: account,
        repository: health,
        writer: writer,
        stillCurrent: () => true,
        watchPaired: () => false,
        clock: () => DateTime.utc(2026, 10, 26),
      );
    }

    test(
      'editing feel or note leaves a confirmed Health record alone',
      () async {
        final done = finishedStrength();
        final writer = FakeHealthWorkoutWriter();
        final exporter = exporterFor(writer);
        await exporter.runPass();
        final receipt = ObjectBoxHealthExportRepository(store)
            .receipt(workoutId)!;
        expect(receipt.state, 'confirmed');
        final version = receipt.exportedVersion;
        expect(writer.writes, hasLength(1));

        await Future<void>.delayed(const Duration(milliseconds: 5));
        final updated = repository.updateWorkoutReflection(
          sessionUuid: workoutId,
          expectedRevision: done.revision,
          feel: 9,
          note: 'Changed my mind',
        );
        expect(updated.revision, done.revision + 1);
        await exporter.runPass();

        expect(writer.writes, hasLength(1));
        expect(writer.deletes, isEmpty);
        final after = ObjectBoxHealthExportRepository(store)
            .receipt(workoutId)!;
        expect(after.state, 'confirmed');
        expect(after.exportedVersion, version);
      },
    );

    test(
      'editing an activity effort leaves a confirmed record alone',
      () async {
        final started = engine.startActivity(
          sessionUuid: workoutId,
          kind: ActivityKind.run,
          indoor: true,
          startedAtUtc: DateTime.utc(2026, 10, 25, 9),
          originalOffsetMinutes: 330,
        );
        engine.finishActivity(
          workoutId,
          expectedRevision: started.revision,
          finishedAtUtc: DateTime.utc(2026, 10, 25, 9, 30),
          effort: 6,
        );
        final done = repository.getSession(workoutId)!;
        final writer = FakeHealthWorkoutWriter();
        final exporter = exporterFor(writer);
        await exporter.runPass();
        expect(writer.writes, hasLength(1));

        await Future<void>.delayed(const Duration(milliseconds: 5));
        repository.updateWorkoutReflection(
          sessionUuid: workoutId,
          expectedRevision: done.revision,
          effort: 9,
          note: 'Windy',
        );
        await exporter.runPass();
        expect(writer.writes, hasLength(1));
        expect(
          ObjectBoxHealthExportRepository(store).receipt(workoutId)!.state,
          'confirmed',
        );
      },
    );
  });

  test('same values write nothing', () {
    final done = finishedStrength();
    final again = repository.updateWorkoutReflection(
      sessionUuid: workoutId,
      expectedRevision: done.revision,
      feel: 4,
      note: ' Tired ',
    );
    expect(again.revision, done.revision);
    expect(outbox.pending(), hasLength(1));
  });

  test('stale revision throws and changes nothing', () {
    final done = finishedStrength();
    expect(
      () => repository.updateWorkoutReflection(
        sessionUuid: workoutId,
        expectedRevision: done.revision - 1,
        feel: 9,
      ),
      throwsA(isA<WorkoutRevisionConflict>()),
    );
    expect(repository.getSession(workoutId)!.feel, 4);
    expect(outbox.pending(), hasLength(1));
  });

  test('bad values throw before writing', () {
    final done = finishedStrength();
    for (final bad in [
      () => repository.updateWorkoutReflection(
        sessionUuid: workoutId,
        expectedRevision: done.revision,
        feel: 11,
      ),
      () => repository.updateWorkoutReflection(
        sessionUuid: workoutId,
        expectedRevision: done.revision,
        note: 'a' * 501,
      ),
      () => repository.updateWorkoutReflection(
        sessionUuid: workoutId,
        expectedRevision: done.revision,
        effort: 5,
      ),
    ]) {
      expect(bad, throwsArgumentError);
    }
    expect(repository.getSession(workoutId)!.revision, done.revision);
  });

  test('deleted workout throws', () {
    final done = finishedStrength();
    outbox.deleteCompletedWorkout(
      sessionUuid: workoutId,
      expectedLocalRevision: done.revision,
    );
    expect(
      () => repository.updateWorkoutReflection(
        sessionUuid: workoutId,
        expectedRevision: done.revision + 1,
        feel: 5,
      ),
      throwsStateError,
    );
  });

  test('a workout that is not completed throws', () {
    final started = engine.startWorkout(
      sessionUuid: workoutId,
      quickName: 'Live',
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 330,
    );
    expect(
      () => repository.updateWorkoutReflection(
        sessionUuid: workoutId,
        expectedRevision: started.revision,
        feel: 5,
      ),
      throwsStateError,
    );
  });

  test('effort edit on an activity', () {
    final started = engine.startActivity(
      sessionUuid: workoutId,
      kind: ActivityKind.run,
      indoor: true,
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 330,
    );
    engine.finishActivity(
      workoutId,
      expectedRevision: started.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 9, 30),
      effort: 6,
    );
    final done = repository.getSession(workoutId)!;
    final updated = repository.updateWorkoutReflection(
      sessionUuid: workoutId,
      expectedRevision: done.revision,
      effort: 8,
      note: 'Windy',
    );
    expect(updated.activity!.effort, 8);
    expect(updated.note, 'Windy');
    expect(updated.feel, isNull);
    expect(updated.revision, done.revision + 1);
    final dto = jsonDecode(outbox.pending().last.payloadJson) as Map;
    expect(dto.containsKey('feel'), isFalse);
    expect(dto['note'], 'Windy');
  });

  test('feel on an activity throws', () {
    final started = engine.startActivity(
      sessionUuid: workoutId,
      kind: ActivityKind.run,
      indoor: true,
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 330,
    );
    engine.finishActivity(
      workoutId,
      expectedRevision: started.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 9, 30),
    );
    final done = repository.getSession(workoutId)!;
    expect(
      () => repository.updateWorkoutReflection(
        sessionUuid: workoutId,
        expectedRevision: done.revision,
        feel: 5,
      ),
      throwsArgumentError,
    );
  });

  test('an edit that cannot be backed up throws and changes nothing', () {
    seedWatch();
    outbox.backfillCompleted();
    final sets = store.box<WorkoutSetEntity>();
    sets.put(sets.getAll().single..reps = null);
    expect(
      () => repository.updateWorkoutReflection(
        sessionUuid: workoutId,
        expectedRevision: 1,
        feel: 6,
      ),
      throwsA(isA<InvalidCloudSnapshot>()),
    );
    final s = store.box<WorkoutSessionEntity>().getAll().single;
    expect(s.revision, 1);
    expect(s.feel, 0);
    expect(outbox.pending(), hasLength(1));
  });

  test('Apple Watch workout can be edited', () {
    seedWatch();
    outbox.backfillCompleted();
    final updated = repository.updateWorkoutReflection(
      sessionUuid: workoutId,
      expectedRevision: 1,
      feel: 6,
      note: 'Good',
    );
    expect(updated.revision, 2);
    final dto = jsonDecode(outbox.pending().last.payloadJson) as Map;
    expect(dto['origin'], 'beyondrep_watch');
    expect(dto['feel'], 6);
  });

  test('untracked lists a completed workout with no backup record', () {
    seedWatch();
    expect(outbox.untrackedCompletedWorkouts(), {workoutId});
    outbox.backfillCompleted();
    expect(outbox.untrackedCompletedWorkouts(), isEmpty);
  });

  test('a workout with remote state only is tracked', () {
    seedWatch();
    store.box<WorkoutRemoteStateEntity>().put(
      WorkoutRemoteStateEntity(
        workoutUuid: workoutId,
        ownerAccountId: 'account',
        serverRevision: 1,
        serverChangeSeq: 1,
        cursorEpoch: 'e',
        localRevisionAtImport: 1,
      ),
    );
    expect(outbox.untrackedCompletedWorkouts(), isEmpty);
  });
}
