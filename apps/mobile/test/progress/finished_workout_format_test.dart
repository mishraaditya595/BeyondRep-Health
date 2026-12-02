import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/health/domain/outside_workouts.dart';
import 'package:beyondrep/features/progress/finished_workout_format.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSetRecord _set(
  String uuid, {
  int position = 0,
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  int? reps = 5,
  int? loadGrams,
  int? durationSeconds,
}) => WorkoutSetRecord(
  uuid: uuid,
  exerciseUuid: 'e1',
  position: position,
  kind: kind,
  status: status,
  reps: durationSeconds == null ? reps : null,
  durationSeconds: durationSeconds,
  loadGrams: loadGrams,
);

WorkoutSessionRecord _session({
  List<WorkoutSetRecord> sets = const [],
  ActivitySummary? activity,
  Duration length = const Duration(minutes: 47, seconds: 12),
}) {
  final start = DateTime.utc(2026, 11, 24, 18, 5);
  return WorkoutSessionRecord(
    uuid: 's1',
    name: 'Workout',
    status: WorkoutStatus.completed,
    startedAtUtc: start,
    originalOffsetMinutes: 0,
    revision: 1,
    completedAtUtc: start.add(length),
    sets: sets,
    activity: activity,
  );
}

void main() {
  group('quietWhenLine', () {
    final start = DateTime.utc(2026, 11, 24, 18, 5);
    final end = DateTime.utc(2026, 11, 24, 18, 52);
    final today = DateTime(2026, 11, 26);

    String line({
      bool use24h = true,
      Duration recorded = Duration.zero,
      Duration phone = Duration.zero,
      DateTime? now,
      String? source,
    }) => quietWhenLine(
      startUtc: start,
      endUtc: end,
      recordedOffset: recorded,
      phoneOffsetAtEnd: phone,
      today: now ?? today,
      use24h: use24h,
      source: source,
    );

    test('24 hour with source', () {
      expect(line(source: 'iPhone'), 'Tue 24 Nov · 18:05–18:52 · iPhone');
    });

    test('12 hour without source', () {
      expect(line(use24h: false), 'Tue 24 Nov · 6:05 PM–6:52 PM');
    });

    test('day labels', () {
      expect(line(now: DateTime(2026, 11, 24)), startsWith('Today · '));
      expect(line(now: DateTime(2026, 11, 25)), startsWith('Yesterday · '));
      expect(line(now: DateTime(2026, 12, 30)), startsWith('Tue 24 Nov · '));
      expect(line(now: DateTime(2027, 1, 3)), startsWith('Tue 24 Nov 2026 · '));
    });

    test('uses the recorded offset for day and times', () {
      expect(
        line(
          recorded: const Duration(hours: 5, minutes: 30),
          phone: const Duration(hours: 5, minutes: 30),
        ),
        'Tue 24 Nov · 23:35–00:22',
      );
    });

    test('suffix only when offsets differ', () {
      expect(
        line(recorded: const Duration(hours: 1), phone: Duration.zero),
        'Tue 24 Nov · 19:05–19:52 (UTC+01:00)',
      );
      expect(
        line(
          recorded: const Duration(hours: 1),
          phone: Duration.zero,
          source: 'Phone',
        ),
        'Tue 24 Nov · 19:05–19:52 (UTC+01:00) · Phone',
      );
      expect(
        line(
          recorded: const Duration(hours: 1),
          phone: const Duration(hours: 1),
        ),
        isNot(contains('UTC')),
      );
    });
  });

  test('phoneSourceName', () {
    expect(phoneSourceName(TargetPlatform.iOS), 'iPhone');
    expect(phoneSourceName(TargetPlatform.android), 'Phone');
  });

  group('sessionHeadline', () {
    test('strength volume in kg and lb', () {
      final s = _session(
        sets: [
          _set('a', loadGrams: 100000, reps: 5),
          _set('b', position: 1, loadGrams: 50000, reps: 10),
        ],
      );
      final kg = sessionHeadline(s, LoadUnit.kg);
      expect(kg.value, '1000');
      expect(kg.unit, 'kg');
      expect(kg.metric, NsMetric.training);
      final lb = sessionHeadline(s, LoadUnit.lb);
      expect(lb.unit, 'lb');
      expect(lb.value, '2204.62');
      expect(lb.metric, NsMetric.training);
    });

    test('strength without loaded sets falls back to time', () {
      final s = _session(sets: [_set('a'), _set('b', loadGrams: 0)]);
      final h = sessionHeadline(s, LoadUnit.kg);
      expect(h.value, '47:12');
      expect(h.unit, isNull);
      expect(h.metric, NsMetric.time);
    });

    test('warm-up and skipped sets add no volume', () {
      final s = _session(
        sets: [
          _set('w', kind: WorkoutSetKind.warmup, loadGrams: 20000),
          _set('k', status: WorkoutSetStatus.skipped, loadGrams: 20000),
        ],
      );
      expect(sessionHeadline(s, LoadUnit.kg).metric, NsMetric.time);
    });

    test('run with distance', () {
      final s = _session(
        activity: const ActivitySummary(
          kind: ActivityKind.run,
          indoor: false,
          distanceMeters: 5200,
        ),
      );
      final h = sessionHeadline(s, LoadUnit.kg);
      expect(h.value, '5.20');
      expect(h.unit, 'km');
      expect(h.metric, NsMetric.distance);
    });

    test('run without distance and sport use time', () {
      final run = _session(
        activity: const ActivitySummary(kind: ActivityKind.run, indoor: true),
      );
      expect(sessionHeadline(run, LoadUnit.kg).metric, NsMetric.time);
      final sport = _session(
        activity: const ActivitySummary(
          kind: ActivityKind.football,
          indoor: false,
          distanceMeters: 3000,
        ),
      );
      final h = sessionHeadline(sport, LoadUnit.kg);
      expect(h.value, '47:12');
      expect(h.metric, NsMetric.time);
    });

    test('a run with 0 distance uses time, never 0.00 km', () {
      final s = _session(
        activity: const ActivitySummary(
          kind: ActivityKind.run,
          indoor: false,
          distanceMeters: 0,
        ),
      );
      final h = sessionHeadline(s, LoadUnit.kg);
      expect(h.value, '47:12');
      expect(h.metric, NsMetric.time);
    });

    test('negative duration is 0:00', () {
      final s = _session(length: const Duration(minutes: -3));
      expect(sessionHeadline(s, LoadUnit.kg).value, '0:00');
    });
  });

  group('outsideHeadline', () {
    OutsideWorkout w({double? distance}) => OutsideWorkout(
      id: 'o',
      kind: OutsideWorkoutKind.other,
      start: DateTime.utc(2026, 11, 24, 7),
      end: DateTime.utc(2026, 11, 24, 8, 1, 5),
      source: 'Watch',
      distanceMeters: distance,
    );

    test('distance when present', () {
      final h = outsideHeadline(w(distance: 10250));
      expect(h.value, '10.25');
      expect(h.unit, 'km');
      expect(h.metric, NsMetric.distance);
    });

    test('0 distance uses elapsed time, never 0.00 km', () {
      final h = outsideHeadline(w(distance: 0));
      expect(h.value, '1:01:05');
      expect(h.metric, NsMetric.time);
    });

    test('elapsed otherwise', () {
      final h = outsideHeadline(w());
      expect(h.value, '1:01:05');
      expect(h.unit, isNull);
      expect(h.metric, NsMetric.time);
    });
  });

  group('bestSetUuid', () {
    test('highest load wins', () {
      expect(
        bestSetUuid([_set('a', loadGrams: 50000), _set('b', loadGrams: 60000)]),
        'b',
      );
    });

    test('tie on load goes to more reps', () {
      expect(
        bestSetUuid([
          _set('a', loadGrams: 60000, reps: 5),
          _set('b', loadGrams: 60000, reps: 8),
        ]),
        'b',
      );
    });

    test('full tie goes to lower position', () {
      expect(
        bestSetUuid([
          _set('a', position: 3, loadGrams: 60000),
          _set('b', position: 1, loadGrams: 60000),
        ]),
        'b',
      );
    });

    test('ignores warm-ups, skipped, zero and missing load, timed', () {
      expect(
        bestSetUuid([
          _set('w', kind: WorkoutSetKind.warmup, loadGrams: 99000),
          _set('k', status: WorkoutSetStatus.skipped, loadGrams: 99000),
          _set('z', loadGrams: 0),
          _set('n'),
          _set('t', durationSeconds: 60, loadGrams: 99000),
          _set('p', status: WorkoutSetStatus.planned, loadGrams: 99000),
          _set('ok', loadGrams: 10000),
        ]),
        'ok',
      );
    });

    test('null when none', () {
      expect(bestSetUuid([_set('z', loadGrams: 0)]), isNull);
      expect(bestSetUuid(const []), isNull);
    });
  });

  test('paceParts', () {
    expect(paceParts('5:12 /km'), (value: '5:12', unit: '/km'));
    expect(paceParts('24.0 km/h'), (value: '24.0', unit: 'km/h'));
    expect(paceParts('2:10 /100 m'), (value: '2:10', unit: '/100 m'));
    expect(paceParts(null), isNull);
  });

  group('icons', () {
    test('every kind has an icon, distinct except tennis and badminton', () {
      final icons = {
        for (final k in ActivityKind.values) k: activityKindIcon(k),
      };
      expect(icons[ActivityKind.tennis], icons[ActivityKind.badminton]);
      final rest = [
        for (final e in icons.entries)
          if (e.key != ActivityKind.badminton) e.value,
      ];
      expect(rest.toSet().length, rest.length);
    });

    test('sessionIcon', () {
      expect(sessionIcon(_session()), Icons.fitness_center_outlined);
      expect(
        sessionIcon(
          _session(
            activity: const ActivitySummary(
              kind: ActivityKind.run,
              indoor: false,
            ),
          ),
        ),
        activityKindIcon(ActivityKind.run),
      );
    });
  });
}
