import 'package:flutter/material.dart';

import '../../core/design/action_card.dart';
import '../../core/design/metric_colors.dart';
import '../programs/application/program_providers.dart';
import '../train/routine_cards.dart';
import '../workouts/domain/workout_library_models.dart';

/// Rough length of a plan: each set takes its timed target or 40 s, plus the
/// plan's rest (90 s when none is set), rounded to 5 minutes, at least 5.
int estimatedPlanMinutes(WorkoutPlanRecord plan) {
  var seconds = 0;
  for (final row in plan.exercises) {
    seconds +=
        row.targetSets *
        ((row.targetDurationSeconds ?? 40) + (row.restSeconds ?? 90));
  }
  final rounded = (seconds / 60 / 5).round() * 5;
  return rounded < 5 ? 5 : rounded;
}

/// Today's card for the active program: the Next workout with its Start and
/// a tap to open Train, or a prompt to add a workout to an empty program.
class TodayProgramHero extends StatelessWidget {
  const TodayProgramHero({
    required this.routine,
    required this.exerciseCount,
    required this.onStart,
    required this.onOpenProgram,
    required this.onOpenTrain,
    super.key,
  });

  final ProgramRoutineView routine;

  /// Exercises of the Next workout, counted as Train counts them.
  final int exerciseCount;
  final void Function(String planUuid) onStart;
  final VoidCallback onOpenProgram;
  final VoidCallback onOpenTrain;

  @override
  Widget build(BuildContext context) {
    final name = routine.program.name;
    final next = routine.nextPlan;
    if (next == null) {
      return NsActionCard(
        icon: Icons.add,
        metric: NsMetric.training,
        title: 'Add a workout to $name',
        subtitle: 'Your program has no workouts yet.',
        primary: NsActionCardButton(
          'Add a workout',
          onOpenProgram,
          icon: Icons.add,
          semanticsLabel: 'Add a workout to $name',
        ),
        onTap: onOpenProgram,
      );
    }
    return NsActionCard(
      icon: Icons.fitness_center,
      metric: NsMetric.training,
      tag: 'Next',
      title: next.name,
      subtitle: '$name · ${routineCountLabel(exerciseCount)}',
      primary: NsActionCardButton('Start', () => onStart(next.uuid)),
      onTap: onOpenTrain,
    );
  }
}
