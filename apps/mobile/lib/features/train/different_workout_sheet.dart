import 'package:flutter/material.dart';

import '../../core/date_labels.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/page_header.dart';
import '../programs/application/program_providers.dart';
import '../programs/domain/program_status.dart';
import '../programs/domain/program_schedule.dart';
import '../workouts/domain/workout_library_models.dart';

/// The active program's other live workouts that can be done instead of
/// today's, by first scheduled day then name. Empty unless today is a
/// training day that is not done yet.
List<WorkoutPlanRecord> differentWorkoutChoices(ProgramWeek week) {
  final today = week.todayRow;
  final todayPlan = today?.day.planUuid;
  if (today == null ||
      today.status != ProgramDayStatus.today ||
      todayPlan == null) {
    return const [];
  }
  final choices = [
    for (final p in week.plans.values)
      if (p.uuid != todayPlan && p.archivedAtMs == null) p,
  ];
  final order = _firstDay(week);
  choices.sort((a, b) {
    final byDay = (order[a.uuid]?.dayIndex ?? 7).compareTo(
      order[b.uuid]?.dayIndex ?? 7,
    );
    return byDay != 0
        ? byDay
        : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return choices;
}

/// The first day (in program order) each scheduled workout is on.
Map<String, ({int dayIndex, int weekday})> _firstDay(ProgramWeek week) {
  final first = <String, ({int dayIndex, int weekday})>{};
  for (final e in calendarWeek(week.program)) {
    final uuid = e.day.planUuid;
    if (uuid != null) {
      first.putIfAbsent(
        uuid,
        () => (dayIndex: e.day.dayIndex, weekday: e.weekday),
      );
    }
  }
  return first;
}

/// Asks which other workout of the program to do today; returns its UUID.
Future<String?> showDifferentWorkoutSheet(
  BuildContext context, {
  required ProgramWeek week,
}) {
  final choices = differentWorkoutChoices(week);
  final first = _firstDay(week);
  return showNsSheet<String>(
    context,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          20 + MediaQuery.paddingOf(sheetContext).bottom,
        ),
        children: [
          Text(
            'Do a different workout',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            "It counts as today's workout. Your schedule stays the same.",
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          for (final plan in choices)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: NsListCard(
                icon: Icons.fitness_center,
                title: plan.name,
                subtitle: _subtitle(
                  plan,
                  first[plan.uuid] == null
                      ? null
                      : weekdayNames[first[plan.uuid]!.weekday - 1],
                ),
                onTap: () => Navigator.pop(sheetContext, plan.uuid),
              ),
            ),
        ],
      );
    },
  );
}

String _subtitle(WorkoutPlanRecord plan, String? weekday) {
  final n = plan.exercises.length;
  final count = '$n ${n == 1 ? 'exercise' : 'exercises'}';
  return weekday == null ? count : '$count · $weekday';
}
