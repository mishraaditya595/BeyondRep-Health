import 'package:beyondrep/features/programs/data/objectbox_program_outbox.dart';
import 'package:beyondrep/features/programs/data/program_restore_transport.dart';
import 'package:beyondrep/features/programs/data/program_upload_transport.dart';
import 'package:beyondrep/features/programs/domain/program_remote_models.dart';

/// For tests that mount the account sync host with no programs: it must never
/// touch the network, and sending anything is a test failure. The program feed
/// is always empty.
class IdleProgramUploadTransport
    implements ProgramUploadTransport, ProgramRestoreTransport {
  @override
  Future<Map<String, dynamic>> send(ProgramSyncOperation operation) =>
      throw StateError('No program should be sent in this test');

  @override
  Future<ProgramRemoteLookup> lookup(String programUuid) =>
      throw StateError('No program lookup expected in this test');

  @override
  Future<ProgramRestorePage> fetchPage({
    required int afterSeq,
    required String? cursorEpoch,
    int limit = 100,
  }) async => ProgramRestorePage(
    cursorEpoch: cursorEpoch ?? '00000000-0000-4000-8000-0000000000e1',
    cursorReset: false,
    nextCursor: afterSeq,
    hasMore: false,
    changes: const [],
  );
}
