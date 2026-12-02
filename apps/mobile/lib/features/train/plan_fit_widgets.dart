import 'package:flutter/material.dart';

import '../../core/design/action_card.dart';
import '../../core/design/metric_colors.dart';
import 'plan_fit.dart';

/// "A and B", "A, B and C"; more than three names the first three and more.
String joinMuscleGroups(Set<String> groups) {
  final sorted = groups.toList()..sort();
  if (sorted.length > 3) return '${sorted.take(3).join(', ')} and more';
  if (sorted.length < 3) return sorted.join(' and ');
  return '${sorted.take(2).join(', ')} and ${sorted.last}';
}

/// Empty when the workout has no mapped muscle group.
String planRecoveryLine(PlanRecovery? recovery) {
  if (recovery == null) return '';
  return recovery.isRecovered
      ? '\nRecovered'
      : '\n${joinMuscleGroups(recovery.recovering)} recovering';
}

/// The "Better fit today" suggestion: the tag, the workout and why, and Start.
class BetterFitCard extends StatelessWidget {
  const BetterFitCard({
    required this.name,
    required this.suggestion,
    required this.onStart,
    this.workoutOpen = false,
    super.key,
  });

  final String name;
  final PlanSuggestion suggestion;
  final VoidCallback onStart;

  /// With a workout open no card offers Start; Resume is the one action.
  final bool workoutOpen;

  @override
  Widget build(BuildContext context) {
    final reason = switch (suggestion) {
      SuggestRecovered(:final restedGroups) =>
        '${joinMuscleGroups(restedGroups)} still recovering · '
            'this workout rests them',
      SuggestLightest() =>
        'Lightest workout with recovered muscles · keep effort around RPE 7',
    };
    return NsActionCard(
      icon: Icons.bolt_outlined,
      metric: NsMetric.training,
      tag: 'Better fit today',
      title: name,
      subtitle: reason,
      primary: workoutOpen
          ? null
          : NsActionCardButton('Start', onStart, filled: false),
    );
  }
}
