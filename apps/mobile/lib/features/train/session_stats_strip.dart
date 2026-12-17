import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/glass.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/metric_value.dart';
import '../../core/units/load_units.dart';
import '../health/application/body_weight.dart';
import '../progress/domain/workout_history_models.dart';
import '../progress/muscle_map.dart';
import '../workouts/domain/workout_models.dart';
import 'domain/session_stats.dart';

/// Volume, ticked sets and the muscles worked so far, under the logger's app
/// bar (the elapsed time stays in the bar). Computed from the live session.
class SessionStatsStrip extends ConsumerWidget {
  const SessionStatsStrip({required this.session, super.key});

  final WorkoutSessionRecord session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final stats = sessionStats(
      session,
      bodyGrams: ref.watch(bodyWeightGramsProvider).value,
    );
    final lb = session.sets.any(
      (s) => s.loadGrams != null && s.inputUnit == LoadUnit.lb,
    );
    final unit = lb ? LoadUnit.lb : LoadUnit.kg;
    final volume = formatLoadAmount(stats.volumeGrams, unit);
    final unitLabel = lb ? 'lb' : 'kg';
    final sets = '${stats.completedWorkingSets}';
    // At large text the figures would only crowd the numbers.
    final showMap = MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    Widget stat(String label, String value, String? valueUnit) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(color: theme.mutedColor),
        ),
        NsMetricValue(
          value,
          unit: valueUnit,
          metric: NsMetric.training,
          size: NsMetricSize.small,
        ),
      ],
    );
    return Semantics(
      container: true,
      label: 'Volume $volume $unitLabel, Sets $sets',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8), // the list already insets it
        child: NsGlass(
          radius: 16,
          blur: false, // it scrolls with the list: nothing to blur
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(child: stat('Volume', volume, unitLabel)),
              Expanded(child: stat('Sets', sets, null)),
              if (showMap)
                SizedBox(
                  height: 56,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MuscleMap(side: BodySide.front, recovery: stats.muscles),
                      const SizedBox(width: 6),
                      MuscleMap(side: BodySide.back, recovery: stats.muscles),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
