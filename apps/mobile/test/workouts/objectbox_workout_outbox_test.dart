// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';

import 'fixtures/objectbox_pre_outbox.g.dart' as pre_outbox;
import 'fixtures/objectbox_pre_restore_skip.g.dart' as pre_restore_skip;

const workoutId = '00000000-0000-4000-8000-000000000101';
const exerciseId = '00000000-0000-4000-8000-000000000201';
const setId = '00000000-0000-4000-8000-000000000301';
const operationId = '00000000-0000-4000-8000-000000000401';

class CountingUuid implements UuidFactory {
  var n = 500;
  @override
  String newId() =>
      '00000000-0000-4000-8000-${(n++).toString().padLeft(12, '0')}';
}

class SingleUuid implements UuidFactory {
  @override
  String newId() => operationId;
}

void main() {
  late Directory directory;
  late Store store;
  late ObjectBoxWorkoutOutbox outbox;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutRepository repository;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-outbox-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    outbox = ObjectBoxWorkoutOutbox(store, uuidFactory: SingleUuid());
    engine = ObjectBoxLiveWorkoutEngine(store, outbox: outbox);
    repository = ObjectBoxWorkoutRepository(store);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  WorkoutSessionRecord begin({String id = workoutId}) {
    final started = engine.startWorkout(
      sessionUuid: id,
      quickName: 'Morning training',
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 330,
    );
    repository.addExercise(
      WorkoutExerciseRecord(
        uuid: exerciseId,
        sessionUuid: id,
        nameSnapshot: 'Seated row',
        position: 0,
      ),
    );
    return repository.getSession(started.uuid)!;
  }

  WorkoutSessionRecord withSet() {
    final active = begin();
    repository.saveSet(
      sessionUuid: active.uuid,
      expectedRevision: active.revision,
      set: WorkoutSetRecord(
        uuid: setId,
        exerciseUuid: exerciseId,
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: 8,
        loadGrams: 60000,
        inputUnit: LoadUnit.kg,
        completedAtUtc: DateTime.utc(2026, 10, 25, 9, 15),
      ),
    );
    return repository.getSession(active.uuid)!;
  }

  test('only completed phone workout gets exact server DTO in same commit', () {
    final active = withSet();
    expect(outbox.pending(), isEmpty);
    engine.pauseWorkout(active.uuid, expectedRevision: active.revision);
    expect(outbox.pending(), isEmpty);
    final paused = repository.getSession(active.uuid)!;
    engine.finishWorkout(
      workoutId,
      expectedRevision: paused.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    final queued = outbox.pending();
    expect(queued, hasLength(1));
    final op = queued.single;
    expect(op.operationUuid, operationId);
    expect(op.localRevision, repository.getSession(workoutId)!.revision);
    final dto = jsonDecode(op.payloadJson) as Map<String, dynamic>;
    expect(
      dto.keys,
      containsAll([
        'schema_version',
        'workout_id',
        'origin',
        'status',
        'started_at_utc',
        'completed_at_utc',
        'exercises',
      ]),
    );
    expect(dto['status'], 'completed');
    expect(dto['origin'], 'northstar_phone');
    expect(dto['workout_id'], workoutId);
    final exercises = dto['exercises'] as List<dynamic>;
    final sets =
        (exercises.single as Map<String, dynamic>)['sets'] as List<dynamic>;
    expect((sets.single as Map<String, dynamic>)['load_grams'], 60000);
    expect(op.payloadJson, isNot(contains('restDeadline')));
  });

  group('finish reflection', () {
    test('finish without rating is unchanged', () {
      final active = withSet();
      engine.finishWorkout(
        workoutId,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
        feel: null,
        note: '  ',
      );
      final entity = store.box<WorkoutSessionEntity>().getAll().single;
      expect(entity.feel, 0);
      expect(entity.note, '');
      expect(entity.revision, active.revision + 1);
      final dto = jsonDecode(outbox.pending().single.payloadJson) as Map;
      expect(dto.containsKey('feel'), isFalse);
      expect(dto.containsKey('note'), isFalse);
    });

    test('finish stores feel and note in the same transaction as the outbox '
        'entry', () {
      final active = withSet();
      engine.finishWorkout(
        workoutId,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
        feel: 7,
        note: '  Felt strong today  ',
      );
      final done = repository.getSession(workoutId)!;
      expect(done.feel, 7);
      expect(done.note, 'Felt strong today');
      final op = outbox.pending().single;
      expect(op.localRevision, done.revision);
      final dto = jsonDecode(op.payloadJson) as Map;
      expect(dto['feel'], 7);
      expect(dto['note'], 'Felt strong today');
    });

    test('a whitespace-only note finishes normally and stores no note', () {
      final active = withSet();
      engine.finishWorkout(
        workoutId,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
        feel: 5,
        note: ' \n\t ',
      );
      final done = repository.getSession(workoutId)!;
      expect(done.status, WorkoutStatus.completed);
      expect(done.note, isNull);
      expect(done.feel, 5);
      expect(outbox.pending(), hasLength(1));
    });

    test('a 300 emoji note finishes and is stored', () {
      final active = withSet();
      final note = '\u{1F4AA}' * 300;
      engine.finishWorkout(
        workoutId,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
        note: note,
      );
      final done = repository.getSession(workoutId)!;
      expect(done.status, WorkoutStatus.completed);
      expect(done.note, note);
      final dto = jsonDecode(outbox.pending().single.payloadJson) as Map;
      expect(dto['note'], note);
    });

    test('a 501 code point note is rejected before any write', () {
      final active = withSet();
      expect(
        () => engine.finishWorkout(
          workoutId,
          expectedRevision: active.revision,
          finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
          note: '\u{1F4AA}' * 501,
        ),
        throwsArgumentError,
      );
      expect(outbox.pending(), isEmpty);
    });

    test('a note alone is stored without a feel', () {
      final active = withSet();
      engine.finishWorkout(
        workoutId,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
        note: 'Only a note',
      );
      final done = repository.getSession(workoutId)!;
      expect(done.feel, isNull);
      expect(done.note, 'Only a note');
    });

    test('finishWorkout rejects feel 11 and a 501-character note', () {
      final active = withSet();
      for (final bad in <Map<String, Object?>>[
        {'feel': 11},
        {'feel': 0},
        {'note': 'a' * 501},
      ]) {
        expect(
          () => engine.finishWorkout(
            workoutId,
            expectedRevision: active.revision,
            finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
            feel: bad['feel'] as int?,
            note: bad['note'] as String?,
          ),
          throwsArgumentError,
        );
      }
      expect(
        repository.getSession(workoutId)!.status,
        isNot(WorkoutStatus.completed),
      );
      expect(outbox.pending(), isEmpty);
    });

    test('finishActivity stores the note and never feel', () {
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
        note: ' Easy pace ',
      );
      final entity = store.box<WorkoutSessionEntity>().getAll().single;
      expect(entity.feel, 0);
      expect(entity.note, 'Easy pace');
      final dto = jsonDecode(outbox.pending().single.payloadJson) as Map;
      expect(dto.containsKey('feel'), isFalse);
      expect(dto['note'], 'Easy pace');
      expect(
        () => engine.finishActivity(
          'missing',
          expectedRevision: 1,
          finishedAtUtc: DateTime.utc(2026, 10, 25, 9, 30),
          note: 'a' * 501,
        ),
        throwsArgumentError,
      );
    });
  });

  test('a non-training exercise uploads warm-up sets with no muscles', () {
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: 'builtin.v1.hamstring-stretch',
        name: 'Standing hamstring stretch',
        muscleGroup: 'Legs',
        equipment: 'Bodyweight',
        movementCategory: 'Mobility',
        inputMode: 'duration',
        isBuiltIn: true,
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
    final started = engine.startWorkout(
      sessionUuid: workoutId,
      quickName: 'Mobility',
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 330,
    );
    repository.addExercise(
      WorkoutExerciseRecord(
        uuid: exerciseId,
        sessionUuid: workoutId,
        definitionUuid: 'builtin.v1.hamstring-stretch',
        nameSnapshot: 'Standing hamstring stretch',
        muscleSnapshot: 'Legs',
        equipmentSnapshot: 'Bodyweight',
        position: 0,
        primaryMusclesSnapshot: const ['hamstrings'],
      ),
    );
    final active = repository.getSession(started.uuid)!;
    repository.saveSet(
      sessionUuid: workoutId,
      expectedRevision: active.revision,
      set: WorkoutSetRecord(
        uuid: setId,
        exerciseUuid: exerciseId,
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        durationSeconds: 45,
        loadGrams: 5000,
        rpe: 7,
        completedAtUtc: DateTime.utc(2026, 10, 25, 9, 15),
      ),
    );
    engine.finishWorkout(
      workoutId,
      expectedRevision: repository.getSession(workoutId)!.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    final dto = jsonDecode(outbox.pending().single.payloadJson) as Map;
    final exercise = (dto['exercises'] as List).single as Map;
    expect(exercise['muscle'], '');
    expect(exercise.containsKey('primary_muscles'), isFalse);
    final set = (exercise['sets'] as List).single as Map;
    expect(set['kind'], 'warmup');
    expect(set['duration_seconds'], 45);
    expect(set['load_grams'], isNull);
    expect(set['rpe'], isNull);
  });

  group('activity payload', () {
    Map<String, dynamic> finishRun({int? distance, int? effort}) {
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
        distanceMeters: distance,
        effort: effort,
      );
      return jsonDecode(outbox.pending().single.payloadJson)
          as Map<String, dynamic>;
    }

    void expectNoActivity(WorkoutSessionEntity s) {
      expect(s.deletedAtMs, isNotNull);
      expect(s.activityKind, isNull);
      expect(s.activityIndoor, isNull);
      expect(s.activityDistanceMeters, isNull);
      expect(s.activityDistanceSource, isNull);
      expect(s.activityMovingSeconds, isNull);
      expect(s.activityEffort, isNull);
      expect(s.activityPausedMs, 0);
      expect(s.activityPausedAtMs, isNull);
    }

    test('deleting an activity leaves no activity values', () {
      finishRun(distance: 5000, effort: 7);
      store.box<WorkoutSessionEntity>().put(
        store.box<WorkoutSessionEntity>().getAll().single
          ..activityPausedMs = 5000,
      );
      ObjectBoxWorkoutOutbox(store).deleteCompletedWorkout(
        sessionUuid: workoutId,
        expectedLocalRevision: repository.getSession(workoutId)!.revision,
        clock: () => DateTime.utc(2026, 10, 27),
      );
      expectNoActivity(store.box<WorkoutSessionEntity>().getAll().single);
    });

    test('moving seconds above seven digits block the upload only', () {
      final started = engine.startActivity(
        sessionUuid: workoutId,
        kind: ActivityKind.walk,
        indoor: true,
        startedAtUtc: DateTime.utc(2026, 1, 1),
        originalOffsetMinutes: 0,
      );
      engine.finishActivity(
        workoutId,
        expectedRevision: started.revision,
        finishedAtUtc: DateTime.utc(2026, 6, 1),
      );
      expect(
        repository.getSession(workoutId)!.activity!.movingSeconds,
        greaterThan(maxMovingSeconds),
      );
      expect(outbox.pending(), isEmpty);
      expect(outbox.blockedCount(), 1);
    });

    test('strength payload has no activity key', () {
      final active = withSet();
      engine.finishWorkout(
        workoutId,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
      );
      final dto = jsonDecode(
        outbox.pending().single.payloadJson,
      ) as Map<String, dynamic>;
      expect(dto.containsKey('activity'), isFalse);
    });

    test('activity payload carries the summary and empty exercises', () {
      final dto = finishRun(distance: 5000, effort: 7);
      expect(dto['exercises'], isEmpty);
      expect(dto['origin'], 'northstar_phone');
      expect(dto['activity'], {
        'kind': 'run',
        'indoor': true,
        'distance_meters': 5000,
        'distance_source': 'typed',
        'moving_seconds': 1800,
        'effort': 7,
      });
    });

    test('a missing distance and effort are explicit nulls', () {
      final dto = finishRun();
      final activity = dto['activity'] as Map<String, dynamic>;
      expect(activity.keys, hasLength(6));
      expect(activity['distance_meters'], isNull);
      expect(activity['distance_source'], isNull);
      expect(activity['effort'], isNull);
      expect(outbox.pending().single.payloadJson, isNot(contains('paused')));
    });
  });

  group('reflection payload', () {
    late ObjectBoxWorkoutOutbox editOutbox;
    setUp(() {
      editOutbox = ObjectBoxWorkoutOutbox(store, uuidFactory: CountingUuid());
    });

    void finishStrength() {
      final active = withSet();
      engine.finishWorkout(
        workoutId,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
      );
    }

    // What an edit does: change the fields, bump the revision and queue it.
    Map<String, dynamic> editAndQueue({int feel = 0, String note = ''}) {
      store.runInTransaction(TxMode.write, () {
        final s = store.box<WorkoutSessionEntity>().getAll().single;
        s.feel = feel;
        s.note = note;
        s.revision += 1;
        store.box<WorkoutSessionEntity>().put(s);
        editOutbox.enqueueCompletedInTransaction(workoutId);
      });
      final ops = store.box<WorkoutSyncOutboxEntity>().getAll()
        ..sort((a, b) => a.localRevision.compareTo(b.localRevision));
      return jsonDecode(ops.last.payloadJson) as Map<String, dynamic>;
    }

    test('payload has no feel or note when unset', () {
      finishStrength();
      final dto = jsonDecode(
        outbox.pending().single.payloadJson,
      ) as Map<String, dynamic>;
      expect(dto.containsKey('feel'), isFalse);
      expect(dto.containsKey('note'), isFalse);
      expect(dto.keys.toSet(), {
        'schema_version',
        'workout_id',
        'origin',
        'status',
        'name',
        'started_at_utc',
        'completed_at_utc',
        'original_offset_minutes',
        'exercises',
      });
    });

    test('payload carries feel and note', () {
      finishStrength();
      final dto = editAndQueue(feel: 7, note: 'Strong, left shoulder tight');
      expect(dto['feel'], 7);
      expect(dto['note'], 'Strong, left shoulder tight');
      expect(dto['schema_version'], 1);
    });

    test('a note alone leaves feel out and a feel alone leaves note out', () {
      finishStrength();
      final noteOnly = editAndQueue(note: 'Easy day');
      expect(noteOnly.containsKey('feel'), isFalse);
      expect(noteOnly['note'], 'Easy day');
      final feelOnly = editAndQueue(feel: 10);
      expect(feelOnly['feel'], 10);
      expect(feelOnly.containsKey('note'), isFalse);
    });

    test('activity payload never carries feel', () {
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
      final dto = editAndQueue(feel: 7, note: 'Windy');
      expect(dto.containsKey('feel'), isFalse);
      expect(dto['note'], 'Windy');
      expect((dto['activity'] as Map)['effort'], 6);
    });

    test('an out of range stored feel blocks the upload only', () {
      finishStrength();
      store.runInTransaction(TxMode.write, () {
        final s = store.box<WorkoutSessionEntity>().getAll().single;
        s.feel = 11;
        s.revision += 1;
        store.box<WorkoutSessionEntity>().put(s);
        editOutbox.enqueueCompletedInTransaction(workoutId);
      });
      final blocked = store.box<WorkoutSyncOutboxEntity>().getAll().where(
        (o) => o.state == 'blocked',
      );
      expect(blocked, hasLength(1));
      expect(repository.getSession(workoutId)!.feel, 11);
    });

    test('delete clears feel and note', () {
      finishStrength();
      editAndQueue(feel: 7, note: 'Strong');
      // The first upload was acknowledged, so its snapshot must be redacted.
      final ops = store.box<WorkoutSyncOutboxEntity>().getAll()
        ..sort((a, b) => a.localRevision.compareTo(b.localRevision));
      for (final op in ops) {
        op.state = 'acknowledged';
        op.serverRevision = op.localRevision;
        op.serverChangeSeq = op.localRevision;
        store.box<WorkoutSyncOutboxEntity>().put(op);
      }
      ObjectBoxWorkoutOutbox(store).deleteCompletedWorkout(
        sessionUuid: workoutId,
        expectedLocalRevision: repository.getSession(workoutId)!.revision,
        clock: () => DateTime.utc(2026, 10, 27),
      );
      final s = store.box<WorkoutSessionEntity>().getAll().single;
      expect(s.deletedAtMs, isNotNull);
      expect(s.feel, 0);
      expect(s.note, '');
      for (final op in store.box<WorkoutSyncOutboxEntity>().getAll()) {
        expect(op.payloadJson, isNot(contains('Strong')), reason: '${op.id}');
        if (op.action == 'upsert') expect(op.payloadJson, 'null');
      }
    });
  });

  test('planned rest is local only and never in the cloud payload', () {
    ObjectBoxWorkoutLibraryRepository(store).ensureCatalogSeeded();
    final active = engine.startTemplateWorkout(
      sessionUuid: workoutId,
      name: 'Template day',
      rows: const [
        PlanExerciseRecord(
          uuid: 'row-1',
          exerciseUuid: 'builtin.v1.squat',
          position: 0,
          targetSets: 1,
          targetRepsMin: 5,
          targetRepsMax: 5,
          restSeconds: 75,
        ),
      ],
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 330,
    );
    expect(active.exercises.single.restSeconds, 75);
    final set = active.sets.first;
    repository.saveSet(
      sessionUuid: active.uuid,
      expectedRevision: active.revision,
      set: WorkoutSetRecord(
        uuid: set.uuid,
        exerciseUuid: set.exerciseUuid,
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: 5,
        loadGrams: 100000,
        inputUnit: LoadUnit.kg,
        completedAtUtc: DateTime.utc(2026, 10, 25, 9, 15),
      ),
    );
    final latest = repository.getSession(workoutId)!;
    engine.finishWorkout(
      workoutId,
      expectedRevision: latest.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    final dto =
        jsonDecode(outbox.pending().single.payloadJson) as Map<String, dynamic>;
    final exercise =
        (dto['exercises'] as List<dynamic>).single as Map<String, dynamic>;
    expect(
      exercise.keys.where((k) => k.toLowerCase().contains('rest')),
      isEmpty,
    );
    expect(
      outbox.pending().single.payloadJson.toLowerCase(),
      isNot(contains('rest')),
    );
  });

  test('outbox payload ignores swap fields', () {
    Map<String, dynamic> payloadFor({required bool withSwapFields}) {
      final active = withSet();
      if (withSwapFields) {
        final box = store.box<WorkoutExerciseEntity>();
        box.put(
          box.getAll().single
            ..swappedFromDefinitionUuid = 'builtin.v1.bench-press'
            ..planExerciseUuid = 'plan-item-a',
        );
      }
      engine.finishWorkout(
        active.uuid,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
      );
      return jsonDecode(outbox.pending().single.payloadJson)
          as Map<String, dynamic>;
    }

    final plain = payloadFor(withSwapFields: false);
    store.box<WorkoutExerciseEntity>().removeAll();
    store.box<WorkoutSetEntity>().removeAll();
    store.box<WorkoutSessionEntity>().removeAll();
    store.box<WorkoutSessionStateEntity>().removeAll();
    store.box<WorkoutSyncOutboxEntity>().removeAll();
    final swapped = payloadFor(withSwapFields: true);
    expect(swapped, plain);
    final raw = jsonEncode(swapped).toLowerCase();
    expect(raw, isNot(contains('swap')));
    expect(raw, isNot(contains('plan_exercise')));
  });

  group('muscle snapshots in the cloud payload', () {
    Map<String, dynamic> finishAndRead({
      List<String> primary = const [],
      List<String> secondary = const [],
    }) {
      final active = withSet();
      final box = store.box<WorkoutExerciseEntity>();
      final exercise = box.getAll().single
        ..primaryMusclesSnapshot = primary
        ..secondaryMusclesSnapshot = secondary;
      box.put(exercise);
      engine.finishWorkout(
        active.uuid,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
      );
      final pending = outbox.pending();
      if (pending.isEmpty) return const {};
      final dto =
          jsonDecode(pending.single.payloadJson) as Map<String, dynamic>;
      return (dto['exercises'] as List).single as Map<String, dynamic>;
    }

    test('a catalogue exercise sends both arrays', () {
      final sent = finishAndRead(
        primary: ['hamstrings', 'glutes'],
        secondary: ['lowerBack'],
      );
      expect(sent['primary_muscles'], ['hamstrings', 'glutes']);
      expect(sent['secondary_muscles'], ['lowerBack']);
    });

    test('a primary-only exercise sends an empty secondary array', () {
      final sent = finishAndRead(primary: ['chest']);
      expect(sent['primary_muscles'], ['chest']);
      expect(sent['secondary_muscles'], isEmpty);
    });

    test('a legacy or custom exercise keeps exactly the old key set', () {
      final sent = finishAndRead();
      expect(sent.keys.toSet(), {
        'id',
        'name',
        'muscle',
        'equipment',
        'position',
        'sets',
      });
    });

    test('an invalid snapshot blocks upload but not local completion', () {
      for (final (primary, secondary) in [
        (['wings'], <String>[]),
        (['chest', 'chest'], <String>[]),
        (['chest'], ['chest']),
        (<String>[], ['chest']),
      ]) {
        final sent = finishAndRead(primary: primary, secondary: secondary);
        expect(sent, isEmpty, reason: '$primary/$secondary');
        expect(outbox.blockedCount(), 1);
        expect(repository.getSession(workoutId)!.status.name, 'completed');
        store.box<WorkoutSyncOutboxEntity>().removeAll();
        store.box<WorkoutExerciseEntity>().removeAll();
        store.box<WorkoutSetEntity>().removeAll();
        store.box<WorkoutSessionEntity>().removeAll();
        store.box<WorkoutSessionStateEntity>().removeAll();
      }
    });
  });

  test(
    'restart preserves operation UUID and unchanged replay is idempotent',
    () {
      final active = withSet();
      final finishedAt = DateTime.utc(2026, 10, 25, 10);
      engine.finishWorkout(
        workoutId,
        expectedRevision: active.revision,
        finishedAtUtc: finishedAt,
      );
      final first = outbox.pending().single;
      engine.finishWorkout(
        workoutId,
        expectedRevision: active.revision,
        finishedAtUtc: finishedAt,
      );
      expect(outbox.pending(), hasLength(1));
      store.close();
      store = Store(getObjectBoxModel(), directory: directory.path);
      outbox = ObjectBoxWorkoutOutbox(store, uuidFactory: SingleUuid());
      expect(outbox.pending().single.operationUuid, first.operationUuid);
      expect(outbox.pending().single.payloadJson, first.payloadJson);
      expect(
        outbox.acknowledge(
          operationUuid: operationId,
          localRevision: first.localRevision + 1,
          serverRevision: 1,
          serverChangeSeq: 1,
        ),
        false,
      );
      expect(outbox.pending(), hasLength(1));
      expect(
        outbox.acknowledge(
          operationUuid: operationId,
          localRevision: first.localRevision,
          serverRevision: 1,
          serverChangeSeq: 1,
        ),
        true,
      );
      expect(outbox.pending(), isEmpty);
      expect(
        outbox.acknowledge(
          operationUuid: operationId,
          localRevision: first.localRevision,
          serverRevision: 1,
          serverChangeSeq: 1,
        ),
        true,
      );
    },
  );

  test('discard never enqueues an unfinished phone workout', () {
    final active = withSet();
    engine.discardWorkout(workoutId, expectedRevision: active.revision);
    expect(outbox.pending(), isEmpty);
    expect(repository.getSession(workoutId)!.status, WorkoutStatus.discarded);
  });

  test('invalid cloud DTO never prevents finishing an offline workout', () {
    final active = begin(id: 'legacy-non-uuid');
    engine.finishWorkout(
      active.uuid,
      expectedRevision: active.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    expect(repository.getSession(active.uuid)!.status, WorkoutStatus.completed);
    expect(engine.readCheckpoint(active.uuid), isNull);
    expect(outbox.pending(), isEmpty);
    expect(outbox.blockedCount(), 1);
    expect(outbox.isBlocked(active.uuid), true);
  });

  test('sync flags mark unsynced and local-only workouts', () {
    final box = store.box<WorkoutSyncOutboxEntity>();
    var n = 0;
    void op(String session, String state) => box.put(
      WorkoutSyncOutboxEntity(
        operationUuid: 'op-${n++}',
        sessionUuid: session,
        localRevision: n,
        action: 'upsert',
        payloadJson: '{}',
        state: state,
        createdAtMs: n,
      ),
    );
    op('synced', 'acknowledged');
    op('pending', 'pending');
    op('conflict', 'acknowledged');
    op('conflict', 'conflict');
    op('blocked', 'pending');
    op('blocked', 'blocked');
    store.box<WorkoutRestoreSkipEntity>().put(
      WorkoutRestoreSkipEntity(
        workoutUuid: 'skipped',
        ownerAccountId: 'owner',
        serverChangeSeq: 4,
        cursorEpoch: 'epoch',
        skippedAtMs: 1,
      ),
    );
    expect(outbox.syncFlags(), {
      'pending': WorkoutSyncFlag.notSynced,
      'conflict': WorkoutSyncFlag.needsReview,
      'blocked': WorkoutSyncFlag.localOnly,
      'skipped': WorkoutSyncFlag.needsReview,
    });
  });

  test('server rejects early set timestamp locally without losing finish', () {
    final active = withSet();
    final set = store.box<WorkoutSetEntity>().getAll().single;
    set.completedAtMs = DateTime.utc(2026, 10, 25, 8).millisecondsSinceEpoch;
    store.box<WorkoutSetEntity>().put(set);
    engine.finishWorkout(
      active.uuid,
      expectedRevision: active.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    expect(repository.getSession(workoutId)!.status, WorkoutStatus.completed);
    expect(outbox.pending(), isEmpty);
    expect(outbox.blockedCount(), 1);
  });

  test(
    '160 emoji code points are valid; 161 are blocked without losing data',
    () {
      final active = withSet();
      final box = store.box<WorkoutExerciseEntity>();
      final exercise = box.getAll().single;
      exercise.nameSnapshot = '💪' * 160;
      box.put(exercise);
      engine.finishWorkout(
        active.uuid,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
      );
      expect(outbox.pending(), hasLength(1));

      final otherDirectory = Directory.systemTemp.createTempSync('ns-unicode-');
      final other = Store(getObjectBoxModel(), directory: otherDirectory.path);
      try {
        final out = ObjectBoxWorkoutOutbox(other, uuidFactory: SingleUuid());
        final now = DateTime.utc(2026, 10, 25);
        other.box<WorkoutSessionEntity>().put(
          WorkoutSessionEntity(
            uuid: workoutId,
            name: 'Completed',
            status: 'completed',
            origin: 'northstar_phone',
            startedAtMs: now.millisecondsSinceEpoch,
            completedAtMs: now
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch,
            originalOffsetMinutes: 330,
            updatedAtMs: now.millisecondsSinceEpoch,
          ),
        );
        other.box<WorkoutExerciseEntity>().put(
          WorkoutExerciseEntity(
            uuid: exerciseId,
            sessionUuid: workoutId,
            nameSnapshot: '💪' * 161,
            position: 0,
          ),
        );
        out.enqueueCompletedInTransaction(workoutId);
        expect(out.pending(), isEmpty);
        expect(out.blockedCount(), 1);
      } finally {
        other.close();
        otherDirectory.deleteSync(recursive: true);
      }
    },
  );

  test('server jsonb spacing margin rejects near-limit payloads', () {
    final active = begin();
    final box = store.box<WorkoutExerciseEntity>();
    // 86 emoji-heavy exercises form about 64.5 KiB compact JSON, but
    // PostgreSQL jsonb::text expands it past 64 KiB with whitespace.
    for (var i = 1; i < 86; i++) {
      box.put(
        WorkoutExerciseEntity(
          uuid:
              '00000000-0000-4000-8000-${i.toRadixString(16).padLeft(12, '0')}',
          sessionUuid: workoutId,
          nameSnapshot: '🔥' * 160,
          position: i,
        ),
      );
    }
    final first = box.getAll().first;
    first.nameSnapshot = '🔥' * 160;
    box.put(first);
    engine.finishWorkout(
      active.uuid,
      expectedRevision: active.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    expect(repository.getSession(workoutId)!.status, WorkoutStatus.completed);
    expect(outbox.pending(), isEmpty);
    expect(outbox.blockedCount(), 1);
  });

  test('count limit rejects 121 exercises while preserving completed log', () {
    final active = begin();
    final box = store.box<WorkoutExerciseEntity>();
    for (var i = 1; i <= 120; i++) {
      box.put(
        WorkoutExerciseEntity(
          uuid:
              '00000000-0000-4000-9000-${i.toRadixString(16).padLeft(12, '0')}',
          sessionUuid: workoutId,
          nameSnapshot: 'Valid',
          position: i,
        ),
      );
    }
    engine.finishWorkout(
      active.uuid,
      expectedRevision: active.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    expect(outbox.pending(), isEmpty);
    expect(outbox.blockedCount(), 1);
  });

  test('direct outbox retry does not create duplicate operation', () {
    final active = withSet();
    engine.finishWorkout(
      workoutId,
      expectedRevision: active.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    final original = outbox.pending().single;
    store.runInTransaction(TxMode.write, () {
      outbox.enqueueCompletedInTransaction(workoutId);
    });
    expect(outbox.pending(), hasLength(1));
    expect(outbox.pending().single.operationUuid, original.operationUuid);
  });

  test('deprecated finishSession also enqueues atomically', () {
    final active = withSet();
    final legacy = ObjectBoxWorkoutRepository(store, outbox: outbox);
    legacy.finishSession(
      workoutId,
      expectedRevision: active.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    expect(outbox.pending(), hasLength(1));
  });

  test('bounded pending query filters blocked and acknowledged rows', () {
    final box = store.box<WorkoutSyncOutboxEntity>();
    for (var i = 1; i <= 150; i++) {
      box.put(
        WorkoutSyncOutboxEntity(
          operationUuid:
              '00000000-0000-4000-8000-${i.toRadixString(16).padLeft(12, '0')}',
          sessionUuid: workoutId,
          localRevision: i,
          action: 'upsert',
          payloadJson: '{}',
          createdAtMs: i,
          state: i == 150 ? 'blocked' : 'pending',
        ),
      );
    }
    expect(outbox.pending(limit: 40), hasLength(40));
    expect(outbox.pending(), hasLength(100));
    expect(outbox.blockedCount(), 1);
    expect(() => outbox.pending(limit: 501), throwsArgumentError);
  });

  test('equal-timestamp operations are ordered before the batch limit', () {
    final box = store.box<WorkoutSyncOutboxEntity>();
    // Deliberately insert high revisions first. ObjectBox must order the
    // *query* rather than sorting an arbitrarily limited result afterward.
    for (final revision in [9, 5, 2, 1]) {
      box.put(
        WorkoutSyncOutboxEntity(
          operationUuid:
              '00000000-0000-4000-8000-${revision.toRadixString(16).padLeft(12, '0')}',
          sessionUuid: workoutId,
          localRevision: revision,
          action: 'upsert',
          payloadJson: '{}',
          createdAtMs: 123456789,
        ),
      );
    }
    expect(outbox.pending(limit: 1).single.localRevision, 1);
    expect(
      outbox.pending(limit: 2).map((e) => e.localRevision),
      orderedEquals([1, 2]),
    );
    expect(
      outbox.pending(limit: 4).map((e) => e.localRevision),
      orderedEquals([1, 2, 5, 9]),
    );
  });

  test('populated owner A/B stores remain isolated across reopen', () {
    final otherDirectory = Directory.systemTemp.createTempSync(
      'beyondrep-other-owner-',
    );
    try {
      final active = withSet();
      engine.finishWorkout(
        active.uuid,
        expectedRevision: active.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
      );
      var other = Store(getObjectBoxModel(), directory: otherDirectory.path);
      const otherWorkout = '00000000-0000-4000-8000-000000000102';
      const otherOperation = '00000000-0000-4000-8000-000000000402';
      final at = DateTime.utc(2026, 10, 25).millisecondsSinceEpoch;
      other.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: otherWorkout,
          name: 'Account B only',
          status: 'completed',
          startedAtMs: at,
          completedAtMs: at + 3600000,
          originalOffsetMinutes: 330,
          updatedAtMs: at,
        ),
      );
      other.box<WorkoutSyncOutboxEntity>().put(
        WorkoutSyncOutboxEntity(
          operationUuid: otherOperation,
          sessionUuid: otherWorkout,
          localRevision: 1,
          action: 'upsert',
          payloadJson: '{}',
          createdAtMs: at,
        ),
      );
      expect(outbox.pending().single.sessionUuid, workoutId);
      expect(
        ObjectBoxWorkoutOutbox(other).pending().single.sessionUuid,
        otherWorkout,
      );
      other.close();
      other = Store(getObjectBoxModel(), directory: otherDirectory.path);
      try {
        expect(
          ObjectBoxWorkoutOutbox(other).pending().single.sessionUuid,
          otherWorkout,
        );
        expect(
          other.box<WorkoutSessionEntity>().getAll().single.uuid,
          otherWorkout,
        );
        expect(outbox.pending().single.sessionUuid, workoutId);
        expect(
          store.box<WorkoutSessionEntity>().getAll().single.uuid,
          workoutId,
        );
      } finally {
        other.close();
      }
    } finally {
      otherDirectory.deleteSync(recursive: true);
    }
  });

  test('301 sets are blocked without discarding the finished workout', () {
    final active = begin();
    final box = store.box<WorkoutSetEntity>();
    final now = DateTime.utc(2026, 10, 25, 9).millisecondsSinceEpoch;
    for (var i = 0; i <= 300; i++) {
      box.put(
        WorkoutSetEntity(
          uuid:
              '00000000-0000-4000-b000-${i.toRadixString(16).padLeft(12, '0')}',
          exerciseUuid: exerciseId,
          position: i,
          updatedAtMs: now,
        ),
      );
    }
    engine.finishWorkout(
      workoutId,
      expectedRevision: active.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    expect(repository.getSession(workoutId)!.status, WorkoutStatus.completed);
    expect(outbox.pending(), isEmpty);
    expect(outbox.blockedCount(), 1);
    expect(
      outbox.acknowledge(
        operationUuid: operationId,
        localRevision: repository.getSession(workoutId)!.revision,
        serverRevision: 1,
        serverChangeSeq: 1,
      ),
      false,
    );
  });

  test('case variant session UUID never bypasses outbox deduplication', () {
    const upper = '00000000-0000-4000-ABCD-000000000101';
    final active = begin(id: upper);
    engine.finishWorkout(
      upper,
      expectedRevision: active.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    expect(outbox.pending(), hasLength(1));
    expect(outbox.pending().single.sessionUuid, upper.toLowerCase());
    store.runInTransaction(TxMode.write, () {
      outbox.enqueueCompletedInTransaction(upper);
    });
    expect(outbox.pending(), hasLength(1));
  });

  test('exact base (PR14) DB schema upgrades with unchanged IDs', () {
    final upgradeDir = Directory.systemTemp.createTempSync(
      'beyondrep-outbox-upgrade-',
    );
    try {
      final old = Store(
        pre_outbox.getObjectBoxModel(),
        directory: upgradeDir.path,
      );
      old.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: workoutId,
          name: 'Prior session',
          status: 'completed',
          startedAtMs: DateTime.utc(2026, 10, 24, 9).millisecondsSinceEpoch,
          completedAtMs: DateTime.utc(2026, 10, 24, 10).millisecondsSinceEpoch,
          originalOffsetMinutes: 330,
          updatedAtMs: DateTime.utc(2026, 10, 24, 10).millisecondsSinceEpoch,
        ),
      );
      old.close();
      final upgraded = Store(getObjectBoxModel(), directory: upgradeDir.path);
      try {
        expect(upgraded.box<WorkoutSessionEntity>().count(), 1);
        expect(
          upgraded.box<WorkoutSessionEntity>().getAll().single.uuid,
          workoutId,
        );
        expect(upgraded.box<WorkoutSyncOutboxEntity>().count(), 0);
      } finally {
        upgraded.close();
      }
    } finally {
      upgradeDir.deleteSync(recursive: true);
    }
  });

  test('pre-skip (PR #22 18aa4e4) DB upgrades and keeps restore state', () {
    final upgradeDir = Directory.systemTemp.createTempSync(
      'beyondrep-skip-upgrade-',
    );
    try {
      final old = Store(
        pre_restore_skip.getObjectBoxModel(),
        directory: upgradeDir.path,
      );
      old.box<WorkoutRestoreCursorEntity>().put(
        WorkoutRestoreCursorEntity(
          ownerAccountId: 'owner',
          cursorEpoch: 'epoch',
          nextCursor: 7,
        ),
      );
      old.close();
      final upgraded = Store(getObjectBoxModel(), directory: upgradeDir.path);
      try {
        expect(
          upgraded.box<WorkoutRestoreCursorEntity>().getAll().single.nextCursor,
          7,
        );
        expect(upgraded.box<WorkoutRestoreSkipEntity>().count(), 0);
        upgraded.box<WorkoutRestoreSkipEntity>().put(
          WorkoutRestoreSkipEntity(
            workoutUuid: workoutId,
            ownerAccountId: 'owner',
            serverChangeSeq: 8,
            cursorEpoch: 'epoch',
            skippedAtMs: 1,
          ),
        );
        expect(ObjectBoxWorkoutOutbox(upgraded).syncFlags(), {
          workoutId: WorkoutSyncFlag.needsReview,
        });
      } finally {
        upgraded.close();
      }
    } finally {
      upgradeDir.deleteSync(recursive: true);
    }
  });

  test(
    'an all-rep workout payload is byte-identical to the pre-seconds one',
    () {
      final active = withSet();
      engine.pauseWorkout(active.uuid, expectedRevision: active.revision);
      final paused = repository.getSession(active.uuid)!;
      engine.finishWorkout(
        workoutId,
        expectedRevision: paused.revision,
        finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
      );
      final golden = File('test/workouts/fixtures/rep_workout_payload.json')
          .readAsStringSync();
      expect(outbox.pending().single.payloadJson, golden);
      expect(golden, isNot(contains('duration_seconds')));
      expect(golden, isNot(contains('distance_meters')));
    },
  );

  test('drops are sent as a drops array only when a set has some', () {
    final active = engine.startWorkout(
      sessionUuid: workoutId,
      quickName: 'Push',
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 0,
    );
    repository.addExercise(
      WorkoutExerciseRecord(
        uuid: exerciseId,
        sessionUuid: workoutId,
        nameSnapshot: 'Bench press',
        position: 0,
      ),
    );
    var revision = repository.getSession(active.uuid)!.revision;
    for (final (i, drops) in [
      (0, const [SetDrop(loadGrams: 50000, reps: 4)]),
      (1, const <SetDrop>[]),
    ]) {
      repository.saveSet(
        sessionUuid: workoutId,
        expectedRevision: revision,
        set: WorkoutSetRecord(
          uuid: i == 0 ? setId : 'b0000000-0000-4000-8000-000000000002',
          exerciseUuid: exerciseId,
          position: i,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.completed,
          reps: 6,
          loadGrams: 60000,
          completedAtUtc: DateTime.utc(2026, 10, 25, 9, 15 + i),
          drops: drops,
        ),
      );
      revision = repository.getSession(workoutId)!.revision;
    }
    engine.finishWorkout(
      workoutId,
      expectedRevision: revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    final dto = jsonDecode(outbox.pending().single.payloadJson) as Map;
    final sets = ((dto['exercises'] as List).single as Map)['sets'] as List;
    expect((sets[0] as Map)['drops'], [
      {'load_grams': 50000, 'reps': 4},
    ]);
    expect((sets[1] as Map).containsKey('drops'), isFalse);
  });

  test('a completed timed set sends duration_seconds and no reps value', () {
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: 'builtin.v1.plank',
        name: 'Plank',
        inputMode: 'duration',
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
    final active = engine.startWorkout(
      sessionUuid: workoutId,
      quickName: 'Core',
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 0,
    );
    repository.addExercise(
      WorkoutExerciseRecord(
        uuid: exerciseId,
        sessionUuid: workoutId,
        definitionUuid: 'builtin.v1.plank',
        nameSnapshot: 'Plank',
        position: 0,
      ),
    );
    repository.saveSet(
      sessionUuid: workoutId,
      expectedRevision: repository.getSession(active.uuid)!.revision,
      set: WorkoutSetRecord(
        uuid: setId,
        exerciseUuid: exerciseId,
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        durationSeconds: 45,
        completedAtUtc: DateTime.utc(2026, 10, 25, 9, 15),
      ),
    );
    engine.finishWorkout(
      workoutId,
      expectedRevision: repository.getSession(workoutId)!.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    final dto = jsonDecode(outbox.pending().single.payloadJson) as Map;
    final set =
        ((dto['exercises'] as List).single as Map)['sets'].single as Map;
    expect(set['duration_seconds'], 45);
    expect(set['reps'], isNull);
  });

  test('a completed distance set sends distance_meters and no reps value', () {
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: 'custom-carry',
        name: 'Farmer carry',
        equipment: 'Dumbbell',
        inputMode: 'distance_load',
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
    final active = engine.startWorkout(
      sessionUuid: workoutId,
      quickName: 'Carries',
      startedAtUtc: DateTime.utc(2026, 10, 25, 9),
      originalOffsetMinutes: 0,
    );
    repository.addExercise(
      WorkoutExerciseRecord(
        uuid: exerciseId,
        sessionUuid: workoutId,
        definitionUuid: 'custom-carry',
        nameSnapshot: 'Farmer carry',
        equipmentSnapshot: 'Dumbbell',
        position: 0,
      ),
    );
    repository.saveSet(
      sessionUuid: workoutId,
      expectedRevision: repository.getSession(active.uuid)!.revision,
      set: WorkoutSetRecord(
        uuid: setId,
        exerciseUuid: exerciseId,
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        distanceMeters: 20,
        loadGrams: 60000,
        completedAtUtc: DateTime.utc(2026, 10, 25, 9, 15),
      ),
    );
    engine.finishWorkout(
      workoutId,
      expectedRevision: repository.getSession(workoutId)!.revision,
      finishedAtUtc: DateTime.utc(2026, 10, 25, 10),
    );
    final op = outbox.pending().single;
    final dto = jsonDecode(op.payloadJson) as Map;
    final set =
        ((dto['exercises'] as List).single as Map)['sets'].single as Map;
    expect(set['distance_meters'], 20);
    expect(set['load_grams'], 60000);
    expect(set['reps'], isNull);
    expect(set.containsKey('duration_seconds'), isFalse);
  });

  group('watch-origin workouts', () {
    final at = DateTime.utc(2026, 10, 25, 9).millisecondsSinceEpoch;

    void seedCompleted({
      String origin = 'beyondrep_watch',
      int? reps = 8,
      int? seconds,
    }) {
      store.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: workoutId,
          name: 'Watch session',
          status: 'completed',
          origin: origin,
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
          reps: reps,
          durationSeconds: seconds,
          loadGrams: reps == null ? null : 60000,
          completedAtMs: at + 60000,
          updatedAtMs: at + 60000,
        ),
      );
    }

    test('a completed watch-origin session queues a payload with origin '
        'beyondrep_watch', () {
      seedCompleted();
      store.runInTransaction(TxMode.write, () {
        outbox.enqueueCompletedInTransaction(workoutId);
      });
      final op = outbox.pending().single;
      final dto = jsonDecode(op.payloadJson) as Map<String, dynamic>;
      expect(dto['origin'], 'beyondrep_watch');
      expect(dto['workout_id'], workoutId);
    });

    test('the local check mirrors the server rules for metres', () {
      void seedMetres({int? reps, int? metres}) {
        store.box<WorkoutSyncOutboxEntity>().removeAll();
        store.box<WorkoutSessionEntity>().removeAll();
        store.box<WorkoutExerciseEntity>().removeAll();
        store.box<WorkoutSetEntity>().removeAll();
        seedCompleted(reps: reps);
        final box = store.box<WorkoutSetEntity>();
        box.put(box.getAll().single..distanceMeters = metres);
      }

      for (final (reps, metres) in [(8, 20), (null, 0), (null, 100001)]) {
        seedMetres(reps: reps, metres: metres);
        expect(
          () => store.runInTransaction(TxMode.write, () {
            outbox.enqueueCompletedInTransaction(workoutId, requireValid: true);
          }),
          throwsA(isA<InvalidCloudSnapshot>()),
          reason: 'reps $reps, metres $metres',
        );
        expect(store.box<WorkoutSyncOutboxEntity>().count(), 0);
      }
      for (final metres in [1, 100000]) {
        seedMetres(metres: metres);
        store.runInTransaction(TxMode.write, () {
          outbox.enqueueCompletedInTransaction(workoutId, requireValid: true);
        });
        final dto = jsonDecode(outbox.pending().single.payloadJson) as Map;
        final set =
            ((dto['exercises'] as List).single as Map)['sets'].single as Map;
        expect(set['distance_meters'], metres);
      }
    });

    test('requireValid throws InvalidCloudSnapshot and writes no row', () {
      seedCompleted(reps: null);
      expect(
        () => store.runInTransaction(TxMode.write, () {
          outbox.enqueueCompletedInTransaction(workoutId, requireValid: true);
        }),
        throwsA(
          isA<InvalidCloudSnapshot>().having(
            (e) => e.code,
            'code',
            'invalid_snapshot',
          ),
        ),
      );
      expect(store.box<WorkoutSyncOutboxEntity>().count(), 0);
    });

    test(
      'without requireValid an invalid snapshot is still queued blocked',
      () {
        seedCompleted(reps: null);
        store.runInTransaction(TxMode.write, () {
          outbox.enqueueCompletedInTransaction(workoutId);
        });
        expect(outbox.blockedCount(), 1);
      },
    );

    test('an over-long or untrimmed note is stored blocked, never sent', () {
      for (final bad in ['a' * 501, '\u{1F4AA}' * 501, ' edge ']) {
        store.box<WorkoutSyncOutboxEntity>().removeAll();
        store.box<WorkoutSessionEntity>().removeAll();
        store.box<WorkoutExerciseEntity>().removeAll();
        store.box<WorkoutSetEntity>().removeAll();
        seedCompleted();
        final box = store.box<WorkoutSessionEntity>();
        box.put(box.getAll().single..note = bad);
        store.runInTransaction(TxMode.write, () {
          outbox.enqueueCompletedInTransaction(workoutId);
        });
        final op = store.box<WorkoutSyncOutboxEntity>().getAll().single;
        expect(op.state, 'blocked', reason: bad.length.toString());
        expect(op.errorCode, 'invalid_snapshot');
      }
    });

    test('a 500 code point emoji note is queued pending', () {
      seedCompleted();
      final box = store.box<WorkoutSessionEntity>();
      final note = '\u{1F4AA}' * 500;
      box.put(box.getAll().single..note = note);
      store.runInTransaction(TxMode.write, () {
        outbox.enqueueCompletedInTransaction(workoutId);
      });
      final op = outbox.pending().single;
      expect((jsonDecode(op.payloadJson) as Map)['note'], note);
    });

    test('a watch-origin workout can be deleted with a delete operation', () {
      seedCompleted();
      final realIds = ObjectBoxWorkoutOutbox(store); // SingleUuid repeats ids.
      store.runInTransaction(TxMode.write, () {
        realIds.enqueueCompletedInTransaction(workoutId);
      });
      final result = realIds.deleteCompletedWorkout(
        sessionUuid: workoutId,
        expectedLocalRevision: 1,
        clock: () => DateTime.utc(2026, 10, 27),
      );
      expect(result, CompletedWorkoutDeleteResult.cloudDeleteQueued);
      expect(
        store.box<WorkoutSyncOutboxEntity>().getAll().map((o) => o.action),
        containsAll(['upsert', 'delete']),
      );
    });

    test('an unknown origin still cannot be queued', () {
      seedCompleted(origin: 'health_connect_import');
      expect(
        () => store.runInTransaction(TxMode.write, () {
          outbox.enqueueCompletedInTransaction(workoutId);
        }),
        throwsStateError,
      );
      expect(store.box<WorkoutSyncOutboxEntity>().count(), 0);
    });

    test('backfill picks up a completed watch workout', () {
      seedCompleted();
      expect(outbox.backfillCompleted(), 1);
      expect(
        (jsonDecode(outbox.pending().single.payloadJson) as Map)['origin'],
        'beyondrep_watch',
      );
    });
  });
}
