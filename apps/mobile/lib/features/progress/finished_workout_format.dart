import 'package:flutter/material.dart';

import '../../core/design/metric_colors.dart';
import '../../core/formats.dart';
import '../../core/units/load_units.dart';
import '../health/domain/outside_workouts.dart';
import '../workouts/domain/activity.dart';
import '../workouts/domain/workout_models.dart';
import 'domain/workout_history_models.dart';

/// "Tue 24 Nov · 18:05–18:52 · iPhone". Day and times are in the offset the
/// workout was recorded in; the zone suffix shows only when that differs from
/// the phone's offset at the end instant. [source] is left out when null.
String quietWhenLine({
  required DateTime startUtc,
  required DateTime endUtc,
  required Duration recordedOffset,
  required Duration phoneOffsetAtEnd,
  required DateTime today,
  required bool use24h,
  String? source,
}) {
  final start = startUtc.toUtc().add(recordedOffset);
  final end = endUtc.toUtc().add(recordedOffset);
  final suffix = timeZoneSuffix(
    recordedOffset: recordedOffset,
    phoneOffsetAtThatTime: phoneOffsetAtEnd,
  );
  final times =
      '${formatTimeOfDay(start, use24h: use24h)}–'
      '${formatTimeOfDay(end, use24h: use24h)}'
      '${suffix == null ? '' : ' $suffix'}';
  return [formatDayLabel(start, today: today), times, ?source].join(' · ');
}

/// The name for a workout logged on this phone.
String? phoneSourceName(TargetPlatform platform) =>
    platform == TargetPlatform.iOS ? 'iPhone' : 'Phone';

typedef Headline = ({String? value, String? unit, NsMetric metric});

Headline _timeHeadline(Duration elapsed) => (
  value: formatElapsedClock(elapsed.isNegative ? Duration.zero : elapsed),
  unit: null,
  metric: NsMetric.time,
);

/// Strength: loaded volume. Activity with distance: kilometres. Otherwise
/// elapsed time.
Headline sessionHeadline(WorkoutSessionRecord s, LoadUnit unit) {
  final activity = s.activity;
  if (activity == null) {
    var volume = 0;
    for (final set in s.sets) {
      final load = set.loadGrams;
      if (set.kind != WorkoutSetKind.working ||
          set.status != WorkoutSetStatus.completed ||
          set.reps == null ||
          load == null ||
          load <= 0) {
        continue;
      }
      volume += load * set.reps!;
    }
    if (volume > 0) {
      return (
        value: formatLoadAmount(volume, unit),
        unit: unit == LoadUnit.lb ? 'lb' : 'kg',
        metric: NsMetric.training,
      );
    }
  } else if (activity.kind.takesDistance &&
      (activity.distanceMeters ?? 0) > 0) {
    return (
      value: formatDistanceValue(activity.distanceMeters!),
      unit: 'km',
      metric: NsMetric.distance,
    );
  }
  final end = s.completedAtUtc;
  return _timeHeadline(
    end == null ? Duration.zero : end.difference(s.startedAtUtc),
  );
}

Headline outsideHeadline(OutsideWorkout w) {
  final meters = w.distanceMeters;
  if (meters != null && meters > 0) {
    return (
      value: formatDistanceValue(meters.round()),
      unit: 'km',
      metric: NsMetric.distance,
    );
  }
  return _timeHeadline(w.end.difference(w.start));
}

/// The completed working set with the highest load, then more reps, then the
/// lower position. Null when no set has a load above zero.
String? bestSetUuid(Iterable<WorkoutSetRecord> sets) {
  WorkoutSetRecord? best;
  for (final set in sets) {
    final load = set.loadGrams;
    if (set.kind != WorkoutSetKind.working ||
        set.status != WorkoutSetStatus.completed ||
        set.durationSeconds != null ||
        load == null ||
        load <= 0) {
      continue;
    }
    final current = best;
    if (current == null) {
      best = set;
      continue;
    }
    final byLoad = load.compareTo(current.loadGrams!);
    final byReps = (set.reps ?? 0).compareTo(current.reps ?? 0);
    if (byLoad > 0 ||
        (byLoad == 0 && byReps > 0) ||
        (byLoad == 0 && byReps == 0 && set.position < current.position)) {
      best = set;
    }
  }
  return best?.uuid;
}

/// "5:12 /km" becomes ("5:12", "/km"). Null for null.
({String value, String unit})? paceParts(String? formatted) {
  if (formatted == null) return null;
  final space = formatted.indexOf(' ');
  if (space < 0) return (value: formatted, unit: '');
  return (
    value: formatted.substring(0, space),
    unit: formatted.substring(space + 1),
  );
}

IconData activityKindIcon(ActivityKind kind) => switch (kind) {
  ActivityKind.walk => Icons.directions_walk_outlined,
  ActivityKind.run => Icons.directions_run_outlined,
  ActivityKind.cycle => Icons.directions_bike_outlined,
  ActivityKind.hike => Icons.hiking_outlined,
  ActivityKind.swim => Icons.pool_outlined,
  ActivityKind.football => Icons.sports_soccer_outlined,
  ActivityKind.cricket => Icons.sports_cricket_outlined,
  ActivityKind.basketball => Icons.sports_basketball_outlined,
  ActivityKind.tennis || ActivityKind.badminton => Icons.sports_tennis_outlined,
  ActivityKind.otherSport => Icons.sports_outlined,
};

IconData sessionIcon(WorkoutSessionRecord s) => s.activity == null
    ? Icons.fitness_center_outlined
    : activityKindIcon(s.activity!.kind);
