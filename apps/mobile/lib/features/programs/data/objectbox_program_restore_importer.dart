import '../../../core/ids/uuid_factory.dart';
import '../../../objectbox.g.dart';
import '../../workouts/data/workout_entities.dart';
import '../domain/program_payload.dart';
import '../domain/program_remote_models.dart';
import 'objectbox_program_outbox.dart';
import 'program_sync_entities.dart';

/// This build's program restore decoder level. Raise it whenever the program
/// payload decoder accepts more than the build before it, so an
/// `invalid_change` pause an older build recorded is lifted once after an
/// update. 1: input modes `duration_load` and `distance_load`.
const programRestoreDecoderLevel = 1;

/// The durable program feed position for one owner.
class ProgramRestoreCursor {
  const ProgramRestoreCursor({
    required this.epoch,
    required this.nextCursor,
    this.blockedCode,
  });

  final String? epoch;
  final int nextCursor;

  /// Why the feed is paused (`invalid_change`, `newer_schema`), kept across
  /// restarts until the person retries.
  final String? blockedCode;
}

/// What one page did.
class ProgramRestoreApplied {
  const ProgramRestoreApplied({
    required this.cursor,
    this.imported = 0,
    this.tombstones = 0,
    this.skipped = 0,
    this.alreadyApplied = false,
  });

  final ProgramRestoreCursor cursor;
  final int imported, tombstones, skipped;

  /// The page was a replay of one already imported; nothing was written.
  final bool alreadyApplied;
}

/// The page does not follow the stored cursor.
class ProgramRestoreException implements Exception {
  const ProgramRestoreException(this.code);

  final String code;
}

enum _Outcome { imported, tombstone, skipped, unchanged }

/// Applies cloud program state to this phone's ObjectBox partition (ADR-0017).
/// Every method runs in one write transaction. The owning coordinator checks
/// the account identity before each call. Nothing here writes the outbox,
/// except the copy a kept-both conflict creates: a restore never echoes back.
class ObjectBoxProgramRestoreImporter {
  ObjectBoxProgramRestoreImporter(
    Store store, {
    required this.accountId,
    UuidFactory? uuidFactory,
  }) : _store = store,
       _ids = uuidFactory ?? SecureUuidFactory(),
       _outbox = ObjectBoxProgramOutbox(store),
       _operations = store.box<ProgramSyncOutboxEntity>(),
       _remote = store.box<ProgramRemoteStateEntity>(),
       _notices = store.box<ProgramSyncNoticeEntity>(),
       _cursors = store.box<ProgramRestoreCursorEntity>(),
       _skips = store.box<ProgramRestoreSkipEntity>(),
       _programs = store.box<TrainingProgramEntity>(),
       _days = store.box<ProgramDayEntity>(),
       _plans = store.box<WorkoutPlanEntity>(),
       _items = store.box<PlanExerciseEntity>(),
       _exercises = store.box<ExerciseDefinitionEntity>();

  final String accountId;
  final Store _store;
  final UuidFactory _ids;
  final ObjectBoxProgramOutbox _outbox;
  final Box<ProgramSyncOutboxEntity> _operations;
  final Box<ProgramRemoteStateEntity> _remote;
  final Box<ProgramSyncNoticeEntity> _notices;
  final Box<ProgramRestoreCursorEntity> _cursors;
  final Box<ProgramRestoreSkipEntity> _skips;
  final Box<TrainingProgramEntity> _programs;
  final Box<ProgramDayEntity> _days;
  final Box<WorkoutPlanEntity> _plans;
  final Box<PlanExerciseEntity> _items;
  final Box<ExerciseDefinitionEntity> _exercises;

  List<T> _find<T>(Box<T> box, QueryStringProperty<T> property, String key) {
    final query = box.query(property.equals(key)).build();
    try {
      return query.find();
    } finally {
      query.close();
    }
  }

  void _setRemote(
    String programUuid, {
    required int revision,
    required int changeSeq,
    required bool deleted,
    String cursorEpoch = '',
  }) {
    final rows = _find(
      _remote,
      ProgramRemoteStateEntity_.programUuid,
      programUuid,
    );
    final state =
        rows.isEmpty
              ? ProgramRemoteStateEntity(
                  programUuid: programUuid,
                  ownerAccountId: accountId,
                  serverRevision: revision,
                  serverChangeSeq: changeSeq,
                )
              : rows.first
          ..ownerAccountId = accountId
          ..serverRevision = revision
          ..serverChangeSeq = changeSeq
          ..deleted = deleted;
    if (cursorEpoch.isNotEmpty) state.cursorEpoch = cursorEpoch;
    _remote.put(state);
  }

  /// Deletion wins: the cloud copy of [programUuid] is a tombstone. Archives the
  /// local program and its workouts (even with an unsent edit), drops every
  /// queued operation for it, records the tombstone and leaves a
  /// `deleted_elsewhere` notice. A program this phone had already archived gets
  /// no notice. If it was active, no program is active afterwards.
  void applyTombstone(
    String programUuid, {
    required int serverRevision,
    required int changeSeq,
    String cursorEpoch = '',
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    _store.runInTransaction(TxMode.write, () {
      _tombstone(programUuid, serverRevision, changeSeq, cursorEpoch, now);
    });
  }

  /// Returns true when a live local program was archived.
  bool _tombstone(
    String programUuid,
    int serverRevision,
    int changeSeq,
    String cursorEpoch,
    int now,
  ) {
    var archived = false;
    final found = _find(_programs, TrainingProgramEntity_.uuid, programUuid);
    if (found.isNotEmpty && found.first.archivedAtMs == null) {
      final program = found.first;
      for (final plan in _find(
        _plans,
        WorkoutPlanEntity_.programUuid,
        programUuid,
      )) {
        plan.archivedAtMs ??= now;
        _plans.put(plan);
      }
      program
        ..archivedAtMs = now
        ..isActive = false
        ..updatedAtMs = now;
      _programs.put(program);
      _setNotice(programUuid, 'deleted_elsewhere', program.name, now);
      archived = true;
    }
    final queued = _find(
      _operations,
      ProgramSyncOutboxEntity_.programUuid,
      programUuid,
    );
    if (queued.isNotEmpty) {
      _operations.removeMany([for (final e in queued) e.id]);
    }
    _dropSkip(programUuid);
    _setRemote(
      programUuid,
      revision: serverRevision,
      changeSeq: changeSeq,
      deleted: true,
      cursorEpoch: cursorEpoch,
    );
    return archived;
  }

  void _setNotice(
    String programUuid,
    String kind,
    String name,
    int now, {
    String detail = '',
  }) {
    final notices = _find(
      _notices,
      ProgramSyncNoticeEntity_.programUuid,
      programUuid,
    );
    _notices.put(
      ProgramSyncNoticeEntity(
        id: notices.isEmpty ? 0 : notices.first.id,
        programUuid: programUuid,
        kind: kind,
        programName: name,
        detail: detail,
        createdAtMs: now,
      ),
    );
  }

  void _dropSkip(String programUuid) {
    final rows = _find(
      _skips,
      ProgramRestoreSkipEntity_.programUuid,
      programUuid,
    );
    if (rows.isNotEmpty) _skips.removeMany([for (final r in rows) r.id]);
  }

  ProgramRestoreCursorEntity? _cursorEntity() {
    final rows = _find(
      _cursors,
      ProgramRestoreCursorEntity_.ownerAccountId,
      accountId,
    );
    return rows.isEmpty ? null : rows.first;
  }

  ProgramRestoreCursor _cursorValue(ProgramRestoreCursorEntity? c) =>
      ProgramRestoreCursor(
        epoch: c?.cursorEpoch,
        nextCursor: c?.nextCursor ?? 0,
        blockedCode: c?.blockedCode,
      );

  ProgramRestoreCursor readCursor() =>
      _store.runInTransaction(TxMode.read, () => _cursorValue(_cursorEntity()));

  /// Records why the feed cannot go on, against the cursor the page was fetched
  /// for. False when the cursor has moved on meanwhile.
  bool recordBlocked({
    required int afterSeq,
    required String? requestedEpoch,
    required String code,
  }) => _store.runInTransaction(TxMode.write, () {
    final state = _cursorEntity();
    if ((state?.nextCursor ?? 0) != afterSeq ||
        state?.cursorEpoch != requestedEpoch) {
      return false;
    }
    final row =
        state ??
        ProgramRestoreCursorEntity(
          ownerAccountId: accountId,
          decoderLevel: programRestoreDecoderLevel,
        );
    row
      ..blockedCode = code
      ..blockedAtMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    _cursors.put(row);
    return true;
  });

  /// Upgrade: a pause caused by a payload this build could not read
  /// (`newer_schema`, ADR-0019 (c)) is lifted so the feed is asked again; an
  /// `invalid_change` pause stays. True when a pause was cleared.
  bool clearNewerSchemaBlock() => _store.runInTransaction(TxMode.write, () {
    var cleared = false;
    for (final row in _cursors.getAll()) {
      if (row.ownerAccountId == accountId &&
          row.blockedCode == 'newer_schema') {
        row
          ..blockedCode = null
          ..blockedAtMs = null;
        _cursors.put(row);
        cleared = true;
      }
    }
    return cleared;
  });

  /// Upgrade: once per decoder level, lifts an `invalid_change` pause an
  /// older build recorded on a change it could not decode, so the next pull
  /// asks for the same position again; the cursor does not move. Skips,
  /// notices and outbox entries are never touched, and a pause this build
  /// records stays until the person retries. True when a pause was lifted.
  /// A cursor already at this level is only read.
  bool liftDecodeBlock() {
    bool needsLift() {
      final row = _cursorEntity();
      return row != null && row.decoderLevel < programRestoreDecoderLevel;
    }

    if (!_store.runInTransaction(TxMode.read, needsLift)) return false;
    return _store.runInTransaction(TxMode.write, () {
      if (!needsLift()) return false;
      final row = _cursorEntity()!;
      final lift = row.blockedCode == 'invalid_change';
      if (lift) {
        row
          ..blockedCode = null
          ..blockedAtMs = null;
      }
      row.decoderLevel = programRestoreDecoderLevel;
      _cursors.put(row);
      return lift;
    });
  }

  /// Retry: the next pull asks for the same position again.
  void clearBlocked() => _store.runInTransaction(TxMode.write, () {
    final row = _cursorEntity();
    if (row == null) return;
    row
      ..blockedCode = null
      ..blockedAtMs = null;
    _cursors.put(row);
  });

  /// Imports one page and moves the cursor in the same transaction. A replay of
  /// a page already imported writes nothing.
  ProgramRestoreApplied applyPage(
    ProgramRestorePage page, {
    required int afterSeq,
    required String? requestedEpoch,
  }) => _store.runInTransaction(TxMode.write, () {
    final state = _cursorEntity();
    final current = _cursorValue(state);
    if (!page.cursorReset &&
        current.epoch == page.cursorEpoch &&
        page.nextCursor <= current.nextCursor &&
        afterSeq < current.nextCursor) {
      return ProgramRestoreApplied(cursor: current, alreadyApplied: true);
    }
    // The same reset delivered twice must not rewind a cursor that moved on.
    if (page.cursorReset &&
        current.epoch == page.cursorEpoch &&
        current.nextCursor == 0 &&
        afterSeq != 0) {
      return ProgramRestoreApplied(cursor: current, alreadyApplied: true);
    }
    if (current.nextCursor != afterSeq || current.epoch != requestedEpoch) {
      throw const ProgramRestoreException('cursor_mismatch');
    }
    final cursor =
        state ??
        ProgramRestoreCursorEntity(
          ownerAccountId: accountId,
          decoderLevel: programRestoreDecoderLevel,
        );
    cursor.cursorEpoch = page.cursorEpoch;
    cursor.blockedCode = null;
    cursor.blockedAtMs = null;
    if (page.cursorReset) {
      // Queued entries stay; the replay from zero meets them as skips.
      cursor.nextCursor = 0;
      _cursors.put(cursor);
      return ProgramRestoreApplied(cursor: _cursorValue(cursor));
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    var imported = 0, tombstones = 0, skipped = 0;
    for (final change in page.changes) {
      switch (_applyChange(change, page.cursorEpoch, now)) {
        case _Outcome.imported:
          imported++;
        case _Outcome.tombstone:
          tombstones++;
        case _Outcome.skipped:
          skipped++;
        case _Outcome.unchanged:
          break;
      }
    }
    cursor.nextCursor = page.nextCursor;
    _cursors.put(cursor);
    return ProgramRestoreApplied(
      cursor: _cursorValue(cursor),
      imported: imported,
      tombstones: tombstones,
      skipped: skipped,
    );
  });

  bool _hasQueued(String programUuid) =>
      _find(_operations, ProgramSyncOutboxEntity_.programUuid, programUuid).any(
        (e) =>
            e.state == 'pending' ||
            e.state == 'attempted' ||
            e.state == 'conflict' ||
            e.state == 'rejected',
      );

  _Outcome _applyChange(ProgramRemoteChange change, String epoch, int now) {
    final uuid = change.programUuid;
    final known = _find(
      _remote,
      ProgramRemoteStateEntity_.programUuid,
      uuid,
    ).firstOrNull;
    if (change.deleted) {
      if (known != null &&
          known.deleted &&
          known.serverRevision >= change.serverRevision) {
        return _Outcome.unchanged;
      }
      final archived = _tombstone(
        uuid,
        change.serverRevision,
        change.changeSeq,
        epoch,
        now,
      );
      return archived ? _Outcome.tombstone : _Outcome.unchanged;
    }
    // Deletions are sticky on the server; a stale live copy never revives one.
    if (known != null && known.deleted) return _Outcome.unchanged;
    if (_hasQueued(uuid)) {
      final rows = _find(_skips, ProgramRestoreSkipEntity_.programUuid, uuid);
      final skip =
          rows.isEmpty
                ? ProgramRestoreSkipEntity(
                    programUuid: uuid,
                    ownerAccountId: accountId,
                    serverChangeSeq: change.changeSeq,
                  )
                : rows.first
            ..ownerAccountId = accountId;
      if (change.changeSeq > skip.serverChangeSeq) {
        skip.serverChangeSeq = change.changeSeq;
      }
      _skips.put(skip);
      return _Outcome.skipped;
    }
    if (known != null && known.serverRevision >= change.serverRevision) {
      // After a restore of the server (a new epoch) the cloud can be behind
      // this phone. Never overwrite the newer local copy: take the cloud's
      // position and send the phone's version again on top of it.
      final rewound =
          known.cursorEpoch.isNotEmpty &&
          known.cursorEpoch != epoch &&
          change.serverRevision < known.serverRevision;
      if (rewound) {
        known
          ..serverRevision = change.serverRevision
          ..serverChangeSeq = change.changeSeq;
      }
      if (rewound || known.cursorEpoch != epoch) {
        known.cursorEpoch = epoch;
        _remote.put(known);
      }
      if (rewound &&
          _find(
            _programs,
            TrainingProgramEntity_.uuid,
            uuid,
          ).any((p) => p.archivedAtMs == null)) {
        _outbox.enqueueInTransaction(uuid);
      }
      _dropSkip(uuid);
      return _Outcome.unchanged;
    }
    final found = _find(_programs, TrainingProgramEntity_.uuid, uuid);
    // A program this phone deleted is not brought back by an old live copy.
    if (found.isNotEmpty && found.first.archivedAtMs != null) {
      return _Outcome.unchanged;
    }
    final program = found.isEmpty
        ? TrainingProgramEntity(
            uuid: uuid,
            name: change.snapshot!.name,
            sourceId: change.snapshot!.sourceId,
            sourceRelease: change.snapshot!.sourceRelease,
            firstDayWeekday: 1,
            routineVersion: 1,
            createdAtMs: now,
            updatedAtMs: now,
          )
        : found.first;
    _programs.put(program);
    _writeContent(program, change.snapshot!, now);
    _dropSkip(uuid);
    _setRemote(
      uuid,
      revision: change.serverRevision,
      changeSeq: change.changeSeq,
      deleted: false,
      cursorEpoch: epoch,
    );
    return _Outcome.imported;
  }

  /// Applies one cloud copy fetched by point lookup, for a skipped change. The
  /// caller clears the skip with [clearSkip].
  void applyRemote(ProgramRemoteChange change, {required String cursorEpoch}) {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    _store.runInTransaction(TxMode.write, () {
      _applyChange(change, cursorEpoch, now);
    });
  }

  /// Skipped programs with no unsent entry left: safe to re-fetch.
  List<String> releasableSkips() => _store.runInTransaction(TxMode.read, () {
    return [
      for (final skip in _skips.getAll())
        if (skip.ownerAccountId == accountId && !_hasQueued(skip.programUuid))
          skip.programUuid,
    ];
  });

  void clearSkip(String programUuid) =>
      _store.runInTransaction(TxMode.write, () => _dropSkip(programUuid));

  /// Writes the snapshot into [program]: its name and routine, one plan per
  /// workout (plans the snapshot no longer carries are archived) with rows
  /// replaced by row id, and the routine rows. Exercises are reused by id or
  /// created from the snapshot. The active flag is never touched.
  void _writeContent(
    TrainingProgramEntity program,
    ProgramSnapshot snapshot,
    int now,
  ) {
    program
      ..name = snapshot.name
      ..description = snapshot.description
      ..sourceId = snapshot.sourceId
      ..sourceRelease = snapshot.sourceRelease
      ..routineVersion = 1
      ..updatedAtMs = now;
    _programs.put(program);
    final owned = {
      for (final plan in _find(
        _plans,
        WorkoutPlanEntity_.programUuid,
        program.uuid,
      ))
        plan.uuid: plan,
    };
    final wanted = <String>{};
    // Only this program's own workouts and rows may be rewritten. An id that
    // belongs to another program or a standalone workout is not reassigned.
    final ownPlanIds = {
      ...owned.keys,
      for (final w in snapshot.workouts) w.workoutId,
    };
    for (final workout in snapshot.workouts) {
      wanted.add(workout.workoutId);
      if (!owned.containsKey(workout.workoutId) &&
          _find(
            _plans,
            WorkoutPlanEntity_.uuid,
            workout.workoutId,
          ).isNotEmpty) {
        throw const ProgramRestoreException('invalid_change');
      }
      final plan =
          owned[workout.workoutId] ??
          WorkoutPlanEntity(
            uuid: workout.workoutId,
            name: workout.name,
            createdAtMs: now,
            updatedAtMs: now,
          );
      plan
        ..name = workout.name
        ..description = workout.description
        ..programUuid = program.uuid
        ..archivedAtMs = null
        ..updatedAtMs = now;
      _plans.put(plan);
      final keep = <String>{};
      for (final row in workout.rows) {
        _ensureExercise(row.exercise, now);
        keep.add(row.rowId);
        final existing = _find(
          _items,
          PlanExerciseEntity_.uuid,
          row.rowId,
        ).firstOrNull;
        if (existing != null && !ownPlanIds.contains(existing.planUuid)) {
          throw const ProgramRestoreException('invalid_change');
        }
        final item =
            existing ??
            PlanExerciseEntity(
              uuid: row.rowId,
              planUuid: plan.uuid,
              exerciseUuid: row.exercise.exerciseId,
              position: row.position,
            );
        item
          ..planUuid = plan.uuid
          ..exerciseUuid = row.exercise.exerciseId
          ..position = row.position
          ..targetSets = row.targetSets
          ..targetRepsMin = row.repsMin
          ..targetRepsMax = row.repsMax
          ..targetDurationSeconds = row.durationSeconds
          ..restSeconds = row.restSeconds
          ..notes = row.notes;
        _items.put(item);
      }
      final stale = [
        for (final item in _find(
          _items,
          PlanExerciseEntity_.planUuid,
          plan.uuid,
        ))
          if (!keep.contains(item.uuid)) item.id,
      ];
      if (stale.isNotEmpty) _items.removeMany(stale);
    }
    for (final plan in owned.values) {
      if (!wanted.contains(plan.uuid) && plan.archivedAtMs == null) {
        plan.archivedAtMs = now;
        _plans.put(plan);
      }
    }
    // One row per routine slot, in `order` (spelled as `workouts` spells the
    // ids, so each plan keeps its stored UUID). Existing rows are reused.
    final days = _find(_days, ProgramDayEntity_.programUuid, program.uuid)
      ..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
    for (var i = 0; i < snapshot.order.length; i++) {
      final day = i < days.length
          ? days[i]
          : ProgramDayEntity(
              uuid: _ids.newId(),
              programUuid: program.uuid,
              dayIndex: i,
            );
      day
        ..dayIndex = i
        ..planUuid = snapshot.order[i];
      _days.put(day);
    }
    if (days.length > snapshot.order.length) {
      _days.removeMany([
        for (final day in days.skip(snapshot.order.length)) day.id,
      ]);
    }
  }

  void _ensureExercise(ExerciseSnapshot e, int now) {
    if (_find(
      _exercises,
      ExerciseDefinitionEntity_.uuid,
      e.exerciseId,
    ).isNotEmpty) {
      return;
    }
    _exercises.put(
      ExerciseDefinitionEntity(
        uuid: e.exerciseId,
        name: e.name,
        muscleGroup: e.muscleGroup,
        equipment: e.equipment,
        movementCategory: e.movementCategory,
        inputMode: e.inputMode,
        isBuiltIn: e.isBuiltIn,
        createdAtMs: now,
        updatedAtMs: now,
        primaryMuscles: e.primaryMuscles,
        secondaryMuscles: e.secondaryMuscles,
      ),
    );
  }

  /// [label] made unique among live program names by adding " (n)".
  String _uniqueName(String label, String exceptUuid) {
    final taken = {
      for (final p in _programs.getAll())
        if (p.archivedAtMs == null && p.uuid != exceptUuid)
          p.name.trim().toLowerCase(),
    };
    var unique = label;
    for (var n = 2; taken.contains(unique.toLowerCase()); n++) {
      final suffix = ' ($n)';
      final room = 100 - suffix.length;
      unique =
          '${label.length > room ? label.substring(0, room).trimRight() : label}$suffix';
    }
    return unique;
  }

  /// The upload of [programUuid] met a newer cloud copy ([cloud]). In one
  /// transaction: this phone's version becomes a new program named
  /// `<name> (this phone)` (active if the local one was) and is queued, the
  /// original takes the cloud version under its own UUID, and a `kept_both`
  /// notice is left. A deleted cloud copy wins instead, with no copy. Every
  /// queued entry of the original is dropped: its content lives in the copy.
  void resolveEditConflict(
    String programUuid,
    ProgramRemoteChange cloud, {
    required String cursorEpoch,
    String Function()? newUuid,
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    _store.runInTransaction(TxMode.write, () {
      if (cloud.deleted) {
        _tombstone(
          programUuid,
          cloud.serverRevision,
          cloud.changeSeq,
          cursorEpoch,
          now,
        );
        return;
      }
      final found = _find(_programs, TrainingProgramEntity_.uuid, programUuid);
      final queued = _find(
        _operations,
        ProgramSyncOutboxEntity_.programUuid,
        programUuid,
      );
      if (found.isEmpty || found.first.archivedAtMs != null) {
        // This phone deleted it meanwhile: the edit is moot, the delete goes
        // on top of the cloud revision.
        final moot = [
          for (final e in queued)
            if (e.action == 'upsert') e.id,
        ];
        if (moot.isNotEmpty) _operations.removeMany(moot);
        _setRemote(
          programUuid,
          revision: cloud.serverRevision,
          changeSeq: cloud.changeSeq,
          deleted: false,
          cursorEpoch: cursorEpoch,
        );
        return;
      }
      final local = found.first;
      final localName = local.name;
      final copyUuid = (newUuid ?? _ids.newId)();
      const suffix = ' (this phone)';
      final base = String.fromCharCodes(
        localName.runes.take(100 - suffix.length - 4),
      ).trimRight();
      final copy = TrainingProgramEntity(
        uuid: copyUuid,
        name: _uniqueName('$base$suffix', programUuid),
        description: local.description,
        sourceId: local.sourceId,
        sourceRelease: local.sourceRelease,
        firstDayWeekday: local.firstDayWeekday,
        routineVersion: 1,
        // The original keeps its sessions and its active flag; the copy waits
        // to be picked.
        createdAtMs: now,
        updatedAtMs: now,
      );
      _programs.put(copy);
      final planMap = <String, String>{};
      // Only the routine's slot plans: a stray owned plan is not copied.
      final slots = _find(_days, ProgramDayEntity_.programUuid, programUuid)
        ..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
      final owned = {
        for (final p in _find(
          _plans,
          WorkoutPlanEntity_.programUuid,
          programUuid,
        ))
          if (p.archivedAtMs == null) p.uuid: p,
      };
      final plans = {
        for (final day in slots)
          if (owned[day.planUuid] != null) day.planUuid: owned[day.planUuid]!,
      }.values;
      for (final plan in plans) {
        final id = _ids.newId();
        planMap[plan.uuid] = id;
        _plans.put(
          WorkoutPlanEntity(
            uuid: id,
            name: plan.name,
            description: plan.description,
            createdAtMs: now,
            updatedAtMs: now,
            programUuid: copyUuid,
          ),
        );
        for (final item in _find(
          _items,
          PlanExerciseEntity_.planUuid,
          plan.uuid,
        )) {
          _items.put(
            PlanExerciseEntity(
              uuid: _ids.newId(),
              planUuid: id,
              exerciseUuid: item.exerciseUuid,
              position: item.position,
              targetSets: item.targetSets,
              targetRepsMin: item.targetRepsMin,
              targetRepsMax: item.targetRepsMax,
              targetDurationSeconds: item.targetDurationSeconds,
              restSeconds: item.restSeconds,
              notes: item.notes,
            ),
          );
        }
      }
      var position = 0;
      for (final day in slots) {
        final mapped = planMap[day.planUuid];
        if (mapped == null) continue;
        _days.put(
          ProgramDayEntity(
            uuid: _ids.newId(),
            programUuid: copyUuid,
            dayIndex: position++,
            planUuid: mapped,
          ),
        );
      }
      if (queued.isNotEmpty) {
        _operations.removeMany([for (final e in queued) e.id]);
      }
      _writeContent(local, cloud.snapshot!, now);
      _setRemote(
        programUuid,
        revision: cloud.serverRevision,
        changeSeq: cloud.changeSeq,
        deleted: false,
        cursorEpoch: cursorEpoch,
      );
      _dropSkip(programUuid);
      _setNotice(
        programUuid,
        'kept_both',
        cloud.snapshot!.name,
        now,
        detail: copy.name,
      );
      _outbox.enqueueInTransaction(copyUuid);
    });
  }

  /// The cloud has no record of [programUuid] although this phone thought it
  /// did (a restored server, say). The remembered revision is dropped and the
  /// current local program is queued again at revision 0 under a new operation
  /// UUID. Nothing is deleted from the program itself.
  void requeueWithoutCloudRecord(String programUuid) => _store.runInTransaction(
    TxMode.write,
    () {
      final queued = _find(
        _operations,
        ProgramSyncOutboxEntity_.programUuid,
        programUuid,
      );
      final stale = [
        for (final e in queued)
          if (e.state == 'conflict' ||
              e.state == 'pending' ||
              e.state == 'rejected')
            e.id,
      ];
      if (stale.isNotEmpty) _operations.removeMany(stale);
      final remote = _find(
        _remote,
        ProgramRemoteStateEntity_.programUuid,
        programUuid,
      );
      if (remote.isNotEmpty) _remote.removeMany([for (final r in remote) r.id]);
      _dropSkip(programUuid);
      if (_find(
        _programs,
        TrainingProgramEntity_.uuid,
        programUuid,
      ).any((p) => p.archivedAtMs == null)) {
        _outbox.enqueueInTransaction(programUuid);
      }
    },
  );
}
