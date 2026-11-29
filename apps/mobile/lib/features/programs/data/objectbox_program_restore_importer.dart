import '../../../objectbox.g.dart';
import '../../workouts/data/workout_entities.dart';
import 'program_sync_entities.dart';

/// Applies cloud program state to this phone's ObjectBox partition (ADR-0017).
/// Every method runs in one write transaction. The owning coordinator checks
/// the account identity before each call.
class ObjectBoxProgramRestoreImporter {
  ObjectBoxProgramRestoreImporter(Store store, {required this.accountId})
    : _store = store,
      _operations = store.box<ProgramSyncOutboxEntity>(),
      _remote = store.box<ProgramRemoteStateEntity>(),
      _notices = store.box<ProgramSyncNoticeEntity>(),
      _programs = store.box<TrainingProgramEntity>(),
      _plans = store.box<WorkoutPlanEntity>();

  final String accountId;
  final Store _store;
  final Box<ProgramSyncOutboxEntity> _operations;
  final Box<ProgramRemoteStateEntity> _remote;
  final Box<ProgramSyncNoticeEntity> _notices;
  final Box<TrainingProgramEntity> _programs;
  final Box<WorkoutPlanEntity> _plans;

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
        final notices = _find(
          _notices,
          ProgramSyncNoticeEntity_.programUuid,
          programUuid,
        );
        _notices.put(
          ProgramSyncNoticeEntity(
            id: notices.isEmpty ? 0 : notices.first.id,
            programUuid: programUuid,
            kind: 'deleted_elsewhere',
            programName: program.name,
            createdAtMs: now,
          ),
        );
      }
      final queued = _find(
        _operations,
        ProgramSyncOutboxEntity_.programUuid,
        programUuid,
      );
      if (queued.isNotEmpty) {
        _operations.removeMany([for (final e in queued) e.id]);
      }
      _setRemote(
        programUuid,
        revision: serverRevision,
        changeSeq: changeSeq,
        deleted: true,
        cursorEpoch: cursorEpoch,
      );
    });
  }
}
