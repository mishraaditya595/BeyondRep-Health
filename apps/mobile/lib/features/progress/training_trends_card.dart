import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/card_title.dart';
import '../../core/design/charts/bar_series.dart';
import '../../core/design/charts/line_chart.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/page_header.dart';
import '../../core/design/skeleton.dart';
import '../../core/design/tabs.dart';
import '../../core/units/load_units.dart';
import '../health/application/health_summary_controller.dart';
import '../health/application/training_insights.dart';
import '../health/application/trend_health.dart';
import '../health/domain/energy_tuning.dart';
import '../health/health_format.dart';
import '../health/widgets/training_insight_line.dart';
import '../workouts/domain/workout_models.dart';
import 'domain/training_trends.dart';
import 'domain/workout_history_models.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _kgPerLb = 0.45359237;

/// Weekly and monthly trends on Progress: training volume next to morning
/// energy, body weight next to the change in top loads, and the sentences
/// that join them. Health values are read fresh and only joined here, in
/// memory; without a health connection volume and strength still show.
class TrainingTrendsCard extends ConsumerStatefulWidget {
  const TrainingTrendsCard({
    required this.sessions,
    required this.today,
    required this.unit,
    this.bodyGrams,
    super.key,
  });

  final List<WorkoutSessionRecord> sessions;

  /// A UTC date holding the device's local calendar day.
  final DateTime today;
  final LoadUnit unit;
  final int? bodyGrams;

  @override
  ConsumerState<TrainingTrendsCard> createState() => _TrainingTrendsCardState();
}

class _TrainingTrendsCardState extends ConsumerState<TrainingTrendsCard> {
  TrendPeriod _period = TrendPeriod.week;

  String get _noun => _period == TrendPeriod.week ? 'week' : 'month';

  String _label(DateTime start) => _period == TrendPeriod.week
      ? '${start.day}/${start.month}'
      : _months[start.month - 1];

  String _spoken(List<TrendBucket> buckets, String Function(TrendBucket) of) =>
      buckets.map((b) => '${_label(b.start)}: ${of(b)}').join('; ');

  String get _unitLabel => widget.unit == LoadUnit.lb ? 'lb' : 'kg';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.mutedColor;
    final summary = ref.watch(healthSummaryProvider).value;
    final connected = summary is HealthConnected;
    final health = connected ? ref.watch(trendHealthProvider) : null;
    final values = health?.value;
    final buckets = trainingTrends(
      period: _period,
      today: widget.today,
      sessions: widget.sessions,
      morningEnergy: values?.morningEnergy ?? const [],
      weight: values?.weight ?? const [],
      bodyGrams: widget.bodyGrams,
    );
    final span = _period == TrendPeriod.week
        ? 'Last $trendWeeks weeks'
        : 'Last $trendMonths months';
    final insights = ref.watch(trainingInsightsProvider);

    // A section title, with the latest value of its line on the right so
    // the chart reads as a number too, not only a shape.
    Widget label(String text, {String? latest}) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        runSpacing: 2,
        children: [
          Text(
            text,
            style: theme.textTheme.labelMedium?.copyWith(color: muted),
          ),
          if (latest != null) Text(latest, style: theme.textTheme.labelMedium),
        ],
      ),
    );
    T? lastOf<T>(T? Function(TrendBucket) of) {
      for (final b in buckets.reversed) {
        final v = of(b);
        if (v != null) return v;
      }
      return null;
    }

    final currentVolume = buckets.last.volumeGramReps;
    final latestEnergy = lastOf((b) => b.energy);
    final latestWeight = lastOf((b) => _weight(b.weightKg));
    final latestStrength = lastOf((b) => b.strengthPercent);
    Widget caption(String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(color: muted),
      ),
    );

    final healthRows = <Widget>[];
    if (summary is HealthNotConnected) {
      healthRows.add(
        caption(
          'Connect ${healthPlatformName(summary.platform)} on the Health tab '
          'to see morning energy and body weight here.',
        ),
      );
    } else if (connected && health != null && !health.hasValue) {
      // Only before the first values: a refresh keeps the charts as they are.
      healthRows.add(
        health.hasError
            ? caption(
                "Couldn't read your health data for these trends. Pull to "
                'refresh on the Health tab to try again.',
              )
            : const NsSkeletonCard(height: 80),
      );
    }
    final showHealth = connected && values != null;

    // Weekly only: energy goes back 120 days, so a 6 month view has too few
    // scored months for the comparison to hold from one day to the next.
    final volumeEnergy = showHealth && _period == TrendPeriod.week
        ? volumeEnergyInsight(buckets)
        : null;
    final weightStrength = showHealth ? weightStrengthInsight(buckets) : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const NsCardTitle('Trends'),
            const SizedBox(height: 2),
            Text(
              span,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 8),
            NsTabs(
              labels: const ['Weekly', 'Monthly'],
              index: _period.index,
              onChanged: (i) => setState(() => _period = TrendPeriod.values[i]),
            ),
            const SizedBox(height: 16),
            label(
              'Training volume',
              latest: currentVolume == null
                  ? null
                  : 'This $_noun: '
                        '${formatLoadAmount(currentVolume, widget.unit)} '
                        '$_unitLabel',
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                // With large text on a narrow phone a label per bar would be
                // clipped, so the bars take the line charts' start and end.
                final labelStyle = theme.textTheme.labelSmall?.copyWith(
                  color: muted,
                );
                final widest = buckets
                    .map(
                      (b) => (TextPainter(
                        text: TextSpan(
                          text: _label(b.start),
                          style: labelStyle,
                        ),
                        textDirection: TextDirection.ltr,
                        textScaler: MediaQuery.textScalerOf(context),
                        maxLines: 1,
                      )..layout()).width,
                    )
                    .reduce((a, b) => a > b ? a : b);
                final labelsFit =
                    widest <= constraints.maxWidth / buckets.length - 2;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      container: true,
                      child: NsBarChart(
                        bars: [
                          for (final b in buckets)
                            NsBar(
                              segments: [
                                if (b.volumeGramReps != null)
                                  (
                                    value: b.volumeGramReps!.toDouble(),
                                    color: theme.trainingShade(
                                      b.current
                                          ? NsTrainingShade.high
                                          : NsTrainingShade.mid,
                                    ),
                                  ),
                              ],
                            ),
                        ],
                        height: 100,
                        axisLabels: labelsFit
                            ? [for (final b in buckets) _label(b.start)]
                            : const [],
                        semanticsLabel:
                            'Training volume by $_noun: '
                            '${_spoken(buckets, (b) => b.volumeGramReps == null ? 'no loaded sets' : '${formatLoadAmount(b.volumeGramReps!, widget.unit)} $_unitLabel')}',
                      ),
                    ),
                    if (!labelsFit)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                _label(buckets.first.start),
                                style: labelStyle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'This $_noun',
                                style: labelStyle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
            if (showHealth) ...[
              const SizedBox(height: 16),
              label(
                'Morning energy',
                latest: latestEnergy == null
                    ? null
                    : 'Latest ${latestEnergy.round()}',
              ),
              if (buckets.any((b) => b.energy != null))
                Semantics(
                  container: true,
                  child: NsLineChart(
                    values: [for (final b in buckets) b.energy],
                    color: theme.metricColor(NsMetric.energy),
                    dots: true,
                    connectGaps: true,
                    height: 70,
                    startLabel: _label(buckets.first.start),
                    endLabel: 'This $_noun',
                    semanticsLabel:
                        'Morning energy by $_noun: '
                        '${_spoken(buckets, (b) => b.energy == null ? 'no score' : '${b.energy!.round()}')}',
                  ),
                )
              else
                caption(switch (values.energy) {
                  TrendEnergyStatus.read =>
                    'Morning energy shows once a $_noun has '
                        '${_period == TrendPeriod.week ? 3 : 7} mornings '
                        'with a score.',
                  TrendEnergyStatus.notAllowed =>
                    'Morning energy needs sleep and heart data. You can '
                        'allow them from the Health tab.',
                  TrendEnergyStatus.failed =>
                    "Couldn't read the sleep and heart data for morning "
                        'energy. Pull to refresh on the Health tab to try '
                        'again.',
                }),
              if (_period == TrendPeriod.month &&
                  buckets.any((b) => b.energy != null))
                caption(
                  'Morning energy goes back about '
                  '${energyHistoryDays ~/ 30} months.',
                ),
              if (volumeEnergy != null) ...[
                const SizedBox(height: 10),
                _Insight(
                  icon: Icons.bolt_outlined,
                  sentence:
                      'Morning energy averaged '
                      '${volumeEnergy.difference.abs().round()} points '
                      '${volumeEnergy.difference < 0 ? 'lower' : 'higher'} '
                      'in your bigger training ${_noun}s',
                  caption:
                      '${volumeEnergy.biggerPeriods} bigger vs '
                      '${volumeEnergy.smallerPeriods} smaller ${_noun}s, '
                      '${span.toLowerCase()}',
                ),
              ],
            ],
            ...healthRows,
            const SizedBox(height: 16),
            if (showHealth) ...[
              label(
                'Body weight',
                latest: latestWeight == null
                    ? null
                    : 'Latest ${latestWeight.toStringAsFixed(1)} $_unitLabel',
              ),
              if (buckets.any((b) => b.weightKg != null))
                Semantics(
                  container: true,
                  child: NsLineChart(
                    values: [for (final b in buckets) _weight(b.weightKg)],
                    color: theme.metricColor(NsMetric.body),
                    dots: true,
                    connectGaps: true,
                    height: 70,
                    startLabel: _label(buckets.first.start),
                    endLabel: 'This $_noun',
                    semanticsLabel:
                        'Body weight by $_noun: '
                        '${_spoken(buckets, (b) => b.weightKg == null ? 'no weight' : '${_weight(b.weightKg)!.toStringAsFixed(1)} $_unitLabel')}',
                  ),
                )
              else
                caption('No weight logged in this time.'),
              const SizedBox(height: 16),
            ],
            label(
              'Strength change',
              latest: latestStrength == null
                  ? null
                  : 'Latest ${_percent(latestStrength)}',
            ),
            if (buckets.any((b) => b.strengthPercent != null))
              Semantics(
                container: true,
                child: NsLineChart(
                  values: [for (final b in buckets) b.strengthPercent],
                  color: theme.metricColor(NsMetric.training),
                  dots: true,
                  connectGaps: true,
                  height: 70,
                  startLabel: _label(buckets.first.start),
                  endLabel: 'This $_noun',
                  semanticsLabel:
                      'Strength change by $_noun: '
                      '${_spoken(buckets, (b) => b.strengthPercent == null ? 'nothing to compare' : _percent(b.strengthPercent!))}',
                ),
              )
            else
              Semantics(
                label: 'Strength change by $_noun: nothing to compare yet',
                excludeSemantics: true,
                child: caption(
                  'Log an exercise with weight in two different ${_noun}s '
                  'to see its change.',
                ),
              ),
            caption(
              'Top working-set loads against the first $_noun you logged '
              'each exercise in this view',
            ),
            if (weightStrength != null) ...[
              const SizedBox(height: 10),
              _Insight(
                icon: Icons.monitor_weight_outlined,
                sentence:
                    'Since ${_label(weightStrength.from)}, '
                    '${_weightChange(weightStrength.weightChangeKg)} and '
                    '${_loadChange(weightStrength.strengthPercent)}',
                caption: 'Shown side by side; one does not explain the other',
              ),
            ],
            if (insights?.sleep case final sleep?) ...[
              const SizedBox(height: 10),
              TrainingInsightLine.sleep(sleep),
            ],
            if (insights?.restingHr case final hr?) ...[
              const SizedBox(height: 10),
              TrainingInsightLine.restingHr(hr),
            ],
          ],
        ),
      ),
    );
  }

  double? _weight(double? kg) =>
      kg == null ? null : (widget.unit == LoadUnit.lb ? kg / _kgPerLb : kg);

  String _weightChange(double kg) {
    final value = _weight(kg)!;
    if (value.abs() < 0.1) return 'weight stayed about the same';
    return 'weight went ${value > 0 ? 'up' : 'down'} '
        '${value.abs().toStringAsFixed(1)} $_unitLabel';
  }

  String _loadChange(double percent) {
    if (percent.abs() < 0.5) return 'top loads stayed about the same';
    return 'top loads ${percent > 0 ? 'rose' : 'fell'} '
        '${percent.abs().round()}%';
  }
}

String _percent(double v) {
  final r = v.round();
  return r > 0 ? '+$r%' : '$r%';
}

/// A joined sentence and the caption with what it rests on.
class _Insight extends StatelessWidget {
  const _Insight({
    required this.icon,
    required this.sentence,
    required this.caption,
  });

  final IconData icon;
  final String sentence;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).mutedColor;
    return Semantics(
      container: true,
      label: '$sentence. $caption',
      excludeSemantics: true,
      child: InsightCard(
        icon: icon,
        text: TextSpan(
          children: [
            TextSpan(text: sentence),
            TextSpan(
              text: '\n$caption',
              style: TextStyle(color: muted),
            ),
          ],
        ),
      ),
    );
  }
}
