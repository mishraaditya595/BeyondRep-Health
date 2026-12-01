import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/workouts/domain/workout_reflection.dart';

void main() {
  test(
    'normalizeWorkoutNote trims, empties to null, accepts 500, rejects 501',
    () {
      expect(normalizeWorkoutNote(null), isNull);
      expect(normalizeWorkoutNote('   \n '), isNull);
      expect(normalizeWorkoutNote('  Felt good  '), 'Felt good');
      expect(normalizeWorkoutNote('a' * 500), 'a' * 500);
      expect(normalizeWorkoutNote('  ${'a' * 500}  '), 'a' * 500);
      expect(() => normalizeWorkoutNote('a' * 501), throwsArgumentError);
    },
  );

  test('the note limit counts code points, not UTF-16 units', () {
    final emoji300 = '\u{1F4AA}' * 300;
    expect(normalizeWorkoutNote(emoji300), emoji300);
    final emoji500 = '\u{1F4AA}' * 500;
    expect(normalizeWorkoutNote(emoji500), emoji500);
    expect(() => normalizeWorkoutNote('\u{1F4AA}' * 501), throwsArgumentError);
  });

  test('the error never carries the note text', () {
    try {
      normalizeWorkoutNote('secret ${'a' * 500}');
      fail('should throw');
    } on ArgumentError catch (e) {
      expect(e.toString(), isNot(contains('secret')));
    }
  });

  test('checkFeel accepts null/1/10, rejects 0/11', () {
    expect(checkFeel(null), isNull);
    expect(checkFeel(1), 1);
    expect(checkFeel(10), 10);
    expect(() => checkFeel(0), throwsArgumentError);
    expect(() => checkFeel(11), throwsArgumentError);
  });
}
