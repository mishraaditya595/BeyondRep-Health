import 'package:beyondrep/features/catalog/domain/exercise_image_index.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads the frame count of a listed exercise', () {
    final index = ExerciseImageIndex.parse(
      '{"version":1,"frames":{"builtin.v1.face-pull":2}}',
    );
    expect(index.framesFor('builtin.v1.face-pull'), 2);
  });

  test('an unlisted exercise has no frames', () {
    final index = ExerciseImageIndex.parse('{"version":1,"frames":{}}');
    expect(index.framesFor('builtin.v1.x'), 0);
  });

  test('malformed or unknown-version input is empty, never an error', () {
    for (final text in [
      '',
      'not json',
      '[]',
      '{"version":2,"frames":{"a":2}}',
      '{"version":1,"frames":{"a":"two"}}',
      '{"version":1,"frames":{"a":0,"b":-1,"c":9}}',
    ]) {
      final index = ExerciseImageIndex.parse(text);
      expect(index.framesFor('a'), 0, reason: text);
      expect(index.framesFor('b'), 0, reason: text);
      expect(index.framesFor('c'), 0, reason: text);
    }
  });
}
