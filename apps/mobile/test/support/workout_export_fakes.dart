import 'dart:async';

import 'package:beyondrep/features/account/workout_history_export.dart';
import 'package:beyondrep/features/programs/domain/program_payload.dart';

import 'fake_account_auth.dart';

String workoutId(int index) =>
    '10000000-0000-4000-8000-${index.toRadixString(16).padLeft(12, '0')}';

Map<String, dynamic> exportRow(int index, {String owner = accountA}) {
  final id = workoutId(index);
  return {
    'user_id': owner,
    'workout_id': id,
    'server_revision': 1,
    'server_change_seq': index + 1,
    'status': 'completed',
    'deleted_at': null,
    'payload': {
      'schema_version': 1,
      'workout_id': id,
      'origin': 'northstar_phone',
      'status': 'completed',
      'name': 'Test workout',
      'started_at_utc': '2026-10-27T10:00:00Z',
      'completed_at_utc': '2026-10-27T10:35:00Z',
      'original_offset_minutes': 330,
      'exercises': [
        {
          'id': workoutId(index + 20000),
          'name': 'Row',
          'position': 0,
          'sets': [
            {
              'id': workoutId(index + 30000),
              'position': 0,
              'kind': 'working',
              'status': 'completed',
              'reps': 8,
              'load_grams': null,
              'input_unit': 'kg',
              'rpe': null,
              'completed_at_utc': '2026-10-27T10:30:00Z',
            },
          ],
        },
      ],
    },
  };
}

String programId(int index) =>
    '20000000-0000-4000-8000-${index.toRadixString(16).padLeft(12, '0')}';

/// A live `program_records` row with a valid v1 payload.
Map<String, dynamic> programExportRow(int index, {String owner = accountA}) {
  final id = programId(index);
  final workoutId =
      '30000000-0000-4000-8000-${index.toRadixString(16).padLeft(12, '0')}';
  final snapshot = ProgramSnapshot(
    programId: id,
    name: 'Synthetic program $index',
    description: '',
    sourceId: 'custom',
    sourceRelease: 0,
    firstDayWeekday: 1,
    week: [workoutId, null, null, null, null, null, null],
    workouts: [
      ProgramWorkoutSnapshot(
        workoutId: workoutId,
        name: 'Day A',
        description: '',
        rows: [
          ProgramRowSnapshot(
            rowId:
                '40000000-0000-4000-8000-${index.toRadixString(16).padLeft(12, '0')}',
            position: 0,
            targetSets: 3,
            repsMin: 5,
            repsMax: 8,
            durationSeconds: null,
            restSeconds: 90,
            notes: '',
            exercise: const ExerciseSnapshot(
              exerciseId: 'builtin.v1.synthetic-press',
              name: 'Press',
              muscleGroup: 'Chest',
              equipment: 'Barbell',
              movementCategory: 'push',
              inputMode: 'reps_load',
              primaryMuscles: ['chest'],
              secondaryMuscles: [],
              isBuiltIn: true,
            ),
          ),
        ],
      ),
    ],
  );
  return {
    'user_id': owner,
    'program_id': id,
    'server_revision': 2,
    'server_change_seq': index + 1,
    'deleted_at': null,
    'payload': encodeProgramPayload(snapshot),
  };
}

class FakeExportReader implements WorkoutExportReader {
  FakeExportReader(this.rows, {this.programRows = const []});
  final List<Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> programRows;
  int programHighReads = 0;
  int programPageReads = 0;
  int? programFinalHead;
  int maxRequestedProgramPageSize = 0;

  @override
  Future<int> programHighWatermark() async {
    programHighReads++;
    return programHighReads > 1 && programFinalHead != null
        ? programFinalHead!
        : programRows.fold<int>(
            0,
            (a, b) => a > (b['server_change_seq'] as int)
                ? a
                : b['server_change_seq'] as int,
          );
  }

  @override
  Future<List<Map<String, dynamic>>> programPage({
    required int throughSeq,
    required String? afterId,
    required int limit,
  }) async {
    programPageReads++;
    maxRequestedProgramPageSize = limit > maxRequestedProgramPageSize
        ? limit
        : maxRequestedProgramPageSize;
    return programRows
        .where(
          (r) =>
              (r['server_change_seq'] as int) <= throughSeq &&
              (afterId == null ||
                  (r['program_id'] as String).compareTo(afterId) > 0),
        )
        .take(limit)
        .toList();
  }

  int highReads = 0;
  int pageReads = 0;
  int? finalHead;
  int? serverPageCap;
  Completer<void>? pausePage;
  int maxRequestedPageSize = 0;

  @override
  Future<int> highWatermark() async {
    highReads++;
    return highReads > 1 && finalHead != null
        ? finalHead!
        : rows.fold<int>(
            0,
            (a, b) => a > (b['server_change_seq'] as int)
                ? a
                : b['server_change_seq'] as int,
          );
  }

  @override
  Future<List<Map<String, dynamic>>> page({
    required int throughSeq,
    required String? afterId,
    required int limit,
  }) async {
    pageReads++;
    if (limit > maxRequestedPageSize) maxRequestedPageSize = limit;
    if (pausePage != null) await pausePage!.future;
    return rows
        .where(
          (r) =>
              (r['server_change_seq'] as int) <= throughSeq &&
              (afterId == null ||
                  (r['workout_id'] as String).compareTo(afterId) > 0),
        )
        .take(serverPageCap ?? limit)
        .toList();
  }
}

CompletedWorkoutHistoryExporter makeExporter(
  WorkoutExportReader reader, {
  bool Function()? authorized,
  int pageSize = 5,
  int programPageSize = 10,
}) => CompletedWorkoutHistoryExporter(
  accountId: accountA,
  reader: reader,
  authorized: authorized ?? () => true,
  pageSize: pageSize,
  programPageSize: programPageSize,
  now: () => DateTime.utc(2026, 10, 27, 10),
);

extension CollectExportJson on CompletedWorkoutHistoryExporter {
  /// Test-only: gathers the streamed chunks into one document.
  Future<String> exportJson() async {
    final json = StringBuffer();
    await exportTo((chunk) async => json.write(chunk));
    return json.toString();
  }
}
