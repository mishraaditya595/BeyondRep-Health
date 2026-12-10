import 'package:flutter/material.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/card_title.dart';
import '../../core/design/charts/line_chart.dart';
import '../../core/design/fact_grid.dart';
import '../../core/design/layout.dart';
import '../../core/design/metric_colors.dart';
import '../../core/formats.dart';
import '../health/domain/own_workout_health.dart';

/// Whether [health] holds enough heart rate samples to draw a graph: at
/// least two, so a card never shows one reading as a trend.
bool hasHeartRateGraph(OwnWorkoutHealth? health) =>
    health != null &&
    health.samples.length >= 2 &&
    health.minBpm != null &&
    health.averageBpm != null &&
    health.maxBpm != null;

/// "Heart rate" card of one finished workout: the graph of its samples and
/// Low, Avg and High. Values come from the in-memory health read; nothing is
/// stored. Build it only when [hasHeartRateGraph] is true.
class WorkoutHeartRateCard extends StatelessWidget {
  const WorkoutHeartRateCard({
    required this.health,
    required this.ios,
    super.key,
  });

  final OwnWorkoutHealth health;
  final bool ios;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final use24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final low = health.minBpm!;
    final avg = health.averageBpm!;
    final high = health.maxBpm!;
    final samples = health.samples;
    final spoken =
        'Heart rate. Low $low, average $avg, high $high beats per minute.';
    return Card(
      child: Semantics(
        label: spoken,
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const NsCardTitle('Heart rate'),
              const SizedBox(height: 12),
              // The x-axis is by sample index, not time: samples are spaced
              // evenly and the labels name only the first and last time.
              NsLineChart(
                values: [for (final s in samples) s.bpm.toDouble()],
                // A flat muted line at the average is the reference.
                rollingAverage: [for (final _ in samples) avg.toDouble()],
                color: theme.metricColor(NsMetric.heart),
                semanticsLabel: spoken,
                height: 140,
                startLabel: formatTimeOfDay(
                  samples.first.at.toLocal(),
                  use24h: use24h,
                ),
                endLabel: formatTimeOfDay(
                  samples.last.at.toLocal(),
                  use24h: use24h,
                ),
              ),
              const SizedBox(height: 12),
              NsResponsiveGrid(
                minItemWidth: 96,
                spacing: 10,
                children: [
                  NsFact(
                    label: 'Low',
                    value: '$low',
                    unit: 'bpm',
                    metric: NsMetric.heart,
                  ),
                  NsFact(
                    label: 'Avg',
                    value: '$avg',
                    unit: 'bpm',
                    metric: NsMetric.heart,
                  ),
                  NsFact(
                    label: 'High',
                    value: '$high',
                    unit: 'bpm',
                    metric: NsMetric.heart,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                ios ? 'From Apple Health' : 'From Health Connect',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.mutedColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
