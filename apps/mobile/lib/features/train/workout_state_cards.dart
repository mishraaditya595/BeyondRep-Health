import 'package:flutter/material.dart';

import '../../core/design/action_card.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/page_header.dart';
import '../workouts/domain/workout_models.dart';

/// The open workout, shown on Today and Train: one filled Resume.
class UnfinishedWorkoutCard extends StatelessWidget {
  const UnfinishedWorkoutCard({
    required this.session,
    required this.onResume,
    super.key,
  });

  final WorkoutSessionRecord session;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final activity = session.activity != null;
    final paused = session.status == WorkoutStatus.paused;
    return NsActionCard(
      icon: activity ? Icons.directions_run : Icons.fitness_center,
      metric: NsMetric.training,
      tag: paused ? 'Paused' : 'Unfinished',
      title: session.name,
      subtitle: activity
          ? 'Saved on this device. '
                '${paused ? 'Time is paused.' : 'Time keeps counting.'}'
          : 'Saved on this device. Pick up where you left off.',
      primary: NsActionCardButton('Resume', onResume, icon: Icons.play_arrow),
      onTap: onResume,
    );
  }
}

/// Starting would fail while an unfinished workout can't be recovered.
class WorkoutRecoveryErrorCard extends StatelessWidget {
  const WorkoutRecoveryErrorCard({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => InsightCard(
    icon: Icons.warning_amber_outlined,
    text: const TextSpan(
      text:
          "Couldn't recover your unfinished workout. "
          'No local data was deleted.',
    ),
    actionLabel: 'Try again',
    onAction: onRetry,
  );
}

class ProgramLoadErrorCard extends StatelessWidget {
  const ProgramLoadErrorCard({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => InsightCard(
    icon: Icons.warning_amber_outlined,
    text: const TextSpan(
      text:
          "Couldn't load your program. "
          'Your local workouts were not changed.',
    ),
    actionLabel: 'Try again',
    onAction: onRetry,
  );
}

/// No active program. [onQuick] adds the Quick workout button; Train leaves
/// it out because it shows its own Quick workout card.
class NoProgramCard extends StatelessWidget {
  const NoProgramCard({
    required this.onPick,
    required this.onBuild,
    this.onQuick,
    super.key,
  });

  final VoidCallback onPick;
  final VoidCallback onBuild;
  final VoidCallback? onQuick;

  @override
  Widget build(BuildContext context) => NsActionCard(
    icon: Icons.fitness_center,
    metric: NsMetric.training,
    title: 'Start with a program',
    subtitle: 'A program gives you a workout each time you train.',
    primary: NsActionCardButton(
      'Pick a program',
      onPick,
      icon: Icons.arrow_forward,
      semanticsLabel: 'Pick a program',
    ),
    secondary: [
      NsActionCardButton('Build your own', onBuild),
      if (onQuick != null) NsActionCardButton('Quick workout', onQuick),
    ],
  );
}

/// The active program has no workouts yet.
class EmptyProgramCard extends StatelessWidget {
  const EmptyProgramCard({
    required this.programName,
    required this.onAdd,
    super.key,
  });

  final String programName;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => NsActionCard(
    icon: Icons.add,
    metric: NsMetric.training,
    title: 'Add a workout to $programName',
    subtitle: 'Your program has no workouts yet.',
    primary: NsActionCardButton(
      'Add a workout',
      onAdd,
      icon: Icons.add,
      semanticsLabel: 'Add a workout to $programName',
    ),
    onTap: onAdd,
  );
}
