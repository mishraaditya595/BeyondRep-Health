import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/programs/domain/program_routine.dart';

void main() {
  test('matches every v1→v2 golden case', () {
    final dir = Directory('../../contracts/program_backup/v2/conversion');
    final files = dir.listSync().whereType<File>().where(
      (f) => f.path.endsWith('.json'),
    );
    expect(files, isNotEmpty);
    for (final file in files) {
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final v1 = json['v1'] as Map<String, dynamic>;
      final v2 = json['v2'] as Map<String, dynamic>;
      final days = [...(v1['days'] as List)]
        ..sort(
          (a, b) => (a['day_index'] as int).compareTo(b['day_index'] as int),
        );
      final week = [for (final d in days) d['workout_id'] as String?];
      final ids = [
        for (final w in v1['workouts'] as List) w['workout_id'] as String,
      ];
      final order = routineFromWeek(week, ids).map((e) => e.toLowerCase());
      expect(order.toList(), v2['order'], reason: file.path);
    }
  });

  test('A, B, A keeps first spelling', () {
    expect(routineFromWeek(['A1', null, 'b', 'a1'], []), ['A1', 'b']);
  });

  test('unused workouts are appended in order', () {
    expect(routineFromWeek(['a', null], ['b', 'A', 'c']), ['a', 'b', 'c']);
  });

  test('next wraps', () {
    const r = ['a', 'b', 'c'];
    expect(nextRoutinePlan(r, 'c'), 'a');
    expect(nextRoutinePlan(r, 'B'), 'c');
    expect(nextRoutinePlan(r, null), 'a');
    expect(nextRoutinePlan(r, 'gone'), 'a');
    expect(nextRoutinePlan([], 'a'), isNull);
  });

  test('localDateKey pads', () {
    expect(localDateKey(DateTime(2026, 1, 5)), '2026-01-05');
  });
}
