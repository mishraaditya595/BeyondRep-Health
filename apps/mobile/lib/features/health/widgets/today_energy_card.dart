import 'package:flutter/material.dart';

import '../../../core/design/beyondrep_theme.dart';
import '../../../core/design/card_title.dart';
import '../../../core/design/charts/score_ring.dart';
import '../../../core/design/dot_number.dart';
import '../../../core/design/metric_colors.dart';
import '../domain/energy.dart';
import 'readiness_card.dart' show energyBandMark, readinessBandWords;

/// Today's Energy card: a score ring, the number in the energy colour and
/// the band in words. Low is a quiet tag, never red.
class TodayEnergyCard extends StatelessWidget {
  const TodayEnergyCard({required this.energy, required this.onTap, super.key});

  final Energy energy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final band = energy.band;
    final words = readinessBandWords(band);
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Semantics(
          button: true,
          excludeSemantics: true,
          label: 'Energy ${energy.value} of 100, $words',
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                NsScoreRing(
                  value: energy.value,
                  size: 56,
                  color: theme.metricColor(NsMetric.energy),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NsCardTitle('Energy', onTap: onTap),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          NsDotNumber(
                            '${energy.value}',
                            dotSize: 3.5,
                            color: theme.metricColor(NsMetric.energy),
                          ),
                          energyBandMark(theme, band),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        words,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.mutedColor,
                        ),
                      ),
                    ],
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
