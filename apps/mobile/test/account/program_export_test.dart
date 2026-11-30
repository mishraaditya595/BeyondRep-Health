import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:beyondrep/features/account/workout_history_export.dart';

import '../support/fake_account_auth.dart';
import '../support/workout_export_fakes.dart';

void main() {
  test(
    'the export carries every backed-up program after the workouts',
    () async {
      final reader = FakeExportReader(
        [exportRow(0), exportRow(1)],
        programRows: [programExportRow(0), programExportRow(1)],
      );
      final data = jsonDecode(
        await makeExporter(reader).exportJson(),
      ) as Map<String, dynamic>;
      expect(data['workout_count'], 2);
      final programs = data['programs'] as List<dynamic>;
      expect(programs, hasLength(2));
      expect(data['program_count'], 2);
      expect(data['program_cloud_change_seq'], 2);
      final first = programs.first as Map<String, dynamic>;
      expect(first['program_id'], programId(0));
      expect(first['server_revision'], 2);
      expect(first['server_change_seq'], 1);
      expect(
        (first['payload'] as Map<String, dynamic>)['name'],
        'Synthetic program 0',
      );
      expect((first['payload'] as Map<String, dynamic>)['schema_version'], 2);
      expect((programs.last as Map)['program_id'], programId(1));
      final json = await makeExporter(reader).exportJson();
      expect(json.indexOf('"workouts"'), lessThan(json.indexOf('"programs"')));
    },
  );

  test('an account with no programs exports an empty array', () async {
    final data = jsonDecode(
      await makeExporter(FakeExportReader([])).exportJson(),
    ) as Map<String, dynamic>;
    expect(data['programs'], isEmpty);
    expect(data['program_count'], 0);
    expect(data['program_cloud_change_seq'], 0);
  });

  test('keyset pages export every program, one chunk per page', () async {
    final reader = FakeExportReader(
      const [],
      programRows: List.generate(5, programExportRow),
    );
    final chunks = <String>[];
    await makeExporter(
      reader,
      programPageSize: 2,
    ).exportTo((chunk) async => chunks.add(chunk));
    final data = jsonDecode(chunks.join()) as Map<String, dynamic>;
    expect((data['programs'] as List).length, 5);
    expect(reader.maxRequestedProgramPageSize, 2);
    expect(reader.programPageReads, 4); // 2 + 2 + 1 + the empty page
    expect(reader.programHighReads, 2);
    expect(
      chunks.where((c) => c.contains('"program_id"')).length,
      3,
      reason: 'program pages are written as they arrive, not held back',
    );
  });

  test('a tombstone is never exported', () async {
    final row = programExportRow(0)..['deleted_at'] = '2026-11-29T10:00:00Z';
    await expectLater(
      makeExporter(FakeExportReader(const [], programRows: [row])).exportJson(),
      throwsA(isA<WorkoutExportException>()),
    );
  });

  test('another owner, a payload that is not an object or a wrong order is refused', () async {
    Future<void> expectRefused(List<Map<String, dynamic>> rows) => expectLater(
      makeExporter(FakeExportReader(const [], programRows: rows)).exportJson(),
      throwsA(isA<WorkoutExportException>()),
    );
    await expectRefused([programExportRow(0, owner: accountB)]);
    final notAnObject = programExportRow(1)..['payload'] = 'oops';
    await expectRefused([notAnObject]);
    await expectRefused([programExportRow(1), programExportRow(1)]);
  });

  test('program payloads pass through as stored, so an undecodable one never '
      'fails the workout export', () async {
    final odd = programExportRow(1);
    (odd['payload'] as Map<String, dynamic>)
      ..['schema_version'] = 2
      ..['name'] = ''
      ..['surprise'] = true;
    final data = jsonDecode(
      await makeExporter(
        FakeExportReader(
          [exportRow(0)],
          programRows: [programExportRow(0), odd],
        ),
      ).exportJson(),
    ) as Map<String, dynamic>;
    expect(data['workout_count'], 1);
    final programs = data['programs'] as List<dynamic>;
    expect(programs, hasLength(2));
    final payload = (programs.last as Map)['payload'] as Map;
    expect(payload['schema_version'], 2);
    expect(payload['surprise'], true);
  });

  test('a program change during the export fails closed', () async {
    final reader = FakeExportReader(
      const [],
      programRows: [programExportRow(0)],
    )..programFinalHead = 9;
    await expectLater(
      makeExporter(reader).exportJson(),
      throwsA(
        isA<WorkoutExportException>().having(
          (e) => e.code,
          'code',
          'history_changed_retry',
        ),
      ),
    );
  });

  group('real reader', () {
    SupabaseClient client(List<Uri> requests, String body) {
      final c = SupabaseClient(
        'https://beyondrep.invalid',
        'test-publishable-key',
        httpClient: MockClient((req) async {
          requests.add(req.url);
          return http.Response(
            body,
            200,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }),
      );
      addTearDown(c.dispose);
      return c;
    }

    test('queries live programs of the owner by keyset', () async {
      final requests = <Uri>[];
      final reader = SupabaseWorkoutExportReader(
        client(requests, jsonEncode([programExportRow(1)])),
        accountA,
      );
      final rows = await reader.programPage(
        throughSeq: 50,
        afterId: programId(0),
        limit: 10,
      );
      expect(rows.single['program_id'], programId(1));
      final req = requests.single;
      expect(req.path, endsWith('/rest/v1/program_records'));
      expect(req.queryParameters['user_id'], 'eq.$accountA');
      expect(req.queryParameters['deleted_at'], 'is.null');
      expect(req.queryParameters['server_change_seq'], 'lte.50');
      expect(req.queryParameters['program_id'], 'gt.${programId(0)}');
      expect(req.queryParameters['order'], startsWith('program_id.asc'));
      expect(req.queryParameters['limit'], '10');
      expect(req.queryParameters['select'], contains('payload'));
    });

    test('the head query includes tombstones and is owner scoped', () async {
      final requests = <Uri>[];
      final reader = SupabaseWorkoutExportReader(
        client(requests, '[{"server_change_seq":77}]'),
        accountA,
      );
      expect(await reader.programHighWatermark(), 77);
      final req = requests.single;
      expect(req.path, endsWith('/rest/v1/program_records'));
      expect(req.queryParameters['user_id'], 'eq.$accountA');
      expect(req.queryParameters.containsKey('deleted_at'), isFalse);
      expect(
        req.queryParameters['order'],
        startsWith('server_change_seq.desc'),
      );
      expect(req.queryParameters['limit'], '1');
    });
  });
}
