import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/features/health/domain/daily_series.dart';
import 'package:beyondrep/features/health/domain/health_types.dart';
import 'package:beyondrep/features/health/domain/sleep_nights.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs the language-neutral cases in
/// `contracts/watch_link/v1/cases/health_week` through the phone's
/// `buildNights`. The watch's Swift port (`WatchHealthDerivation.week`) runs
/// the same files, so a watch that reads its own week shows the nights and
/// last night's stages the phone would send (`_week` and the `sleep` object
/// in `buildHealthSnapshot`).

const _dir = '../../contracts/watch_link/v1/cases/health_week';

const _stages = {
  'light': SleepStage.light,
  'deep': SleepStage.deep,
  'rem': SleepStage.rem,
  'asleep_unspecified': SleepStage.asleepUnspecified,
  'awake': SleepStage.awake,
  'in_bed': SleepStage.inBed,
};

List<File> _files() =>
    Directory(_dir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

Map<String, Object?> _derive(Map<String, Object?> c) {
  final today = dayOf(DateTime.parse(c['now']! as String).toLocal());
  final segments = <SleepSegment>[
    for (final s in (c['sleep']! as List).cast<Map<String, Object?>>())
      (
        from: DateTime.parse(s['from']! as String),
        to: DateTime.parse(s['to']! as String),
        stage: _stages[s['stage']]!,
        source: 'synthetic',
        sourceKey: s['source_key']! as String,
      ),
  ];
  final nights = buildNights(segments);
  final week = <String, int>{};
  for (var back = 6; back >= 0; back--) {
    final day = DateTime(today.year, today.month, today.day - back);
    final night = nights.where((n) => dayOf(n.date) == day).firstOrNull;
    if (night != null) week[_iso(day)] = night.asleep.inMinutes;
  }
  final out = <String, Object?>{};
  if (week.isNotEmpty) out['nights'] = week;
  final last = nights.where((n) => dayOf(n.date) == today).lastOrNull;
  // The same keys and rule as the `sleep` object in `buildHealthSnapshot`.
  if (last != null && last.hasStages) {
    out['stages'] = {
      'deep_minutes': last.deep.inMinutes,
      'core_minutes': last.light.inMinutes,
      'rem_minutes': last.rem.inMinutes,
      'awake_minutes': last.awake.inMinutes,
    };
  }
  return out;
}

void main() {
  final files = _files();

  test('there are at least 4 health week cases', () {
    expect(files.length, greaterThanOrEqualTo(4));
  });

  for (final f in files) {
    final name = f.uri.pathSegments.last;
    final c = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    final offset = c['utc_offset_minutes']! as int;
    final sameZone = DateTime.now().timeZoneOffset.inMinutes == offset;
    test(
      name,
      () {
        expect(
          _derive(c),
          equals(c['expected']),
          reason: c['description']! as String,
        );
      },
      skip: sameZone
          ? null
          : 'buildNights uses the device zone; this case needs UTC offset '
                '$offset min',
    );
  }
}
