import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';
import 'metric_colors.dart';
import 'metric_value.dart';
import 'page_header.dart';

/// One finished session in a list: icon, name, one value and the day.
class NsSessionRow extends StatelessWidget {
  const NsSessionRow({
    required this.icon,
    required this.metric,
    required this.title,
    required this.trailing,
    required this.onTap,
    this.value,
    this.unit,
    this.subtitle,
    this.tags = const [],
    this.warningTag,
    this.semanticsLabel,
    super.key,
  });

  final IconData icon;
  final NsMetric metric;
  final String title;

  /// Muted, top right (the day).
  final String trailing;
  final String? value;
  final String? unit;
  final String? subtitle;
  final List<String> tags;
  final String? warningTag;
  final VoidCallback onTap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.metricColor(metric);
    final muted = theme.mutedColor;
    final hasUnit = unit != null && unit!.isNotEmpty;
    final spoken = [
      title,
      if (value != null) hasUnit ? '$value $unit' : value!,
      trailing,
      ?subtitle,
      ...tags,
      ?warningTag,
    ].join(', ');
    return Semantics(
      container: true,
      button: true,
      label: semanticsLabel ?? spoken,
      onTap: onTap,
      excludeSemantics: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color.withValues(alpha: 0.16),
                  ),
                  child: Icon(icon, size: 20, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      NsMetricValue(
                        value,
                        unit: unit,
                        metric: metric,
                        size: NsMetricSize.medium,
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      if (tags.isNotEmpty || warningTag != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final tag in tags) NsTag(tag),
                              if (warningTag != null)
                                NsTag(warningTag!, warning: true),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Flexible so a long day label wraps at large text instead of
                // pushing the row past the card.
                Flexible(
                  flex: 2,
                  child: Text(
                    trailing,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
