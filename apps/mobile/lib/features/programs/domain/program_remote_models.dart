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
    if (raw is! Map) throw const ProgramFeedException('invalid_change');
    const keys = {
      'program_id',
      'server_revision',
      'change_seq',
      'deleted',
      'payload',
    };
    if (raw.length != keys.length || !keys.every(raw.containsKey)) {
      throw const ProgramFeedException('invalid_change');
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
        throw const ProgramFeedException('invalid_change');
      }
    } else {
      final payload = raw['payload'];
      if (payload is! Map) throw const ProgramFeedException('invalid_change');
      final schema = payload['schema_version'];
      if (schema is int && schema > programPayloadSchemaVersion) {
        throw const ProgramFeedException('newer_schema');
      }
      try {
        snapshot = decodeProgramPayload(Map<String, Object?>.from(payload));
      } on NewerProgramInputMode {
        throw const ProgramFeedException('newer_schema');
      } on FormatException {
        throw const ProgramFeedException('invalid_change');
      }
      if (snapshot.programId.toLowerCase() != programUuid) {
        throw const ProgramFeedException('invalid_change');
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

/// One page of the owner's program changes (`get_program_changes`).
class ProgramRestorePage {
  const ProgramRestorePage({
    required this.cursorEpoch,
    required this.cursorReset,
    required this.nextCursor,
    required this.hasMore,
    required this.changes,
  });

  final String cursorEpoch;
  final bool cursorReset;
  final int nextCursor;
  final bool hasMore;
  final List<ProgramRemoteChange> changes;

  /// Checked before a request goes out and again on the response.
  static void validateRequest({
    required int afterSeq,
    required int limit,
    required String? requestedEpoch,
  }) {
    if (afterSeq < 0 ||
        limit < 1 ||
        limit > 200 ||
        (requestedEpoch != null && !_uuid.hasMatch(requestedEpoch)) ||
        (afterSeq > 0 && requestedEpoch == null)) {
      throw const ProgramFeedException('invalid_request');
    }
  }

  static ProgramRestorePage decode(
    Object? raw, {
    required int afterSeq,
    required int limit,
    required String? requestedEpoch,
  }) {
    validateRequest(
      afterSeq: afterSeq,
      limit: limit,
      requestedEpoch: requestedEpoch,
    );
    const keys = {
      'schema_version',
      'cursor_epoch',
      'cursor_reset',
      'next_cursor',
      'has_more',
      'changes',
    };
    if (raw is Map) {
      final schemaVersion = raw['schema_version'];
      if (schemaVersion is int && schemaVersion > 1) {
        throw const ProgramFeedException('newer_schema');
      }
    }
    if (raw is! Map ||
        raw.length != keys.length ||
        !keys.every(raw.containsKey)) {
      throw const ProgramFeedException('invalid_page');
    }
    final epoch = raw['cursor_epoch'];
    final reset = raw['cursor_reset'];
    final more = raw['has_more'];
    final next = raw['next_cursor'];
    final values = raw['changes'];
    if (raw['schema_version'] != 1 ||
        epoch is! String ||
        !_uuid.hasMatch(epoch) ||
        reset is! bool ||
        more is! bool ||
        next is! int ||
        next < 0 ||
        values is! List ||
        values.length > 200) {
      throw const ProgramFeedException('invalid_page');
    }
    final currentEpoch = epoch.toLowerCase();
    if (reset) {
      if (next != 0 || more || values.isNotEmpty) {
        throw const ProgramFeedException('invalid_cursor_reset');
      }
      return ProgramRestorePage(
        cursorEpoch: currentEpoch,
        cursorReset: true,
        nextCursor: 0,
        hasMore: false,
        changes: const [],
      );
    }
    if (requestedEpoch != null &&
        requestedEpoch.toLowerCase() != currentEpoch) {
      throw const ProgramFeedException('epoch_mismatch');
    }
    if (values.length > limit || (more && values.length != limit)) {
      throw const ProgramFeedException('invalid_page_limit');
    }
    final changes = <ProgramRemoteChange>[];
    final seen = <String>{};
    var seq = afterSeq;
    for (final value in values) {
      final change = ProgramRemoteChange.decode(value);
      if (!seen.add(change.programUuid)) {
        throw const ProgramFeedException('duplicate_program_id');
      }
      if (change.changeSeq <= seq) {
        throw const ProgramFeedException('invalid_change_order');
      }
      seq = change.changeSeq;
      changes.add(change);
    }
    if (next != (changes.isEmpty ? afterSeq : seq)) {
      throw const ProgramFeedException('invalid_page_cursor');
    }
    return ProgramRestorePage(
      cursorEpoch: currentEpoch,
      cursorReset: false,
      nextCursor: next,
      hasMore: more,
      changes: changes,
    );
  }
}

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);
