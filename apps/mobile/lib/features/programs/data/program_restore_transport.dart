import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../sync/cloud_session_guard.dart';
import '../domain/program_remote_models.dart';

/// Read-only program feed. A page is validated here and never imported by the
/// transport itself.
abstract class ProgramRestoreTransport {
  Future<ProgramRestorePage> fetchPage({
    required int afterSeq,
    required String? cursorEpoch,
    int limit = 100,
  });
}

class SupabaseProgramRestoreTransport implements ProgramRestoreTransport {
  SupabaseProgramRestoreTransport(this.client, this.accountId);

  final SupabaseClient client;
  final String accountId;

  bool get _authorized {
    final session = client.auth.currentSession;
    return matchesCloudWorkoutSession(
      sessionUserId: session?.user.id,
      anonymous: session?.user.isAnonymous ?? true,
      expiresAtSeconds: session?.expiresAt,
      accountId: accountId,
      nowSeconds: DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
    );
  }

  @override
  Future<ProgramRestorePage> fetchPage({
    required int afterSeq,
    required String? cursorEpoch,
    int limit = 100,
  }) async {
    ProgramRestorePage.validateRequest(
      afterSeq: afterSeq,
      limit: limit,
      requestedEpoch: cursorEpoch,
    );
    if (!_authorized) throw const AuthException('Cloud session unavailable');
    final data = await client.rpc(
      'get_program_changes',
      params: {
        'p_after_seq': afterSeq,
        'p_limit': limit,
        'p_cursor_epoch': cursorEpoch,
      },
    );
    // Sign-out or an account switch while the request was pending must never
    // release the page.
    if (!_authorized) throw const AuthException('Cloud session unavailable');
    return ProgramRestorePage.decode(
      data,
      afterSeq: afterSeq,
      limit: limit,
      requestedEpoch: cursorEpoch,
    );
  }
}

/// Testable factory; no real Supabase accounts are created in tests.
final programRestoreTransportProvider =
    Provider<ProgramRestoreTransport Function(String)>(
      (ref) =>
          (owner) =>
              SupabaseProgramRestoreTransport(Supabase.instance.client, owner),
    );
