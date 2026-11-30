import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/features/programs/domain/program_remote_models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _full() => jsonDecode(
  File('../../contracts/program_backup/v2/fixtures/valid/full.json')
      .readAsStringSync(),
) as Map<String, Object?>;

Map<String, Object?> _change(Map<String, Object?> payload) => {
  'program_id': payload['program_id'],
  'server_revision': 1,
  'change_seq': 1,
  'deleted': false,
  'payload': payload,
};

void main() {
  test('a v2 payload decodes', () {
    final change = ProgramRemoteChange.decode(_change(_full()));
    expect(change.snapshot!.order, hasLength(3));
  });

  test('schema 3 is newer_schema, not invalid', () {
    final payload = _full()..['schema_version'] = 3;
    expect(
      () => ProgramRemoteChange.decode(_change(payload)),
      throwsA(
        isA<ProgramFeedException>().having(
          (e) => e.code,
          'code',
          'newer_schema',
        ),
      ),
    );
  });

  test('a malformed v2 payload is invalid_change', () {
    final payload = _full()..remove('order');
    expect(
      () => ProgramRemoteChange.decode(_change(payload)),
      throwsA(
        isA<ProgramFeedException>().having(
          (e) => e.code,
          'code',
          'invalid_change',
        ),
      ),
    );
  });
}
