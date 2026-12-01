import 'package:flutter/material.dart';

import '../../../core/design/beyondrep_theme.dart';
import '../../../core/design/metric_colors.dart';
import '../../../core/design/charts/bar_series.dart';
import '../../../core/design/metric_value.dart';
import '../application/health_overview.dart';
import '../data/health_reader.dart';
import '../domain/metric_explanations.dart';
import '../health_format.dart';
import 'health_card_frame.dart';
import 'metric_info_sheet.dart';
import 'metric_unavailable.dart';

const _title = 'Activity';
const _icon = Icons.directions_walk;

/// Steps today with the 7-day average and mini bars, and active calories.
class ActivityCard extends StatelessWidget {
  const ActivityCard({
    required this.section,
    required this.platform,
    required this.today,
    this.onTap,
    this.onAllowMore,
    super.key,
  });

  final Section<ActivityOverview> section;
  final HealthPlatformKind platform;

  /// Local date of today; the bars end here.
  final DateTime today;
  final VoidCallback? onTap;
  final VoidCallback? onAllowMore;

  @override
  Widget build(BuildContext context) {
    final section = this.section;
    if (section is SectionGap<ActivityOverview>) {
      return HealthCardFrame(
        title: _title,
        icon: _icon,
        metric: NsMetric.activity,
        onTap: onTap,
        children: [
          MetricUnavailable(
            gap: section.gap,
            metricName: _title,
            platform: platform,
            onAction: onAllowMore,
          ),
        ],
      );
    }
    final value = (section as SectionData<ActivityOverview>).value;
    final theme = Theme.of(context);
    final steps = value.stepsToday;
    final stepsText = steps == null ? null : formatCount(steps);
    final average = value.stepsWeekAverage;
    final stepsGap = value.stepsGap;
    final caption = steps == null
        ? stepsGap == null
              ? 'No steps yet today'
              : 'Steps: ${metricUnavailableText(stepsGap, _title, platform)}'
        : average == null
        ? null
        : 'Average ${formatCount(average)}';
    final energy = value.activeEnergyToday;
    final energyGap = value.energyGap;
    final energyText = energy != null
        ? 'Active calories'
        : energyGap != null
        ? 'Active calories: '
              '${metricUnavailableText(energyGap, _title, platform)}'
        : value.activeEnergyDaily.isEmpty
        ? 'Active calories need a watch'
        : null;
    final week = dailySlots(value.stepsDaily, today, 7);
    final activity = theme.metricColor(NsMetric.activity);
    final label = [
      if (stepsText == null && stepsGap != null)
        'Activity: $caption.'
      else
        'Activity: ${stepsText == null ? 'no steps yet' : '$stepsText steps'} '
            'today${average == null ? '' : ', 7-day average ${formatCount(average)}'}.',
      if (energy != null) '${energy.round()} active kcal.' else ?energyText,
    ].join(' ');
    return HealthCardFrame(
      title: _title,
      icon: _icon,
      metric: NsMetric.activity,
      onTap: onTap,
      semanticsLabel: label,
      bodyInfos: [
        metricInfoButton(
          context,
          MetricKey.steps,
          platform: platform,
          usual: dailyAverageFrom(value.stepsDaily, today),
        ),
        if (energyText != null)
          metricInfoButton(
            context,
            MetricKey.activeCalories,
            platform: platform,
            usual: dailyAverageFrom(value.activeEnergyDaily, today),
          ),
      ],
      children: [
        if (steps != null)
          Text(
            'Today',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.mutedColor,
            ),
          ),
        Row(
          children: [
            Flexible(
              child: HealthValue(
                stepsText,
                unit: 'steps',
                metric: NsMetric.activity,
              ),
            ),
            const HealthInfoAnchor(index: 0),
          ],
        ),
        if (caption != null) HealthCaption(caption),
        const SizedBox(height: 8),
        NsBarChart(
          height: 36,
          semanticsLabel: 'Steps, last 7 days',
          bars: [
            for (var i = 0; i < week.length; i++)
              NsBar(
                highlight: i == week.length - 1,
                segments: week[i] == null
                    ? const []
                    : [
                        (
                          value: week[i]!,
                          color: i == week.length - 1
                              ? activity
                              : activity.withValues(alpha: 0.25),
                        ),
                      ],
              ),
          ],
        ),
        if (energyText != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              if (energy != null) ...[
                Flexible(
                  child: Text(
                    energyText,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.mutedColor,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                NsMetricValue(
                  '${energy.round()}',
                  unit: 'kcal',
                  metric: NsMetric.activity,
                  size: NsMetricSize.small,
                ),
              ] else
                Flexible(child: HealthCaption(energyText)),
              const HealthInfoAnchor(index: 1),
            ],
          ),
        ],
      ],
    );
  }
}
