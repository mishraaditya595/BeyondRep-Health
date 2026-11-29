import 'program_payload.dart';

/// Thrown for a server answer that does not match the program contract. Carries
/// a stable code only, never server data.
class ProgramFeedException extends FormatException {
  const ProgramFeedException(this.code) : super('Invalid program feed');

  final String code;
}

/// The current cloud state of one program: a snapshot, or a tombstone.
class ProgramRemoteChange {
  const ProgramRemoteChange({
    required this.programUuid,
    required this.serverRevision,
    required this.changeSeq,
    required this.deleted,
    required this.snapshot,
  });

  final String programUuid;
  final int serverRevision;
  final int changeSeq;
  final bool deleted;

  /// Null for a tombstone.
  final ProgramSnapshot? snapshot;

  /// Strict decode of one feed or lookup entry. The program id is canonical
  /// lower case; a live entry must carry a payload for the same program.
  static ProgramRemoteChange decode(Object? raw) {
    if (raw is! Map) throw const ProgramFeedException('invalid_object');
    const keys = {
      'program_id',
      'server_revision',
      'change_seq',
      'deleted',
      'payload',
    };
    if (raw.length != keys.length || !keys.every(raw.containsKey)) {
      throw const ProgramFeedException('invalid_object');
    }
    final id = raw['program_id'];
    final revision = raw['server_revision'];
    final seq = raw['change_seq'];
    final deleted = raw['deleted'];
    if (id is! String ||
        !_uuid.hasMatch(id) ||
        revision is! int ||
        revision < 1 ||
        seq is! int ||
        seq < 1 ||
        deleted is! bool) {
      throw const ProgramFeedException('invalid_change');
    }
    final programUuid = id.toLowerCase();
    ProgramSnapshot? snapshot;
    if (deleted) {
      if (raw['payload'] != null) {
        throw const ProgramFeedException('tombstone_with_payload');
      }
    } else {
      final payload = raw['payload'];
      if (payload is! Map) throw const ProgramFeedException('missing_payload');
      try {
        snapshot = decodeProgramPayload(Map<String, Object?>.from(payload));
      } on FormatException {
        throw const ProgramFeedException('invalid_payload');
      }
      if (snapshot.programId.toLowerCase() != programUuid) {
        throw const ProgramFeedException('program_id_mismatch');
      }
    }
    return ProgramRemoteChange(
      programUuid: programUuid,
      serverRevision: revision,
      changeSeq: seq,
      deleted: deleted,
      snapshot: snapshot,
    );
  }
}

/// Answer of the point lookup `get_program_for_resolution`.
class ProgramRemoteLookup {
  const ProgramRemoteLookup({required this.cursorEpoch, required this.change});

  final String cursorEpoch;

  /// Null when the cloud has no record of the program.
  final ProgramRemoteChange? change;

  static ProgramRemoteLookup decode(Object? raw) {
    if (raw is! Map ||
        raw['schema_version'] != 1 ||
        raw['cursor_epoch'] is! String) {
      throw const ProgramFeedException('invalid_lookup');
    }
    final change = raw['change'];
    return ProgramRemoteLookup(
      cursorEpoch: raw['cursor_epoch'] as String,
      change: change == null ? null : ProgramRemoteChange.decode(change),
    );
  }
}

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);
