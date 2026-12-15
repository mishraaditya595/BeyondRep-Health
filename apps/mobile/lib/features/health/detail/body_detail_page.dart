import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/charts/line_chart.dart';
import '../../../core/design/metric_colors.dart';
import '../../../core/design/metric_value.dart';
import '../../../core/units/load_units.dart';
import '../../../core/units/weight_unit_setting.dart';
import '../application/body_weight_unit.dart';
import '../application/health_details.dart';
import '../application/health_overview.dart';
import '../domain/metric_explanations.dart';
import '../domain/series_stats.dart';
import '../domain/trend.dart';
import '../domain/daily_series.dart';
import '../health_format.dart';
import '../widgets/detail_layout.dart';
import '../widgets/health_card_frame.dart';
import '../widgets/log_weight_sheet.dart';
import '../widgets/metric_info_sheet.dart';

/// Signed [label] per week; neutral, as goals differ.
({String value, String unit}) _rateParts(double perWeek, String label) {
  final amount = perWeek.abs().toStringAsFixed(1);
  final unit = '$label a week';
  if (amount == '0.0') return (value: '0.0', unit: unit);
  return (value: '${perWeek < 0 ? '−' : '+'}$amount', unit: unit);
}

String _rate(double perWeek, String label) {
  final parts = _rateParts(perWeek, label);
  return '${parts.value} ${parts.unit}';
}

/// Weight, its average weekly change, body fat and lean mass over 7 or 30
/// days, read fresh and held in memory only.
class BodyDetailPage extends ConsumerStatefulWidget {
  const BodyDetailPage({super.key});

  @override
  ConsumerState<BodyDetailPage> createState() => _BodyDetailPageState();
}

class _BodyDetailPageState extends ConsumerState<BodyDetailPage> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    return HealthDetailScaffold(
      title: 'Body',
      icon: Icons.monitor_weight_outlined,
      chips: DetailRangeChips(
        options: detailRanges,
        selected: _days,
        onSelected: (days) => setState(() => _days = days),
      ),
      builder: (overview) => switch (overview.body) {
        SectionGap(:final gap) => DetailPanel(
          children: [
            DetailUnavailable(
              gap: gap,
              metricName: 'Body',
              platform: overview.platform,
              onRetry: () =>
                  ref.read(healthOverviewProvider.notifier).refresh(),
            ),
            const _LogWeightButton(),
          ],
        ),
        SectionData(:final value) => _BodyView(
          overview: overview,
          body: bodyIn(value, ref.watch(weightUnitProvider)),
          weightUnit: ref.watch(weightUnitProvider),
          days: _days,
          onRetry: () => ref.read(healthOverviewProvider.notifier).refresh(),
        ),
      },
    );
  }
}

class _LogWeightButton extends ConsumerWidget {
  const _LogWeightButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      onPressed: () => showLogWeightSheet(context, ref),
      icon: const Icon(Icons.add),
      label: const Text('Log weight'),
    ),
  );
}

class _BodyView extends ConsumerWidget {
  const _BodyView({
    required this.overview,
    required this.body,
    required this.weightUnit,
    required this.days,
    required this.onRetry,
  });

  final HealthOverview overview;

  /// Weights already in [weightUnit] (ADR-0028).
  final BodyOverview body;
  final LoadUnit weightUnit;
  final int days;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leanAsync = ref.watch(leanMassProvider);
    // While a reload (e.g. after an account switch) runs, the previous value
    // is not shown.
    final lean = leanAsync.isLoading ? null : leanAsync.value;
    final fat = body.bodyFat;
    final tiles = [
      if (fat != null)
        DetailStat(
          'Body fat',
          fat.value.toStringAsFixed(1),
          unit: '%',
          caption: formatHealthDate(fat.day),
          info: metricInfoButton(
            context,
            MetricKey.bodyFat,
            platform: overview.platform,
          ),
          metric: NsMetric.body,
        )
      else if (body.bodyFatGap case final gap?)
        DetailUnavailableTile(
          label: 'Body fat',
          gap: gap,
          metricName: 'body fat',
          platform: overview.platform,
          onRetry: onRetry,
        ),
      if (lean != null)
        DetailStat(
          'Lean mass',
          weightIn(lean.value, weightUnit).toStringAsFixed(1),
          unit: weightUnitLabel(weightUnit),
          caption: formatHealthDate(lean.day),
          metric: NsMetric.body,
        ),
    ];
    return DetailPanels(
      children: [
        _weight(context),
        if (tiles.isNotEmpty) DetailPanel(children: [DetailPairs(tiles)]),
      ],
    );
  }

  Widget _weight(BuildContext context) {
    final unit = weightUnitLabel(weightUnit);
    final today = dayOf(overview.readAt);
    final first = DateTime(today.year, today.month, today.day - (days - 1));
    final range = '${formatHealthDate(first)} – ${formatHealthDate(today)}';
    final latest = body.weight;
    final trend = body.weightVsMonth;
    final inRange = [
      for (final d in body.weightDaily)
        if (!d.day.isBefore(first)) d,
    ];
    final rate = weeklyChange(inRange);
    final parts = rate == null ? null : _rateParts(rate, unit);
    final latestText = latest?.value.toStringAsFixed(1);
    if (latest == null && body.weightGap != null) {
      return DetailGapPanel(
        title: 'Weight',
        gap: body.weightGap!,
        metricName: 'weight',
        platform: overview.platform,
        onRetry: onRetry,
        footer: const _LogWeightButton(),
      );
    }
    return DetailPanel(
      title: 'Weight',
      trailing: range,
      info: metricInfoButton(
        context,
        MetricKey.weight,
        platform: overview.platform,
        usual: usualFrom(body.weightDaily, today, reading: latest),
        unit: unit,
      ),
      children: [
        DetailHeadline(
          latestText,
          label: latest == null
              ? null
              : 'Weighed ${formatHealthDate(latest.day)}',
          unit: unit,
          metric: NsMetric.body,
          size: NsMetricSize.large,
          trend: trend == null
              ? null
              : healthTrendLabel(
                  TrendMetric.weight,
                  trend,
                  since: body.weightSince,
                  weightUnit: weightUnit,
                ),
        ),
        if (latest == null) const HealthCaption('No weight in 30 days'),
        if (inRange.isEmpty)
          HealthCaption('No weigh-ins in these $days days.')
        else ...[
          const SizedBox(height: 10),
          NsLineChart(
            color: Theme.of(context).metricColor(NsMetric.body),
            values: dailySlots(body.weightDaily, today, days),
            connectGaps: true,
            startLabel: formatHealthDate(first),
            endLabel: 'Today',
            semanticsLabel:
                'Weight, $range: ${inRange.length} weigh-ins. '
                'Latest $latestText $unit on ${formatHealthDate(latest!.day)}. '
                '${rate == null ? '' : 'Average weekly change ${_rate(rate, unit)}.'}',
          ),
        ],
        const SizedBox(height: 10),
        DetailPairs([
          DetailStat(
            'Average weekly change',
            parts?.value,
            unit: parts?.unit,
            metric: NsMetric.body,
          ),
        ]),
        if (rate == null)
          HealthCaption('Needs 4 weigh-ins in these $days days.'),
        const _LogWeightButton(),
      ],
    );
  }
}
