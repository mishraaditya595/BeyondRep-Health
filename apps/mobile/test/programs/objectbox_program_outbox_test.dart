import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_outbox.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/data/program_sync_entities.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/programs/domain/program_payload.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/objectbox.g.dart';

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

const _uuidA = '00000000-0000-4000-8000-0000000000a1';
const _uuidB = '00000000-0000-4000-8000-0000000000b2';

void main() {
  late Directory directory;
  late Store store;
  late ObjectBoxWorkoutLibraryRepository library;
  late ObjectBoxProgramOutbox outbox;
  late ObjectBoxProgramRepository programs;

  final workouts = <String>['tpl.a', 'tpl.b'];
  final today = DateTime(2026, 11, 25);

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-prog-outbox-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    library = ObjectBoxWorkoutLibraryRepository(store);
    outbox = ObjectBoxProgramOutbox(store);
    programs = ObjectBoxProgramRepository(store, programOutbox: outbox);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  TrainingProgramRecord import(String request, {bool makeActive = false}) =>
      programs.importProgram(
        requestUuid: request,
        program: catalogProgram('prog.synthetic', workouts),
        templateRows: {
          'tpl.a': [
            row('builtin.v1.synthetic-press'),
            row('builtin.v1.synthetic-plank', mode: 'duration'),
          ],
          'tpl.b': [row('builtin.v1.synthetic-row')],
        },
        templateNames: const {'tpl.a': 'Day A', 'tpl.b': 'Day B'},
        release: 4,
        makeActive: makeActive,
        localToday: today,
      );

  List<ProgramSyncOutboxEntity> entries() =>
      store.box<ProgramSyncOutboxEntity>().getAll();

  List<ProgramSyncOutboxEntity> pending() =>
      entries().where((e) => e.state == 'pending').toList();

  ProgramSnapshot snapshotOf(ProgramSyncOutboxEntity e) =>
      decodeProgramPayload(jsonDecode(e.payloadJson) as Map<String, Object?>);

  /// Sends and acknowledges every entry the way the upload lane would.
  void ackAll() {
    for (final op in outbox.nextBatch(50)) {
      outbox.markAttempted(op.operationUuid, 1);
      outbox.ack(
        op.operationUuid,
        op.expectedRevision + 1,
        op.expectedRevision + 1,
        ownerAccountId: _uuidA,
      );
    }
  }

  group('every content write leaves exactly one pending entry', () {
    test('importProgram', () {
      final p = import('00000000-0000-4000-8000-000000000001');
      final e = pending().single;
      expect(e.programUuid, p.uuid);
      expect(e.action, 'upsert');
      final s = snapshotOf(e);
      expect(s.name, 'Synthetic split');
      expect(s.sourceId, 'prog.synthetic');
      expect(s.sourceRelease, 4);
      expect(s.workouts.map((w) => w.name), ['Day A', 'Day B']);
      expect(s.order, [for (final w in s.workouts) w.workoutId]);
      final press = s.workouts[0].rows[0];
      expect(press.exercise.exerciseId, 'builtin.v1.synthetic-press');
      expect(press.exercise.isBuiltIn, isTrue);
      expect(press.exercise.primaryMuscles, ['chest']);
      expect(press.exercise.inputMode, 'reps_load');
      expect(press.notes, 'Slow');
      expect(s.workouts[0].rows[1].durationSeconds, 45);
    });

    test('createProgram', () {
      library.materializeCatalogExercise(
        id: 'builtin.v1.synthetic-press',
        name: 'Press',
        muscleGroup: 'Chest',
        equipment: 'Barbell',
        category: 'push',
        mode: 'reps_load',
        release: 4,
        primaryMuscles: const ['chest'],
        secondaryMuscles: const [],
      );
      final p = programs.createProgram(
        requestUuid: '00000000-0000-4000-8000-000000000002',
        name: 'Mine',
        description: 'Custom',
        workouts: const [
          DraftWorkoutSource(
            name: 'Only',
            description: '',
            rows: [
              PlanExerciseRecord(
                uuid: '00000000-0000-4000-8000-0000000000c1',
                exerciseUuid: 'builtin.v1.synthetic-press',
                position: 0,
                targetSets: 3,
                targetRepsMin: 5,
                targetRepsMax: 5,
              ),
            ],
          ),
        ],
        makeActive: true,
        localToday: today,
      );
      final s = snapshotOf(pending().single);
      expect(s.programId, p.uuid);
      expect(s.sourceId, 'custom');
      expect(s.description, 'Custom');
    });

    test('updateDetails, move, remove and addWorkout', () {
      final p = import('00000000-0000-4000-8000-000000000003');
      programs.updateDetails(p.uuid, name: 'Renamed', description: 'New');
      expect(pending(), hasLength(1));
      expect(snapshotOf(pending().single).name, 'Renamed');
      expect(snapshotOf(pending().single).description, 'New');

      programs.moveWorkout(p.uuid, 1, 0);
      expect(pending(), hasLength(1));
      final moved = snapshotOf(pending().single);
      expect(moved.order, [p.routine[1], p.routine[0]]);

      programs.removeWorkout(p.uuid, p.routine[1]);
      expect(pending(), hasLength(1));
      final archivedB = snapshotOf(pending().single);
      expect(archivedB.workouts.map((w) => w.name), ['Day A']);
      expect(archivedB.order, [p.routine[0]]);

      final added = programs.addWorkout(
        p.uuid,
        const DraftWorkoutSource(
          name: 'Extra',
          description: '',
          rows: [
            PlanExerciseRecord(
              uuid: '00000000-0000-4000-8000-0000000000c2',
              exerciseUuid: 'builtin.v1.synthetic-press',
              position: 0,
              targetSets: 2,
              targetRepsMin: 10,
              targetRepsMax: 10,
            ),
          ],
        ),
        requestUuid: '00000000-0000-4000-8000-0000000000d1',
      );
      expect(pending(), hasLength(1));
      final afterAdd = snapshotOf(pending().single);
      expect(afterAdd.order.last, added);
      expect(afterAdd.workouts.map((w) => w.name), ['Day A', 'Extra']);
    });

    test('queues a v2 payload whose order is the routine', () {
      final p = import('00000000-0000-4000-8000-000000000010');
      programs.moveWorkout(p.uuid, 1, 0);
      final json = jsonDecode(pending().single.payloadJson) as Map;
      expect(json['schema_version'], 2);
      expect(json.keys, isNot(contains('days')));
      expect(json.keys, isNot(contains('first_day_weekday')));
      expect(json['order'], [p.routine[1], p.routine[0]]);
      expect(
        [for (final w in json['workouts'] as List) w['workout_id']],
        [p.routine[1], p.routine[0]],
      );
    });

    test(
      'leaves an attempted v1 entry byte-equal when a new edit is queued',
      () {
        final p = import('00000000-0000-4000-8000-000000000011');
        final first = pending().single;
        store.box<ProgramSyncOutboxEntity>().put(
          first
            ..payloadJson = '{"schema_version":1,"legacy":true}'
            ..state = 'attempted'
            ..attempts = 1,
        );
        programs.updateDetails(p.uuid, name: 'Later', description: '');
        final kept = entries().firstWhere((e) => e.state == 'attempted');
        expect(kept.operationUuid, first.operationUuid);
        expect(kept.payloadJson, '{"schema_version":1,"legacy":true}');
        final queued = pending().single;
        expect((jsonDecode(queued.payloadJson) as Map)['schema_version'], 2);
        // The attempted entry goes first, unchanged.
        expect(outbox.nextBatch(5).single.payloadJson, kept.payloadJson);
      },
    );

    test('a program-owned workout saved in the editor', () {
      final p = import('00000000-0000-4000-8000-000000000004');
      final planUuid = p.routine[0];
      final plan = library.getPlan(planUuid)!;
      library.savePlan(
        uuid: planUuid,
        name: plan.name,
        description: plan.description,
        exercises: [
          for (final r in plan.exercises)
            PlanExerciseRecord(
              uuid: r.uuid,
              exerciseUuid: r.exerciseUuid,
              position: r.position,
              targetSets: r.targetSets,
              targetRepsMin: r.targetRepsMin,
              targetRepsMax: r.targetRepsMax,
              targetDurationSeconds: r.targetDurationSeconds,
              restSeconds: r.restSeconds,
              notes: 'Edited note',
            ),
        ],
        expectedUpdatedAtMs: plan.updatedAtMs,
      );
      expect(pending(), hasLength(1));
      expect(
        snapshotOf(pending().single).workouts[0].rows.first.notes,
        'Edited note',
      );
    });

    test('a program with carry and weighted hold rows is queued, not '
        'rejected', () {
      programs.importProgram(
        requestUuid: '00000000-0000-4000-8000-000000000012',
        program: catalogProgram('prog.synthetic', const ['tpl.c']),
        templateRows: {
          'tpl.c': [
            row('builtin.v1.synthetic-hold', mode: 'duration_load'),
            row('builtin.v1.synthetic-carry', mode: 'distance_load'),
          ],
        },
        templateNames: const {'tpl.c': 'Strongman'},
        release: 8,
        makeActive: false,
        localToday: today,
      );
      final rows = snapshotOf(pending().single).workouts.single.rows;
      expect(rows.map((r) => r.exercise.inputMode), [
        'duration_load',
        'distance_load',
      ]);
      expect(rows.map((r) => r.durationSeconds), [45, null]);
      expect(entries().where((e) => e.state == 'rejected'), isEmpty);
    });

    test('a standalone saved workout enqueues nothing', () {
      library.savePlan(
        uuid: '00000000-0000-4000-8000-0000000000e1',
        name: 'Old plan',
        description: '',
        exercises: const [],
      );
      expect(entries(), isEmpty);
    });
  });

  test('setActive leaves the entry untouched and enqueues nothing', () {
    final p = import('00000000-0000-4000-8000-000000000005');
    final before = pending().single;
    programs.setActive(p.uuid, true, today);
    programs.setActive(p.uuid, false, today);
    final after = pending().single;
    expect(after.operationUuid, before.operationUuid);
    expect(after.payloadJson, before.payloadJson);
    expect(entries(), hasLength(1));
    expect(after.payloadJson, isNot(contains('active')));
  });

  test('payload never carries the active flag or local timestamps', () {
    import('00000000-0000-4000-8000-000000000006', makeActive: true);
    final text = pending().single.payloadJson.toLowerCase();
    for (final word in [
      'active',
      'activated',
      'created',
      'updated',
      'archiv',
    ]) {
      expect(text, isNot(contains(word)), reason: word);
    }
  });

  test('a failure after the write rolls back the change and the entry', () {
    final p = import('00000000-0000-4000-8000-000000000007');
    final before = pending().single;
    outbox.debugAfterEnqueue = () => throw StateError('boom');
    expect(
      () => programs.updateDetails(p.uuid, name: 'Nope', description: ''),
      throwsStateError,
    );
    expect(programs.getProgram(p.uuid)!.name, 'Synthetic split');
    expect(pending().single.operationUuid, before.operationUuid);
    expect(snapshotOf(pending().single).name, 'Synthetic split');
    outbox.debugAfterEnqueue = null;
    expect(
      () => import('00000000-0000-4000-8000-000000000008'),
      returnsNormally,
    );
    outbox.debugAfterEnqueue = () => throw StateError('boom');
    expect(
      () => import('00000000-0000-4000-8000-000000000009'),
      throwsStateError,
    );
    expect(programs.getProgram('00000000-0000-4000-8000-000000000009'), isNull);
    expect(entries(), hasLength(2));
  });

  test('newer snapshot supersedes a never-sent pending entry', () {
    final p = import('00000000-0000-4000-8000-00000000000a');
    final first = pending().single;
    programs.updateDetails(p.uuid, name: 'Second', description: '');
    programs.updateDetails(p.uuid, name: 'Third', description: '');
    final only = entries().single;
    expect(only.state, 'pending');
    expect(only.operationUuid, isNot(first.operationUuid));
    expect(snapshotOf(only).name, 'Third');
    expect(outbox.nextBatch(10).single.operationUuid, only.operationUuid);
    expect(outbox.pendingCount(), 1);
  });

  test('attempted entry is resent with its own operation UUID before the '
      'newer one', () {
    final p = import('00000000-0000-4000-8000-00000000000b');
    final first = outbox.nextBatch(10).single;
    outbox.markAttempted(first.operationUuid, 100);
    programs.updateDetails(p.uuid, name: 'Newer', description: '');
    expect(entries().map((e) => e.state).toList()..sort(), [
      'attempted',
      'pending',
    ]);
    // The attempted entry goes first, unchanged.
    final retry = outbox.nextBatch(10).single;
    expect(retry.operationUuid, first.operationUuid);
    expect(retry.payloadJson, first.payloadJson);
    expect(retry.expectedRevision, 0);
    outbox.markAttempted(retry.operationUuid, 200);
    expect(entries().firstWhere((e) => e.state == 'attempted').attempts, 2);
    // Another edit while attempted keeps one pending entry, the newest.
    programs.updateDetails(p.uuid, name: 'Newest', description: '');
    expect(entries(), hasLength(2));
    expect(
      snapshotOf(entries().firstWhere((e) => e.state == 'pending')).name,
      'Newest',
    );
    // After the ack the newer snapshot goes out against the new revision.
    expect(
      outbox.ack(
        retry.operationUuid,
        1,
        5,
        ownerAccountId: _uuidA,
        cursorEpoch: 'epoch-1',
      ),
      isTrue,
    );
    final next = outbox.nextBatch(10).single;
    expect(next.expectedRevision, 1);
    expect(snapshotOf(entries().single).name, 'Newest');
  });

  test('archive sends a delete once the server knows the program', () {
    final p = import('00000000-0000-4000-8000-00000000000c');
    ackAll();
    expect(entries(), isEmpty);
    programs.archiveProgram(p.uuid, 1000);
    final e = entries().single;
    expect(e.action, 'delete');
    expect(e.state, 'pending');
    expect(e.payloadJson, 'null');
    final op = outbox.nextBatch(10).single;
    expect(op.action, 'delete');
    expect(op.expectedRevision, 1);
  });

  test('archive drops a never-sent program and sends no delete', () {
    final p = import('00000000-0000-4000-8000-00000000000d');
    programs.archiveProgram(p.uuid, 1000);
    expect(entries(), isEmpty);
    expect(store.box<ProgramRemoteStateEntity>().isEmpty(), isTrue);
  });

  test('archive after an attempted upsert queues a delete behind it', () {
    final p = import('00000000-0000-4000-8000-00000000000e');
    outbox.markAttempted(outbox.nextBatch(1).single.operationUuid, 1);
    programs.archiveProgram(p.uuid, 1000);
    expect(entries().map((e) => '${e.state}/${e.action}').toList()..sort(), [
      'attempted/upsert',
      'pending/delete',
    ]);
    expect(outbox.nextBatch(10).single.action, 'upsert');
  });

  test('a program over 512 KiB is refused and nothing is written', () {
    for (var i = 0; i < 5; i++) {
      library.materializeCatalogExercise(
        id: 'builtin.v1.big-$i',
        name: 'Big $i',
        muscleGroup: 'Chest',
        equipment: 'Barbell',
        category: 'push',
        mode: 'reps_load',
        release: 4,
        primaryMuscles: const ['chest'],
        secondaryMuscles: const [],
      );
    }
    var n = 0;
    final workouts = [
      for (var w = 0; w < 5; w++)
        DraftWorkoutSource(
          name: 'Big $w',
          description: '',
          rows: [
            for (var r = 0; r < 100; r++)
              PlanExerciseRecord(
                uuid:
                    '00000000-0000-4000-8000-${(0x1000 + n++).toRadixString(16).padLeft(12, '0')}',
                exerciseUuid: 'builtin.v1.big-$w',
                position: r,
                targetSets: 3,
                targetRepsMin: 5,
                targetRepsMax: 5,
                notes: 'n' * 1000,
              ),
          ],
        ),
    ];
    expect(
      () => programs.createProgram(
        requestUuid: '00000000-0000-4000-8000-00000000000f',
        name: 'Huge',
        description: '',
        workouts: workouts,
        makeActive: false,
        localToday: today,
      ),
      throwsA(isA<ProgramTooLargeToBackUp>()),
    );
    expect(programs.listPrograms(), isEmpty);
    expect(store.box<WorkoutPlanEntity>().isEmpty(), isTrue);
    expect(store.box<PlanExerciseEntity>().isEmpty(), isTrue);
    expect(entries(), isEmpty);
  });

  group('backfillPrograms', () {
    test('enqueues live programs with no entry and no remote state once', () {
      final a = import('00000000-0000-4000-8000-000000000011');
      final b = import('00000000-0000-4000-8000-000000000012');
      final c = import('00000000-0000-4000-8000-000000000013');
      final gone = import('00000000-0000-4000-8000-000000000014');
      programs.archiveProgram(gone.uuid, 1);
      store.box<ProgramSyncOutboxEntity>().removeAll();
      store.box<ProgramRemoteStateEntity>().put(
        ProgramRemoteStateEntity(
          programUuid: c.uuid,
          ownerAccountId: _uuidA,
          serverRevision: 3,
          serverChangeSeq: 9,
        ),
      );
      // b already has an entry.
      programs.updateDetails(b.uuid, name: 'Has entry', description: '');
      expect(entries(), hasLength(1));
      expect(outbox.backfillPrograms(), 1);
      expect(entries().map((e) => e.programUuid).toSet(), {a.uuid, b.uuid});
      expect(outbox.backfillPrograms(), 0);
      expect(entries(), hasLength(2));
    });
  });

  test('nextBatch returns one entry per program and skips conflicts', () {
    final a = import('00000000-0000-4000-8000-000000000021');
    final b = import('00000000-0000-4000-8000-000000000022');
    programs.updateDetails(b.uuid, name: 'B2', description: '');
    final batch = outbox.nextBatch(10);
    expect(batch.map((o) => o.programUuid).toSet(), {a.uuid, b.uuid});
    expect(batch, hasLength(2));
    expect(outbox.nextBatch(1), hasLength(1));
    outbox.markConflict(
      batch.firstWhere((o) => o.programUuid == a.uuid).operationUuid,
    );
    expect(outbox.nextBatch(10).single.programUuid, b.uuid);
    expect(outbox.pendingCount(), 2); // the conflict still counts as waiting
  });

  test('ack stores the server revision and removes the entry', () {
    final p = import('00000000-0000-4000-8000-000000000031');
    final op = outbox.nextBatch(1).single;
    outbox.markAttempted(op.operationUuid, 5);
    expect(
      outbox.ack(
        op.operationUuid,
        1,
        7,
        ownerAccountId: _uuidB,
        cursorEpoch: 'e1',
      ),
      isTrue,
    );
    expect(entries(), isEmpty);
    final remote = store.box<ProgramRemoteStateEntity>().getAll().single;
    expect(
      [remote.programUuid, remote.serverRevision, remote.serverChangeSeq],
      [p.uuid, 1, 7],
    );
    expect(remote.ownerAccountId, _uuidB);
    expect(remote.deleted, isFalse);
    expect(
      outbox.ack(op.operationUuid, 1, 7, ownerAccountId: _uuidB),
      isFalse,
      reason: 'a late duplicate ack changes nothing',
    );
    expect(outbox.pendingCount(), 0);
  });

  test('a delete ack marks the remote state deleted', () {
    final p = import('00000000-0000-4000-8000-000000000032');
    ackAll();
    programs.archiveProgram(p.uuid, 2);
    final op = outbox.nextBatch(1).single;
    outbox.markAttempted(op.operationUuid, 5);
    outbox.ack(op.operationUuid, 2, 8, ownerAccountId: _uuidA);
    expect(
      store.box<ProgramRemoteStateEntity>().getAll().single.deleted,
      isTrue,
    );
    expect(entries(), isEmpty);
  });

  test('a rejected entry never blocks a newer snapshot or other programs', () {
    final a = import('00000000-0000-4000-8000-000000000041');
    final b = import('00000000-0000-4000-8000-000000000042');
    final op = outbox.nextBatch(10).firstWhere((o) => o.programUuid == a.uuid);
    outbox.markAttempted(op.operationUuid, 1);
    outbox.markRejected(op.operationUuid, 'validation');
    final rejected = entries().firstWhere((e) => e.programUuid == a.uuid);
    expect(rejected.state, 'rejected');
    expect(rejected.errorCode, 'validation');
    expect(outbox.nextBatch(10).single.programUuid, b.uuid);
    programs.updateDetails(a.uuid, name: 'Fixed', description: '');
    expect(outbox.nextBatch(10).map((o) => o.programUuid).toSet(), {
      a.uuid,
      b.uuid,
    });
    expect(
      entries().where((e) => e.programUuid == a.uuid).map((e) => e.state),
      ['pending'],
      reason: 'a newer snapshot replaces the rejected entry',
    );
  });
}
