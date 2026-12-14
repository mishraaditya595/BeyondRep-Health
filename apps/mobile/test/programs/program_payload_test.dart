import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/features/programs/domain/program_payload.dart';
import 'package:beyondrep/features/programs/domain/program_routine.dart';
import 'package:flutter_test/flutter_test.dart';

const _fixtures = '../../contracts/program_backup/v2/fixtures';
const _v1Fixtures = '../../contracts/program_backup/v1/fixtures';

List<File> _files(String kind, [String root = _fixtures]) =>
    Directory('$root/$kind')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

Map<String, Object?> _read(File f) =>
    jsonDecode(f.readAsStringSync()) as Map<String, Object?>;

Map<String, Object?> _fullFixture() =>
    _read(File('$_fixtures/valid/full.json'));

/// Applies [change] to a deep copy of the full fixture and decodes it.
void _decodeMutated(void Function(Map<String, Object?> doc) change) {
  final doc = jsonDecode(jsonEncode(_fullFixture())) as Map<String, Object?>;
  change(doc);
  decodeProgramPayload(doc);
}

List<Object?> _workouts(Map<String, Object?> d) =>
    d['workouts']! as List<Object?>;
Map<String, Object?> _row(Map<String, Object?> d, int w, int r) =>
    ((_workouts(d)[w]! as Map<String, Object?>)['exercises']!
            as List<Object?>)[r]!
        as Map<String, Object?>;
Map<String, Object?> _exercise(Map<String, Object?> d, int w, int r) =>
    _row(d, w, r)['exercise']! as Map<String, Object?>;

void main() {
  test('every valid fixture round-trips through the codec unchanged', () {
    final files = _files('valid');
    expect(files, isNotEmpty);
    for (final file in files) {
      final json = _read(file);
      final snapshot = decodeProgramPayload(json);
      expect(
        jsonDecode(jsonEncode(encodeProgramPayload(snapshot))),
        json,
        reason: file.path,
      );
    }
  });

  test('every invalid fixture is rejected with a FormatException', () {
    final files = _files('invalid');
    expect(files.length, greaterThanOrEqualTo(8));
    for (final file in files) {
      // The server refuses an uppercase `order` id; the phone tolerates it
      // (ADR-0019 (b)), see the dedicated test below.
      if (file.path.endsWith('uppercase_order_id.json')) continue;
      expect(
        () => decodeProgramPayload(_read(file)),
        throwsFormatException,
        reason: file.path,
      );
    }
  });

  test('the phone tolerates the uppercase order id the server rejects', () {
    final s = decodeProgramPayload(
      _read(File('$_fixtures/invalid/uppercase_order_id.json')),
    );
    expect(s.order.first, s.workouts.first.workoutId);
    expect(
      (encodeProgramPayload(s)['order']! as List).first,
      '00000000-0000-4000-8000-10000000000a',
    );
  });

  test('every v1 fixture decodes to the converted routine', () {
    final files = _files('valid', _v1Fixtures);
    expect(files, isNotEmpty);
    for (final file in files) {
      final json = _read(file);
      final days = [...(json['days']! as List)]
        ..sort(
          (a, b) => (a['day_index'] as int).compareTo(b['day_index'] as int),
        );
      final ids = [
        for (final w in json['workouts']! as List) w['workout_id'] as String,
      ];
      final expected = routineFromWeek([
        for (final d in days) d['workout_id'] as String?,
      ], ids);
      final s = decodeProgramPayload(json);
      expect(s.order, expected, reason: file.path);
      expect(encodeProgramPayload(s)['schema_version'], 2);
    }
  });

  test('order matches workouts case-insensitively', () {
    final doc = _fullFixture();
    final w = _workouts(doc);
    (w[0]! as Map)['workout_id'] = '00000000-0000-4000-8000-00000000000A';
    (doc['order']! as List)[0] = '00000000-0000-4000-8000-00000000000a';
    final s = decodeProgramPayload(doc);
    expect(s.workouts[0].workoutId, '00000000-0000-4000-8000-00000000000A');
    expect(s.order[0], '00000000-0000-4000-8000-00000000000A');
    expect((encodeProgramPayload(s)['order']! as List)[0], endsWith('0a'));
  });

  test('decode exposes the snapshot fields', () {
    final s = decodeProgramPayload(_fullFixture());
    expect(s.name, 'Full routine');
    expect(s.order, [for (final w in s.workouts) w.workoutId]);
    expect(s.workouts, hasLength(3));
    final timed = s.workouts[1].rows.single;
    expect(timed.durationSeconds, 45);
    expect(timed.repsMin, isNull);
    expect(timed.exercise.inputMode, 'duration');
    final bench = s.workouts[0].rows.first.exercise;
    expect(bench.isBuiltIn, isTrue);
    expect(bench.primaryMuscles, ['chest']);
  });

  group('decode rejects', () {
    final cases = <String, void Function(Map<String, Object?>)>{
      'a wrong schema version': (d) => d['schema_version'] = 3,
      'an extra program key': (d) => d['x'] = 1,
      'days in a v2 payload': (d) => d['days'] = <Object?>[],
      'a weekday in a v2 payload': (d) => d['first_day_weekday'] = 1,
      'a missing program key': (d) => d.remove('description'),
      'an empty name': (d) => d['name'] = '',
      'a name over 100 characters': (d) => d['name'] = 'n' * 101,
      'a description over 1000 characters': (d) =>
          d['description'] = 'd' * 1001,
      'an empty source id': (d) => d['source_id'] = '',
      'a negative source release': (d) => d['source_release'] = -1,
      'a source release over 100000': (d) => d['source_release'] = 100001,
      'a program id that is not a UUID': (d) => d['program_id'] = 'nope',
      'a duplicate order id': (d) =>
          (d['order']! as List)[1] = (d['order']! as List)[0],
      'an order id of an unknown workout': (d) =>
          (d['order']! as List)[1] = '00000000-0000-4000-8000-000000000fff',
      'an order that misses a workout': (d) =>
          (d['order']! as List).removeLast(),
      'no workouts while the order names one': (d) =>
          d['workouts'] = <Object?>[],
      '31 workouts': (d) {
        final list = _workouts(d);
        for (var i = 0; i < 28; i++) {
          final copy =
              jsonDecode(jsonEncode(list.first)) as Map<String, Object?>;
          copy['workout_id'] =
              '00000000-0000-4000-8000-${(0x900 + i).toRadixString(16).padLeft(12, '0')}';
          (d['order']! as List).add(copy['workout_id']);
          ((copy['exercises']! as List).first as Map)['row_id'] =
              '00000000-0000-4000-8000-${(0xa00 + i).toRadixString(16).padLeft(12, '0')}';
          list.add(copy);
        }
      },
      'a duplicate workout id': (d) => (_workouts(d)[1]! as Map)['workout_id'] =
          (_workouts(d)[0]! as Map)['workout_id'],
      'an extra workout key': (d) => (_workouts(d)[0]! as Map)['x'] = 1,
      'a workout with no exercises': (d) =>
          (_workouts(d)[0]! as Map)['exercises'] = <Object?>[],
      '101 exercises': (d) {
        final rows = (_workouts(d)[0]! as Map)['exercises']! as List;
        for (var i = 0; i < 99; i++) {
          final copy =
              jsonDecode(jsonEncode(rows.first)) as Map<String, Object?>;
          copy['row_id'] =
              '00000000-0000-4000-8000-${(0xb00 + i).toRadixString(16).padLeft(12, '0')}';
          rows.add(copy);
        }
      },
      'a duplicate row id': (d) =>
          _row(d, 0, 1)['row_id'] = _row(d, 0, 0)['row_id'],
      'an extra row key': (d) => _row(d, 0, 0)['x'] = 1,
      'a negative position': (d) => _row(d, 0, 0)['position'] = -1,
      '0 sets': (d) => _row(d, 0, 0)['target_sets'] = 0,
      '31 sets': (d) => _row(d, 0, 0)['target_sets'] = 31,
      '0 reps': (d) => _row(d, 0, 0)['target_reps_min'] = 0,
      '1001 reps': (d) => _row(d, 0, 0)['target_reps_max'] = 1001,
      'a maximum below the minimum': (d) {
        _row(d, 0, 0)['target_reps_min'] = 12;
        _row(d, 0, 0)['target_reps_max'] = 8;
      },
      'reps with a duration': (d) => _row(d, 1, 0)['target_reps_min'] = 5,
      'a duration of 0': (d) => _row(d, 1, 0)['target_duration_seconds'] = 0,
      'a duration over 3600': (d) =>
          _row(d, 1, 0)['target_duration_seconds'] = 3601,
      'a negative rest': (d) => _row(d, 0, 0)['rest_seconds'] = -1,
      'a rest over 3600': (d) => _row(d, 0, 0)['rest_seconds'] = 3601,
      'notes over 1000 characters': (d) => _row(d, 0, 0)['notes'] = 'n' * 1001,
      'a fractional set count': (d) => _row(d, 0, 0)['target_sets'] = 3.5,
      'a missing exercise key': (d) => _exercise(d, 0, 0).remove('equipment'),
      'an extra exercise key': (d) => _exercise(d, 0, 0)['x'] = 1,
      'an empty exercise id': (d) => _exercise(d, 0, 0)['exercise_id'] = '',
      'an exercise id over 128 characters': (d) =>
          _exercise(d, 0, 0)['exercise_id'] = 'e' * 129,
      'an exercise name over 100 characters': (d) =>
          _exercise(d, 0, 0)['name'] = 'n' * 101,
      'a muscle group over 64 characters': (d) =>
          _exercise(d, 0, 0)['muscle_group'] = 'm' * 65,
      'an unknown input mode': (d) =>
          _exercise(d, 0, 0)['input_mode'] = 'timed',
      'a non-boolean built-in flag': (d) =>
          _exercise(d, 0, 0)['is_built_in'] = 'yes',
      '13 primary muscles': (d) => _exercise(d, 0, 0)['primary_muscles'] =
          List<String>.generate(13, (i) => 'm$i'),
      'a muscle over 64 characters': (d) =>
          _exercise(d, 0, 0)['secondary_muscles'] = ['m' * 65],
      'a non-string muscle': (d) => _exercise(d, 0, 0)['primary_muscles'] = [1],
    };
    cases.forEach((name, change) {
      test(name, () {
        expect(() => _decodeMutated(change), throwsFormatException);
      });
    });
  });

  group('input modes', () {
    test('the four loggable modes decode and round-trip', () {
      for (final mode in [
        'reps_load',
        'duration',
        'duration_load',
        'distance_load',
      ]) {
        final doc =
            jsonDecode(jsonEncode(_fullFixture())) as Map<String, Object?>;
        _exercise(doc, 0, 0)['input_mode'] = mode;
        _row(doc, 0, 0)
          ..['target_reps_min'] = null
          ..['target_reps_max'] = null;
        final snapshot = decodeProgramPayload(doc);
        expect(
          snapshot.workouts.first.rows.first.exercise.inputMode,
          mode,
          reason: mode,
        );
        expect(
          jsonDecode(jsonEncode(encodeProgramPayload(snapshot))),
          doc,
          reason: mode,
        );
      }
    });

    test('the carry and sled fixture decodes with its targets', () {
      final rows = decodeProgramPayload(
        _read(File('$_fixtures/valid/carry_and_sled_rows.json')),
      ).workouts.single.rows;
      expect(rows.map((r) => r.exercise.inputMode), [
        'duration_load',
        'distance_load',
      ]);
      expect(rows.map((r) => r.durationSeconds), [30, null]);
    });

    test('targets that do not fit the row\'s mode are dropped', () {
      ({int? min, int? max, int? seconds}) decoded(
        String mode, {
        int? min,
        int? max,
        int? seconds,
      }) {
        final doc =
            jsonDecode(jsonEncode(_fullFixture())) as Map<String, Object?>;
        _exercise(doc, 0, 0)['input_mode'] = mode;
        _row(doc, 0, 0)
          ..['target_reps_min'] = min
          ..['target_reps_max'] = max
          ..['target_duration_seconds'] = seconds;
        final row = decodeProgramPayload(doc).workouts.first.rows.first;
        return (
          min: row.repsMin,
          max: row.repsMax,
          seconds: row.durationSeconds,
        );
      }

      // The server takes these; the phone could not save them.
      expect(decoded('distance_load', min: 8, max: 12), (
        min: null,
        max: null,
        seconds: null,
      ));
      expect(decoded('distance_load', seconds: 30), (
        min: null,
        max: null,
        seconds: null,
      ));
      expect(decoded('duration_load', min: 8, max: 12), (
        min: null,
        max: null,
        seconds: null,
      ));
      expect(decoded('duration', min: 5), (
        min: null,
        max: null,
        seconds: null,
      ));
      expect(decoded('reps_load', seconds: 30), (
        min: null,
        max: null,
        seconds: null,
      ));
      // Targets that fit are kept.
      expect(decoded('reps_load', min: 8, max: 12), (
        min: 8,
        max: 12,
        seconds: null,
      ));
      expect(decoded('duration_load', seconds: 30), (
        min: null,
        max: null,
        seconds: 30,
      ));
    });

    void expectUnknown(Object? mode, {required bool newer}) {
      final doc =
          jsonDecode(jsonEncode(_fullFixture())) as Map<String, Object?>;
      _exercise(doc, 0, 0)['input_mode'] = mode;
      expect(
        () => decodeProgramPayload(doc),
        newer
            ? throwsA(isA<NewerProgramInputMode>())
            : throwsA(
                isA<FormatException>().having(
                  (e) => e is NewerProgramInputMode,
                  'newer',
                  isFalse,
                ),
              ),
        reason: '$mode',
      );
    }

    test('a well-formed unknown mode is a newer mode', () {
      for (final mode in ['pace', 'reps_distance', 'distance']) {
        expectUnknown(mode, newer: true);
      }
    });

    test('timed, reps and malformed modes are invalid', () {
      for (final mode in [
        'timed',
        'reps',
        '',
        'Distance_Load',
        'distance-load',
        'load2',
        1,
        null,
      ]) {
        expectUnknown(mode, newer: false);
      }
    });

    test('an unknown mode never hides another fault', () {
      final doc =
          jsonDecode(jsonEncode(_fullFixture())) as Map<String, Object?>;
      _exercise(doc, 0, 0)['input_mode'] = 'pace';
      _row(doc, 1, 0)['target_sets'] = 0;
      expect(
        () => decodeProgramPayload(doc),
        throwsA(
          isA<FormatException>().having(
            (e) => e is NewerProgramInputMode,
            'newer',
            isFalse,
          ),
        ),
      );
    });
  });

  test('the full fixture itself decodes (control for the mutations)', () {
    expect(() => _decodeMutated((_) {}), returnsNormally);
  });

  test('programPayloadBytes is the UTF-8 length of the encoded JSON', () {
    final payload = encodeProgramPayload(decodeProgramPayload(_fullFixture()));
    expect(
      programPayloadBytes(payload),
      utf8.encode(jsonEncode(payload)).length,
    );
    final accented = Map<String, Object?>.of(payload)..['name'] = 'Poussée é';
    expect(
      programPayloadBytes(accented),
      utf8.encode(jsonEncode(accented)).length,
    );
    expect(
      programPayloadBytes(accented),
      greaterThan(jsonEncode(accented).length),
    );
  });

  test('programPayloadServerBytes counts the spaces Postgres adds', () {
    expect(
      programPayloadServerBytes({
        'a': 1,
        'b': [1, 2],
        'c': {'d': null, 'e': 'é'},
      }),
      utf8.encode('{"a": 1, "b": [1, 2], "c": {"d": null, "e": "é"}}').length,
    );
    final payload = encodeProgramPayload(decodeProgramPayload(_fullFixture()));
    expect(
      programPayloadServerBytes(payload),
      greaterThan(programPayloadBytes(payload)),
    );
  });

  test('a program with long notes over 512 KiB is detected', () {
    final doc = _fullFixture();
    final workout = _workouts(doc)[0]! as Map<String, Object?>;
    final rows = workout['exercises']! as List<Object?>;
    final template = rows.first! as Map<String, Object?>;
    rows.clear();
    for (var i = 0; i < 100; i++) {
      final copy = jsonDecode(jsonEncode(template)) as Map<String, Object?>;
      copy['row_id'] =
          '00000000-0000-4000-8000-${(0xc00 + i).toRadixString(16).padLeft(12, '0')}';
      copy['position'] = i;
      copy['notes'] = 'n' * 1000;
      rows.add(copy);
    }
    for (var w = 0; w < 4; w++) {
      final copy = jsonDecode(jsonEncode(workout)) as Map<String, Object?>;
      copy['workout_id'] =
          '00000000-0000-4000-8000-${(0xd00 + w).toRadixString(16).padLeft(12, '0')}';
      for (final r in copy['exercises']! as List) {
        (r as Map)['row_id'] =
            '00000000-0000-4000-8000-${(0xe00 + w * 100 + (r['position'] as int)).toRadixString(16).padLeft(12, '0')}';
      }
      _workouts(doc).add(copy);
      (doc['order']! as List).add(copy['workout_id']);
    }
    final payload = encodeProgramPayload(decodeProgramPayload(doc));
    expect(programPayloadBytes(payload), greaterThan(programPayloadMaxBytes));
    expect(
      programPayloadServerBytes(payload),
      greaterThan(programPayloadMaxBytes),
    );
    expect(programPayloadMaxBytes, 524288);
    expect(programPayloadSchemaVersion, 2);
  });

  test('ProgramTooLargeToBackUp is an Exception', () {
    expect(const ProgramTooLargeToBackUp(), isA<Exception>());
  });
}
