import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ids/uuid_factory.dart';
import '../../../core/storage/objectbox_store_provider.dart';
import '../../../objectbox.g.dart';
import '../../workouts/data/workout_entities.dart';
import '../domain/program_payload.dart';
import 'program_sync_entities.dart';

final programOutboxProvider = Provider<ObjectBoxProgramOutbox>(
  (ref) => ObjectBoxProgramOutbox(ref.watch(objectBoxStoreProvider)),
);

/// One queued cloud operation for a program, with the server revision it must
/// be applied on top of.
class ProgramSyncOperation {
  const ProgramSyncOperation({
    required this.operationUuid,
    required this.programUuid,
    required this.action,
    required this.payloadJson,
    required this.expectedRevision,
    required this.attempts,
    required this.createdAtMs,
  });

  final String operationUuid;
  final String programUuid;

  /// `upsert` or `delete`.
  final String action;

  /// The v1 payload JSON, or `null` for a delete.
  final String payloadJson;
  final int expectedRevision;
  final int attempts;
  final int createdAtMs;
}

/// Durable program backup queue (ADR-0017). Separate from the workout outbox so
/// completed-workout sync cannot change. Every program content write calls
/// [enqueueInTransaction] inside its own write transaction.
class ObjectBoxProgramOutbox {
  ObjectBoxProgramOutbox(Store store, {UuidFactory? uuidFactory})
    : _store = store,
      _ids = uuidFactory ?? SecureUuidFactory(),
      _operations = store.box<ProgramSyncOutboxEntity>(),
      _remote = store.box<ProgramRemoteStateEntity>(),
      _programs = store.box<TrainingProgramEntity>(),
      _days = store.box<ProgramDayEntity>(),
      _plans = store.box<WorkoutPlanEntity>(),
      _items = store.box<PlanExerciseEntity>(),
      _exercises = store.box<ExerciseDefinitionEntity>();

  final Store _store;
  final UuidFactory _ids;
  final Box<ProgramSyncOutboxEntity> _operations;
  final Box<ProgramRemoteStateEntity> _remote;
  final Box<TrainingProgramEntity> _programs;
  final Box<ProgramDayEntity> _days;
  final Box<WorkoutPlanEntity> _plans;
  final Box<PlanExerciseEntity> _items;
  final Box<ExerciseDefinitionEntity> _exercises;

  /// Runs after an entry is written, inside the caller's transaction. A throw
  /// rolls back the caller's whole write.
  @visibleForTesting
  void Function()? debugAfterEnqueue;

  /// The server rejects a payload over 512 KiB measured as `payload::text`;
  /// the phone refuses earlier, with a margin for escaping differences.
  static const _sizeMargin = 1024;

  List<T> _find<T>(Box<T> box, QueryStringProperty<T> property, String key) {
    final query = box.query(property.equals(key)).build();
    try {
      return query.find();
    } finally {
      query.close();
    }
  }

  List<ProgramSyncOutboxEntity> _entriesOf(String programUuid) =>
      _find(_operations, ProgramSyncOutboxEntity_.programUuid, programUuid);

  ProgramRemoteStateEntity? _remoteOf(String programUuid) {
    final rows = _find(
      _remote,
      ProgramRemoteStateEntity_.programUuid,
      programUuid,
    );
    return rows.isEmpty ? null : rows.first;
  }

  String _clip(String value, int max) {
    final runes = value.runes;
    return runes.length <= max ? value : String.fromCharCodes(runes.take(max));
  }

  /// The program as the cloud payload sees it: only the workouts a day uses,
  /// every row with a full exercise snapshot.
  ProgramSnapshot _snapshotOf(TrainingProgramEntity program) {
    final days = _find(_days, ProgramDayEntity_.programUuid, program.uuid)
      ..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
    final live = {
      for (final plan in _find(
        _plans,
        WorkoutPlanEntity_.programUuid,
        program.uuid,
      ))
        if (plan.archivedAtMs == null) plan.uuid: plan,
    };
    final week = List<String?>.filled(7, null);
    for (final day in days) {
      final plan = day.planUuid;
      if (day.dayIndex >= 0 &&
          day.dayIndex < 7 &&
          plan != null &&
          live.containsKey(plan)) {
        week[day.dayIndex] = plan;
      }
    }
    final used = live.values.where((p) => week.contains(p.uuid)).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final workouts = <ProgramWorkoutSnapshot>[];
    for (final plan in used) {
      final items = _find(_items, PlanExerciseEntity_.planUuid, plan.uuid)
        ..sort((a, b) => a.position.compareTo(b.position));
      workouts.add(
        ProgramWorkoutSnapshot(
          workoutId: plan.uuid,
          name: _clip(plan.name, 100),
          description: _clip(plan.description, 1000),
          rows: [for (final item in items) _rowOf(item)],
        ),
      );
    }
    return ProgramSnapshot(
      programId: program.uuid,
      name: _clip(program.name, 100),
      description: _clip(program.description, 1000),
      sourceId: _clip(program.sourceId, 100),
      sourceRelease: program.sourceRelease,
      firstDayWeekday: program.firstDayWeekday,
      week: week,
      workouts: workouts,
    );
  }

  ProgramRowSnapshot _rowOf(PlanExerciseEntity item) {
    final found = _find(
      _exercises,
      ExerciseDefinitionEntity_.uuid,
      item.exerciseUuid,
    );
    if (found.isEmpty) {
      throw StateError('Workout refers to an unknown exercise');
    }
    final x = found.first;
    return ProgramRowSnapshot(
      rowId: item.uuid,
      position: item.position,
      targetSets: item.targetSets,
      repsMin: item.targetRepsMin,
      repsMax: item.targetRepsMax,
      durationSeconds: item.targetDurationSeconds,
      restSeconds: item.restSeconds,
      notes: _clip(item.notes, 1000),
      exercise: ExerciseSnapshot(
        exerciseId: x.uuid,
        name: _clip(x.name, 100),
        muscleGroup: _clip(x.muscleGroup, 64),
        equipment: _clip(x.equipment, 64),
        movementCategory: _clip(x.movementCategory, 64),
        inputMode: x.inputMode,
        primaryMuscles: [
          for (final m in x.primaryMuscles.take(12)) _clip(m, 64),
        ],
        secondaryMuscles: [
          for (final m in x.secondaryMuscles.take(12)) _clip(m, 64),
        ],
        isBuiltIn: x.isBuiltIn,
      ),
    );
  }

  ProgramSyncOutboxEntity _newEntry(
    String programUuid,
    String action,
    String payloadJson, {
    String state = 'pending',
    String? errorCode,
  }) => ProgramSyncOutboxEntity(
    operationUuid: _ids.newId(),
    programUuid: programUuid,
    action: action,
    payloadJson: payloadJson,
    state: state,
    errorCode: errorCode,
    createdAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
  );

  /// MUST run inside the write transaction that changed the program. Builds the
  /// full snapshot (or a delete when the program is archived) and replaces any
  /// never-sent entry for it. An entry already sent stays and goes first.
  /// Throws [ProgramTooLargeToBackUp] when the snapshot is over 512 KiB, which
  /// rolls back the caller's whole write.
  void enqueueInTransaction(String programUuid) {
    final found = _find(_programs, TrainingProgramEntity_.uuid, programUuid);
    if (found.isEmpty) throw StateError('Unknown program');
    final program = found.first;
    final entries = _entriesOf(programUuid);
    // A newer snapshot supersedes a never-sent entry and a rejected one.
    final stale = [
      for (final e in entries)
        if (e.state == 'pending' || e.state == 'rejected') e.id,
    ];
    if (stale.isNotEmpty) _operations.removeMany(stale);

    if (program.archivedAtMs != null) {
      final remote = _remoteOf(programUuid);
      final serverMayKnow =
          (remote != null && !remote.deleted) ||
          entries.any((e) => e.state == 'attempted');
      if (serverMayKnow) {
        _operations.put(_newEntry(programUuid, 'delete', 'null'));
      }
    } else {
      final payload = encodeProgramPayload(_snapshotOf(program));
      if (programPayloadServerBytes(payload) + _sizeMargin >
          programPayloadMaxBytes) {
        throw const ProgramTooLargeToBackUp();
      }
      var valid = true;
      try {
        decodeProgramPayload(
          jsonDecode(jsonEncode(payload)) as Map<String, Object?>,
        );
      } on FormatException {
        valid = false; // Never blocks the local edit; stays on this phone.
      }
      _operations.put(
        valid
            ? _newEntry(programUuid, 'upsert', jsonEncode(payload))
            : _newEntry(
                programUuid,
                'upsert',
                'null',
                state: 'rejected',
                errorCode: 'invalid_snapshot',
              ),
      );
    }
    debugAfterEnqueue?.call();
  }

  /// The next sendable entry of each program, oldest first: an attempted entry
  /// before any pending one, nothing for a program waiting on a conflict.
  List<ProgramSyncOperation> nextBatch(int limit) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit');
    return _store.runInTransaction(TxMode.read, () {
      final query = _operations
          .query(
            ProgramSyncOutboxEntity_.state.oneOf([
              'pending',
              'attempted',
              'conflict',
            ]),
          )
          .order(ProgramSyncOutboxEntity_.createdAtMs)
          .order(ProgramSyncOutboxEntity_.id)
          .build();
      final List<ProgramSyncOutboxEntity> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      final byProgram = <String, List<ProgramSyncOutboxEntity>>{};
      for (final row in rows) {
        byProgram.putIfAbsent(row.programUuid, () => []).add(row);
      }
      final picked = <ProgramSyncOutboxEntity>[];
      for (final list in byProgram.values) {
        if (list.any((e) => e.state == 'conflict')) continue;
        picked.add(
          list.firstWhere(
            (e) => e.state == 'attempted',
            orElse: () => list.first,
          ),
        );
      }
      picked.sort((a, b) {
        final byTime = a.createdAtMs.compareTo(b.createdAtMs);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
      return [
        for (final e in picked.take(limit))
          ProgramSyncOperation(
            operationUuid: e.operationUuid,
            programUuid: e.programUuid,
            action: e.action,
            payloadJson: e.payloadJson,
            expectedRevision: _remoteOf(e.programUuid)?.serverRevision ?? 0,
            attempts: e.attempts,
            createdAtMs: e.createdAtMs,
          ),
      ];
    });
  }

  ProgramSyncOutboxEntity? _byOperation(String operationUuid) {
    final rows = _find(
      _operations,
      ProgramSyncOutboxEntity_.operationUuid,
      operationUuid,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Marks the entry as sent (or sent again) before the network call, so a
  /// crash mid-request resends the same operation UUID.
  void markAttempted(String operationUuid, int nowMs) {
    _store.runInTransaction(TxMode.write, () {
      final row = _byOperation(operationUuid);
      if (row == null || (row.state != 'pending' && row.state != 'attempted')) {
        return;
      }
      row.state = 'attempted';
      row.attemptedAtMs = nowMs;
      row.attempts++;
      _operations.put(row);
    });
  }

  /// Persists the server receipt (revision, change sequence, tombstone) and
  /// removes the entry in one transaction. Returns false for an unknown or
  /// already finished entry.
  bool ack(
    String operationUuid,
    int revision,
    int changeSeq, {
    required String ownerAccountId,
    String cursorEpoch = '',
  }) {
    if (revision < 1 || changeSeq < 1) {
      throw ArgumentError('Invalid server acknowledgement');
    }
    return _store.runInTransaction(TxMode.write, () {
      final row = _byOperation(operationUuid);
      if (row == null || (row.state != 'pending' && row.state != 'attempted')) {
        return false;
      }
      final remote =
          _remoteOf(row.programUuid) ??
          ProgramRemoteStateEntity(
            programUuid: row.programUuid,
            ownerAccountId: ownerAccountId,
            serverRevision: revision,
            serverChangeSeq: changeSeq,
          );
      remote
        ..ownerAccountId = ownerAccountId
        ..serverRevision = revision
        ..serverChangeSeq = changeSeq
        ..deleted = row.action == 'delete';
      if (cursorEpoch.isNotEmpty) remote.cursorEpoch = cursorEpoch;
      _remote.put(remote);
      _operations.remove(row.id);
      return true;
    });
  }

  /// A delete found the server revision moved. The user asked for the program to
  /// be gone, so it is sent again on top of [serverRevision] under a NEW
  /// operation UUID (the server hashes the expected revision, so the old UUID
  /// cannot be reused). No conflict copy is made.
  bool rebaseDelete(
    String operationUuid, {
    required String ownerAccountId,
    required int serverRevision,
    required int serverChangeSeq,
  }) => _store.runInTransaction(TxMode.write, () {
    final row = _byOperation(operationUuid);
    if (row == null ||
        row.action != 'delete' ||
        (row.state != 'pending' && row.state != 'attempted')) {
      return false;
    }
    final remote =
        _remoteOf(row.programUuid) ??
        ProgramRemoteStateEntity(
          programUuid: row.programUuid,
          ownerAccountId: ownerAccountId,
          serverRevision: serverRevision,
          serverChangeSeq: serverChangeSeq,
        );
    remote
      ..ownerAccountId = ownerAccountId
      ..serverRevision = serverRevision
      ..serverChangeSeq = serverChangeSeq
      ..deleted = false;
    _remote.put(remote);
    _operations.remove(row.id);
    _operations.put(_newEntry(row.programUuid, 'delete', 'null'));
    return true;
  });

  /// A delete found the cloud copy already gone (a tombstone, or never there).
  /// The entry is finished; a known tombstone is recorded.
  bool completeDelete(
    String operationUuid, {
    required String ownerAccountId,
    int? serverRevision,
    int? serverChangeSeq,
  }) => _store.runInTransaction(TxMode.write, () {
    final row = _byOperation(operationUuid);
    if (row == null ||
        row.action != 'delete' ||
        (row.state != 'pending' && row.state != 'attempted')) {
      return false;
    }
    if (serverRevision != null && serverChangeSeq != null) {
      final remote =
          _remoteOf(row.programUuid) ??
          ProgramRemoteStateEntity(
            programUuid: row.programUuid,
            ownerAccountId: ownerAccountId,
            serverRevision: serverRevision,
            serverChangeSeq: serverChangeSeq,
          );
      remote
        ..ownerAccountId = ownerAccountId
        ..serverRevision = serverRevision
        ..serverChangeSeq = serverChangeSeq
        ..deleted = true;
      _remote.put(remote);
    }
    _operations.remove(row.id);
    return true;
  });

  /// The server revision moved: the entry waits for the conflict resolver.
  void markConflict(String operationUuid) {
    _store.runInTransaction(TxMode.write, () {
      final row = _byOperation(operationUuid);
      if (row == null || (row.state != 'pending' && row.state != 'attempted')) {
        return;
      }
      row.state = 'conflict';
      _operations.put(row);
    });
  }

  /// The server refused the snapshot for good. Never blocks other programs or
  /// a newer snapshot of this one.
  void markRejected(String operationUuid, String code) {
    _store.runInTransaction(TxMode.write, () {
      final row = _byOperation(operationUuid);
      if (row == null || (row.state != 'pending' && row.state != 'attempted')) {
        return;
      }
      row
        ..state = 'rejected'
        ..errorCode = code
        ..payloadJson = 'null';
      _operations.put(row);
    });
  }

  /// Snapshots the server refused for good. They never block other programs;
  /// the next edit of the program replaces them.
  int rejectedCount() {
    final query = _operations
        .query(ProgramSyncOutboxEntity_.state.equals('rejected'))
        .build();
    try {
      return query.count();
    } finally {
      query.close();
    }
  }

  /// Programs with an entry waiting on the conflict resolver, oldest first.
  List<String> conflictedPrograms() => _store.runInTransaction(TxMode.read, () {
    final query = _operations
        .query(ProgramSyncOutboxEntity_.state.equals('conflict'))
        .order(ProgramSyncOutboxEntity_.createdAtMs)
        .build();
    try {
      return {for (final e in query.find()) e.programUuid}.toList();
    } finally {
      query.close();
    }
  });

  /// Changes still waiting to reach the cloud (pending, attempted or waiting on
  /// a conflict).
  int pendingCount() {
    final query = _operations
        .query(
          ProgramSyncOutboxEntity_.state.oneOf([
            'pending',
            'attempted',
            'conflict',
          ]),
        )
        .build();
    try {
      return query.count();
    } finally {
      query.close();
    }
  }

  /// Enqueues every live program with no remote state and no entry, once per
  /// app session. Programs that existed before backup shipped are uploaded.
  int backfillPrograms() => _store.runInTransaction(TxMode.write, () {
    var added = 0;
    for (final program in _programs.getAll()) {
      if (program.archivedAtMs != null) continue;
      if (_remoteOf(program.uuid) != null ||
          _entriesOf(program.uuid).isNotEmpty) {
        continue;
      }
      try {
        enqueueInTransaction(program.uuid);
        added++;
      } on ProgramTooLargeToBackUp {
        continue; // Stays on this phone until it is edited down.
      } on StateError {
        continue;
      }
    }
    return added;
  });
}
