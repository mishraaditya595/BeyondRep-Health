import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/visible_strings.dart';

/// Exact string literals that are wire keys or identifiers, not text.
const _wireLiterals = {'plan_id', 'plans', 'plans_snapshot', 'plan'};

final _word = RegExp(r'\bplans?\b', caseSensitive: false);

/// The `file:line: text` hits for user-visible "plan" in [source].
List<String> planHits(String path, String source) {
  return [
    for (final hit in visibleStringHits(path, source, _word))
      if (!_exempt(path, hit.substring(hit.indexOf(': ', path.length + 1) + 2)))
        hit,
  ];
}

bool _exempt(String path, String text) =>
    text.contains('/train/plans/') ||
    (path.startsWith('lib/features/watch/') && _wireLiterals.contains(text));

/// Programs replaced plans: no user-visible string in lib/ says plan.
void main() {
  test('no user-visible string in lib/ says plan', () {
    final hits = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      hits.addAll(planHits(entity.path, entity.readAsStringSync()));
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  group('the guard itself', () {
    List<String> hits(String source, {String path = 'lib/x.dart'}) =>
        planHits(path, source);

    test('wire keys are exempt only in the watch files', () {
      expect(
        hits("final k = 'plans';", path: 'lib/features/watch/x.dart'),
        isEmpty,
      );
      expect(
        hits("final k = 'plans';", path: 'lib/features/train/x.dart'),
        hasLength(1),
      );
    });

    test('ordinary text and calls are caught', () {
      expect(hits("Text('Your plan');"), hasLength(1));
      expect(hits("showError('plan');"), hasLength(1));
      expect(hits("final e = StateError('Unknown plan');"), hasLength(1));
      expect(hits("Text('Planet');"), isEmpty);
      expect(hits("context.push('/train/plans/new');"), isEmpty);
      expect(hits(r"Text('${plan.name}');"), isEmpty);
    });

    test('throwing an error or exception is internal, also over lines', () {
      expect(hits("throw StateError('Unknown plan');"), isEmpty);
      expect(
        hits("if (x) {\n  throw ArgumentError(\n    'Invalid plan',\n  );\n}"),
        isEmpty,
      );
      expect(hits("throw const FormatException('plan');"), isEmpty);
      expect(hits("if (a == null) throw StateError('Unknown plan');"), isEmpty);
      expect(
        hits(
          "class E {\n  @override\n  String toString() => 'plan changed';\n}",
        ),
        isEmpty,
      );
    });

    test('triple-quoted strings and comments', () {
      expect(hits("final t = '''\nOpen your plan\n''';"), hasLength(1));
      expect(hits('final t = """\nOpen your plan\n""";'), hasLength(1));
      expect(hits("// a plan in a comment\nfinal x = 1;"), isEmpty);
      expect(hits("import 'package:x/plan.dart';"), isEmpty);
      expect(hits("final u = 'https://x.dev/a'; // plan"), isEmpty);
    });
  });
}
