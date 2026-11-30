import 'dart:io';

import 'package:beyondrep/features/programs/data/program_routine_migration.dart';
import 'package:beyondrep/features/programs/data/program_sync_entities.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/objectbox_pre_routine.g.dart' as legacy;

String _id(int n) =>
    '00000000-0000-4000-8000-${n.toRadixString(16).padLeft(12, '0')}';

void _program(
  Store s,
  String uuid,
  List<String?> week, {
  bool archived = false,
  List<String> extraPlans = const [],
}) {
  s.box<TrainingProgramEntity>().put(
    TrainingProgramEntity(
      uuid: uuid,
      name: 'P $uuid',
      sourceId: 'custom',
      sourceRelease: 0,
      firstDayWeekday: 1,
      isActive: !archived,
      createdAtMs: 10,
      updatedAtMs: 20,
      archivedAtMs: archived ? 30 : null,
    ),
  );
  for (final plan in {...week.whereType<String>(), ...extraPlans}) {
    s.box<WorkoutPlanEntity>().put(
      WorkoutPlanEntity(
        uuid: plan,
        name: 'W $plan',
        createdAtMs: 1,
        updatedAtMs: 1,
        programUuid: uuid,
        archivedAtMs: archived ? 30 : null,
      ),
    );
  }
  for (var i = 0; i < week.length; i++) {
    s.box<ProgramDayEntity>().put(
      ProgramDayEntity(
        uuid: '$uuid-d$i',
        programUuid: uuid,
        dayIndex: i,
        planUuid: week[i],
      ),
    );
  }
}

List<String?> _routine(Store s, String program) {
  final rows = s.box<ProgramDayEntity>().getAll()
    ..removeWhere((d) => d.programUuid != program)
    ..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
  for (var i = 0; i < rows.length; i++) {
    expect(rows[i].dayIndex, i, reason: program);
  }
  return [for (final d in rows) d.planUuid];
}

ProgramSyncOutboxEntity _entry(String op, String state, String payload) =>
    ProgramSyncOutboxEntity(
      operationUuid: op,
      programUuid: 'p1',
      action: 'upsert',
      payloadJson: payload,
      state: state,
      createdAtMs: 5,
      attemptedAtMs: state == 'attempted' ? 6 : null,
      attempts: state == 'attempted' ? 1 : 0,
    );

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('beyondrep-routine-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'a weekly database becomes routines, once, without queueing anything',
    () {
      final a = _id(0xa), b = _id(0xb), c = _id(0xc), d = _id(0xd);
      final e = _id(0xe), f = _id(0xf);
      final old = Store(legacy.getObjectBoxModel(), directory: dir.path);
      _program(old, 'p1', [a, null, b, null, a, null, null]);
      _program(old, 'p2', List.filled(7, null));
      _program(old, 'p3', [c, null, d, null, null, null, null], archived: true);
      _program(
        old,
        'p4',
        [f, null, null, null, null, null, null],
        extraPlans: [e],
      );
      old.box<ProgramSyncOutboxEntity>().putMany([
        _entry('op-attempted', 'attempted', '{"schema_version":1,"x":"keep"}'),
        _entry('op-pending', 'pending', '{"schema_version":1,"y":"keep"}'),
      ]);
      final row0 = old
          .box<ProgramDayEntity>()
          .getAll()
          .firstWhere((r) => r.uuid == 'p1-d0')
          .uuid;
      final row2 = 'p1-d2';
      old.close();

      final store = Store(getObjectBoxModel(), directory: dir.path);
      try {
        expect(migrateProgramsToRoutines(store), 4);

        expect(_routine(store, 'p1'), [a, b]);
        final p1rows =
            store
                .box<ProgramDayEntity>()
                .getAll()
                .where((r) => r.programUuid == 'p1')
                .toList()
              ..sort((x, y) => x.dayIndex.compareTo(y.dayIndex));
        expect([for (final r in p1rows) r.uuid], [row0, row2]);
        expect(_routine(store, 'p2'), isEmpty);
        expect(_routine(store, 'p3'), [c, d]);
        expect(_routine(store, 'p4'), [f]);

        final plans = {
          for (final p in store.box<WorkoutPlanEntity>().getAll()) p.uuid: p,
        };
        expect(plans[e]!.archivedAtMs, isNotNull);
        expect(plans[f]!.archivedAtMs, isNull);
        expect(plans[a]!.archivedAtMs, isNull);
        expect(plans[c]!.archivedAtMs, 30, reason: 'archived stays as it was');

        for (final p in store.box<TrainingProgramEntity>().getAll()) {
          expect(p.routineVersion, 1, reason: p.uuid);
          expect(p.updatedAtMs, 20, reason: 'updatedAtMs is kept');
        }
        final outbox = {
          for (final o in store.box<ProgramSyncOutboxEntity>().getAll())
            o.operationUuid: o,
        };
        expect(outbox, hasLength(2));
        expect(
          outbox['op-attempted']!.payloadJson,
          '{"schema_version":1,"x":"keep"}',
        );
        expect(outbox['op-attempted']!.state, 'attempted');
        expect(
          outbox['op-pending']!.payloadJson,
          '{"schema_version":1,"y":"keep"}',
        );
        expect(outbox['op-pending']!.state, 'pending');

        expect(migrateProgramsToRoutines(store), 0);
        expect(_routine(store, 'p1'), [a, b]);
      } finally {
        store.close();
      }
    },
  );

  test('a failure inside the migration leaves the store untouched', () {
    final old = Store(legacy.getObjectBoxModel(), directory: dir.path);
    _program(old, 'p1', [_id(1), null, _id(2), null, null, null, null]);
    old.close();
    final store = Store(getObjectBoxModel(), directory: dir.path);
    try {
      expect(
        () => store.runInTransaction(TxMode.write, () {
          migrateProgramsToRoutines(store);
          if (store.box<TrainingProgramEntity>().count() > 0) {
            throw StateError('crash before commit');
          }
          return 0;
        }),
        throwsStateError,
      );
      expect(
        store.box<TrainingProgramEntity>().getAll().single.routineVersion,
        0,
      );
      expect(store.box<ProgramDayEntity>().count(), 7);
    } finally {
      store.close();
    }
  });
}
