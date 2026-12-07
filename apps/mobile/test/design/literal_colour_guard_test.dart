import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('features and app shell use no literal colours', () {
    final literal = RegExp(r'Color\(0x|(?<![A-Za-z])Colors\.(?!transparent)');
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

  test('features read muted one way', () {
    final literal = RegExp(
      r'BeyondRepColors>\(\)|onSurfaceVariant|BeyondRepPalette\.',
    );
    const exempt = {
      'lib/features/progress/activity_route_map.dart',
      'lib/features/progress/route_map_tiles.dart',
    };
    final hits = <String>[];
    for (final entity in Directory('lib/features').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (exempt.contains(entity.path)) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (literal.hasMatch(lines[i])) hits.add('${entity.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('lib holds colour literals only in the theme and sleep stages', () {
    const allowed = {
      'lib/core/design/beyondrep_theme.dart',
      'lib/core/design/charts/sleep_stages.dart',
    };
    final hits = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (allowed.contains(entity.path)) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('Color(0x')) hits.add('${entity.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
