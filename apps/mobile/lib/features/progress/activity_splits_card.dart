import 'package:flutter/material.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/card_title.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/metric_value.dart';
import '../workouts/domain/activity.dart';
import '../workouts/domain/activity_format.dart';
import '../workouts/domain/route_splits.dart';
import 'finished_workout_format.dart';

/// One row per kilometre of a GPS route: the split, then its pace or speed.
class ActivitySplitsCard extends StatelessWidget {
  const ActivitySplitsCard({
    required this.kind,
    required this.splits,
    super.key,
  });

  final ActivityKind kind;
  final List<RouteSplit> splits;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: NsCardTitle('Splits')),
                Text(
                  paceLabel(kind),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.mutedColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final split in splits) _row(theme, split, _pace(split)),
          ],
        ),
      ),
    );
  }

  String? _pace(RouteSplit split) => formatAveragePace(
    kind,
    split.distanceMeters.round(),
    Duration(milliseconds: split.movingMs),
  );

  Widget _row(ThemeData theme, RouteSplit split, String? pace) {
    final name = split.distanceMeters >= 1000
        ? 'Km ${split.number}'
        : '${((split.distanceMeters / 10).floor() / 100).toStringAsFixed(2)} km';
    final parts = paceParts(pace);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          '$name, ${pace == null ? 'no pace' : pace.replaceFirst(' /', ' per ')}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(name, style: theme.textTheme.bodyMedium)),
            NsMetricValue(
              parts?.value,
              unit: parts?.unit,
              metric: NsMetric.distance,
              size: NsMetricSize.small,
            ),
          ],
        ),
      ),
    );
  }
}
