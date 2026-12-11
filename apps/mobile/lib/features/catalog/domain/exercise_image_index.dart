import 'dart:convert';

/// The bucket's `v1/index.json`: which exercises have drawings and how many
/// frames each has (ADR-0025). Anything unreadable is an empty index.
class ExerciseImageIndex {
  const ExerciseImageIndex._(this._frames);

  static const empty = ExerciseImageIndex._({});

  /// Frames a drawing can have: the start and the finish position.
  static const maxFrames = 2;

  final Map<String, int> _frames;

  static ExerciseImageIndex parse(String text) {
    try {
      final data = jsonDecode(text);
      if (data is! Map || data['version'] != 1) return empty;
      final frames = data['frames'];
      if (frames is! Map) return empty;
      final result = <String, int>{};
      for (final entry in frames.entries) {
        final value = entry.value;
        if (entry.key is String &&
            value is int &&
            value >= 1 &&
            value <= maxFrames) {
          result[entry.key as String] = value;
        }
      }
      return ExerciseImageIndex._(result);
    } on FormatException {
      return empty;
    }
  }

  int framesFor(String exerciseId) => _frames[exerciseId] ?? 0;
}
