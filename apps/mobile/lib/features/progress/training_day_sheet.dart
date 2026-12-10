import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/section.dart';
import '../../core/design/session_row.dart';
import '../../core/units/load_units.dart';
import '../../core/formats.dart';
import '../health/domain/outside_workouts.dart';
import '../health/health_format.dart';
import '../health/widgets/outside_workout_ui.dart';
import '../watch/domain/watch_platform.dart';
import '../workouts/domain/workout_models.dart';
import 'finished_workout_format.dart';

/// The workouts of one day, BeyondRep and from other apps, by start time. A row
/// closes the sheet and passes its page route to [open].
Future<void> showTrainingDaySheet(
  BuildContext context, {
  required DateTime date,
  required List<WorkoutSessionRecord> sessions,
  required List<OutsideWorkout> outside,
  required LoadUnit unit,
  required void Function(String route) open,
  int? bodyGrams,
}) {
  final use24h = MediaQuery.alwaysUse24HourFormatOf(context);
  final rows =
      <({DateTime start, String route, Widget Function(VoidCallback tap) row})>[
        for (final s in sessions)
          (
            start: s.startedAtUtc,
            route: '/progress/workouts/${s.uuid}',
            row: (tap) {
              final headline = sessionHeadline(s, unit, bodyGrams: bodyGrams);
              return NsSessionRow(
                icon: sessionIcon(s),
                metric: headline.metric,
                title: s.name,
                value: headline.value,
                unit: headline.unit,
                trailing: formatTimeOfDay(
                  s.startedAtUtc.toLocal(),
                  use24h: use24h,
                ),
                tags: [
                  if (s.origin == WorkoutOrigin.watch)
                    watchName(defaultTargetPlatform),
                ],
                onTap: tap,
              );
            },
          ),
        for (final w in outside)
          (
            start: w.start,
            route: '/progress/health-workouts/${w.id}',
            row: (tap) {
              final headline = outsideHeadline(w);
              return NsSessionRow(
                icon: outsideWorkoutIcon(w.kind),
                metric: headline.metric,
                title: outsideWorkoutName(w.kind),
                value: headline.value,
                unit: headline.unit,
                trailing: formatTimeOfDay(w.start.toLocal(), use24h: use24h),
                subtitle: 'From ${w.source}',
                onTap: tap,
              );
            },
          ),
      ]..sort((a, b) => a.start.compareTo(b.start));
  return showNsSheet<void>(
    context,
    heightFactor: 0.6,
    builder: (sheetContext) => ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        24 + MediaQuery.paddingOf(sheetContext).bottom,
      ),
      children: [
        SectionHeading(formatHealthDate(date)),
        for (final r in rows) ...[
          r.row(() {
            Navigator.of(sheetContext).pop();
            open(r.route);
          }),
          const SizedBox(height: 10),
        ],
      ],
    ),
  );
}
