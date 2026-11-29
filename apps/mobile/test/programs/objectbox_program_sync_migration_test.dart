import 'dart:io';

import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_outbox.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/data/program_sync_entities.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/objectbox_pre_program_sync.g.dart' as legacy;

void main() {
  test('a programs stage 1 database opens and its programs backfill', () {
    final dir = Directory.systemTemp.createTempSync('beyondrep-prog-sync-');
    try {
      // Stage 1 schema: programs exist, the sync entities do not.
      final old = Store(legacy.getObjectBoxModel(), directory: dir.path);
      final created = ObjectBoxProgramRepository(old, backup: false)
          .importProgram(
            requestUuid: '00000000-0000-4000-8000-000000000a01',
            program: CatalogProgram(
              id: 'prog.synthetic',
              name: 'Old program',
              description: '',
              goals: const ['general'],
              level: 'beginner',
              daysPerWeek: 1,
              estimatedMinutes: 30,
              equipment: const ['barbell'],
              week: const ['tpl.a', null, null, null, null, null, null],
            ),
            templateRows: {
              'tpl.a': [
                (
                  exercise: (
                    id: 'builtin.v1.old-press',
                    name: 'Old press',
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
                ),
              ],
            },
            templateNames: const {'tpl.a': 'Old day'},
            release: 4,
            firstDayWeekday: 1,
            makeActive: true,
            localToday: DateTime(2026, 11, 20),
          );
      old.close();

      final upgraded = Store(getObjectBoxModel(), directory: dir.path);
      try {
        expect(upgraded.box<ProgramSyncOutboxEntity>().isEmpty(), isTrue);
        expect(upgraded.box<ProgramRemoteStateEntity>().isEmpty(), isTrue);
        final repo = ObjectBoxProgramRepository(upgraded);
        expect(repo.getProgram(created.uuid)!.name, 'Old program');
        expect(repo.getProgram(created.uuid)!.isActive, isTrue);
        final outbox = ObjectBoxProgramOutbox(upgraded);
        expect(outbox.backfillPrograms(), 1);
        final op = outbox.nextBatch(10).single;
        expect(op.programUuid, created.uuid);
        expect(op.action, 'upsert');
        expect(op.payloadJson, contains('Old program'));
        expect(outbox.backfillPrograms(), 0);
      } finally {
        upgraded.close();
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
