import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';
import 'layout.dart';
import 'metric_colors.dart';
import 'metric_value.dart';

/// A muted label over one medium value. Reads as one phrase.
class NsFact extends StatelessWidget {
  const NsFact({
    required this.label,
    this.value,
    this.unit,
    this.metric,
    this.semanticsLabel,
    super.key,
  });

  final String label;

  /// Null shows the kit's muted "—".
  final String? value;
  final String? unit;
  final NsMetric? metric;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasUnit = unit != null && unit!.isNotEmpty;
    final spoken = value == null
        ? '$label, no data'
        : '$label, $value${hasUnit ? ' $unit' : ''}';
    return Semantics(
      container: true,
      label: semanticsLabel ?? spoken,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.mutedColor,
            ),
          ),
          const SizedBox(height: 2),
          NsMetricValue(
            value,
            unit: unit,
            metric: metric,
            size: NsMetricSize.medium,
          ),
        ],
      ),
    );
  }
}

/// [NsFact]s two to a row; one column at large text.
class NsFactGrid extends StatelessWidget {
  const NsFactGrid({required this.facts, super.key});

  final List<NsFact> facts;

  @override
  Widget build(BuildContext context) => NsResponsiveGrid(
    minItemWidth: 140,
    maxColumns: 2,
    spacing: 10,
    children: facts,
  );
}
