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

  String? codeFor(Object? mode) {
    final payload = _full();
    final workout = (payload['workouts']! as List).first as Map;
    final row = (workout['exercises']! as List).first as Map;
    (row['exercise']! as Map)['input_mode'] = mode;
    try {
      ProgramRemoteChange.decode(_change(payload));
      return null;
    } on ProgramFeedException catch (e) {
      return e.code;
    }
  }

  test('the new loggable modes decode', () {
    expect(codeFor('duration_load'), isNull);
    expect(codeFor('distance_load'), isNull);
  });

  test('a well-formed unknown input mode is newer_schema', () {
    expect(codeFor('pace'), 'newer_schema');
  });

  test('timed, reps and malformed input modes are invalid_change', () {
    for (final mode in ['timed', 'reps', '', 'Distance_Load', 7, null]) {
      expect(codeFor(mode), 'invalid_change', reason: '$mode');
    }
  });
}
