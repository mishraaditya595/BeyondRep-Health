import 'package:flutter/material.dart';

import '../../../core/design/charts/sleep_stages.dart';
import '../../../core/design/metric_colors.dart';
import '../application/health_overview.dart';
import '../domain/metric_explanations.dart';
import '../domain/trend.dart';
import '../health_format.dart';
import 'health_card_frame.dart';

/// The tiny picture under a tile's value.
sealed class TodayPicture {
  const TodayPicture();
}

/// The night's stage totals as one stacked bar.
class TodaySleepStages extends TodayPicture {
  const TodaySleepStages(this.totals);
  final Map<NsStage, Duration> totals;
}

/// The last 7 days, oldest first, today last; null where a day has no value.
class TodayBars extends TodayPicture {
  const TodayBars(this.values);
  final List<double?> values;
}

/// 30 daily slots, oldest first; null where a day has no value.
class TodayLine extends TodayPicture {
  const TodayLine(this.values);
  final List<double?> values;
}

/// One tile of the Today health grid. A null [value] shows as a dash.
typedef TodayTile = ({
  String label,
  IconData icon,
  NsMetric metric,
  String? when,
  String? value,
  String? unit,
  String caption,
  MetricGap? gap,
  String? route,
  MetricUsual? usual,
  TodayPicture? picture,
});

TodayTile _gapTile(
  String label,
  IconData icon,
  NsMetric metric,
  MetricGap gap,
  String noData,
) => (
  label: label,
  icon: icon,
  metric: metric,
  when: null,
  value: null,
  unit: null,
  caption: switch (gap) {
    MetricGap.noData => noData,
    MetricGap.needsAccess => 'Allow more data',
    MetricGap.notAllowed => 'Not allowed · Manage',
    MetricGap.failed => "Couldn't read · Try again",
    MetricGap.unsupported => 'Not available on this device',
  },
  gap: gap,
  route: null,
  usual: null,
  picture: null,
);

const _noSleep = 'No sleep recorded last night';
const _noSteps = 'No steps yet today';
const _noRestingHr = 'None in the last 30 days';

DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

TodayTile sleepTile(HealthOverview o, {required bool use24h}) {
  TodayTile gapOf(MetricGap g) =>
      _gapTile('Sleep', Icons.bedtime_outlined, NsMetric.sleep, g, _noSleep);
  return switch (o.sleep) {
    SectionGap(gap: final g) => gapOf(g),
    SectionData(:final value) =>
      value.lastNight.date == _dayOf(o.readAt)
          ? (
              label: 'Sleep',
              icon: Icons.bedtime_outlined,
              metric: NsMetric.sleep,
              when: 'Last night',
              value: formatDuration(value.lastNight.asleep),
              unit: null,
              caption:
                  'Ended ${formatClockTime(value.lastNight.end, use24h: use24h)}',
              gap: null,
              route: '/health/sleep',
              usual: null,
              picture: TodaySleepStages({
                NsStage.deep: value.lastNight.deep,
                NsStage.core: value.lastNight.light,
                NsStage.rem: value.lastNight.rem,
                NsStage.awake: value.lastNight.awake,
              }),
            )
          : gapOf(MetricGap.noData),
  };
}

TodayTile stepsTile(HealthOverview o, {required bool use24h}) {
  TodayTile gap(MetricGap g) =>
      _gapTile('Steps', Icons.directions_walk, NsMetric.activity, g, _noSteps);
  return switch (o.activity) {
    SectionGap(gap: final g) => gap(g),
    SectionData(:final value) when value.stepsToday != null => (
      label: 'Steps',
      icon: Icons.directions_walk,
      metric: NsMetric.activity,
      when: 'Today',
      value: formatCount(value.stepsToday!),
      unit: null,
      caption: 'As of ${formatClockTime(o.readAt, use24h: use24h)}',
      gap: null,
      route: '/health/activity',
      usual: dailyAverageFrom(value.stepsDaily, o.readAt),
      picture: TodayBars([
        ...dailySlots(value.stepsDaily, _dayOf(o.readAt), 7).take(6),
        value.stepsToday!.toDouble(),
      ]),
    ),
    SectionData(value: ActivityOverview(stepsGap: final g?)) => gap(g),
    SectionData() => gap(MetricGap.noData),
  };
}

TodayTile restingHrTile(HealthOverview o) {
  TodayTile gap(MetricGap g) => _gapTile(
    'Resting HR',
    Icons.favorite_outline,
    NsMetric.heart,
    g,
    _noRestingHr,
  );
  return switch (o.heart) {
    SectionGap(gap: final g) => gap(g),
    SectionData(value: HeartOverview(restingHr: final hr?) && final heart) =>
      _restingHrData(o, heart, hr),
    SectionData(value: HeartOverview(restingHrGap: final g?)) => gap(g),
    SectionData() => gap(MetricGap.noData),
  };
}

TodayTile _restingHrData(
  HealthOverview o,
  HeartOverview heart,
  ({DateTime day, double value}) hr,
) {
  final today = _dayOf(o.readAt);
  final isToday = hr.day == today;
  final usual = usualFrom(heart.restingHrDaily, today, reading: hr);
  var caption = '';
  if (usual != null && isToday) {
    final exact = hr.value - (usual.low + usual.high) / 2;
    final diff = exact.round();
    caption = exact.abs() < 1
        ? 'about usual'
        : diff < 0
        ? '${-diff} below usual'
        : '$diff above usual';
  }
  final slots = dailySlots(heart.restingHrDaily, today, 30);
  return (
    label: 'Resting HR',
    icon: Icons.favorite_outline,
    metric: NsMetric.heart,
    when: isToday ? 'Today' : formatHealthDate(hr.day),
    value: '${hr.value.round()}',
    unit: 'bpm',
    caption: caption,
    gap: null,
    route: '/health/heart',
    usual: usual,
    picture: slots.where((v) => v != null).length >= 2
        ? TodayLine(slots)
        : null,
  );
}

TodayTile weightTile(HealthOverview o) {
  TodayTile gap(MetricGap g) => _gapTile(
    'Weight',
    Icons.monitor_weight_outlined,
    NsMetric.body,
    g,
    'No weight in 30 days',
  );
  return switch (o.body) {
    SectionGap(gap: final g) => gap(g),
    SectionData(value: BodyOverview(weight: final weight?) && final body) => (
      label: 'Weight',
      icon: Icons.monitor_weight_outlined,
      metric: NsMetric.body,
      when: weight.day == _dayOf(o.readAt)
          ? 'Today'
          : formatHealthDate(weight.day),
      value: weight.value.toStringAsFixed(1),
      unit: 'kg',
      caption: switch (body.weightVsMonth) {
        final trend? => _sentence(
          formatTrendSpoken(TrendMetric.weight, trend, since: body.weightSince),
        ),
        null => 'No change data yet',
      },
      gap: null,
      route: '/health/body',
      usual: null,
      picture: null,
    ),
    SectionData(value: BodyOverview(weightGap: final g?)) => gap(g),
    SectionData() => gap(MetricGap.noData),
  };
}

String _sentence(String text) {
  // Flat trends read "no change, steady over 30 days"; the caption keeps the
  // second half.
  final shown = text.startsWith('no change, ') ? text.substring(11) : text;
  return shown[0].toUpperCase() + shown.substring(1);
}
