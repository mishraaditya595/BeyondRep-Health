import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/features/catalog/domain/canonical_json.dart';
import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/catalog/domain/catalog_parser.dart';
import 'package:beyondrep/features/catalog/domain/catalog_programs.dart';
import 'package:beyondrep/features/catalog/domain/catalog_templates.dart';
import 'package:flutter_test/flutter_test.dart';

import 'frozen_catalog_parser_2026_12.dart' as frozen;

Map<String, Object?> exercise(String id, {String mode = 'reps_load'}) => {
  'id': id,
  'name': 'Name of $id',
  'aliases': ['Alias of $id'],
  'muscleGroup': 'Legs',
  'primaryMuscles': ['quads'],
  'secondaryMuscles': ['glutes'],
  'equipment': ['barbell'],
  'category': 'squat',
  'mode': mode,
  'cues': ['Cue'],
  'status': 'active',
};

Map<String, Object?> validSnapshot() => {
  'schemaVersion': 1,
  'minAppCatalogSchema': 1,
  'release': 3,
  'publishedAt': '2026-11-26T00:00:00Z',
  'provenance': {'source': 's', 'license': 'MPL-2.0', 'attribution': ''},
  'exercises': [
    exercise('builtin.v1.squat'),
    exercise('builtin.v1.plank', mode: 'duration'),
  ],
  'templates': [
    {
      'id': 'tpl.a',
      'name': 'A',
      'description': '',
      'tags': {
        'goal': ['general'],
        'level': 'beginner',
        'equipment': ['barbell'],
      },
      'estimatedMinutes': 40,
      'exercises': [
        {
          'exerciseId': 'builtin.v1.squat',
          'sets': 3,
          'repsMin': 5,
          'repsMax': 8,
          'restSeconds': 90,
        },
        {
          'exerciseId': 'builtin.v1.plank',
          'sets': 3,
          'durationSeconds': 45,
          'restSeconds': 60,
        },
      ],
    },
  ],
  'programs': [
    {
      'id': 'prog.a',
      'name': 'P',
      'description': '',
      'goals': ['general'],
      'level': 'beginner',
      'daysPerWeek': 3,
      'estimatedMinutes': 40,
      'equipment': ['barbell'],
      'week': ['tpl.a', null, 'tpl.a', null, 'tpl.a', null, null],
    },
  ],
};

Map<String, Object?> firstPrescription(Map<String, Object?> s) {
  final template = (s['templates']! as List).first as Map<String, Object?>;
  return (template['exercises']! as List).first as Map<String, Object?>;
}

void expectCode(Object? json, String code, {String? expectedSha256}) {
  expect(
    () => parseCatalogSnapshot(json, expectedSha256: expectedSha256),
    throwsA(isA<CatalogFormatException>().having((e) => e.code, 'code', code)),
  );
}

String releaseOneBody() {
  final sql = File(
    '../../supabase/migrations/20261126000100_catalog_release_1.sql',
  ).readAsStringSync();
  final start = sql.indexOf(r'$catalog$') + r'$catalog$'.length;
  final end = sql.indexOf(r'$catalog$', start);
  return sql.substring(start, end);
}

void main() {
  group('snapshot', () {
    test('parses valid snapshot', () {
      final json = validSnapshot();
      final snapshot = parseCatalogSnapshot(
        json,
        expectedSha256: sha256Hex(canonicalJsonBytes(json)),
      );
      expect(snapshot.release, 3);
      expect(snapshot.schemaVersion, 1);
      expect(snapshot.minAppCatalogSchema, 1);
      expect(snapshot.exercises, hasLength(2));
      expect(snapshot.templates, hasLength(1));
      expect(snapshot.programs, hasLength(1));
      expect(snapshot.sha256, sha256Hex(canonicalJsonBytes(json)));
      final squat = snapshot.exercises.first;
      expect(squat.id, 'builtin.v1.squat');
      expect(squat.aliases, ['Alias of builtin.v1.squat']);
      expect(squat.primaryMuscles, ['quads']);
      expect(squat.retired, isFalse);
    });

    test('parses the published release 1', () {
      final snapshot = parseCatalogSnapshot(jsonDecode(releaseOneBody()));
      expect(snapshot.release, 1);
      expect(snapshot.exercises, hasLength(18));
      expect(
        snapshot.exercises.firstWhere((e) => e.id == 'builtin.v1.plank').mode,
        'duration',
      );
    });

    test('activeExercises hides retired exercises', () {
      final json = validSnapshot();
      (json['templates']! as List).clear();
      (json['programs']! as List).clear();
      (json['exercises']! as List<Object?>).add({
        ...exercise('builtin.v1.old'),
        'status': 'retired',
      });
      final snapshot = parseCatalogSnapshot(json);
      expect(snapshot.exercises, hasLength(3));
      expect(
        snapshot.activeExercises.map((e) => e.id),
        isNot(contains('builtin.v1.old')),
      );
      expect(snapshot.exercises.last.retired, isTrue);
    });

    test('template and program status: missing is active, retired parses', () {
      final plain = parseCatalogSnapshot(validSnapshot());
      expect(plain.templates.single.retired, isFalse);
      expect(plain.programs.single.retired, isFalse);

      final json = validSnapshot();
      ((json['templates']! as List).first as Map<String, Object?>)['status'] =
          'retired';
      ((json['programs']! as List).first as Map<String, Object?>)['status'] =
          'retired';
      final retired = parseCatalogSnapshot(json);
      expect(retired.templates.single.retired, isTrue);
      expect(retired.programs.single.retired, isTrue);

      ((json['templates']! as List).first as Map<String, Object?>)['status'] =
          'active';
      expect(parseCatalogSnapshot(json).templates.single.retired, isFalse);
    });

    test('an unknown template or program status keeps the snapshot and hides '
        'only that item', () {
      for (final key in ['templates', 'programs']) {
        for (final bad in ['archived', 3, '', 'Retired']) {
          final json = validSnapshot();
          ((json[key]! as List).first as Map<String, Object?>)['status'] = bad;
          final snapshot = parseCatalogSnapshot(json);
          expect(snapshot.exercises, hasLength(2), reason: '$key $bad');
          final item = key == 'templates'
              ? snapshot.templates.single.retired
              : snapshot.programs.single.retired;
          expect(item, isTrue, reason: '$key $bad');
        }
      }
    });

    test('an unknown exercise status is still rejected', () {
      final json = validSnapshot();
      ((json['exercises']! as List).first as Map<String, Object?>)['status'] =
          'archived';
      expectCode(json, 'shape');
    });

    test('checksum mismatch', () {
      expectCode(validSnapshot(), 'checksum', expectedSha256: 'a' * 64);
    });

    test('min app schema above the supported one is a schema error', () {
      expect(supportedCatalogSchema, 3);
      final json = validSnapshot()
        ..['schemaVersion'] = 4
        ..['minAppCatalogSchema'] = 4;
      expectCode(json, 'schema');
    });

    test('newer schemaVersion with min 1 is accepted and extras ignored', () {
      final json = validSnapshot()
        ..['schemaVersion'] = 3
        ..['minAppCatalogSchema'] = 1
        ..['futureTopLevel'] = {
          'anything': [1, 2],
        };
      ((json['exercises']! as List).first
              as Map<String, Object?>)['futureKey'] =
          'x';
      ((json['templates']! as List).first
              as Map<String, Object?>)['futureKey'] =
          1;
      firstPrescription(json)['futureKey'] = true;
      ((json['programs']! as List).first as Map<String, Object?>)['futureKey'] =
          0;
      final snapshot = parseCatalogSnapshot(json);
      expect(snapshot.schemaVersion, 3);
      expect(snapshot.exercises, hasLength(2));
    });

    test('shape: missing field', () {
      final json = validSnapshot()..remove('exercises');
      expectCode(json, 'shape');
    });

    test('shape: wrong type', () {
      final json = validSnapshot()..['release'] = '3';
      expectCode(json, 'shape');
    });

    test('shape: not an object', () {
      expectCode(<Object?>[], 'shape');
      expectCode(null, 'shape');
    });

    test('shape: double anywhere', () {
      final json = validSnapshot();
      firstPrescription(json)['restSeconds'] = 90.5;
      expectCode(json, 'shape');
    });

    test('shape: a mode that is not a string', () {
      final json = validSnapshot();
      ((json['exercises']! as List).first as Map<String, Object?>)['mode'] = 1;
      expectCode(json, 'shape');
    });

    test('duplicate id', () {
      final json = validSnapshot();
      (json['exercises']! as List<Object?>).add(exercise('builtin.v1.squat'));
      expectCode(json, 'duplicateId');
    });

    test('duplicate id across kinds', () {
      final json = validSnapshot();
      ((json['programs']! as List).first as Map<String, Object?>)['id'] =
          'tpl.a';
      expectCode(json, 'duplicateId');
    });

    test('reference: unknown exercise in template', () {
      final json = validSnapshot();
      firstPrescription(json)['exerciseId'] = 'builtin.v1.missing';
      expectCode(json, 'reference');
    });

    test('reference: retired exercise in template', () {
      final json = validSnapshot();
      ((json['exercises']! as List).first as Map<String, Object?>)['status'] =
          'retired';
      expectCode(json, 'reference');
    });

    test('reference: unknown template in program week', () {
      final json = validSnapshot();
      (((json['programs']! as List).first as Map<String, Object?>)['week']!
              as List<Object?>)[0] =
          'tpl.missing';
      expectCode(json, 'reference');
    });

    test('range: sets', () {
      for (final bad in [0, 31]) {
        final json = validSnapshot();
        firstPrescription(json)['sets'] = bad;
        expectCode(json, 'range');
      }
    });

    test('range: reps', () {
      final low = validSnapshot();
      firstPrescription(low)['repsMin'] = 0;
      expectCode(low, 'range');
      final high = validSnapshot();
      firstPrescription(high)['repsMax'] = 1001;
      expectCode(high, 'range');
      final inverted = validSnapshot();
      firstPrescription(inverted)
        ..['repsMin'] = 9
        ..['repsMax'] = 8;
      expectCode(inverted, 'range');
    });

    test('range: rest', () {
      for (final bad in [-1, 3601]) {
        final json = validSnapshot();
        firstPrescription(json)['restSeconds'] = bad;
        expectCode(json, 'range');
      }
    });

    test('range: duration', () {
      for (final bad in [0, 3601]) {
        final json = validSnapshot();
        final plank =
            ((json['templates']! as List).first
                    as Map<String, Object?>)['exercises']
                as List<Object?>;
        (plank[1]! as Map<String, Object?>)['durationSeconds'] = bad;
        expectCode(json, 'range');
      }
    });

    test('parses a schema-2 program with workouts', () {
      final json = validSnapshot();
      (json['programs']! as List).first
        ..remove('week')
        ..['workouts'] = ['tpl.a']
        ..['daysPerWeek'] = 3;
      final p = parseCatalogSnapshot(json).programs.single;
      expect(p.workouts, ['tpl.a']);
      expect(p.daysPerWeek, 3);
    });

    test('still parses a release-4 week as an ordered list', () {
      final json = validSnapshot();
      final tpl = Map<String, Object?>.of(
        (json['templates']! as List).first as Map<String, Object?>,
      )..['id'] = 'tpl.b';
      json['templates'] = [...(json['templates']! as List), tpl];
      ((json['programs']! as List).first as Map<String, Object?>)['week'] = [
        'tpl.a',
        null,
        'tpl.b',
        null,
        'tpl.a',
        null,
        null,
      ];
      final p = parseCatalogSnapshot(json).programs.single;
      expect(p.workouts, ['tpl.a', 'tpl.b']);
    });

    group('workouts rejections', () {
      Map<String, Object?> withWorkouts(Object? workouts) {
        final json = validSnapshot();
        (json['programs']! as List).first
          ..remove('week')
          ..['workouts'] = workouts;
        return json;
      }

      test('duplicate ids', () {
        expectCode(withWorkouts(['tpl.a', 'tpl.a']), 'range');
      });
      test('more than 30', () {
        final json = validSnapshot();
        final base = (json['templates']! as List).first as Map<String, Object?>;
        final templates = <Object?>[base];
        final ids = <String>[];
        for (var i = 0; i < 31; i++) {
          final id = 'tpl.t$i';
          ids.add(id);
          templates.add(Map<String, Object?>.of(base)..['id'] = id);
        }
        json['templates'] = templates;
        (json['programs']! as List).first
          ..remove('week')
          ..['workouts'] = ids;
        expectCode(json, 'range');
      });
      test('unknown template', () {
        expectCode(withWorkouts(['tpl.missing']), 'reference');
      });
      test('empty list', () {
        expectCode(withWorkouts(<Object?>[]), 'range');
      });
      test('both week and workouts', () {
        final json = validSnapshot();
        ((json['programs']! as List).first
            as Map<String, Object?>)['workouts'] = [
          'tpl.a',
        ];
        expectCode(json, 'shape');
      });
      test('neither key', () {
        final json = validSnapshot();
        ((json['programs']! as List).first as Map<String, Object?>).remove(
          'week',
        );
        expectCode(json, 'shape');
      });
    });

    test('range: week length', () {
      final json = validSnapshot();
      (((json['programs']! as List).first as Map<String, Object?>)['week']!
              as List<Object?>)
          .removeLast();
      expectCode(json, 'range');
    });

    test('mode: reps on a duration exercise', () {
      final json = validSnapshot();
      final items =
          ((json['templates']! as List).first
                  as Map<String, Object?>)['exercises']
              as List<Object?>;
      (items[1]! as Map<String, Object?>)
        ..remove('durationSeconds')
        ..['repsMin'] = 5
        ..['repsMax'] = 8;
      expectCode(json, 'mode');
    });

    test('mode: seconds on a rep exercise', () {
      final json = validSnapshot();
      firstPrescription(json)
        ..remove('repsMin')
        ..remove('repsMax')
        ..['durationSeconds'] = 30;
      expectCode(json, 'mode');
    });

    test('mode: both reps and seconds', () {
      final json = validSnapshot();
      firstPrescription(json)['durationSeconds'] = 30;
      expectCode(json, 'mode');
    });

    test('mode: neither reps nor seconds', () {
      final json = validSnapshot();
      firstPrescription(json)
        ..remove('repsMin')
        ..remove('repsMax');
      expectCode(json, 'mode');
    });
  });

  group('manifest', () {
    Map<String, Object?> manifest() => {
      'release': 3,
      'schemaVersion': 1,
      'minAppCatalogSchema': 1,
      'publishedAt': '2026-11-26T00:00:00Z',
      'sha256': 'ab' * 32,
      'sizeBytes': 6801,
      'url': 'https://example.invalid/x',
    };

    test('parses', () {
      final m = parseCatalogManifest(manifest())!;
      expect(m.release, 3);
      expect(m.sha256, 'ab' * 32);
      expect(m.sizeBytes, 6801);
    });

    test('manifest null means no live release', () {
      expect(parseCatalogManifest(null), isNull);
    });

    test('manifest rejects bad sha', () {
      for (final bad in ['A' * 64, 'ab' * 31, 'zz' * 32]) {
        expect(
          () => parseCatalogManifest(manifest()..['sha256'] = bad),
          throwsA(isA<CatalogFormatException>()),
        );
      }
    });

    test('manifest rejects missing key', () {
      for (final key in manifest().keys) {
        expect(
          () => parseCatalogManifest(manifest()..remove(key)),
          throwsA(
            isA<CatalogFormatException>().having(
              (e) => e.code,
              'code',
              'shape',
            ),
          ),
        );
      }
    });
  });

  group('schema limits', () {
    Map<String, Object?> at(Map<String, Object?> json, String key) =>
        (json[key]! as List).first as Map<String, Object?>;

    void expectRejected(
      String reason,
      void Function(Map<String, Object?> json) edit,
    ) {
      final json = validSnapshot();
      edit(json);
      expect(
        () => parseCatalogSnapshot(json),
        throwsA(isA<CatalogFormatException>()),
        reason: reason,
      );
    }

    test('text lengths are enforced like the schema', () {
      expectRejected(
        'exercise name 81',
        (j) => at(j, 'exercises')['name'] = 'a' * 81,
      );
      expectRejected(
        'alias 61',
        (j) => at(j, 'exercises')['aliases'] = ['a' * 61],
      );
      expectRejected(
        '11 aliases',
        (j) => at(j, 'exercises')['aliases'] = [
          for (var i = 0; i < 11; i++) 'a$i',
        ],
      );
      expectRejected(
        'cue 161',
        (j) => at(j, 'exercises')['cues'] = ['a' * 161],
      );
      expectRejected(
        '7 cues',
        (j) => at(j, 'exercises')['cues'] = [for (var i = 0; i < 7; i++) 'c$i'],
      );
      expectRejected(
        'template name 81',
        (j) => at(j, 'templates')['name'] = 'a' * 81,
      );
      expectRejected(
        'template description 1001',
        (j) => at(j, 'templates')['description'] = 'a' * 1001,
      );
      expectRejected(
        'program name 81',
        (j) => at(j, 'programs')['name'] = 'a' * 81,
      );
      expectRejected(
        'program description 1001',
        (j) => at(j, 'programs')['description'] = 'a' * 1001,
      );
      expectRejected(
        'note 301',
        (j) => firstPrescription(j)['note'] = 'a' * 301,
      );
      // The limits themselves are fine.
      final json = validSnapshot();
      at(json, 'exercises')['name'] = 'a' * 80;
      at(json, 'templates')['description'] = 'a' * 1000;
      firstPrescription(json)['note'] = 'a' * 300;
      expect(parseCatalogSnapshot(json).exercises.first.name, hasLength(80));
    });

    test('ids follow the schema pattern and length', () {
      expectRejected(
        'exercise id case',
        (j) => at(j, 'exercises')['id'] = 'builtin.v1.Squat',
      );
      expectRejected(
        'exercise id prefix',
        (j) => at(j, 'exercises')['id'] = 'custom.squat',
      );
      expectRejected(
        'exercise id double dash',
        (j) => at(j, 'exercises')['id'] = 'builtin.v1.a--b',
      );
      expectRejected(
        'exercise id 121',
        (j) => at(j, 'exercises')['id'] = 'builtin.v1.${'a' * 109}',
      );
      expectRejected(
        'template id',
        (j) => at(j, 'templates')['id'] = 'tpl.Bad Id',
      );
      expectRejected(
        'program id',
        (j) => at(j, 'programs')['id'] = 'program.a',
      );
    });

    test('an exercise whose primary muscle is a new one is kept', () {
      for (final muscle in ['adductors', 'neck', 'hipFlexors']) {
        final json = validSnapshot();
        at(json, 'exercises')['primaryMuscles'] = [muscle];
        final squat = parseCatalogSnapshot(json).exercises.first;
        expect(squat.primaryMuscles, [muscle]);
        expect(squat.retired, isFalse, reason: muscle);
      }
    });

    test('unknown values in list fields are dropped', () {
      final json = validSnapshot();
      at(json, 'exercises')['primaryMuscles'] = ['quads', 'wings'];
      at(json, 'exercises')['secondaryMuscles'] = ['wings'];
      at(json, 'exercises')['equipment'] = ['barbell', 'rocket'];
      (at(json, 'templates')['tags']! as Map)['goal'] = ['general', 'fame'];
      (at(json, 'templates')['tags']! as Map)['equipment'] = ['rocket'];
      at(json, 'programs')['goals'] = ['fame', 'strength'];
      at(json, 'programs')['equipment'] = ['barbell', 'rocket'];
      final snapshot = parseCatalogSnapshot(json);
      final squat = snapshot.exercises.first;
      expect(squat.primaryMuscles, ['quads']);
      expect(squat.secondaryMuscles, isEmpty);
      expect(squat.equipment, ['barbell']);
      expect(squat.retired, isFalse);
      expect(snapshot.templates.single.goals, ['general']);
      expect(snapshot.templates.single.equipment, isEmpty);
      expect(snapshot.templates.single.retired, isFalse);
      expect(snapshot.programs.single.goals, ['strength']);
      expect(snapshot.programs.single.equipment, ['barbell']);
    });

    test('an unknown scalar value hides that item, not the snapshot', () {
      for (final (key, field) in [
        ('exercises', 'muscleGroup'),
        ('exercises', 'category'),
      ]) {
        final json = validSnapshot();
        at(json, key)[field] = 'future-value';
        final snapshot = parseCatalogSnapshot(json);
        expect(snapshot.exercises.first.retired, isTrue, reason: field);
        expect(snapshot.exercises.last.retired, isFalse, reason: field);
        expect(snapshot.activeExercises.map((e) => e.id), ['builtin.v1.plank']);
      }
      var json = validSnapshot();
      (at(json, 'templates')['tags']! as Map)['level'] = 'expert';
      var snapshot = parseCatalogSnapshot(json);
      expect(snapshot.templates.single.retired, isTrue);
      expect(snapshot.programs.single.retired, isFalse);
      expect(snapshot.exercises, hasLength(2));
      json = validSnapshot();
      at(json, 'programs')['level'] = 'expert';
      snapshot = parseCatalogSnapshot(json);
      expect(snapshot.programs.single.retired, isTrue);
      expect(snapshot.templates.single.retired, isFalse);
    });

    test('an exercise with nothing known to log it with is hidden', () {
      for (final (field, value) in [
        ('equipment', ['rocket']),
        ('equipment', <String>[]),
        ('primaryMuscles', ['wings']),
      ]) {
        final json = validSnapshot();
        at(json, 'exercises')[field] = value;
        final snapshot = parseCatalogSnapshot(json);
        expect(snapshot.exercises.first.retired, isTrue, reason: field);
        expect(snapshot.exercises, hasLength(2));
      }
    });

    test('a template using a hidden exercise is hidden, a program using a '
        'hidden template is not browsable, nothing crashes', () {
      final json = validSnapshot();
      at(json, 'exercises')['category'] = 'future-value';
      final snapshot = parseCatalogSnapshot(json);
      expect(snapshot.exercises.first.retired, isTrue);
      expect(snapshot.templates.single.retired, isTrue);
      expect(snapshot.templates.single.exercises, hasLength(2));
      expect(browsablePrograms(snapshot), isEmpty);
      expect(browsableTemplates(snapshot), isEmpty);
      // A genuinely retired exercise in a template is still a publisher error.
      final strict = validSnapshot();
      at(strict, 'exercises')['status'] = 'retired';
      expectCode(strict, 'reference');
    });

    test('blank names hide the item, not the snapshot', () {
      for (final blank in ['', '   ', ' \u00A0 ']) {
        final json = validSnapshot();
        at(json, 'exercises')['name'] = blank;
        at(json, 'programs')['name'] = blank;
        final snapshot = parseCatalogSnapshot(json);
        expect(snapshot.exercises.first.retired, isTrue, reason: '"$blank"');
        expect(snapshot.programs.single.retired, isTrue);
        // The template uses the hidden exercise, so it is hidden as well.
        expect(snapshot.templates.single.retired, isTrue);
        final tpl = validSnapshot();
        at(tpl, 'templates')['name'] = blank;
        expect(parseCatalogSnapshot(tpl).templates.single.retired, isTrue);
      }
    });

    test('control characters and lone surrogates are rejected', () {
      for (final bad in [
        'a\u0000b',
        'tab\there',
        'x\u007f',
        'new\nline',
        'lone\ud800',
        'lone\udc00x',
      ]) {
        expectRejected(
          'name ${bad.codeUnits}',
          (j) => at(j, 'exercises')['name'] = bad,
        );
        expectRejected(
          'cue ${bad.codeUnits}',
          (j) => at(j, 'exercises')['cues'] = [bad],
        );
        expectRejected(
          'description ${bad.codeUnits}',
          (j) => at(j, 'templates')['description'] = bad,
        );
        expectRejected(
          'note ${bad.codeUnits}',
          (j) => firstPrescription(j)['note'] = bad,
        );
        expectRejected(
          'program ${bad.codeUnits}',
          (j) => at(j, 'programs')['name'] = bad,
        );
      }
      // A valid surrogate pair (an emoji) and accents stay accepted.
      final json = validSnapshot();
      at(json, 'exercises')['name'] = 'Curl \u{1F4AA} Zoë';
      expect(
        parseCatalogSnapshot(json).exercises.first.name,
        'Curl \u{1F4AA} Zoë',
      );
    });

    test('every published release still parses', () {
      for (final file in [
        '20261126000100_catalog_release_1.sql',
        '20261126030000_catalog_release_2.sql',
        '20261126040000_catalog_release_3.sql',
        '20261126050000_catalog_release_4.sql',
        '20261130110000_catalog_release_5.sql',
        '20261208120000_catalog_release_6.sql',
        '20261215100000_catalog_release_7.sql',
        '20261215110000_catalog_release_8.sql',
        '20261215120000_catalog_release_9.sql',
      ]) {
        final sql = File('../../supabase/migrations/$file').readAsStringSync();
        final start = sql.indexOf(r'$catalog$') + r'$catalog$'.length;
        final end = sql.indexOf(r'$catalog$', start);
        expect(
          () => parseCatalogSnapshot(jsonDecode(sql.substring(start, end))),
          returnsNormally,
          reason: file,
        );
      }
    });

    test('release 5 has 17 ordered programs and release 4 converts to it', () {
      CatalogSnapshot load(String file) {
        final sql = File('../../supabase/migrations/$file').readAsStringSync();
        final start = sql.indexOf(r'$catalog$') + r'$catalog$'.length;
        final end = sql.indexOf(r'$catalog$', start);
        return parseCatalogSnapshot(jsonDecode(sql.substring(start, end)));
      }

      final five = load('20261130110000_catalog_release_5.sql');
      final four = load('20261126050000_catalog_release_4.sql');
      expect(five.schemaVersion, 2);
      expect(five.minAppCatalogSchema, 2);
      expect(five.programs, hasLength(17));
      for (final program in five.programs) {
        expect(program.workouts, isNotEmpty, reason: program.id);
        expect(program.workouts.toSet(), hasLength(program.workouts.length));
      }
      // The release-4 weeks read as the same ordered, repeat-free routines.
      expect(
        {for (final p in four.programs) p.id: p.workouts},
        {for (final p in five.programs) p.id: p.workouts},
      );
    });
  });

  group('non-training (mobility) exercises', () {
    Map<String, Object?> stretch({Map<String, Object?> extra = const {}}) => {
      'id': 'builtin.v1.hamstring-stretch',
      'name': 'Standing hamstring stretch',
      'aliases': <String>[],
      'muscleGroup': 'Legs',
      'primaryMuscles': <String>[],
      'secondaryMuscles': <String>[],
      'targetMuscles': ['hamstrings'],
      'equipment': ['bodyweight'],
      'category': 'mobility',
      'mode': 'duration',
      'cues': ['Hinge at the hips'],
      'status': 'active',
      ...extra,
    };

    Map<String, Object?> withRow(Map<String, Object?> row) {
      final json = validSnapshot();
      (json['exercises']! as List).add(row);
      return json;
    }

    CatalogExercise parsedRow(Map<String, Object?> row) =>
        parseCatalogSnapshot(withRow(row)).exercises.last;

    test('a timed mobility row with no muscles is active and non-training', () {
      final exercise = parsedRow(stretch());
      expect(exercise.retired, isFalse);
      expect(exercise.nonTraining, isTrue);
      expect(exercise.primaryMuscles, isEmpty);
      expect(exercise.targetMuscles, ['hamstrings']);
      final squat = parseCatalogSnapshot(validSnapshot()).exercises.first;
      expect(squat.nonTraining, isFalse);
      expect(squat.targetMuscles, isEmpty);
    });

    test('muscles listed on a mobility row are dropped', () {
      final exercise = parsedRow(
        stretch(
          extra: {
            'primaryMuscles': ['hamstrings'],
            'secondaryMuscles': ['glutes'],
          },
        ),
      );
      expect(exercise.retired, isFalse);
      expect(exercise.primaryMuscles, isEmpty);
      expect(exercise.secondaryMuscles, isEmpty);
    });

    test('a mobility row that is not timed is hidden', () {
      for (final mode in ['reps_load', 'reps', 'duration_load']) {
        final exercise = parsedRow(stretch(extra: {'mode': mode}));
        expect(exercise.retired, isTrue, reason: mode);
      }
    });

    test('a training row with no primary muscle is still hidden', () {
      final json = validSnapshot();
      ((json['exercises']! as List).first
              as Map<String, Object?>)['primaryMuscles'] =
          <String>[];
      expect(parseCatalogSnapshot(json).exercises.first.retired, isTrue);
    });

    test('targetMuscles: optional, unknown names dropped, not a list '
        'rejected', () {
      expect(parsedRow(stretch()..remove('targetMuscles')).targetMuscles, []);
      expect(
        parsedRow(
          stretch(
            extra: {
              'targetMuscles': ['calves', 'wings'],
            },
          ),
        ).targetMuscles,
        ['calves'],
      );
      expectCode(withRow(stretch(extra: {'targetMuscles': 'calves'})), 'shape');
      expectCode(
        withRow(
          stretch(
            extra: {
              'targetMuscles': [3],
            },
          ),
        ),
        'shape',
      );
    });

    test('Full body and foam_roller are known values', () {
      final exercise = parsedRow(
        stretch(
          extra: {
            'muscleGroup': 'Full body',
            'equipment': ['foam_roller'],
          },
        ),
      );
      expect(exercise.retired, isFalse);
      expect(exercise.muscleGroup, 'Full body');
      expect(exercise.equipment, ['foam_roller']);
    });

    test('unknown keys on a mobility row are ignored', () {
      final exercise = parsedRow(stretch(extra: {'futureKey': 1}));
      expect(exercise.retired, isFalse);
    });

    test('release 7: every exercise shows, mobility rows are non-training '
        'and the new muscles are primary', () {
      final sql = File(
        '../../supabase/migrations/20261215100000_catalog_release_7.sql',
      ).readAsStringSync();
      final start = sql.indexOf(r'$catalog$') + r'$catalog$'.length;
      final end = sql.indexOf(r'$catalog$', start);
      final snapshot = parseCatalogSnapshot(
        jsonDecode(sql.substring(start, end)),
      );
      expect(snapshot.release, 7);
      expect(snapshot.exercises.where((e) => e.retired), isEmpty);
      final nonTraining = snapshot.exercises.where((e) => e.nonTraining);
      expect(nonTraining, hasLength(85));
      for (final exercise in nonTraining) {
        expect(exercise.mode, 'duration', reason: exercise.id);
        expect(exercise.primaryMuscles, isEmpty, reason: exercise.id);
      }
      final warmUp = snapshot.exercises.firstWhere(
        (e) => e.id == 'builtin.v1.warm-up',
      );
      expect(warmUp.nonTraining, isTrue);
      expect(warmUp.muscleGroup, 'Full body');
      for (final muscle in ['adductors', 'neck', 'hipFlexors']) {
        expect(
          snapshot.exercises.where((e) => e.primaryMuscles.contains(muscle)),
          hasLength(greaterThanOrEqualTo(5)),
          reason: muscle,
        );
      }
    });

    test('release 8: loaded holds show here, and an older build still '
        'accepts the snapshot', () {
      final sql = File(
        '../../supabase/migrations/20261215110000_catalog_release_8.sql',
      ).readAsStringSync();
      final start = sql.indexOf(r'$catalog$') + r'$catalog$'.length;
      final end = sql.indexOf(r'$catalog$', start);
      final json = jsonDecode(sql.substring(start, end));
      final snapshot = parseCatalogSnapshot(json);
      expect(snapshot.release, 8);
      expect(snapshot.minAppCatalogSchema, 2);
      expect(snapshot.exercises.where((e) => e.retired), isEmpty);
      final loaded = snapshot.exercises.where((e) => e.mode == 'duration_load');
      expect(loaded, hasLength(10));
      expect(
        snapshot.exercises.where((e) => e.mode == 'distance_load'),
        isEmpty,
      );
      // The build before carry, sled and sprint logging parses it too; its
      // pickers leave the duration_load rows out (loggable modes).
      late final CatalogSnapshot old;
      expect(() => old = frozen.parseCatalogSnapshot(json), returnsNormally);
      expect(old.exercises, hasLength(snapshot.exercises.length));
    });

    test('release 9: distance exercises show here, and an older build '
        'reports it as a newer schema', () {
      final sql = File(
        '../../supabase/migrations/20261215120000_catalog_release_9.sql',
      ).readAsStringSync();
      final start = sql.indexOf(r'$catalog$') + r'$catalog$'.length;
      final end = sql.indexOf(r'$catalog$', start);
      final json = jsonDecode(sql.substring(start, end));
      final snapshot = parseCatalogSnapshot(json);
      expect(snapshot.release, 9);
      expect(snapshot.schemaVersion, 3);
      expect(snapshot.minAppCatalogSchema, 3);
      expect(snapshot.exercises.where((e) => e.retired), isEmpty);
      final distance = snapshot.exercises.where(
        (e) => e.mode == 'distance_load',
      );
      expect(distance, hasLength(20));
      expect(
        snapshot.exercises.where((e) => e.mode == 'duration_load'),
        hasLength(10),
      );
      // Templates never prescribe a distance exercise.
      final distanceIds = {for (final e in distance) e.id};
      for (final template in snapshot.templates) {
        for (final row in template.exercises) {
          expect(distanceIds, isNot(contains(row.exerciseId)));
        }
      }
      // The build before carry, sled and sprint logging refuses it as a
      // newer schema and keeps release 8 ("Update BeyondRep").
      expect(
        () => frozen.parseCatalogSnapshot(json),
        throwsA(
          isA<CatalogFormatException>().having((e) => e.code, 'code', 'schema'),
        ),
      );
    });

    test('older builds hide every mobility row and still accept the '
        'snapshot', () {
      // Parsed by a frozen copy of the parser before non-training exercises
      // (catalog_parser.dart at 49dac0e), as an installed older build would.
      final rows = [
        stretch(),
        stretch(extra: {'muscleGroup': 'Full body'}),
        stretch(
          extra: {
            'equipment': ['foam_roller'],
          },
        ),
        stretch(
          extra: {
            'muscleGroup': 'Full body',
            'equipment': ['foam_roller'],
            'targetMuscles': ['quads', 'glutes', 'calves'],
          },
        ),
      ];
      final json = validSnapshot()
        ..['schemaVersion'] = 2
        ..['minAppCatalogSchema'] = 2
        ..['release'] = 7;
      (json['exercises']! as List).addAll(<Map<String, Object?>>[
        for (final (i, row) in rows.indexed)
          {...row, 'id': 'builtin.v1.mobility-$i'},
      ]);
      late final CatalogSnapshot old;
      expect(() => old = frozen.parseCatalogSnapshot(json), returnsNormally);
      final byId = {for (final e in old.exercises) e.id: e};
      for (var i = 0; i < rows.length; i++) {
        expect(byId['builtin.v1.mobility-$i']!.retired, isTrue, reason: '$i');
      }
      expect(byId['builtin.v1.squat']!.retired, isFalse);
      expect(byId['builtin.v1.plank']!.retired, isFalse);
      expect(old.templates.single.retired, isFalse);
    });
  });

  group('carry, sled and sprint modes', () {
    Map<String, Object?> schema3() {
      final json = validSnapshot()
        ..['schemaVersion'] = 3
        ..['minAppCatalogSchema'] = 3
        ..['release'] = 9;
      json['templates'] = <Object?>[...json['templates']! as List];
      (json['exercises']! as List).addAll(<Map<String, Object?>>[
        {
          ...exercise('builtin.v1.synthetic-carry', mode: 'distance_load'),
          'category': 'carry',
          'muscleGroup': 'Full body',
          'primaryMuscles': ['forearms'],
          'equipment': ['dumbbell'],
        },
        {
          ...exercise('builtin.v1.synthetic-hold', mode: 'duration_load'),
          'category': 'core',
        },
      ]);
      return json;
    }

    Map<String, Object?> template(String id, List<Map<String, Object?>> rows) =>
        {
          'id': id,
          'name': 'Template $id',
          'description': '',
          'tags': {
            'goal': ['general'],
            'level': 'beginner',
            'equipment': ['dumbbell'],
          },
          'estimatedMinutes': 30,
          'exercises': rows,
        };

    test('schema 3 parses with distance_load and duration_load exercises', () {
      final snapshot = parseCatalogSnapshot(schema3());
      expect(snapshot.schemaVersion, 3);
      expect(snapshot.minAppCatalogSchema, 3);
      final byId = {for (final e in snapshot.exercises) e.id: e};
      expect(byId['builtin.v1.synthetic-carry']!.mode, 'distance_load');
      expect(byId['builtin.v1.synthetic-carry']!.retired, isFalse);
      expect(byId['builtin.v1.synthetic-hold']!.mode, 'duration_load');
      expect(byId['builtin.v1.synthetic-hold']!.retired, isFalse);
      expect(snapshot.templates.single.retired, isFalse);
    });

    test('a template with a distance_load row is hidden, not rejected', () {
      final json = schema3();
      (json['templates']! as List).add(
        template('tpl.carry', [
          {
            'exerciseId': 'builtin.v1.synthetic-carry',
            'sets': 3,
            'restSeconds': 90,
          },
        ]),
      );
      final snapshot = parseCatalogSnapshot(json);
      final byId = {for (final t in snapshot.templates) t.id: t};
      expect(byId['tpl.carry']!.retired, isTrue);
      expect(byId['tpl.a']!.retired, isFalse);
      expect(browsableTemplates(snapshot).map((t) => t.id), ['tpl.a']);
    });

    test('a duration_load template row takes seconds, as before', () {
      final json = schema3();
      (json['templates']! as List).add(
        template('tpl.hold', [
          {
            'exerciseId': 'builtin.v1.synthetic-hold',
            'sets': 3,
            'durationSeconds': 30,
            'restSeconds': 60,
          },
        ]),
      );
      final snapshot = parseCatalogSnapshot(json);
      final hold = snapshot.templates.firstWhere((t) => t.id == 'tpl.hold');
      expect(hold.retired, isFalse);
      expect(hold.exercises.single.durationSeconds, 30);
      expect(
        browsableTemplates(snapshot).map((t) => t.id),
        contains('tpl.hold'),
      );
    });

    test('an unknown mode hides that exercise and its templates only', () {
      final json = schema3();
      (json['exercises']! as List).add(
        exercise('builtin.v1.synthetic-future', mode: 'future_mode'),
      );
      (json['templates']! as List).add(
        template('tpl.future', [
          {
            'exerciseId': 'builtin.v1.synthetic-future',
            'sets': 3,
            'restSeconds': 60,
            'futureTarget': 20,
          },
        ]),
      );
      final snapshot = parseCatalogSnapshot(json);
      final future = snapshot.exercises.firstWhere(
        (e) => e.id == 'builtin.v1.synthetic-future',
      );
      expect(future.retired, isTrue);
      expect(future.mode, 'future_mode');
      expect(
        snapshot.activeExercises.map((e) => e.id),
        isNot(contains('builtin.v1.synthetic-future')),
      );
      final byId = {for (final t in snapshot.templates) t.id: t};
      expect(byId['tpl.future']!.retired, isTrue);
      expect(byId['tpl.a']!.retired, isFalse);
      expect(snapshot.programs.single.retired, isFalse);
    });

    test('a row of a hidden, unknown-mode or distance exercise checks only '
        'reference, sets and rest, and hides its template', () {
      final json = schema3();
      (json['exercises']! as List).add(
        exercise('builtin.v1.synthetic-future', mode: 'future_mode'),
      );
      (json['templates']! as List).addAll([
        template('tpl.future-both', [
          {
            'exerciseId': 'builtin.v1.synthetic-future',
            'sets': 3,
            'repsMin': 8,
            'repsMax': 12,
            'durationSeconds': 30,
            'restSeconds': 60,
          },
        ]),
        template('tpl.future-range', [
          {
            'exerciseId': 'builtin.v1.synthetic-future',
            'sets': 3,
            'durationSeconds': 5000,
            'restSeconds': 60,
          },
        ]),
        template('tpl.carry-reps', [
          {
            'exerciseId': 'builtin.v1.synthetic-carry',
            'sets': 3,
            'repsMin': 8,
            'restSeconds': 60,
          },
        ]),
      ]);
      final snapshot = parseCatalogSnapshot(json);
      final byId = {for (final t in snapshot.templates) t.id: t};
      for (final id in [
        'tpl.future-both',
        'tpl.future-range',
        'tpl.carry-reps',
      ]) {
        expect(byId[id]!.retired, isTrue, reason: id);
      }
      expect(byId['tpl.a']!.retired, isFalse);
    });

    test('such a row still needs a known exercise and valid sets and rest', () {
      Map<String, Object?> withRow(Map<String, Object?> row) {
        final json = schema3();
        (json['exercises']! as List).add(
          exercise('builtin.v1.synthetic-future', mode: 'future_mode'),
        );
        (json['templates']! as List).add(template('tpl.future', [row]));
        return json;
      }

      expectCode(
        withRow({
          'exerciseId': 'builtin.v1.synthetic-future',
          'sets': 0,
          'restSeconds': 60,
        }),
        'range',
      );
      expectCode(
        withRow({
          'exerciseId': 'builtin.v1.synthetic-future',
          'sets': 3,
          'restSeconds': 4000,
        }),
        'range',
      );
      expectCode(
        withRow({
          'exerciseId': 'builtin.v1.synthetic-nope',
          'sets': 3,
          'restSeconds': 60,
        }),
        'reference',
      );
    });

    test('a known mode still checks its row shape', () {
      final json = schema3();
      (json['templates']! as List).add(
        template('tpl.hold', [
          {
            'exerciseId': 'builtin.v1.synthetic-hold',
            'sets': 3,
            'repsMin': 8,
            'repsMax': 12,
            'restSeconds': 60,
          },
        ]),
      );
      expectCode(json, 'mode');
    });

    test('older builds report schema 3 as outdated and keep release 8', () {
      // The frozen parser stands in for an installed build before this
      // stage: release 9 (schema 3, min 3) is refused as a newer schema,
      // which the repository shows as "Update BeyondRep".
      expect(
        () => frozen.parseCatalogSnapshot(schema3()),
        throwsA(
          isA<CatalogFormatException>().having((e) => e.code, 'code', 'schema'),
        ),
      );
      // Release 8 (schema 2, min 2) with a duration_load exercise still
      // parses there.
      final release8 = validSnapshot()
        ..['schemaVersion'] = 2
        ..['minAppCatalogSchema'] = 2
        ..['release'] = 8;
      (release8['exercises']! as List).add({
        ...exercise('builtin.v1.synthetic-hold', mode: 'duration_load'),
        'category': 'core',
      });
      final old = frozen.parseCatalogSnapshot(release8);
      expect(
        old.exercises
            .firstWhere((e) => e.id == 'builtin.v1.synthetic-hold')
            .retired,
        isFalse,
      );
    });
  });
}
