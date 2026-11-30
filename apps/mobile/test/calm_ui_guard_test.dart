import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/visible_strings.dart';

/// The calm-UI rules (docs/DESIGN_SYSTEM.md, "Calm rules") that code can
/// check: no uppercase eyebrows.
void main() {
  test('no eyebrows in lib', () {
    // No \b: this also catches _eyebrow and todayEyebrow.
    final word = RegExp('eyebrow', caseSensitive: false);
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

  test('no engineering words in visible text', () {
    // The account and sync pages explain storage on purpose.
    final pattern = RegExp(
      r'\blocally\b|in this phase|calibrated|connection needed|'
      r'saved on this device first',
      caseSensitive: false,
    );
    final hits = <String>[];
    for (final entity in Directory('lib/features').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.startsWith('lib/features/account/') ||
          entity.path.startsWith('lib/features/sync/')) {
        continue;
      }
      hits.addAll(
        visibleStringHits(entity.path, entity.readAsStringSync(), pattern),
      );
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('no all-caps words in visible text', () {
    // Real abbreviations; everything else is sentence case. They are only
    // 4+ letters when they must be: none of these is a styled heading.
    const allowed = {'HRV', 'SDNN', 'RMSSD', 'GPS', 'JSON', 'HIIT'};
    // Strings that are never shown: a typed wire value, a platform enum
    // name and SVG path patterns.
    const notVisible = {
      'DELETE MY ACCOUNT',
      'DANCE',
      r'[MLCQZ]',
      r'[MLCQZ]|-?\d+(\.\d+)?',
    };
    final caps = RegExp(r'\b[A-Z]{4,}\b');
    final hits = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      for (final hit in visibleStringHits(
        entity.path,
        entity.readAsStringSync(),
        caps,
      )) {
        final text = hit.substring(hit.indexOf(': ') + 2);
        if (notVisible.contains(text)) continue;
        final words = caps.allMatches(text);
        if (words.any((m) => !allowed.contains(m[0]))) hits.add(hit);
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
