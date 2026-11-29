import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/features/programs/domain/program_payload.dart';
import 'package:flutter_test/flutter_test.dart';

const _fixtures = '../../contracts/program_backup/v1/fixtures';

List<File> _files(String kind) =>
    Directory('$_fixtures/$kind')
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
      expect(
        () => decodeProgramPayload(_read(file)),
        throwsFormatException,
        reason: file.path,
      );
    }
  });

  test('decode exposes the snapshot fields', () {
    final s = decodeProgramPayload(_fullFixture());
    expect(s.name, 'Push Plank Sample');
    expect(s.week, hasLength(7));
    expect(s.week[1], isNull);
    expect(s.week[0], s.workouts.first.workoutId);
    expect(s.workouts, hasLength(2));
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
      'a wrong schema version': (d) => d['schema_version'] = 2,
      'an extra program key': (d) => d['x'] = 1,
      'a missing program key': (d) => d.remove('description'),
      'an empty name': (d) => d['name'] = '',
      'a name over 100 characters': (d) => d['name'] = 'n' * 101,
      'a description over 1000 characters': (d) =>
          d['description'] = 'd' * 1001,
      'an empty source id': (d) => d['source_id'] = '',
      'a negative source release': (d) => d['source_release'] = -1,
      'a source release over 100000': (d) => d['source_release'] = 100001,
      'weekday 0': (d) => d['first_day_weekday'] = 0,
      'weekday 8': (d) => d['first_day_weekday'] = 8,
      'a program id that is not a UUID': (d) => d['program_id'] = 'nope',
      'eight days': (d) =>
          (d['days']! as List).add({'day_index': 6, 'workout_id': null}),
      'six days': (d) => (d['days']! as List).removeLast(),
      'a duplicate day index': (d) =>
          ((d['days']! as List)[1] as Map)['day_index'] = 0,
      'day index 7': (d) => ((d['days']! as List)[1] as Map)['day_index'] = 7,
      'an extra day key': (d) => ((d['days']! as List)[0] as Map)['x'] = 1,
      'a day with an unknown workout': (d) =>
          ((d['days']! as List)[1] as Map)['workout_id'] =
              '00000000-0000-4000-8000-000000000fff',
      'no workouts while a day names one': (d) =>
          d['workouts'] = <Object?>[],
      '31 workouts': (d) {
        final list = _workouts(d);
        for (var i = 0; i < 29; i++) {
          final copy =
              jsonDecode(jsonEncode(list.first)) as Map<String, Object?>;
          copy['workout_id'] =
              '00000000-0000-4000-8000-${(0x900 + i).toRadixString(16).padLeft(12, '0')}';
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
    }
    final payload = encodeProgramPayload(decodeProgramPayload(doc));
    expect(programPayloadBytes(payload), greaterThan(programPayloadMaxBytes));
    expect(
      programPayloadServerBytes(payload),
      greaterThan(programPayloadMaxBytes),
    );
    expect(programPayloadMaxBytes, 524288);
    expect(programPayloadSchemaVersion, 1);
  });

  test('ProgramTooLargeToBackUp is an Exception', () {
    expect(const ProgramTooLargeToBackUp(), isA<Exception>());
  });
}
