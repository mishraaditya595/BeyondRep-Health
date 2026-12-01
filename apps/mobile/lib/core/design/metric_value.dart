import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';
import 'metric_colors.dart';

/// Headline number sizes: 34, 24 and 17 dp.
enum NsMetricSize {
  large(34),
  medium(24),
  small(17);

  const NsMetricSize(this.fontSize);
  final double fontSize;
}

/// One headline number with its unit, in the metric's colour.
///
/// Value and unit are one [Text.rich], so the unit wraps with the text at
/// large text scales. A missing [value] shows a muted "—" and no unit.
class NsMetricValue extends StatelessWidget {
  const NsMetricValue(
    this.value, {
    this.unit,
    this.metric,
    this.size = NsMetricSize.medium,
    this.semanticsLabel,
    super.key,
  });

  /// The formatted number, or null when there is no data.
  final String? value;

  /// Drawn after the value at 0.55 of its size, in the same colour and weight.
  final String? unit;

  /// Null draws the value in ink.
  final NsMetric? metric;
  final NsMetricSize size;

  /// Replaces the spoken text.
  final String? semanticsLabel;

  /// Width of the value and unit on one line, to decide a layout before
  /// building it. A null [value] measures the "—".
  static double widthOf(
    BuildContext context,
    String? value, {
    String? unit,
    NsMetricSize size = NsMetricSize.medium,
  }) {
    final hasUnit = value != null && unit != null && unit.isNotEmpty;
    final painter = TextPainter(
      text: TextSpan(
        children: [
          TextSpan(
            text: value ?? '—',
            style: TextStyle(
              fontSize: size.fontSize,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (hasUnit)
            TextSpan(
              text: ' $unit',
              style: TextStyle(
                fontSize: size.fontSize * 0.55,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fontSize = size.fontSize;
    final value = this.value;
    final unit = this.unit;
    if (value == null) {
      return Semantics(
        label: semanticsLabel ?? 'No data',
        excludeSemantics: true,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '—',
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w700,
                  color: theme.mutedColor,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final color = metric == null
        ? theme.colorScheme.onSurface
        : theme.metricColor(metric!);
    final hasUnit = unit != null && unit.isNotEmpty;
    return Semantics(
      label: semanticsLabel ?? (hasUnit ? '$value $unit' : value),
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: value,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (hasUnit)
              TextSpan(
                text: ' $unit',
                style: TextStyle(
                  fontSize: fontSize * 0.55,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
