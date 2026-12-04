import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/features/widgets/domain/widget_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

final _fixtures = Directory('../../contracts/widget_snapshot/v1/fixtures');

List<File> _files(String kind) =>
    Directory('${_fixtures.path}/$kind').listSync().whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));

Map<String, Object?> _read(File f) =>
    (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>();

String _name(File f) => f.uri.pathSegments.last.replaceAll('.json', '');

Map<String, Object?> _full() =>
    _read(File('${_fixtures.path}/valid/full.json'));

Map<String, Object?> _obj(Object? o) => (o! as Map).cast<String, Object?>();

void main() {
  test('fixtures exist', () {
    expect(_files('valid'), isNotEmpty);
    expect(_files('invalid'), isNotEmpty);
  });

  test('every valid fixture round-trips', () {
    for (final f in _files('valid')) {
      final json = _read(f);
      final decoded = jsonDecode(WidgetSnapshot.fromJson(json).encode());
      expect(decoded, equals(json), reason: _name(f));
    }
  });

  test('every invalid fixture throws FormatException', () {
    for (final f in _files('invalid')) {
      expect(
        () => WidgetSnapshot.fromJson(_read(f)),
        throwsFormatException,
        reason: _name(f),
      );
    }
  });

  test('over_byte_cap is rejected for its size', () {
    final f = File('${_fixtures.path}/invalid/over_byte_cap.json');
    expect(
      () => WidgetSnapshot.fromJson(_read(f)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('8192'),
        ),
      ),
    );
  });

  test('encode of an over-cap snapshot throws StateError', () {
    final s = WidgetSnapshot.fromJson(_full());
    final big = WidgetSnapshot(
      accountKey: s.accountKey,
      generatedAtUtc: s.generatedAtUtc,
      localDate: s.localDate,
      expiresAtUtc: s.expiresAtUtc,
      loadUnit: s.loadUnit,
      uses24h: s.uses24h,
      training: WidgetTraining(
        week: s.training.week,
        latestWorkout: WidgetLatestWorkout(
          title: 'x' * (widgetSnapshotMaxBytes + 1),
          finishedLocalDate: '2026-12-02',
          durationMinutes: 1,
          setCount: 1,
        ),
      ),
    );
    expect(big.encode, throwsStateError);
  });

  test('encode of an expiry not after generation throws', () {
    final s = WidgetSnapshot.fromJson(_full());
    final bad = WidgetSnapshot(
      accountKey: s.accountKey,
      generatedAtUtc: s.expiresAtUtc,
      localDate: s.localDate,
      expiresAtUtc: s.generatedAtUtc.subtract(const Duration(hours: 1)),
      loadUnit: s.loadUnit,
      uses24h: s.uses24h,
      training: s.training,
    );
    expect(bad.encode, throwsFormatException);
  });

  test('toJson omits absent values', () {
    expect(const WidgetHeart(restingBpm: 52).toJson(), {'resting_bpm': 52});
    final s = WidgetSnapshot.fromJson(
      _read(File('${_fixtures.path}/valid/training_only.json')),
    );
    expect(s.health, isNull);
    expect(s.toJson().containsKey('health'), isFalse);
  });

  test('utc times serialize with three fractional digits and Z', () {
    final s = WidgetSnapshot.fromJson(_full());
    expect(s.generatedAtUtc.isUtc, isTrue);
    expect(s.toJson()['generated_at_utc'], '2026-12-04T10:30:00.000Z');
  });

  group('cross-field and strictness', () {
    void rejects(String why, void Function(Map<String, Object?> j) mutate) {
      test(why, () {
        final j = _full();
        mutate(j);
        expect(() => WidgetSnapshot.fromJson(j), throwsFormatException);
      });
    }

    rejects('expiry equal to generation', (j) {
      j['expires_at_utc'] = j['generated_at_utc'];
    });
    rejects('week start not a Sunday', (j) {
      _obj(_obj(j['training'])['week'])['week_start_local_date'] = '2026-11-30';
    });
    rejects('local date before week start', (j) {
      j['local_date'] = '2026-11-28';
    });
    rejects('local date a week after start', (j) {
      j['local_date'] = '2026-12-06';
    });
    rejects('position above round length', (j) {
      _obj(_obj(j['training'])['next_workout'])['position'] = 5;
    });
    rejects('impossible calendar date', (j) {
      j['local_date'] = '2026-02-30';
    });
    rejects('utc without milliseconds', (j) {
      j['generated_at_utc'] = '2026-12-04T10:30:00Z';
    });
    rejects('utc with offset', (j) {
      j['generated_at_utc'] = '2026-12-04T10:30:00.000+01:00';
    });
    rejects('unknown nested key', (j) {
      _obj(_obj(j['training'])['week'])['extra'] = 1;
    });
    rejects('wrong type', (j) {
      _obj(j['locale_hints'])['uses_24h'] = 'yes';
    });
    rejects('title over 60 code points', (j) {
      _obj(_obj(j['training'])['latest_workout'])['title'] = 'x' * 61;
    });
    rejects('stale false', (j) {
      _obj(j['health'])['stale'] = false;
    });
    rejects('empty heart object', (j) {
      _obj(j['health'])['heart'] = <String, Object?>{};
    });
    rejects('energy with both forms', (j) {
      _obj(_obj(j['health'])['energy'])['learning_days_left'] = 3;
    });
    rejects('weight below range', (j) {
      _obj(_obj(j['health'])['body'])['weight_kg'] = 19.9;
    });
  });

  test('text caps count code points', () {
    final j = _full();
    // 60 astral characters: 60 code points, 120 UTF-16 units.
    _obj(_obj(j['training'])['latest_workout'])['title'] = '\u{1F3CB}' * 60;
    final s = WidgetSnapshot.fromJson(j);
    expect(s.training.latestWorkout!.title.runes.length, 60);
  });
}
