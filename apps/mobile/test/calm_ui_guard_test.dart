import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The calm-UI rules (docs/DESIGN_SYSTEM.md, "Calm rules") that code can
/// check: no uppercase eyebrows.
void main() {
  test('no eyebrows in lib', () {
    final word = RegExp(r'\beyebrow\b');
    final hits = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (word.hasMatch(lines[i])) {
          hits.add('${entity.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
