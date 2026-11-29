import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/objectbox_store_provider.dart';
import '../../../objectbox.g.dart';
import '../domain/program_notice.dart';
import 'program_sync_entities.dart';

/// Reads and clears the program sync notices of this phone's account store.
class ObjectBoxProgramNoticeRepository {
  ObjectBoxProgramNoticeRepository(Store store)
    : _notices = store.box<ProgramSyncNoticeEntity>(),
      _remote = store.box<ProgramRemoteStateEntity>(),
      _cursors = store.box<ProgramRestoreCursorEntity>();

  final Box<ProgramSyncNoticeEntity> _notices;
  final Box<ProgramRemoteStateEntity> _remote;
  final Box<ProgramRestoreCursorEntity> _cursors;

  /// Oldest first.
  List<ProgramNotice> list() {
    final rows = _notices.getAll()
      ..sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
    return [
      for (final row in rows)
        ProgramNotice(
          programUuid: row.programUuid,
          kind: row.kind,
          programName: row.programName,
          detail: row.detail,
        ),
    ];
  }

  void dismiss(String programUuid) {
    final query = _notices
        .query(ProgramSyncNoticeEntity_.programUuid.equals(programUuid))
        .build();
    try {
      _notices.removeMany([for (final row in query.find()) row.id]);
    } finally {
      query.close();
    }
  }

  /// Why the program feed is paused, or null.
  String? blockedCode() =>
      _cursors.getAll().map((c) => c.blockedCode).nonNulls.firstOrNull;

  /// Retry: clears the block; the next sync asks for the same position again.
  void clearBlocked() {
    for (final cursor in _cursors.getAll()) {
      if (cursor.blockedCode == null) continue;
      cursor
        ..blockedCode = null
        ..blockedAtMs = null;
      _cursors.put(cursor);
    }
  }

  /// The cloud holds a tombstone for [programUuid].
  bool isDeletedInCloud(String programUuid) {
    final query = _remote
        .query(ProgramRemoteStateEntity_.programUuid.equals(programUuid))
        .build();
    try {
      return query.find().any((row) => row.deleted);
    } finally {
      query.close();
    }
  }
}

final programNoticeRepositoryProvider =
    Provider<ObjectBoxProgramNoticeRepository>(
      (ref) =>
          ObjectBoxProgramNoticeRepository(ref.watch(objectBoxStoreProvider)),
    );
