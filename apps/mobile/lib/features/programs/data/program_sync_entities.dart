import 'package:objectbox/objectbox.dart';

/// One immutable program snapshot (or delete) waiting for the cloud (ADR-0017).
/// Device-only protocol state: never uploaded itself, never exported.
@Entity()
class ProgramSyncOutboxEntity {
  @Id()
  int id = 0;

  /// Stable identity of one snapshot; a retry always reuses it.
  @Unique()
  String operationUuid;

  @Index()
  String programUuid;

  /// `upsert` or `delete`.
  String action;

  /// The v1 payload JSON, or `null` for a delete or a rejected entry.
  String payloadJson;

  /// `pending`, `attempted`, `acked`, `conflict` or `rejected`.
  @Index()
  String state;
  int createdAtMs;
  int? attemptedAtMs;
  int attempts;
  int? serverRevision;
  int? serverChangeSeq;
  String? errorCode;

  ProgramSyncOutboxEntity({
    this.id = 0,
    required this.operationUuid,
    required this.programUuid,
    required this.action,
    required this.payloadJson,
    this.state = 'pending',
    required this.createdAtMs,
    this.attemptedAtMs,
    this.attempts = 0,
    this.serverRevision,
    this.serverChangeSeq,
    this.errorCode,
  });
}

/// The server revision this phone last saw for one program, including
/// tombstones for programs it never held.
@Entity()
class ProgramRemoteStateEntity {
  @Id()
  int id = 0;
  @Unique()
  String programUuid;
  String ownerAccountId;
  int serverRevision;
  int serverChangeSeq;

  /// Empty when the state came from an upload acknowledgement.
  String cursorEpoch;
  bool deleted;

  ProgramRemoteStateEntity({
    this.id = 0,
    required this.programUuid,
    required this.ownerAccountId,
    required this.serverRevision,
    required this.serverChangeSeq,
    this.cursorEpoch = '',
    this.deleted = false,
  });
}

/// One durable program feed cursor per verified owner, written in the same
/// transaction as the imported programs.
@Entity()
class ProgramRestoreCursorEntity {
  @Id()
  int id = 0;
  @Unique()
  String ownerAccountId;
  String? cursorEpoch;
  int nextCursor;
  String? blockedCode;
  int? blockedAtMs;

  /// The restore decoder level of the build that last wrote this row; 0 for
  /// rows from builds before levels existed. See programRestoreDecoderLevel.
  int decoderLevel;

  ProgramRestoreCursorEntity({
    this.id = 0,
    required this.ownerAccountId,
    this.cursorEpoch,
    this.nextCursor = 0,
    this.blockedCode,
    this.blockedAtMs,
    this.decoderLevel = 0,
  });
}

/// A remote program change not imported because this phone still has an
/// unsent edit for the same program; re-fetched after that upload resolves.
@Entity()
class ProgramRestoreSkipEntity {
  @Id()
  int id = 0;
  @Unique()
  String programUuid;
  String ownerAccountId;
  int serverChangeSeq;

  ProgramRestoreSkipEntity({
    this.id = 0,
    required this.programUuid,
    required this.ownerAccountId,
    required this.serverChangeSeq,
  });
}

/// A one-time message for the Programs page: a program was deleted on another
/// device, or both versions were kept.
@Entity()
class ProgramSyncNoticeEntity {
  @Id()
  int id = 0;
  @Unique()
  String programUuid;

  /// `deleted_elsewhere` or `kept_both`.
  String kind;
  String programName;

  /// `kept_both`: the name of the "(this phone)" copy. Empty otherwise.
  String detail;
  int createdAtMs;

  ProgramSyncNoticeEntity({
    this.id = 0,
    required this.programUuid,
    required this.kind,
    required this.programName,
    this.detail = '',
    required this.createdAtMs,
  });
}
