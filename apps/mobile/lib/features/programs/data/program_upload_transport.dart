import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../sync/cloud_session_guard.dart';
import '../domain/program_remote_models.dart';
import 'objectbox_program_outbox.dart';

/// Sends program operations to `sync_program`. Authorization is the server JWT
/// plus RLS; the app only holds its public publishable key.
abstract class ProgramUploadTransport {
  Future<Map<String, dynamic>> send(ProgramSyncOperation operation);

  /// Reads the cloud's current copy of one program (`get_program_for_resolution`)
  /// for conflict handling. Never advances a restore cursor.
  Future<ProgramRemoteLookup> lookup(String programUuid);
}

class SupabaseProgramUploadTransport implements ProgramUploadTransport {
  SupabaseProgramUploadTransport(this.client, this.accountId);

  final SupabaseClient client;
  final String accountId;

  void _requireSession() {
    final session = client.auth.currentSession;
    if (!matchesCloudWorkoutSession(
      sessionUserId: session?.user.id,
      anonymous: session?.user.isAnonymous ?? true,
      expiresAtSeconds: session?.expiresAt,
      accountId: accountId,
      nowSeconds: DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
    )) {
      throw const AuthException('Cloud session unavailable');
    }
  }

  @override
  Future<Map<String, dynamic>> send(ProgramSyncOperation operation) async {
    _requireSession();
    // The server derives auth.uid(); no owner is sent.
    final data = await client.rpc(
      'sync_program',
      params: {
        'p_operation_id': operation.operationUuid,
        'p_program_id': operation.programUuid,
        'p_expected_revision': operation.expectedRevision,
        'p_action': operation.action,
        'p_payload': jsonDecode(operation.payloadJson),
      },
    );
    if (data is! Map) throw const FormatException('Unexpected sync response');
    return Map<String, dynamic>.from(data);
  }

  @override
  Future<ProgramRemoteLookup> lookup(String programUuid) async {
    _requireSession();
    final data = await client.rpc(
      'get_program_for_resolution',
      params: {'p_program_id': programUuid},
    );
    _requireSession();
    return ProgramRemoteLookup.decode(data);
  }
}

/// Testable factory; no real Supabase accounts are created in tests.
final programUploadTransportProvider =
    Provider<ProgramUploadTransport Function(String)>(
      (ref) =>
          (owner) =>
              SupabaseProgramUploadTransport(Supabase.instance.client, owner),
    );
