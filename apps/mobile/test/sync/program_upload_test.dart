import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:beyondrep/features/account/account_auth_controller.dart';
import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_outbox.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_restore_importer.dart';
import 'package:beyondrep/features/programs/data/program_sync_entities.dart';
import 'package:beyondrep/features/programs/data/program_upload_transport.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/programs/domain/program_remote_models.dart';
import 'package:beyondrep/features/sync/workout_upload_coordinator.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/objectbox.g.dart';

import '../support/fake_account_auth.dart';

const _p1 = '00000000-0000-4000-8000-000000000a01';
const _p2 = '00000000-0000-4000-8000-000000000a02';

class _Transport implements ProgramUploadTransport {
  final sent = <ProgramSyncOperation>[];
  final lookups = <String>[];
  final log = <String>[];
  Future<Map<String, dynamic>> Function(ProgramSyncOperation op)? handler;
  Future<ProgramRemoteLookup> Function(String programUuid)? lookupHandler;

  @override
  Future<Map<String, dynamic>> send(ProgramSyncOperation operation) async {
    sent.add(operation);
    log.add('program:${operation.programUuid}');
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
    lookups.add(programUuid);
    final impl = lookupHandler;
    if (impl != null) return impl(programUuid);
    return const ProgramRemoteLookup(cursorEpoch: 'epoch-1', change: null);
  }
}

class _WorkoutTransport implements WorkoutUploadTransport {
  _WorkoutTransport(this.log);
  final List<String> log;
  @override
  Future<Map<String, dynamic>> send(
    WorkoutSyncOperation operation, {
    required int expectedServerRevision,
  }) async {
    log.add('workout');
    return {
      'result': 'applied',
      'revision': expectedServerRevision + 1,
      'change_seq': 1,
      'replay': false,
      'processing': 'processed',
    };
  }
}

CatalogProgram _catalog() => CatalogProgram(
  id: 'prog.synthetic',
  name: 'Synthetic split',
  description: '',
  goals: const ['general'],
  level: 'beginner',
  daysPerWeek: 1,
  estimatedMinutes: 30,
  equipment: const ['barbell'],
  workouts: const ['tpl.a'],
);

TemplateRowInput _row() => (
  exercise: (
    id: 'builtin.v1.synthetic-press',
    name: 'Press',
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
  late FakeAuthApi api;
  late FakeBoundAccountStore bound;
  late AccountAuthController auth;
  late _Transport transport;
  late ObjectBoxProgramOutbox programOutbox;
  late ObjectBoxProgramRepository programs;
  late WorkoutUploadCoordinator uploader;
  late List<String> conflicts;

  WorkoutUploadCoordinator build({
    ObjectBoxProgramOutbox? outbox,
    ProgramUploadTransport? programTransport,
  }) => WorkoutUploadCoordinator(
    accountId: accountA,
    auth: auth,
    outbox: ObjectBoxWorkoutOutbox(store),
    transport: _WorkoutTransport(transport.log),
    programOutbox: outbox ?? programOutbox,
    programTransport: programTransport ?? transport,
    programImporter: ObjectBoxProgramRestoreImporter(
      store,
      accountId: accountA,
    ),
    onProgramConflict: (uuid) async => conflicts.add(uuid),
    clock: () => DateTime.utc(2026, 11, 29, 12),
  );

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('beyondrep-prog-upload-');
    store = Store(getObjectBoxModel(), directory: dir.path);
    api = FakeAuthApi()..sessionId = accountA;
    bound = FakeBoundAccountStore()..saved = accountA;
    auth = controller(api, bound);
    await auth.restore();
    transport = _Transport();
    conflicts = [];
    programOutbox = ObjectBoxProgramOutbox(store);
    programs = ObjectBoxProgramRepository(store, programOutbox: programOutbox);
    uploader = build();
  });

  tearDown(() async {
    uploader.dispose();
    auth.dispose();
    await api.dispose();
    store.close();
    dir.deleteSync(recursive: true);
  });

  TrainingProgramRecord make(String id, {String name = 'Synthetic split'}) =>
      programs.importProgram(
        requestUuid: id,
        program: CatalogProgram(
          id: 'prog.synthetic',
          name: name,
          description: '',
          goals: const ['general'],
          level: 'beginner',
          daysPerWeek: 1,
          estimatedMinutes: 30,
          equipment: const ['barbell'],
          workouts: _catalog().workouts,
        ),
        templateRows: {
          'tpl.a': [_row()],
        },
        templateNames: const {'tpl.a': 'Day A'},
        release: 4,
        makeActive: true,
        localToday: DateTime(2026, 11, 29),
      );

  List<ProgramSyncOutboxEntity> entries() =>
      store.box<ProgramSyncOutboxEntity>().getAll();
  ProgramRemoteStateEntity? remote(String uuid) => store
      .box<ProgramRemoteStateEntity>()
      .getAll()
      .where((r) => r.programUuid == uuid)
      .firstOrNull;

  test(
    'an applied ack persists the revision and change seq, then dequeues',
    () async {
      make(_p1);
      await uploader.drain();
      expect(transport.sent, hasLength(1));
      expect(transport.sent.single.expectedRevision, 0);
      expect(transport.sent.single.action, 'upsert');
      expect(entries(), isEmpty);
      final state = remote(_p1)!;
      expect([state.serverRevision, state.serverChangeSeq], [1, 10]);
      expect(state.ownerAccountId, accountA);
      expect(state.deleted, isFalse);
      expect(uploader.lastProgramFailureKind, isNull);
    },
  );

  test(
    'sends a stored v1 payload unchanged under its own operation UUID',
    () async {
      make(_p1);
      const legacy = '{"schema_version":1,"program_id":"$_p1","legacy":true}';
      final stored = entries().single
        ..payloadJson = legacy
        ..state = 'attempted'
        ..attempts = 1;
      store.box<ProgramSyncOutboxEntity>().put(stored);
      final operation = stored.operationUuid;
      // Another edit queued meanwhile must not rewrite the attempted entry.
      programs.updateDetails(_p1, name: 'Later edit', description: '');
      await uploader.drain();
      final first = transport.sent.first;
      expect(first.operationUuid, operation);
      expect(jsonDecode(first.payloadJson), jsonDecode(legacy));
      expect(first.payloadJson, legacy);
      // The queued edit follows as v2.
      expect(transport.sent, hasLength(2));
      expect(
        (jsonDecode(transport.sent.last.payloadJson) as Map)['schema_version'],
        2,
      );
    },
  );

  test('programs go after the workout lane', () async {
    make(_p1);
    store.box<WorkoutSyncOutboxEntity>().put(
      WorkoutSyncOutboxEntity(
        operationUuid: '00000000-0000-4000-8000-000000000201',
        sessionUuid: '00000000-0000-4000-8000-000000000101',
        localRevision: 1,
        action: 'upsert',
        payloadJson: jsonEncode({
          'schema_version': 1,
          'workout_id': '00000000-0000-4000-8000-000000000101',
          'status': 'completed',
          'origin': 'northstar_phone',
          'name': 'Rows',
          'started_at_utc': '2026-10-25T09:00:00Z',
          'completed_at_utc': '2026-10-25T10:00:00Z',
          'original_offset_minutes': 330,
          'exercises': <Object>[],
        }),
        createdAtMs: 1,
      ),
    );
    await uploader.drain();
    expect(transport.log, ['workout', 'program:$_p1']);
  });

  test('a network error keeps the entry attempted and retries the same '
      'operation UUID', () async {
    make(_p1);
    var first = true;
    transport.handler = (op) async {
      if (first) {
        first = false;
        throw TimeoutException('lost response');
      }
      return {
        'result': 'applied',
        'revision': 1,
        'change_seq': 4,
        'replay': true,
        'processing': 'processed',
      };
    };
    await uploader.drain();
    final stuck = entries().single;
    expect(stuck.state, 'attempted');
    expect(stuck.attempts, 1);
    expect(uploader.lastProgramFailureKind, 'rpc_timeout');
    final id = stuck.operationUuid;
    await uploader.drain();
    expect(transport.sent.map((o) => o.operationUuid), [id, id]);
    expect(transport.sent.map((o) => o.expectedRevision), [0, 0]);
    expect(entries(), isEmpty);
    expect(remote(_p1)!.serverRevision, 1, reason: 'replay ack is applied');
    expect(remote(_p1)!.serverChangeSeq, 4);
  });

  test('a server error leaves the entry for the next drain', () async {
    make(_p1);
    transport.handler = (_) async =>
        throw const PostgrestException(message: 'unavailable', code: '503');
    await uploader.drain();
    expect(entries().single.state, 'attempted');
    expect(uploader.lastProgramFailureKind, 'rpc_unavailable');
  });

  test('an incomplete ack never dequeues', () async {
    make(_p1);
    transport.handler = (_) async => {'result': 'applied', 'revision': 1};
    await uploader.drain();
    expect(entries().single.state, 'attempted');
    expect(remote(_p1), isNull);
    expect(uploader.lastProgramFailureKind, 'invalid_server_ack');
  });

  test(
    'a conflict marks the entry and hands it to the resolver once',
    () async {
      make(_p1);
      transport.handler = (_) async => {
        'result': 'conflict',
        'revision': 3,
        'change_seq': 9,
        'replay': false,
        'processing': 'not_applied',
      };
      await uploader.drain();
      expect(entries().single.state, 'conflict');
      expect(conflicts, [_p1]);
      await uploader.drain();
      expect(transport.sent, hasLength(1), reason: 'a conflict is not resent');
    },
  );

  test(
    'a deleted conflict on an upsert archives locally with a notice',
    () async {
      final p = make(_p1, name: 'Gone program');
      programs.setActive(p.uuid, true, DateTime(2026, 11, 29));
      transport.handler = (_) async => {
        'result': 'conflict',
        'revision': 2,
        'change_seq': 12,
        'replay': false,
        'processing': 'not_applied',
        'reason': 'deleted',
      };
      await uploader.drain();
      expect(entries(), isEmpty);
      expect(conflicts, isEmpty);
      final entity = store.box<TrainingProgramEntity>().getAll().single;
      expect(entity.archivedAtMs, isNotNull);
      expect(entity.isActive, isFalse);
      expect(
        store.box<WorkoutPlanEntity>().getAll().every(
          (plan) => plan.archivedAtMs != null,
        ),
        isTrue,
      );
      final state = remote(_p1)!;
      expect([state.serverRevision, state.deleted], [2, true]);
      final notice = store.box<ProgramSyncNoticeEntity>().getAll().single;
      expect(
        [notice.programUuid, notice.kind, notice.programName],
        [_p1, 'deleted_elsewhere', 'Gone program'],
      );
    },
  );

  group('a delete that conflicts', () {
    Future<void> archivedWithRemote() async {
      final p = make(_p1);
      await uploader.drain(); // upsert acked at revision 1
      transport.sent.clear();
      programs.archiveProgram(p.uuid, 5000);
    }

    test(
      'is retried on the newer server revision with a new operation',
      () async {
        await archivedWithRemote();
        final firstDelete = entries().single.operationUuid;
        var step = 0;
        transport.handler = (op) async {
          step++;
          if (step == 1) {
            return {
              'result': 'conflict',
              'revision': 4,
              'change_seq': 30,
              'replay': false,
              'processing': 'not_applied',
            };
          }
          return {
            'result': 'applied',
            'revision': op.expectedRevision + 1,
            'change_seq': 31,
            'replay': false,
            'processing': 'processed',
          };
        };
        transport.lookupHandler = (_) async => ProgramRemoteLookup(
          cursorEpoch: 'epoch-1',
          change: ProgramRemoteChange(
            programUuid: _p1,
            serverRevision: 4,
            changeSeq: 30,
            deleted: false,
            snapshot: null,
          ),
        );
        await uploader.drain();
        expect(transport.lookups, [_p1]);
        expect(transport.sent.map((o) => o.expectedRevision), [1, 4]);
        expect(transport.sent[1].operationUuid, isNot(firstDelete));
        expect(transport.sent.every((o) => o.action == 'delete'), isTrue);
        expect(entries(), isEmpty);
        final state = remote(_p1)!;
        expect([state.serverRevision, state.deleted], [5, true]);
        expect(conflicts, isEmpty, reason: 'no conflict copy for a delete');
      },
    );

    test('is done when the cloud copy is already deleted', () async {
      await archivedWithRemote();
      transport.handler = (_) async => {
        'result': 'conflict',
        'revision': 2,
        'change_seq': 20,
        'replay': false,
        'processing': 'not_applied',
      };
      transport.lookupHandler = (_) async => ProgramRemoteLookup(
        cursorEpoch: 'epoch-1',
        change: ProgramRemoteChange(
          programUuid: _p1,
          serverRevision: 2,
          changeSeq: 20,
          deleted: true,
          snapshot: null,
        ),
      );
      await uploader.drain();
      expect(transport.sent, hasLength(1));
      expect(entries(), isEmpty);
      expect(remote(_p1)!.deleted, isTrue);
      expect(remote(_p1)!.serverRevision, 2);
    });

    test('is done when the cloud never had the program', () async {
      await archivedWithRemote();
      transport.handler = (_) async => {
        'result': 'conflict',
        'revision': 0,
        'change_seq': null,
        'replay': false,
        'processing': 'not_applied',
      };
      await uploader.drain(); // default lookup: no record
      expect(entries(), isEmpty);
      expect(transport.sent, hasLength(1));
    });
  });

  test('a validation error rejects one entry and never blocks other '
      'programs', () async {
    make(_p1);
    make(_p2, name: 'Second');
    transport.handler = (op) async {
      if (op.programUuid == _p1) {
        throw const PostgrestException(message: 'bad', code: '22023');
      }
      return {
        'result': 'applied',
        'revision': 1,
        'change_seq': 3,
        'replay': false,
        'processing': 'processed',
      };
    };
    await uploader.drain();
    final rejected = entries().single;
    expect(rejected.programUuid, _p1);
    expect(rejected.state, 'rejected');
    expect(rejected.errorCode, 'server_validation');
    expect(remote(_p2)!.serverRevision, 1);
  });

  test(
    'programs that predate backup are backfilled once and uploaded',
    () async {
      make(_p1);
      store.box<ProgramSyncOutboxEntity>().removeAll();
      await uploader.drain();
      expect(transport.sent.map((o) => o.programUuid), [_p1]);
      make(_p2, name: 'Second');
      store.box<ProgramSyncOutboxEntity>().removeAll();
      await uploader.drain(); // the backfill runs once per bound session
      expect(transport.sent.map((o) => o.programUuid), [_p1]);
    },
  );

  test('an account switch mid-RPC writes no acknowledgement', () async {
    make(_p1);
    final response = Completer<Map<String, dynamic>>();
    transport.handler = (_) => response.future;
    final ongoing = uploader.drain();
    await Future<void>.delayed(Duration.zero);
    expect(transport.sent, hasLength(1));
    api.emitSession(accountB);
    response.complete({
      'result': 'applied',
      'revision': 1,
      'change_seq': 1,
      'replay': false,
      'processing': 'processed',
    });
    await ongoing;
    expect(entries().single.state, 'attempted');
    expect(remote(_p1), isNull);
  });

  test('dispose mid-RPC writes no acknowledgement and no archive', () async {
    make(_p1);
    final response = Completer<Map<String, dynamic>>();
    transport.handler = (_) => response.future;
    final ongoing = uploader.drain();
    await Future<void>.delayed(Duration.zero);
    uploader.dispose();
    response.complete({
      'result': 'conflict',
      'revision': 2,
      'change_seq': 12,
      'replay': false,
      'processing': 'not_applied',
      'reason': 'deleted',
    });
    await ongoing;
    expect(entries().single.state, 'attempted');
    expect(remote(_p1), isNull);
    expect(
      store.box<TrainingProgramEntity>().getAll().single.archivedAtMs,
      isNull,
    );
    expect(store.box<ProgramSyncNoticeEntity>().isEmpty(), isTrue);
  });

  test('the transport refuses without a matching cloud session', () async {
    final client = SupabaseClient(
      'https://localhost.supabase.co',
      'sb_publishable_test',
    );
    final rpc = SupabaseProgramUploadTransport(client, accountA);
    make(_p1);
    await expectLater(
      rpc.send(programOutbox.nextBatch(1).single),
      throwsA(isA<AuthException>()),
    );
    await expectLater(rpc.lookup(_p1), throwsA(isA<AuthException>()));
  });
}
