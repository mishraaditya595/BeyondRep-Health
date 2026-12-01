import 'package:flutter/material.dart';

import '../../../core/design/beyondrep_theme.dart';
import '../../../core/design/card_title.dart';
import '../../../core/design/charts/bar_series.dart';
import '../../../core/design/charts/line_chart.dart';
import '../../../core/design/charts/sleep_stages.dart';
import '../../../core/design/metric_colors.dart';
import '../../../core/design/metric_value.dart';
import 'today_health_tiles.dart';

/// One Today health card: title, when, a headline value in its metric colour,
/// a caption and, with data, a tiny picture.
class TodayHealthTile extends StatelessWidget {
  const TodayHealthTile(this.tile, {this.onTap, super.key});

  final TodayTile tile;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.mutedColor;
    final when = tile.when;
    final picture = tile.value == null ? null : tile.picture;
    final spoken = [
      tile.label,
      ?when,
      if (tile.value != null)
        tile.unit == null ? tile.value! : '${tile.value} ${tile.unit}',
      if (tile.caption.isNotEmpty) tile.caption,
    ].join(', ');
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                label: spoken,
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NsCardTitle(
                      tile.label,
                      onTap: tile.route != null ? onTap : null,
                    ),
                    if (when != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        when,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 2),
                    NsMetricValue(
                      tile.value,
                      unit: tile.unit,
                      metric: tile.metric,
                    ),
                    if (tile.caption.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        tile.caption,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (picture != null) ...[
                const SizedBox(height: 8),
                _picture(context, picture),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(BuildContext context, TodayPicture picture) {
    final color = Theme.of(context).metricColor(tile.metric);
    return switch (picture) {
      TodaySleepStages(:final totals) => NsStageBar(
        totals: totals,
        semanticsLabel: 'Sleep stages last night',
      ),
      TodayBars(:final values) => NsBarChart(
        height: 36,
        semanticsLabel: 'Steps, last 7 days',
        bars: [
          for (var i = 0; i < values.length; i++)
            NsBar(
              highlight: i == values.length - 1,
              segments: values[i] == null
                  ? const []
                  : [
                      (
                        value: values[i]!,
                        color: i == values.length - 1
                            ? color
                            : color.withValues(alpha: 0.25),
                      ),
                    ],
            ),
        ],
      ),
      TodayLine(:final values) => NsSparkline(
        values: values,
        color: color,
        semanticsLabel: 'Resting heart rate, last 30 days',
        width: double.infinity,
        height: 30,
      ),
    };
  }
}
