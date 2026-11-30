import 'package:flutter/material.dart';

import '../../core/design/beyondrep_theme.dart';
import '../workouts/domain/activity.dart';
import '../workouts/domain/activity_format.dart';
import '../workouts/domain/route_splits.dart';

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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            for (final split in splits) _row(theme, split, _pace(split) ?? '—'),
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

  Widget _row(ThemeData theme, RouteSplit split, String pace) {
    final name = split.distanceMeters >= 1000
        ? 'Km ${split.number}'
        : '${((split.distanceMeters / 10).floor() / 100).toStringAsFixed(2)} km';
    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          '$name, ${pace == '—' ? 'no pace' : pace.replaceFirst(' /', ' per ')}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(child: Text(name, style: theme.textTheme.bodyMedium)),
            Text(
              pace,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: pace == '—' ? theme.mutedColor : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
