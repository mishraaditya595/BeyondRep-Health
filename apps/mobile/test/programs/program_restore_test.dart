import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/account/account_auth_controller.dart';
import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_outbox.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_restore_importer.dart';
import 'package:beyondrep/features/programs/data/program_restore_transport.dart';
import 'package:beyondrep/features/programs/data/program_sync_entities.dart';
import 'package:beyondrep/features/programs/data/program_upload_transport.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/programs/domain/program_payload.dart';
import 'package:beyondrep/features/programs/domain/program_remote_models.dart';
import 'package:beyondrep/features/sync/workout_upload_coordinator.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/objectbox.g.dart';

import '../support/fake_account_auth.dart';

const _p1 = '00000000-0000-4000-8000-000000000a01';
const _p2 = '00000000-0000-4000-8000-000000000a02';
const _w1 = '00000000-0000-4000-8000-000000000b01';
const _w2 = '00000000-0000-4000-8000-000000000b02';
const _epoch = '00000000-0000-4000-8000-0000000000e1';
const _epoch2 = '00000000-0000-4000-8000-0000000000e2';
const _press = 'builtin.v1.synthetic-press';
const _custom = '00000000-0000-4000-8000-000000000c01';

ExerciseSnapshot _exercise(
  String id, {
  String name = 'Cloud press',
  bool builtIn = false,
}) => ExerciseSnapshot(
  exerciseId: id,
  name: name,
  muscleGroup: 'Chest',
  equipment: 'Barbell',
  movementCategory: 'push',
  inputMode: 'reps_load',
  primaryMuscles: const ['chest'],
  secondaryMuscles: const [],
  isBuiltIn: builtIn,
);

ProgramRowSnapshot _row(
  String rowId,
  ExerciseSnapshot exercise,
  int position,
) => ProgramRowSnapshot(
  rowId: rowId,
  position: position,
  targetSets: 3,
  repsMin: 5,
  repsMax: 8,
  durationSeconds: null,
  restSeconds: 90,
  notes: 'note $rowId',
  exercise: exercise,
);

/// Two workouts in the order [_w1], [_w2] (or [_w2], [_w1] when [reversed]),
/// unless [withSecond] is false.
ProgramSnapshot _snapshot(
  String id, {
  String name = 'Cloud program',
  bool withSecond = true,
  bool reversed = false,
  String firstWorkoutName = 'Cloud day A',
  ExerciseSnapshot? firstExercise,
}) => ProgramSnapshot(
  programId: id,
  name: name,
  description: 'Cloud description',
  sourceId: 'custom',
  sourceRelease: 0,
  order: withSecond ? (reversed ? [_w2, _w1] : [_w1, _w2]) : [_w1],
  workouts: [
    ProgramWorkoutSnapshot(
      workoutId: _w1,
      name: firstWorkoutName,
      description: 'A',
      rows: [
        _row(
          '00000000-0000-4000-8000-000000000d01',
          firstExercise ?? _exercise(_press, builtIn: true),
          0,
        ),
        _row(
          '00000000-0000-4000-8000-000000000d02',
          _exercise(_custom, name: 'Cloud custom move'),
          1,
        ),
      ],
    ),
    if (withSecond)
      ProgramWorkoutSnapshot(
        workoutId: _w2,
        name: 'Cloud day B',
        description: 'B',
        rows: [
          _row(
            '00000000-0000-4000-8000-000000000d03',
            _exercise(_custom, name: 'Cloud custom move'),
            0,
          ),
        ],
      ),
  ],
);

ProgramRemoteChange _live(
  String id,
  int revision,
  int seq, {
  ProgramSnapshot? snapshot,
}) => ProgramRemoteChange(
  programUuid: id,
  serverRevision: revision,
  changeSeq: seq,
  deleted: false,
  snapshot: snapshot ?? _snapshot(id),
);

ProgramRemoteChange _gone(String id, int revision, int seq) =>
    ProgramRemoteChange(
      programUuid: id,
      serverRevision: revision,
      changeSeq: seq,
      deleted: true,
      snapshot: null,
    );

ProgramRestorePage _page(
  List<ProgramRemoteChange> changes, {
  String epoch = _epoch,
  bool more = false,
}) => ProgramRestorePage(
  cursorEpoch: epoch,
  cursorReset: false,
  nextCursor: changes.isEmpty ? 0 : changes.last.changeSeq,
  hasMore: more,
  changes: changes,
);

ProgramRestorePage _reset(String epoch) => ProgramRestorePage(
  cursorEpoch: epoch,
  cursorReset: true,
  nextCursor: 0,
  hasMore: false,
  changes: const [],
);

class _RestoreTransport implements ProgramRestoreTransport {
  final requests = <({int afterSeq, String? epoch})>[];
  final limits = <int>[];
  final log = <String>[];
  Future<ProgramRestorePage> Function(int afterSeq, String? epoch)? handler;

  @override
  Future<ProgramRestorePage> fetchPage({
    required int afterSeq,
    required String? cursorEpoch,
    int limit = 100,
  }) async {
    requests.add((afterSeq: afterSeq, epoch: cursorEpoch));
    limits.add(limit);
    log.add('fetch');
    final impl = handler;
    if (impl != null) return impl(afterSeq, cursorEpoch);
    return _page(const [], epoch: _epoch);
  }
}

class _UploadTransport implements ProgramUploadTransport {
  final sent = <ProgramSyncOperation>[];
  List<String>? log;
  Future<Map<String, dynamic>> Function(ProgramSyncOperation op)? handler;
  Future<ProgramRemoteLookup> Function(String programUuid)? lookupHandler;

  @override
  Future<Map<String, dynamic>> send(ProgramSyncOperation operation) async {
    sent.add(operation);
    log?.add('send');
    final impl = handler;
    if (impl != null) return impl(operation);
    return {
      'result': 'applied',
      'revision': operation.expectedRevision + 1,
      'change_seq': operation.expectedRevision + 10,
      'replay': false,
      'processing': 'processed',
    };
  }

  @override
  Future<ProgramRemoteLookup> lookup(String programUuid) async {
    final impl = lookupHandler;
    if (impl != null) return impl(programUuid);
    return const ProgramRemoteLookup(cursorEpoch: _epoch, change: null);
  }
}

CatalogProgram _catalog(String name) => CatalogProgram(
  id: 'prog.synthetic',
  name: name,
  description: '',
  goals: const ['general'],
  level: 'beginner',
  daysPerWeek: 1,
  estimatedMinutes: 30,
  equipment: const ['barbell'],
  workouts: const ['tpl.a'],
);

TemplateRowInput _templateRow() => (
  exercise: (
    id: _press,
    name: 'Local press',
    muscleGroup: 'Chest',
    equipment: 'Barbell',
    category: 'push',
    mode: 'reps_load',
    primaryMuscles: const ['chest'],
    secondaryMuscles: const <String>[],
  ),
  sets: 3,
  repsMin: 5,
  repsMax: 5,
  durationSeconds: null,
  restSeconds: 90,
  note: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store store;
  late ObjectBoxProgramOutbox outbox;
  late ObjectBoxProgramRepository programs;
  late ObjectBoxProgramRestoreImporter importer;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('beyondrep-prog-restore-');
    store = Store(getObjectBoxModel(), directory: dir.path);
    outbox = ObjectBoxProgramOutbox(store);
    programs = ObjectBoxProgramRepository(store, programOutbox: outbox);
    importer = ObjectBoxProgramRestoreImporter(store, accountId: accountA);
  });

  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  TrainingProgramRecord make(
    String id, {
    String name = 'Synthetic split',
    bool active = true,
  }) => programs.importProgram(
    requestUuid: id,
    program: _catalog(name),
    templateRows: {
      'tpl.a': [_templateRow()],
    },
    templateNames: const {'tpl.a': 'Day A'},
    release: 4,
    makeActive: active,
    localToday: DateTime(2026, 11, 29),
  );

  ProgramRestoreApplied apply(
    ProgramRestorePage page, {
    int afterSeq = 0,
    String? epoch,
  }) => importer.applyPage(page, afterSeq: afterSeq, requestedEpoch: epoch);

  TrainingProgramEntity? program(String id) => store
      .box<TrainingProgramEntity>()
      .getAll()
      .where((p) => p.uuid == id)
      .firstOrNull;
  List<WorkoutPlanEntity> plansOf(String id) => store
      .box<WorkoutPlanEntity>()
      .getAll()
      .where((p) => p.programUuid == id)
      .toList();
  List<PlanExerciseEntity> rowsOf(String planUuid) =>
      store
          .box<PlanExerciseEntity>()
          .getAll()
          .where((r) => r.planUuid == planUuid)
          .toList()
        ..sort((a, b) => a.position.compareTo(b.position));
  List<ProgramDayEntity> daysOf(String id) =>
      store
          .box<ProgramDayEntity>()
          .getAll()
          .where((d) => d.programUuid == id)
          .toList()
        ..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
  ProgramRemoteStateEntity? remote(String id) => store
      .box<ProgramRemoteStateEntity>()
      .getAll()
      .where((r) => r.programUuid == id)
      .firstOrNull;
  List<ProgramSyncOutboxEntity> entries() =>
      store.box<ProgramSyncOutboxEntity>().getAll();
  List<ProgramSyncNoticeEntity> notices() =>
      store.box<ProgramSyncNoticeEntity>().getAll();
  ExerciseDefinitionEntity? exercise(String id) => store
      .box<ExerciseDefinitionEntity>()
      .getAll()
      .where((e) => e.uuid == id)
      .firstOrNull;

  group('page decoding', () {
    Map<String, Object?> body({
      Object? changes,
      bool reset = false,
      bool more = false,
      int next = 4,
      Object? epoch = _epoch,
      Object? schema = 1,
    }) => {
      'schema_version': schema,
      'cursor_epoch': epoch,
      'cursor_reset': reset,
      'next_cursor': next,
      'has_more': more,
      'changes': changes ?? <Object?>[],
    };

    Map<String, Object?> change(String id, int seq, {bool deleted = false}) => {
      'program_id': id,
      'server_revision': 2,
      'change_seq': seq,
      'deleted': deleted,
      'payload': deleted ? null : encodeProgramPayload(_snapshot(id)),
    };

    ProgramRestorePage decode(
      Object? raw, {
      int afterSeq = 0,
      String? epoch,
      int limit = 100,
    }) => ProgramRestorePage.decode(
      raw,
      afterSeq: afterSeq,
      limit: limit,
      requestedEpoch: epoch,
    );

    test('a valid page decodes live changes and tombstones', () {
      final page = decode(
        body(changes: [change(_p1, 3), change(_p2, 4, deleted: true)]),
      );
      expect(page.changes, hasLength(2));
      expect(page.changes.first.snapshot!.name, 'Cloud program');
      expect(page.changes.last.deleted, isTrue);
      expect(page.nextCursor, 4);
    });

    test('a duplicate program, a wrong order or a stale epoch is refused', () {
      expect(
        () => decode(body(changes: [change(_p1, 3), change(_p1, 4)])),
        throwsA(isA<ProgramFeedException>()),
      );
      expect(
        () => decode(body(changes: [change(_p1, 4), change(_p2, 3)])),
        throwsA(isA<ProgramFeedException>()),
      );
      expect(
        () => decode(
          body(changes: [change(_p1, 4)]),
          epoch: _epoch2,
          afterSeq: 1,
        ),
        throwsA(isA<ProgramFeedException>()),
      );
      expect(
        () => decode(body(schema: 2)),
        throwsA(isA<ProgramFeedException>()),
      );
    });

    test('a newer schema is told apart from a broken change', () {
      String codeOf(Object? raw) {
        try {
          decode(raw);
        } on ProgramFeedException catch (e) {
          return e.code;
        }
        return 'none';
      }

      expect(codeOf(body(schema: 2)), 'newer_schema');
      final newer = change(_p1, 3);
      (newer['payload'] as Map<String, dynamic>)['schema_version'] = 3;
      expect(codeOf(body(changes: [newer])), 'newer_schema');
      final broken = change(_p1, 3);
      (broken['payload'] as Map<String, dynamic>)['name'] = '';
      expect(codeOf(body(changes: [broken])), 'invalid_change');
      expect(
        codeOf(
          body(
            changes: [
              {'program_id': _p1},
            ],
          ),
        ),
        'invalid_change',
      );
    });

    test('a cursor reset carries no changes', () {
      final page = decode(body(reset: true, next: 0));
      expect(page.cursorReset, isTrue);
      expect(
        () => decode(body(reset: true, next: 0, changes: [change(_p1, 3)])),
        throwsA(isA<ProgramFeedException>()),
      );
    });
  });

  group('importing changes', () {
    test('a new program arrives inactive with its workouts program-owned, '
        'reusing local exercises and creating missing ones', () {
      store.box<ExerciseDefinitionEntity>().put(
        ExerciseDefinitionEntity(
          uuid: _press,
          name: 'Local press',
          isBuiltIn: true,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      final applied = apply(_page([_live(_p1, 1, 3)]));
      expect(applied.imported, 1);
      final p = program(_p1)!;
      expect(p.isActive, isFalse);
      expect(p.archivedAtMs, isNull);
      expect(p.name, 'Cloud program');
      expect(p.routineVersion, 1);
      final plans = plansOf(_p1)..sort((a, b) => a.uuid.compareTo(b.uuid));
      expect(plans.map((e) => e.uuid), [_w1, _w2]);
      expect(plans.map((e) => e.name), ['Cloud day A', 'Cloud day B']);
      expect(rowsOf(_w1).map((r) => r.exerciseUuid), [_press, _custom]);
      expect(rowsOf(_w1).first.restSeconds, 90);
      expect(rowsOf(_w1).first.notes, startsWith('note'));
      expect(rowsOf(_w2), hasLength(1));
      final days = daysOf(_p1);
      expect(days.map((d) => d.planUuid), [_w1, _w2]);
      expect(days.map((d) => d.dayIndex), [0, 1]);
      expect(exercise(_press)!.name, 'Local press');
      final created = exercise(_custom)!;
      expect(created.name, 'Cloud custom move');
      expect(created.isBuiltIn, isFalse);
      final state = remote(_p1)!;
      expect([state.serverRevision, state.serverChangeSeq], [1, 3]);
      expect(state.cursorEpoch, _epoch);
      expect(state.deleted, isFalse);
      expect(importer.readCursor().nextCursor, 3);
      expect(importer.readCursor().epoch, _epoch);
      expect(entries(), isEmpty, reason: 'a restore never echoes an upload');
    });

    test('restores order from v2', () {
      apply(
        _page([_live(_p1, 1, 3, snapshot: _snapshot(_p1, reversed: true))]),
      );
      expect(daysOf(_p1).map((d) => d.planUuid), [_w2, _w1]);
      expect(daysOf(_p1).map((d) => d.dayIndex), [0, 1]);
      expect(program(_p1)!.routineVersion, 1);
    });

    test('restores a v1 page entry as a routine', () {
      final v1 = jsonDecode(
        File('../../contracts/program_backup/v1/fixtures/valid/full.json')
            .readAsStringSync(),
      ) as Map<String, Object?>;
      final id = v1['program_id']! as String;
      final change = ProgramRemoteChange.decode({
        'program_id': id,
        'server_revision': 1,
        'change_seq': 3,
        'deleted': false,
        'payload': v1,
      });
      apply(_page([change]));
      final planIds = [for (final d in daysOf(id)) d.planUuid];
      expect(planIds, change.snapshot!.order);
      expect(planIds.toSet(), hasLength(planIds.length));
      expect(entries(), isEmpty);
    });

    test('matches uppercase workout ids and uploads a lowercase order', () {
      final upper = _w1.toUpperCase();
      final payload = encodeProgramPayload(_snapshot(_p1));
      ((payload['workouts']! as List)[0] as Map)['workout_id'] = upper;
      final change = ProgramRemoteChange.decode({
        'program_id': _p1,
        'server_revision': 1,
        'change_seq': 3,
        'deleted': false,
        'payload': payload,
      });
      expect((payload['order']! as List)[0], _w1, reason: 'wire is lowercase');
      apply(_page([change]));
      expect(daysOf(_p1).map((d) => d.planUuid), [upper, _w2]);
      expect(plansOf(_p1).map((e) => e.uuid), containsAll([upper, _w2]));
      // Editing the restored program uploads a lowercase order again.
      programs.updateDetails(_p1, name: 'Edited', description: '');
      final sent = jsonDecode(entries().single.payloadJson) as Map;
      expect(sent['schema_version'], 2);
      expect(sent['order'], [_w1, _w2]);
    });

    test('a restored program never becomes active or replaces the active '
        'one', () {
      make(_p2);
      apply(_page([_live(_p1, 1, 3)]));
      expect(program(_p2)!.isActive, isTrue);
      expect(program(_p1)!.isActive, isFalse);
    });

    test('replaying the same page changes nothing', () {
      apply(_page([_live(_p1, 1, 3)]));
      final again = apply(_page([_live(_p1, 1, 3)]));
      expect(again.alreadyApplied, isTrue);
      expect(again.imported, 0);
      expect(plansOf(_p1), hasLength(2));
      expect(store.box<TrainingProgramEntity>().count(), 1);
    });

    test('the same revision after a cursor reset is not imported again', () {
      apply(_page([_live(_p1, 1, 3)]));
      final before = program(_p1)!.updatedAtMs;
      apply(_reset(_epoch2), afterSeq: 3, epoch: _epoch);
      expect(importer.readCursor().nextCursor, 0);
      expect(importer.readCursor().epoch, _epoch2);
      final replay = apply(
        _page([_live(_p1, 1, 3)], epoch: _epoch2),
        epoch: _epoch2,
      );
      expect(replay.imported, 0);
      expect(program(_p1)!.updatedAtMs, before);
      expect(remote(_p1)!.cursorEpoch, _epoch2);
    });

    test('a newer revision replaces the content and keeps the active flag', () {
      apply(_page([_live(_p1, 1, 3)]));
      final row = program(_p1)!..isActive = true;
      store.box<TrainingProgramEntity>().put(row);
      final newer = _snapshot(
        _p1,
        name: 'Renamed in the cloud',
        withSecond: false,
        firstWorkoutName: 'Renamed day A',
        firstExercise: _exercise(
          '00000000-0000-4000-8000-000000000c09',
          name: 'Swapped move',
        ),
      );
      final applied = apply(
        _page([_live(_p1, 2, 8, snapshot: newer)], epoch: _epoch),
        afterSeq: 3,
        epoch: _epoch,
      );
      expect(applied.imported, 1);
      final p = program(_p1)!;
      expect(p.name, 'Renamed in the cloud');
      expect(p.isActive, isTrue);
      final plans = {for (final e in plansOf(_p1)) e.uuid: e};
      expect(plans[_w1]!.name, 'Renamed day A');
      expect(plans[_w1]!.archivedAtMs, isNull);
      expect(plans[_w2]!.archivedAtMs, isNotNull);
      expect(rowsOf(_w1).map((r) => r.exerciseUuid), [
        '00000000-0000-4000-8000-000000000c09',
        _custom,
      ]);
      expect(daysOf(_p1).map((d) => d.planUuid), [_w1]);
      expect(remote(_p1)!.serverRevision, 2);
      expect(entries(), isEmpty);
    });

    test('a change for a program with an unsent edit is skipped, not '
        'imported', () {
      make(_p1, name: 'Local edit');
      final applied = apply(
        _page([_live(_p1, 3, 4, snapshot: _snapshot(_p1, name: 'Cloud one'))]),
      );
      expect(applied.imported, 0);
      expect(applied.skipped, 1);
      expect(program(_p1)!.name, 'Local edit');
      expect(entries().single.state, 'pending');
      final skip = store.box<ProgramRestoreSkipEntity>().getAll().single;
      expect([skip.programUuid, skip.serverChangeSeq], [_p1, 4]);
      expect(remote(_p1), isNull);
      expect(importer.readCursor().nextCursor, 4);
      expect(importer.releasableSkips(), isEmpty);
    });

    test('a skip is releasable once the local entry is gone and then applies '
        'the cloud copy', () {
      make(_p1, name: 'Local edit');
      apply(_page([_live(_p1, 3, 4)]));
      outbox.ack(
        entries().single.operationUuid,
        2,
        9,
        ownerAccountId: accountA,
      );
      expect(importer.releasableSkips(), [_p1]);
      importer.applyRemote(
        _live(_p1, 3, 12, snapshot: _snapshot(_p1, name: 'Cloud one')),
        cursorEpoch: _epoch,
      );
      importer.clearSkip(_p1);
      expect(program(_p1)!.name, 'Cloud one');
      expect(remote(_p1)!.serverRevision, 3);
      expect(store.box<ProgramRestoreSkipEntity>().count(), 0);
    });

    test('a rejected entry counts as an unsent local change, so restore '
        'skips that program', () {
      make(_p1, name: 'Local edit');
      outbox.markRejected(entries().single.operationUuid, 'server_validation');
      final applied = apply(_page([_live(_p1, 3, 4)]));
      expect(applied.skipped, 1);
      expect(program(_p1)!.name, 'Local edit');
      expect(importer.releasableSkips(), isEmpty);
    });

    test('a later edit after a rejection queues a fresh snapshot in place of '
        'the rejected entry', () {
      make(_p1);
      outbox.markRejected(entries().single.operationUuid, 'server_validation');
      expect(outbox.rejectedCount(), 1);
      programs.updateDetails(_p1, name: 'Fixed name', description: '');
      final queued = entries().single;
      expect([queued.state, queued.action], ['pending', 'upsert']);
      expect(queued.payloadJson, contains('Fixed name'));
      expect(outbox.rejectedCount(), 0);
    });

    test('a replayed cursor reset is a no-op', () {
      apply(_page([_live(_p1, 1, 3)]));
      final reset = _reset(_epoch2);
      apply(reset, afterSeq: 3, epoch: _epoch);
      final again = apply(reset, afterSeq: 3, epoch: _epoch);
      expect(again.alreadyApplied, isTrue);
      expect(again.cursor.epoch, _epoch2);
      expect(again.cursor.nextCursor, 0);
    });

    test('after an epoch reset a cloud copy older than this phone never '
        'overwrites it: the phone copy is queued again on top', () {
      apply(_page([_live(_p1, 4, 9)]));
      programs.updateDetails(_p1, name: 'Newer here', description: '');
      outbox.ack(
        entries().single.operationUuid,
        5,
        12,
        ownerAccountId: accountA,
      );
      apply(_reset(_epoch2), afterSeq: 9, epoch: _epoch);
      final replay = apply(
        _page([_live(_p1, 1, 2)], epoch: _epoch2),
        epoch: _epoch2,
      );
      expect(replay.imported, 0);
      expect(program(_p1)!.name, 'Newer here');
      final state = remote(_p1)!;
      expect([state.serverRevision, state.cursorEpoch], [1, _epoch2]);
      final queued = entries().single;
      expect([queued.state, queued.action], ['pending', 'upsert']);
    });

    test('the program cursor can be blocked durably and cleared', () {
      expect(
        importer.recordBlocked(
          afterSeq: 0,
          requestedEpoch: null,
          code: 'invalid_change',
        ),
        isTrue,
      );
      expect(importer.readCursor().blockedCode, 'invalid_change');
      expect(
        importer.recordBlocked(
          afterSeq: 5,
          requestedEpoch: _epoch,
          code: 'newer_schema',
        ),
        isFalse,
        reason: 'only the cursor the page was fetched for can be blocked',
      );
      expect(importer.readCursor().blockedCode, 'invalid_change');
      importer.clearBlocked();
      expect(importer.readCursor().blockedCode, isNull);
    });

    test('a workout id owned by a standalone plan fails as invalid_change '
        'and writes nothing', () {
      store.box<WorkoutPlanEntity>().put(
        WorkoutPlanEntity(
          uuid: _w1,
          name: 'Standalone',
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      expect(
        () => apply(_page([_live(_p1, 1, 3)])),
        throwsA(
          isA<ProgramRestoreException>().having(
            (e) => e.code,
            'code',
            'invalid_change',
          ),
        ),
      );
      expect(program(_p1), isNull);
      expect(plansOf(_p1), isEmpty);
      expect(importer.readCursor().nextCursor, 0);
      expect(
        store.box<WorkoutPlanEntity>().getAll().single.programUuid,
        isNull,
      );
    });

    test('a row id owned by a plan outside the program fails as '
        'invalid_change', () {
      store.box<WorkoutPlanEntity>().put(
        WorkoutPlanEntity(
          uuid: '00000000-0000-4000-8000-000000000b99',
          name: 'Standalone',
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      store.box<PlanExerciseEntity>().put(
        PlanExerciseEntity(
          uuid: '00000000-0000-4000-8000-000000000d01',
          planUuid: '00000000-0000-4000-8000-000000000b99',
          exerciseUuid: _press,
          position: 0,
        ),
      );
      expect(
        () => apply(_page([_live(_p1, 1, 3)])),
        throwsA(isA<ProgramRestoreException>()),
      );
      expect(program(_p1), isNull);
      expect(
        store.box<PlanExerciseEntity>().getAll().single.planUuid,
        '00000000-0000-4000-8000-000000000b99',
      );
    });

    test('a cursor reset keeps queued entries', () {
      make(_p1);
      apply(_reset(_epoch));
      expect(entries(), hasLength(1));
      expect(importer.readCursor().epoch, _epoch);
    });
  });

  group('deleted elsewhere', () {
    test('a tombstone archives the program and its workouts, clears the '
        'active flag, drops queued edits and leaves a notice', () {
      make(_p1, name: 'Mine');
      expect(entries(), hasLength(1));
      final applied = apply(_page([_gone(_p1, 5, 9)]));
      expect(applied.tombstones, 1);
      final p = program(_p1)!;
      expect(p.archivedAtMs, isNotNull);
      expect(p.isActive, isFalse);
      expect(plansOf(_p1).every((e) => e.archivedAtMs != null), isTrue);
      expect(entries(), isEmpty);
      final state = remote(_p1)!;
      expect([state.serverRevision, state.deleted], [5, true]);
      final notice = notices().single;
      expect([notice.kind, notice.programName], ['deleted_elsewhere', 'Mine']);
    });

    test('a tombstone for a program this phone never had writes no notice', () {
      apply(_page([_gone(_p1, 2, 3)]));
      expect(program(_p1), isNull);
      expect(remote(_p1)!.deleted, isTrue);
      expect(notices(), isEmpty);
    });
  });

  group('edit conflict', () {
    String conflicted({String name = 'Synthetic split'}) {
      make(_p1, name: name);
      outbox.markConflict(entries().single.operationUuid);
      return _p1;
    }

    test('keeps both: this phone copy, cloud version under the original id, '
        'a notice, and the copy queued', () {
      conflicted();
      importer.resolveEditConflict(
        _p1,
        _live(_p1, 4, 9, snapshot: _snapshot(_p1, name: 'Cloud name')),
        cursorEpoch: _epoch,
        newUuid: () => _p2,
      );
      final original = program(_p1)!;
      expect(original.name, 'Cloud name');
      expect(
        original.isActive,
        isTrue,
        reason: 'the original keeps this week and its active flag',
      );
      final copy = program(_p2)!;
      expect(copy.name, 'Synthetic split (this phone)');
      expect(copy.isActive, isFalse);
      expect(copy.archivedAtMs, isNull);
      final copyPlans = plansOf(_p2);
      expect(copyPlans, hasLength(1));
      expect(copyPlans.single.name, 'Day A');
      expect(copyPlans.single.uuid, isNot(_w1));
      expect(rowsOf(copyPlans.single.uuid).single.exerciseUuid, _press);
      expect(daysOf(_p2).first.planUuid, copyPlans.single.uuid);
      expect(
        plansOf(_p1)
            .where((e) => e.archivedAtMs == null)
            .map((e) => e.uuid)
            .toSet(),
        {_w1, _w2},
      );
      final queued = entries().single;
      expect(
        [queued.programUuid, queued.action, queued.state],
        [_p2, 'upsert', 'pending'],
      );
      expect(remote(_p2), isNull);
      final state = remote(_p1)!;
      expect([state.serverRevision, state.serverChangeSeq], [4, 9]);
      final notice = notices().single;
      expect(
        [notice.kind, notice.programName, notice.detail],
        ['kept_both', 'Cloud name', 'Synthetic split (this phone)'],
      );
    });

    test('the kept-both copy leaves out a stray owned workout', () {
      conflicted();
      store.box<WorkoutPlanEntity>().put(
        WorkoutPlanEntity(
          uuid: 'stray-plan',
          name: 'Stray',
          createdAtMs: 1,
          updatedAtMs: 1,
          programUuid: _p1,
        ),
      );
      importer.resolveEditConflict(
        _p1,
        _live(_p1, 4, 9, snapshot: _snapshot(_p1, name: 'Cloud name')),
        cursorEpoch: _epoch,
        newUuid: () => _p2,
      );
      expect([for (final p in plansOf(_p2)) p.name], ['Day A']);
    });

    test('the kept-both copy keeps the order', () {
      make(_p1);
      final first = programs.programPlans(_p1).single;
      programs.addWorkout(
        _p1,
        CopyWorkoutSource(first.uuid),
        requestUuid: '00000000-0000-4000-8000-000000000b09',
      );
      programs.moveWorkout(_p1, 1, 0);
      final local = programs.getProgram(_p1)!.routine;
      outbox.markConflict(
        entries().firstWhere((e) => e.state == 'pending').operationUuid,
      );
      importer.resolveEditConflict(
        _p1,
        _live(_p1, 4, 9),
        cursorEpoch: _epoch,
        newUuid: () => _p2,
      );
      final copy = [for (final d in daysOf(_p2)) d.planUuid!];
      expect(copy, hasLength(2));
      expect(program(_p2)!.routineVersion, 1);
      expect(daysOf(_p2).map((d) => d.dayIndex), [0, 1]);
      final names = {for (final p in plansOf(_p2)) p.uuid: p.name};
      final originalNames = {for (final p in plansOf(_p1)) p.uuid: p.name};
      expect(
        [for (final id in copy) names[id]],
        [for (final id in local) originalNames[id]],
      );
    });

    test('an inactive local program stays inactive, and a taken '
        'copy name is made unique', () {
      make(_p1, active: false);
      outbox.markConflict(entries().single.operationUuid);
      programs.importProgram(
        requestUuid: '00000000-0000-4000-8000-000000000a03',
        program: _catalog('Synthetic split (this phone)'),
        templateRows: {
          'tpl.a': [_templateRow()],
        },
        templateNames: const {'tpl.a': 'Day A'},
        release: 4,
        makeActive: false,
        localToday: DateTime(2026, 11, 29),
      );
      importer.resolveEditConflict(
        _p1,
        _live(_p1, 4, 9),
        cursorEpoch: _epoch,
        newUuid: () => _p2,
      );
      final copy = program(_p2)!;
      expect(copy.isActive, isFalse);
      expect(program(_p1)!.isActive, isFalse);
      expect(copy.name, 'Synthetic split (this phone) (2)');
      expect(notices().single.detail, 'Synthetic split (this phone) (2)');
    });

    test('a later local edit queued behind the conflict is part of the copy '
        'and not sent for the original', () {
      conflicted();
      programs.updateDetails(
        _p1,
        name: 'Edited after conflict',
        description: '',
      );
      importer.resolveEditConflict(
        _p1,
        _live(_p1, 4, 9),
        cursorEpoch: _epoch,
        newUuid: () => _p2,
      );
      expect(program(_p2)!.name, 'Edited after conflict (this phone)');
      expect(entries().map((e) => e.programUuid), [_p2]);
    });

    test('when the cloud copy was deleted, deletion wins and no copy is '
        'made', () {
      conflicted();
      importer.resolveEditConflict(
        _p1,
        _gone(_p1, 5, 11),
        cursorEpoch: _epoch,
        newUuid: () => _p2,
      );
      expect(program(_p1)!.archivedAtMs, isNotNull);
      expect(program(_p2), isNull);
      expect(entries(), isEmpty);
      expect(notices().single.kind, 'deleted_elsewhere');
    });

    test('conflicts the coordinator left behind are listed', () {
      conflicted();
      expect(outbox.conflictedPrograms(), [_p1]);
    });
  });

  group('coordinator', () {
    late FakeAuthApi api;
    late FakeBoundAccountStore bound;
    late AccountAuthController auth;
    late _RestoreTransport pull;
    late _UploadTransport push;
    late WorkoutUploadCoordinator uploader;

    setUp(() async {
      api = FakeAuthApi()..sessionId = accountA;
      bound = FakeBoundAccountStore()..saved = accountA;
      auth = controller(api, bound);
      await auth.restore();
      pull = _RestoreTransport();
      push = _UploadTransport();
      uploader = WorkoutUploadCoordinator(
        accountId: accountA,
        auth: auth,
        outbox: ObjectBoxWorkoutOutbox(store),
        transport: _NoWorkouts(),
        programOutbox: outbox,
        programTransport: push,
        programImporter: importer,
        programRestoreTransport: pull,
        clock: () => DateTime.utc(2026, 11, 29, 12),
      );
    });

    tearDown(() async {
      uploader.dispose();
      auth.dispose();
      await api.dispose();
    });

    test('a pull imports a new program from another device', () async {
      pull.handler = (afterSeq, epoch) async =>
          afterSeq == 0 ? _page([_live(_p1, 1, 3)]) : _page(const []);
      await uploader.drain();
      expect(program(_p1)!.name, 'Cloud program');
      expect(importer.readCursor().nextCursor, 3);
    });

    test('incoming change for a program with a pending upload is skipped and '
        'retried after upload', () async {
      make(_p1, name: 'Local edit');
      var firstSend = true;
      push.handler = (op) async {
        if (firstSend) {
          firstSend = false;
          throw TimeoutException('offline');
        }
        return {
          'result': 'applied',
          'revision': 1,
          'change_seq': 5,
          'replay': false,
          'processing': 'processed',
        };
      };
      push.lookupHandler = (id) async => ProgramRemoteLookup(
        cursorEpoch: _epoch,
        change: _live(id, 2, 12, snapshot: _snapshot(id, name: 'Cloud one')),
      );
      pull.handler = (afterSeq, epoch) async => afterSeq == 0
          ? _page([
              _live(_p1, 2, 7, snapshot: _snapshot(_p1, name: 'Cloud one')),
            ])
          : _page(const []);
      await uploader.drain();
      expect(program(_p1)!.name, 'Local edit');
      expect(store.box<ProgramRestoreSkipEntity>().count(), 1);

      await uploader.drain();
      expect(entries(), isEmpty);
      expect(program(_p1)!.name, 'Cloud one');
      expect(store.box<ProgramRestoreSkipEntity>().count(), 0);
      expect(remote(_p1)!.serverRevision, 2);
    });

    test('an upload conflict keeps both versions and then uploads the '
        'copy', () async {
      make(_p1, name: 'Local edit');
      push.handler = (op) async => op.programUuid == _p1
          ? {'result': 'conflict', 'reason': 'revision', 'revision': 4}
          : {
              'result': 'applied',
              'revision': 1,
              'change_seq': 20,
              'replay': false,
              'processing': 'processed',
            };
      push.lookupHandler = (id) async => ProgramRemoteLookup(
        cursorEpoch: _epoch,
        change: _live(id, 4, 9, snapshot: _snapshot(id, name: 'Cloud name')),
      );
      await uploader.drain();
      final live = store
          .box<TrainingProgramEntity>()
          .getAll()
          .where((p) => p.archivedAtMs == null)
          .map((p) => p.name)
          .toSet();
      expect(live, {'Cloud name', 'Local edit (this phone)'});
      expect(notices().single.kind, 'kept_both');
      // The copy goes out on the next pass.
      await uploader.drain();
      expect(push.sent.last.programUuid, isNot(_p1));
      expect(push.sent.last.expectedRevision, 0);
      expect(entries(), isEmpty);
    });

    test('a leftover conflict entry is resolved on the next drain', () async {
      make(_p1, name: 'Local edit');
      outbox.markConflict(entries().single.operationUuid);
      push.lookupHandler = (id) async => ProgramRemoteLookup(
        cursorEpoch: _epoch,
        change: _live(id, 4, 9, snapshot: _snapshot(id, name: 'Cloud name')),
      );
      await uploader.drain();
      expect(notices().single.kind, 'kept_both');
      expect(program(_p1)!.name, 'Cloud name');
    });

    test(
      'a pull in flight when the coordinator stops writes nothing',
      () async {
        final gate = Completer<ProgramRestorePage>();
        pull.handler = (afterSeq, epoch) => gate.future;
        final running = uploader.drain();
        await Future<void>.delayed(Duration.zero);
        uploader.dispose();
        gate.complete(_page([_live(_p1, 1, 3)]));
        await running;
        expect(program(_p1), isNull);
        expect(importer.readCursor().nextCursor, 0);
      },
    );

    test('the feed is asked for ten programs at a time', () async {
      await uploader.drain();
      expect(pull.limits, [10]);
    });

    test('a change the phone cannot decode blocks the program pull until '
        'cleared', () async {
      final broken = _live(_p1, 1, 3);
      pull.handler = (afterSeq, epoch) async =>
          throw const ProgramFeedException('invalid_change');
      await uploader.drain();
      expect(importer.readCursor().blockedCode, 'invalid_change');
      expect(uploader.lastProgramRestoreFailureKind, 'invalid_change');
      final asked = pull.requests.length;
      await uploader.drain();
      expect(pull.requests.length, asked, reason: 'a blocked cursor is idle');
      importer.clearBlocked();
      pull.handler = (afterSeq, epoch) async => _page([broken]);
      await uploader.drain();
      expect(program(_p1), isNotNull);
      expect(importer.readCursor().blockedCode, isNull);
    });

    test('a newer schema blocks with its own code', () async {
      pull.handler = (afterSeq, epoch) async =>
          throw const ProgramFeedException('newer_schema');
      await uploader.drain();
      expect(importer.readCursor().blockedCode, 'newer_schema');
    });

    test('clears a newer_schema pause once per session and pulls', () async {
      importer.recordBlocked(
        afterSeq: 0,
        requestedEpoch: null,
        code: 'newer_schema',
      );
      expect(importer.readCursor().blockedCode, 'newer_schema');
      pull.handler = (afterSeq, epoch) async => _page([_live(_p1, 1, 3)]);
      await uploader.drain();
      expect(pull.requests, isNotEmpty, reason: 'the pause was lifted');
      expect(importer.readCursor().blockedCode, isNull);
      expect(program(_p1), isNotNull);
      // Once per session: a pause recorded later stays until Retry.
      pull.handler = (afterSeq, epoch) async =>
          throw const ProgramFeedException('newer_schema');
      await uploader.drain();
      expect(importer.readCursor().blockedCode, 'newer_schema');
      final asked = pull.requests.length;
      await uploader.drain();
      expect(pull.requests.length, asked);
    });

    test('lifting a newer_schema pause refreshes what shows it', () async {
      var refreshed = 0;
      uploader.dispose();
      uploader = WorkoutUploadCoordinator(
        accountId: accountA,
        auth: auth,
        outbox: ObjectBoxWorkoutOutbox(store),
        transport: _NoWorkouts(),
        programOutbox: outbox,
        programTransport: push,
        programImporter: importer,
        programRestoreTransport: pull,
        onProgramsChanged: () => refreshed++,
        clock: () => DateTime.utc(2026, 11, 29, 12),
      );
      importer.recordBlocked(
        afterSeq: 0,
        requestedEpoch: null,
        code: 'newer_schema',
      );
      pull.handler = (afterSeq, epoch) async => _page(const []);
      await uploader.drain();
      expect(importer.readCursor().blockedCode, isNull);
      expect(refreshed, greaterThan(0));
    });

    test(
      'an older build\'s invalid_change pause lifts once and imports',
      () async {
        store.box<ProgramRestoreCursorEntity>().put(
          ProgramRestoreCursorEntity(
            ownerAccountId: accountA,
            blockedCode: 'invalid_change',
            blockedAtMs: 1,
          ),
        );
        pull.handler = (afterSeq, epoch) async => _page([_live(_p1, 1, 3)]);
        await uploader.drain();
        expect(pull.requests.first, (afterSeq: 0, epoch: null));
        expect(importer.readCursor().blockedCode, isNull);
        expect(program(_p1), isNotNull);
        expect(
          store.box<ProgramRestoreCursorEntity>().getAll().single.decoderLevel,
          programRestoreDecoderLevel,
        );
        // A pause recorded at this level stays until Try again.
        pull.handler = (afterSeq, epoch) async =>
            throw const ProgramFeedException('invalid_change');
        await uploader.drain();
        expect(importer.readCursor().blockedCode, 'invalid_change');
        final asked = pull.requests.length;
        await uploader.drain();
        expect(pull.requests.length, asked);
        expect(importer.readCursor().blockedCode, 'invalid_change');
      },
    );

    test('at the current level the check opens no write transaction', () {
      store.box<ProgramRestoreCursorEntity>().put(
        ProgramRestoreCursorEntity(
          ownerAccountId: accountA,
          blockedCode: 'invalid_change',
          decoderLevel: programRestoreDecoderLevel,
        ),
      );
      // A write transaction cannot open inside a read one, so this throws
      // if the check writes when nothing needs lifting.
      expect(
        store.runInTransaction(TxMode.read, importer.liftDecodeBlock),
        isFalse,
      );
      expect(importer.readCursor().blockedCode, 'invalid_change');
      store.box<ProgramRestoreCursorEntity>().removeAll();
      expect(
        store.runInTransaction(TxMode.read, importer.liftDecodeBlock),
        isFalse,
      );
    });

    test(
      'an older build\'s pause on a carry program lifts and imports it',
      () async {
        store.box<ProgramRestoreCursorEntity>().put(
          ProgramRestoreCursorEntity(
            ownerAccountId: accountA,
            blockedCode: 'invalid_change',
          ),
        );
        final payload = jsonDecode(
          File(
            '../../contracts/program_backup/v2/fixtures/valid/'
            'carry_and_sled_rows.json',
          ).readAsStringSync(),
        ) as Map<String, Object?>;
        final id = payload['program_id']! as String;
        pull.handler = (afterSeq, epoch) async => _page([
          ProgramRemoteChange.decode({
            'program_id': id,
            'server_revision': 1,
            'change_seq': 3,
            'deleted': false,
            'payload': payload,
          }),
        ]);
        await uploader.drain();
        expect(importer.readCursor().blockedCode, isNull);
        expect(program(id), isNotNull);
        final modes = {
          for (final e in store.box<ExerciseDefinitionEntity>().getAll())
            e.name: e.inputMode,
        };
        expect(modes['Farmer hold'], 'duration_load');
        expect(modes['Sled push'], 'distance_load');
      },
    );

    test('a lifted pause keeps the kept-both notices', () async {
      store.box<ProgramRestoreCursorEntity>().put(
        ProgramRestoreCursorEntity(
          ownerAccountId: accountA,
          blockedCode: 'invalid_change',
        ),
      );
      store.box<ProgramSyncNoticeEntity>().put(
        ProgramSyncNoticeEntity(
          programUuid: _p2,
          kind: 'kept_both',
          programName: 'Synthetic',
          createdAtMs: 1,
        ),
      );
      pull.handler = (afterSeq, epoch) async => _page(const []);
      await uploader.drain();
      expect(importer.readCursor().blockedCode, isNull);
      expect(notices().single.kind, 'kept_both');
    });

    test('keeps an invalid_change pause', () async {
      importer.recordBlocked(
        afterSeq: 0,
        requestedEpoch: null,
        code: 'invalid_change',
      );
      await uploader.drain();
      expect(pull.requests, isEmpty);
      expect(importer.readCursor().blockedCode, 'invalid_change');
    });

    test('a colliding row id blocks as invalid_change', () async {
      store.box<WorkoutPlanEntity>().put(
        WorkoutPlanEntity(
          uuid: _w1,
          name: 'Standalone',
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      pull.handler = (afterSeq, epoch) async => _page([_live(_p1, 1, 3)]);
      await uploader.drain();
      expect(importer.readCursor().blockedCode, 'invalid_change');
      expect(program(_p1), isNull);
    });

    test('a network failure on the feed stays transient', () async {
      pull.handler = (afterSeq, epoch) async =>
          throw TimeoutException('offline');
      await uploader.drain();
      expect(importer.readCursor().blockedCode, isNull);
      expect(uploader.lastProgramRestoreFailureKind, 'restore_timeout');
    });

    test('a conflict where the cloud has no record queues the program again '
        'at revision zero under a new operation', () async {
      make(_p1, name: 'Local edit');
      await uploader.drain();
      programs.updateDetails(_p1, name: 'Edited again', description: '');
      var first = true;
      push.handler = (op) async {
        if (first) {
          first = false;
          return {'result': 'conflict', 'reason': 'revision', 'revision': 0};
        }
        return {
          'result': 'applied',
          'revision': 1,
          'change_seq': 30,
          'replay': false,
          'processing': 'processed',
        };
      };
      push.lookupHandler = (id) async =>
          const ProgramRemoteLookup(cursorEpoch: _epoch, change: null);
      final conflictedOp = entries().single.operationUuid;
      await uploader.drain();
      expect(push.sent.last.expectedRevision, 0);
      expect(push.sent.last.operationUuid, isNot(conflictedOp));
      expect(entries(), isEmpty);
      expect(remote(_p1)!.serverRevision, 1);
      expect(notices(), isEmpty);
    });

    test('one conflict that cannot be resolved this drain does not hold up '
        'the next', () async {
      make(_p1, name: 'First');
      make(_p2, name: 'Second', active: false);
      for (final e in entries()) {
        outbox.markConflict(e.operationUuid);
      }
      push.lookupHandler = (id) async {
        if (id == _p1) throw TimeoutException('offline');
        return ProgramRemoteLookup(
          cursorEpoch: _epoch,
          change: _live(id, 4, 9, snapshot: _snapshot(id, name: 'Cloud two')),
        );
      };
      await uploader.drain();
      expect(program(_p2)!.name, 'Cloud two');
      expect(
        entries().any((e) => e.programUuid == _p1 && e.state == 'conflict'),
        isTrue,
      );
    });

    test('at most ten programs go out per pass, then the pull runs, then '
        'the rest follow', () async {
      final log = <String>[];
      push.log = log;
      pull.log.clear();
      for (var i = 0; i < 12; i++) {
        make(
          '00000000-0000-4000-8000-00000000f${i.toRadixString(16).padLeft(3, '0')}',
          name: 'Program $i',
          active: false,
        );
      }
      final shared = <String>[];
      push.log = shared;
      pull.handler = (afterSeq, epoch) async {
        shared.add('fetch');
        return _page(const [], epoch: _epoch);
      };
      await uploader.drain();
      expect(push.sent, hasLength(12));
      expect(shared.take(10).every((e) => e == 'send'), isTrue);
      expect(shared[10], 'fetch');
      expect(shared.skip(11).where((e) => e == 'send'), hasLength(2));
    });

    test('a cursor reset is followed by a pull from zero', () async {
      pull.handler = (afterSeq, epoch) async {
        if (epoch == null) return _reset(_epoch);
        return _page([_live(_p1, 1, 3)], epoch: _epoch);
      };
      await uploader.drain();
      expect(program(_p1), isNotNull);
      expect(pull.requests.map((r) => r.afterSeq), [0, 0]);
    });
  });
}

class _NoWorkouts implements WorkoutUploadTransport {
  @override
  Future<Map<String, dynamic>> send(
    WorkoutSyncOperation operation, {
    required int expectedServerRevision,
  }) => throw StateError('No workout upload expected');
}
