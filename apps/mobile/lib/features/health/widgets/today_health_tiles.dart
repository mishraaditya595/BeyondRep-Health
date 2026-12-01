import 'package:flutter/material.dart';

import '../../workouts/domain/workout_models.dart';
import '../application/health_overview.dart';
import '../domain/outside_workouts.dart';
import '../domain/metric_explanations.dart';
import '../health_format.dart';

/// One tile of the Today health grid. A null [value] shows as a dash.
typedef TodayTile = ({
  String label,
  IconData icon,
  String? value,
  String? unit,
  String caption,
  MetricGap? gap,
  String? route,
  MetricUsual? usual,
  bool sleepTint,
});

TodayTile _gapTile(
  String label,
  IconData icon,
  MetricGap gap,
  String noData, {
  bool sleepTint = false,
}) => (
  label: label,
  icon: icon,
  value: null,
  unit: null,
  caption: switch (gap) {
    MetricGap.noData => noData,
    MetricGap.needsAccess => 'Allow more data',
    MetricGap.notAllowed => 'Not allowed · Manage',
    MetricGap.failed => "Couldn't read · Try again",
    MetricGap.unsupported => 'Not available on this device',
  },
  gap: gap,
  route: null,
  usual: null,
  sleepTint: sleepTint,
);

const _noSleep = 'No sleep recorded last night';
const _noSteps = 'No steps yet today';
const _noRestingHr = 'None in the last 30 days';

DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

TodayTile sleepTile(HealthOverview o, {required bool use24h}) {
  TodayTile gapOf(MetricGap g) =>
      _gapTile('Sleep', Icons.bedtime_outlined, g, _noSleep, sleepTint: true);
  return switch (o.sleep) {
    SectionGap(gap: final g) => gapOf(g),
    SectionData(:final value) =>
      value.lastNight.date == _dayOf(o.readAt)
          ? (
              label: 'Sleep',
              icon: Icons.bedtime_outlined,
              value: formatDuration(value.lastNight.asleep),
              unit: null,
              caption:
                  'Ended ${formatClockTime(value.lastNight.end, use24h: use24h)}',
              gap: null,
              route: '/health/sleep',
              usual: null,
              sleepTint: true,
            )
          : gapOf(MetricGap.noData),
  };
}

TodayTile stepsTile(HealthOverview o, {required bool use24h}) {
  TodayTile gap(MetricGap g) =>
      _gapTile('Steps', Icons.directions_walk, g, _noSteps);
  return switch (o.activity) {
    SectionGap(gap: final g) => gap(g),
    SectionData(:final value) when value.stepsToday != null => (
      label: 'Steps',
      icon: Icons.directions_walk,
      value: formatCount(value.stepsToday!),
      unit: null,
      caption: 'As of ${formatClockTime(o.readAt, use24h: use24h)}',
      gap: null,
      route: '/health/activity',
      usual: dailyAverageFrom(value.stepsDaily, o.readAt),
      sleepTint: false,
    ),
    SectionData(value: ActivityOverview(stepsGap: final g?)) => gap(g),
    SectionData() => gap(MetricGap.noData),
  };
}

TodayTile restingHrTile(HealthOverview o) {
  TodayTile gap(MetricGap g) =>
      _gapTile('Resting HR', Icons.favorite_outline, g, _noRestingHr);
  return switch (o.heart) {
    SectionGap(gap: final g) => gap(g),
    SectionData(value: HeartOverview(restingHr: final hr?) && final heart) =>
      _restingHrData(o, heart, hr),
    SectionData(value: HeartOverview(restingHrGap: final g?)) => gap(g),
    SectionData() => gap(MetricGap.noData),
  };
}

TodayTile _restingHrData(
  HealthOverview o,
  HeartOverview heart,
  ({DateTime day, double value}) hr,
) {
  final today = _dayOf(o.readAt);
  final isToday = hr.day == today;
  final usual = usualFrom(heart.restingHrDaily, today, reading: hr);
  var caption = isToday ? 'Today' : formatHealthDate(hr.day);
  if (usual != null && isToday) {
    final exact = hr.value - (usual.low + usual.high) / 2;
    final diff = exact.round();
    caption +=
        ' · ${exact.abs() < 1
            ? 'about usual'
            : diff < 0
            ? '${-diff} below usual'
            : '$diff above usual'}';
  }
  return (
    label: 'Resting HR',
    icon: Icons.favorite_outline,
    value: '${hr.value.round()}',
    unit: 'bpm',
    caption: caption,
    gap: null,
    route: '/health/heart',
    usual: usual,
    sleepTint: false,
  );
}

/// Finished BeyondRep sessions plus [standaloneOutside] workouts (those not
/// merged into a session) on the local day of [localNow]. A null [completed]
/// (history loading or failed) makes no claim about today. The caption names
/// the first workout of the day.
TodayTile workoutsTile(
  List<WorkoutSessionRecord>? completed,
  List<OutsideWorkout> standaloneOutside,
  DateTime localNow,
) {
  TodayTile tile(String value, String? unit, String caption) => (
    label: 'Workouts',
    icon: Icons.fitness_center,
    value: value,
    unit: unit,
    caption: caption,
    gap: null,
    route: '/progress',
    usual: null,
    sleepTint: false,
  );
  if (completed == null) return tile('—', null, 'Finished today');
  bool today(DateTime t) {
    final local = t.toLocal();
    return local.year == localNow.year &&
        local.month == localNow.month &&
        local.day == localNow.day;
  }

  final workouts = <({DateTime start, String name, int minutes})>[
    for (final s in completed)
      if (s.status == WorkoutStatus.completed &&
          s.completedAtUtc != null &&
          today(s.completedAtUtc!))
        (
          start: s.startedAtUtc,
          name: s.name,
          minutes: (s.completedAtUtc!.difference(s.startedAtUtc).inSeconds / 60)
              .round(),
        ),
    for (final w in standaloneOutside)
      if (today(w.end))
        (
          start: w.start,
          name: outsideWorkoutName(w.kind),
          minutes: (w.end.difference(w.start).inSeconds / 60).round(),
        ),
  ]..sort((a, b) => a.start.compareTo(b.start));
  if (workouts.isEmpty) return tile('—', null, 'None yet today');
  final first = workouts.first;
  return tile(
    '${workouts.length}',
    'today',
    '${first.name} · ${first.minutes} min',
  );
}
