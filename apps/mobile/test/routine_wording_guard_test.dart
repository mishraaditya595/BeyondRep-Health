import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Programs are ordered routines (ADR-0019): the program screens never talk
/// about weekdays, rest days or missed days.
const _banned = [
  'Rest day',
  'Missed',
  'Start for',
  'Change start day',
  'Day 1 falls on',
  r"'Day $",
];

const _roots = [
  'lib/features/train',
  'lib/features/today',
  'lib/features/programs',
];

/// The `file:line: literal` hits of [banned] in [source].
List<String> routineHits(String path, String source) {
  final hits = <String>[];
  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trimLeft();
    if (line.startsWith('//')) continue;
    for (final word in _banned) {
      if (line.contains(word)) hits.add('$path:${i + 1}: $word');
    }
  }
  return hits;
}

void main() {
  test('no routine screen mentions rest days, missed days or start days', () {
    final hits = <String>[];
    for (final root in _roots) {
      for (final entity in Directory(root).listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        hits.addAll(routineHits(entity.path, entity.readAsStringSync()));
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('the guard catches each banned literal', () {
    expect(routineHits('a.dart', "Text('Rest day');"), hasLength(1));
    expect(routineHits('a.dart', "Text('Missed Monday');"), hasLength(1));
    expect(routineHits('a.dart', "Text('Start for Monday');"), hasLength(1));
    expect(routineHits('a.dart', "Text('Change start day');"), hasLength(1));
    expect(routineHits('a.dart', "Text('Day 1 falls on');"), hasLength(1));
    expect(routineHits('a.dart', "Text('Day \${i + 1}');"), hasLength(1));
    expect(routineHits('a.dart', "// Rest day is gone"), isEmpty);
    expect(routineHits('a.dart', "Text('Next: Pull');"), isEmpty);
  });
}
