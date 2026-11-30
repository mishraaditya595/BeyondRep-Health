import 'package:flutter/material.dart';

import '../../core/design/hero_frame.dart';
import '../programs/application/program_providers.dart';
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

/// Today's hero for the active program: the Next workout with Start, or a
/// prompt to add a workout to an empty program.
class TodayProgramHero extends StatelessWidget {
  const TodayProgramHero({
    required this.routine,
    required this.onStart,
    required this.onOpenProgram,
    super.key,
  });

  final ProgramRoutineView routine;
  final void Function(String planUuid) onStart;
  final VoidCallback onOpenProgram;

  @override
  Widget build(BuildContext context) {
    final name = routine.program.name;
    final next = routine.nextPlan;
    if (next == null) {
      return NsHeroFrame(
        title: 'Add a workout to $name',
        actions: [NsHeroAction('Add a workout', onOpenProgram)],
      );
    }
    return NsHeroFrame(
      title: 'Next: ${next.name}',
      subtitle: name,
      actions: [
        NsHeroAction('Start', () => onStart(next.uuid)),
        NsHeroAction('Open program', onOpenProgram),
      ],
    );
  }
}
