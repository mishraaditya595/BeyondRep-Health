import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Owned by the route map thread; reported in the PR.
const _exemptFiles = {
  'lib/features/progress/activity_route_map.dart',
  'lib/features/progress/route_map_tiles.dart',
};

/// The `file:line: text` hits for "could not" or a bare "Retry" in [lines].
List<String> couldNotHits(String path, List<String> lines) {
  if (_exemptFiles.contains(path)) return const [];
  final literal = RegExp(r'''(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")''');
  final hits = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].replaceAll(RegExp(r'\$\{[^{}]*\}'), '');
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('//') ||
        trimmed.startsWith('import ') ||
        trimmed.startsWith('export ')) {
      continue;
    }
    for (final m in literal.allMatches(line)) {
      final text = m.group(1) ?? m.group(2) ?? '';
      if (RegExp(r'\bcould not\b', caseSensitive: false).hasMatch(text) ||
          text == 'Retry') {
        hits.add('$path:${i + 1}: $text');
      }
    }
  }
  return hits;
}

void main() {
  test("user-visible text says Couldn't", () {
    final hits = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      hits.addAll(couldNotHits(entity.path, entity.readAsLinesSync()));
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('the guard finds Could not and bare Retry only', () {
    expect(
      couldNotHits('lib/x.dart', ["Text('Could not save')"]),
      hasLength(1),
    );
    expect(couldNotHits('lib/x.dart', ["Text('Retry')"]), hasLength(1));
    expect(couldNotHits('lib/x.dart', [r"'Couldn\'t save'"]), isEmpty);
    expect(couldNotHits('lib/x.dart', ["'Retry restore'"]), isEmpty);
  });
}
