import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('outlined icons only', () {
    final literal = RegExp(
      r'Icons\.\w+_(rounded|sharp)\b|Icons\.(favorite_outline|sync|bolt)\b',
    );
    final hits = <String>[];
    for (final root in ['lib/features', 'lib/app']) {
      for (final entity in Directory(root).listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (literal.hasMatch(lines[i])) hits.add('${entity.path}:${i + 1}');
        }
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
