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
    final byDay = (order[a.uuid] ?? 7).compareTo(order[b.uuid] ?? 7);
    return byDay != 0 ? byDay : a.name.compareTo(b.name);
  });
  return choices;
}

/// Program day index of the first day each workout is scheduled on.
Map<String, int> _firstDay(ProgramWeek week) => {
  for (final day in week.program.days.reversed)
    if (day.planUuid != null) day.planUuid!: day.dayIndex,
};

/// Asks which other workout of the program to do today; returns its UUID.
Future<String?> showDifferentWorkoutSheet(
  BuildContext context, {
  required ProgramWeek week,
}) {
  final choices = differentWorkoutChoices(week);
  final weekdays = {
    for (final e in calendarWeek(week.program).reversed)
      if (e.day.planUuid != null) e.day.planUuid!: weekdayNames[e.weekday - 1],
  };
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
                subtitle: _subtitle(plan, weekdays[plan.uuid]),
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
