import 'package:beyondrep/features/programs/data/objectbox_program_outbox.dart';
import 'package:beyondrep/features/programs/data/program_upload_transport.dart';
import 'package:beyondrep/features/programs/domain/program_remote_models.dart';

/// For tests that mount the account sync host with no programs: it must never
/// touch the network, and sending anything is a test failure.
class IdleProgramUploadTransport implements ProgramUploadTransport {
  @override
  Future<Map<String, dynamic>> send(ProgramSyncOperation operation) =>
      throw StateError('No program should be sent in this test');

  @override
  Future<ProgramRemoteLookup> lookup(String programUuid) =>
      throw StateError('No program lookup expected in this test');
}
