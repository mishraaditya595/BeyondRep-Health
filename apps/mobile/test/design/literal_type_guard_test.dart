import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('features use theme type roles, no literal size or spacing', () {
    final literal = RegExp(r'\b(fontSize|letterSpacing):');
    final hits = <String>[];
    for (final entity in Directory('lib/features').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (literal.hasMatch(lines[i])) hits.add('${entity.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
