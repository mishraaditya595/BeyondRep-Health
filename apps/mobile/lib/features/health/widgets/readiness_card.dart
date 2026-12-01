import 'package:flutter/material.dart';

import '../../../core/design/beyondrep_theme.dart';
import '../../../core/design/charts/score_ring.dart';
import '../../../core/design/charts/trend_label.dart';
import '../../../core/design/metric_colors.dart';
import '../../../core/design/metric_value.dart';
import '../../../core/design/page_header.dart';
import '../../../core/design/skeleton.dart';
import '../application/health_overview.dart';
import '../domain/energy.dart';
import '../domain/metric_explanations.dart';
import '../domain/readiness.dart';
import '../domain/trend.dart';
import '../health_format.dart';
import 'energy_text.dart';
import 'health_card_frame.dart';
import 'metric_info_sheet.dart';
import 'metric_unavailable.dart';

/// Ring, score and bar colour for [band]: primary when good, amber when
/// fair, red when low.
Color readinessBandColor(ThemeData theme, ReadinessBand band) {
  final dark = theme.brightness == Brightness.dark;
  return switch (band) {
    ReadinessBand.good => theme.colorScheme.primary,
    ReadinessBand.fair =>
      dark ? BeyondRepPalette.amberDark : BeyondRepPalette.amberLight,
    ReadinessBand.low =>
      dark ? BeyondRepPalette.redDark : BeyondRepPalette.redLight,
  };
}

String readinessBandWords(ReadinessBand band) => switch (band) {
  ReadinessBand.good => 'Good to train',
  ReadinessBand.fair => 'Train as planned, watch effort',
  ReadinessBand.low => 'Take it easier',
};

String energyBandShort(ReadinessBand band) => switch (band) {
  ReadinessBand.good => 'Good',
  ReadinessBand.fair => 'Fair',
  ReadinessBand.low => 'Low',
};

/// The band beside the score: Low is a quiet tag, never red; the others are
/// plain muted words.
Widget energyBandMark(ThemeData theme, ReadinessBand band) =>
    band == ReadinessBand.low
    ? const NsTag('Low', warning: true)
    : Text(
        energyBandShort(band),
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.mutedColor),
      );

String readinessHrvName(bool sdnn) => sdnn ? 'HRV (SDNN)' : 'HRV (RMSSD)';

/// The reasons line under a score, e.g. `HRV (SDNN) above your normal ·
/// slept 7h 12m`; empty when no input has a reason to give.
String readinessReasons(
  HealthOverview overview,
  ReadinessOverview value,
  Readiness readiness,
) {
  final sleep = switch (overview.sleep) {
    SectionData(:final value) => value,
    SectionGap() => null,
  };
  final inputs = {for (final p in readiness.parts) p.input};
  final hrvName = readinessHrvName(value.hrvIsSdnn);
  String vsNormal(TrendResult? t) => switch (t?.direction) {
    TrendDirection.up => 'above',
    TrendDirection.down => 'below',
    _ => 'about',
  };
  final reasons = [
    if (inputs.contains(ReadinessInput.hrv))
      '$hrvName ${vsNormal(value.hrvVsNormal)} your normal',
    if (inputs.contains(ReadinessInput.restingHr))
      'resting HR ${vsNormal(value.restingHrVsNormal)} your normal',
    if (sleep != null) 'slept ${formatDuration(sleep.lastNight.asleep)}',
    if (readiness.loadRatio case final r? when r > 1.3)
      'training load above your usual',
  ].join(' · ');
  return reasons.isEmpty
      ? reasons
      : reasons[0].toUpperCase() + reasons.substring(1);
}

/// One readiness input as the watch shows it: [input] is a `watch_link`
/// contract string, [status] at most 24 code points, [tone] `good`,
/// `neutral` or `caution`.
class ReadinessFactor {
  const ReadinessFactor({
    required this.input,
    required this.status,
    required this.tone,
  });

  final String input;
  final String status;
  final String tone;
}

/// The inputs behind a score with the same trend words as
/// [readinessReasons]: sleep, HRV, resting HR, then training load.
List<ReadinessFactor> readinessFactors(
  HealthOverview overview,
  ReadinessOverview value,
  Readiness readiness,
) {
  final inputs = {for (final p in readiness.parts) p.input};
  ReadinessFactor vsUsual(
    String input,
    TrendResult? t, {
    required TrendDirection better,
  }) {
    final direction = t?.direction;
    return ReadinessFactor(
      input: input,
      status: switch (direction) {
        TrendDirection.up => 'Above usual',
        TrendDirection.down => 'Below usual',
        _ => 'About usual',
      },
      tone: direction == null || direction == TrendDirection.flat
          ? 'neutral'
          : direction == better
          ? 'good'
          : 'caution',
    );
  }

  final sleep = switch (overview.sleep) {
    SectionData(:final value) => value,
    SectionGap() => null,
  };
  final ratio = readiness.loadRatio;
  return [
    if (inputs.contains(ReadinessInput.sleep) && sleep != null)
      ReadinessFactor(
        input: 'sleep',
        status: 'Slept ${formatDuration(sleep.lastNight.asleep)}',
        tone: sleep.lastNight.asleep >= const Duration(hours: 7)
            ? 'good'
            : sleep.lastNight.asleep < const Duration(hours: 6)
            ? 'caution'
            : 'neutral',
      ),
    if (inputs.contains(ReadinessInput.hrv))
      vsUsual('hrv', value.hrvVsNormal, better: TrendDirection.up),
    if (inputs.contains(ReadinessInput.restingHr))
      vsUsual(
        'resting_hr',
        value.restingHrVsNormal,
        better: TrendDirection.down,
      ),
    if (ratio != null)
      ReadinessFactor(
        input: 'training_load',
        status: ratio > 1.3 ? 'Above usual' : 'Normal',
        tone: ratio > 1.3 ? 'caution' : 'neutral',
      ),
  ];
}

/// Energy hero on the Health tab: the score with its change since morning and
/// reasons, or what is missing for one. [overview] is null while loading.
/// [onTap] opens the detail for a score and handles Manage / Try again for a
/// gap.
class ReadinessCard extends StatelessWidget {
  const ReadinessCard({
    required this.overview,
    required this.now,
    this.refreshing = false,
    this.onTap,
    this.onAllowMore,
    super.key,
  });

  final HealthOverview? overview;

  /// The device's local time: energy outlives its waking day only briefly.
  final DateTime now;

  /// A re-read is in flight; shown instead of a score from an earlier day.
  final bool refreshing;
  final VoidCallback? onTap;
  final VoidCallback? onAllowMore;

  @override
  Widget build(BuildContext context) {
    final overview = this.overview;
    if (overview == null) {
      return _loading;
    }
    final platform = overview.platform;
    if (hasStaleEnergy(overview, now)) {
      return refreshing
          ? _loading
          : _frame(
              children: [
                MetricUnavailable(
                  gap: MetricGap.failed,
                  metricName: 'Energy',
                  platform: platform,
                ),
              ],
            );
    }
    return switch (overview.energy) {
      SectionGap(gap: MetricGap.noData) => _notEnough(context, overview, null),
      SectionGap(:final gap) => _frame(
        children: [
          MetricUnavailable(
            gap: gap,
            metricName: 'Energy',
            platform: platform,
            onAction: onAllowMore,
          ),
        ],
      ),
      SectionData(:final value) => switch ((value.energy, value.start.result)) {
        (final energy?, ReadinessReady(:final readiness)) => _ready(
          context,
          overview,
          value,
          energy,
          readiness,
        ),
        (_, ReadinessNotReady(:final daysUntilBaseline?)) => _building(
          context,
          overview,
          value.start,
          daysUntilBaseline,
        ),
        (null, ReadinessReady()) => _resets(context, overview),
        _ => _notEnough(context, overview, value.start),
      },
    };
  }

  static final _loading = Semantics(
    label: 'Loading energy',
    child: const NsSkeletonCard(height: 180),
  );

  Widget _frame({
    required List<Widget> children,
    Widget? info,
    String? semanticsLabel,
    bool tappable = true,
  }) => HealthCardFrame(
    title: 'Energy',
    icon: Icons.bolt_outlined,
    metric: NsMetric.energy,
    onTap: tappable ? onTap : null,
    info: info,
    semanticsLabel: semanticsLabel,
    children: children,
  );

  Widget _ready(
    BuildContext context,
    HealthOverview overview,
    EnergyOverview energyOverview,
    Energy energy,
    Readiness readiness,
  ) {
    final value = energyOverview.start;
    final heart = _heart(overview);
    final sleep = _sleep(overview);
    final inputs = {for (final p in readiness.parts) p.input};
    final sentence = readinessReasons(overview, value, readiness);
    final basedOn = !inputs.contains(ReadinessInput.restingHr)
        ? 'Based on HRV and sleep'
        : !inputs.contains(ReadinessInput.hrv)
        ? 'Based on sleep and resting HR'
        : null;
    final words = readinessBandWords(energy.band);
    final change = energyChangeText(energy);
    final learning = energyLearningText(energyOverview.learning);

    final hrv = value.hasHrv ? heart?.hrv?.value.round() : null;
    final rhr = value.hasRestingHr ? heart?.restingHr?.value.round() : null;
    final tiles = [
      _InputTile(
        label: readinessHrvName(value.hrvIsSdnn),
        value: hrv == null ? null : '$hrv',
        unit: 'ms',
        metric: NsMetric.heart,
        trend: value.hrvVsNormal,
      ),
      _InputTile(
        label: 'Resting HR',
        value: rhr == null ? null : '$rhr',
        unit: 'bpm',
        metric: NsMetric.heart,
        trend: value.restingHrVsNormal,
      ),
      _InputTile(
        label: 'Sleep',
        value: sleep == null ? null : formatDuration(sleep.lastNight.asleep),
        metric: NsMetric.sleep,
        trend: sleep?.vsWeek,
        needsBaseline: false,
      ),
    ];
    final label = [
      'Energy now ${energy.value} of 100, $words.',
      '$change.',
      if (energy.tuned) 'Tuned to your last 90 days.',
      if (sentence.isNotEmpty) '$sentence.',
      if (basedOn != null) '$basedOn.',
      ?learning,
      for (final c in tiles) '${c.spoken}.',
    ].join(' ');

    final theme = Theme.of(context);
    return _frame(
      info: _info(context, overview),
      semanticsLabel: label,
      children: [
        Row(
          children: [
            NsScoreRing(
              value: energy.value,
              size: 88,
              color: theme.metricColor(NsMetric.energy),
              caption: 'Energy',
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      NsMetricValue(
                        '${energy.value}',
                        metric: NsMetric.energy,
                        size: NsMetricSize.large,
                      ),
                      energyBandMark(theme, energy.band),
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
        const SizedBox(height: 10),
        HealthCaption(
          [
            change,
            if (energy.tuned) 'Tuned to your last 90 days.',
            if (sentence.isNotEmpty) sentence,
            ?basedOn,
          ].join('\n'),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, tile) in tiles.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: tile),
            ],
          ],
        ),
        if (learning != null) ...[
          const SizedBox(height: 10),
          HealthCaption(learning),
        ],
      ],
    );
  }

  Widget _building(
    BuildContext context,
    HealthOverview overview,
    ReadinessOverview value,
    int days,
  ) {
    final title = energyBuildingText(days);
    final measures = [
      if (value.hasHrv) readinessHrvName(value.hrvIsSdnn),
      if (value.hasRestingHr) 'resting HR',
    ];
    final body = measures.isEmpty
        ? null
        : 'Building your normal for ${measures.join(' and ')}.';
    final tags = _inputTags(overview, value);
    return _frame(
      tappable: false,
      info: _info(context, overview),
      semanticsLabel: [
        'Energy: $title',
        ?body,
        '${tags.join(', ')}.',
      ].join(' '),
      children: [
        _StateTitle(title),
        if (body != null) ...[const SizedBox(height: 6), HealthCaption(body)],
        const SizedBox(height: 10),
        _Tags(tags),
      ],
    );
  }

  /// No sleep last night or no HRV / resting HR today; [value] is null when
  /// neither sleep nor heart has any data.
  Widget _notEnough(
    BuildContext context,
    HealthOverview overview,
    ReadinessOverview? value,
  ) {
    const title = 'Not enough data for a score';
    final body =
        "Energy needs last night's sleep plus HRV or resting heart rate. "
        'A watch or ring that syncs to '
        '${healthPlatformName(overview.platform)} provides these.';
    final tags = _inputTags(overview, value);
    return _frame(
      tappable: false,
      info: _info(context, overview),
      semanticsLabel: 'Energy: $title. $body ${tags.join(', ')}.',
      children: [
        const _StateTitle(title),
        const SizedBox(height: 6),
        HealthCaption(body),
        const SizedBox(height: 10),
        _Tags(tags),
      ],
    );
  }

  /// The start is scored but the waking day has ended: no energy to show
  /// until the next main sleep.
  Widget _resets(BuildContext context, HealthOverview overview) {
    const title = 'Energy resets after your next sleep';
    const body =
        'Your day started more than 20 hours ago. '
        'Energy starts again from your next main sleep.';
    return _frame(
      tappable: false,
      info: _info(context, overview),
      semanticsLabel: 'Energy: $title. $body',
      children: const [
        _StateTitle(title),
        SizedBox(height: 6),
        HealthCaption(body),
      ],
    );
  }

  Widget _info(BuildContext context, HealthOverview overview) =>
      metricInfoButton(
        context,
        MetricKey.readiness,
        platform: overview.platform,
      );

  /// `Sleep: 7h 12m`, `HRV: none`, `Resting HR: none`.
  List<String> _inputTags(HealthOverview overview, ReadinessOverview? value) {
    final sleep = value != null && value.hasSleep ? _sleep(overview) : null;
    final heart = _heart(overview);
    final hrv = value != null && value.hasHrv ? heart?.hrv : null;
    final rhr = value != null && value.hasRestingHr ? heart?.restingHr : null;
    return [
      'Sleep: ${sleep == null ? 'none' : formatDuration(sleep.lastNight.asleep)}',
      'HRV: ${hrv == null ? 'none' : '${hrv.value.round()} ms'}',
      'Resting HR: ${rhr == null ? 'none' : '${rhr.value.round()} bpm'}',
    ];
  }

  static SleepOverview? _sleep(HealthOverview o) => switch (o.sleep) {
    SectionData(:final value) => value,
    SectionGap() => null,
  };

  static HeartOverview? _heart(HealthOverview o) => switch (o.heart) {
    SectionData(:final value) => value,
    SectionGap() => null,
  };
}

/// One input under the score: name, value or `—`, and its trend words.
class _InputTile extends StatelessWidget {
  const _InputTile({
    required this.label,
    required this.value,
    required this.metric,
    required this.trend,
    this.unit,
    this.needsBaseline = true,
  });

  final String label;
  final String? value;
  final String? unit;
  final NsMetric metric;
  final TrendResult? trend;

  /// HRV and resting HR compare with a 30-day normal; sleep with its week.
  final bool needsBaseline;

  String get _note => value == null
      ? 'None today'
      : trend == null && needsBaseline
      ? 'No normal yet'
      : '';

  String get _words => switch (trend?.tone) {
    TrendTone.better => 'better',
    TrendTone.worse => 'worse',
    _ => 'same',
  };

  String get spoken {
    final v = unit == null ? value : '$value $unit';
    final t = trend;
    if (value == null) return '$label: none today';
    if (t == null) return '$label $v${_note.isEmpty ? '' : ', $_note'}';
    return '$label $v, $_words';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = trend;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.mutedColor.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.mutedColor,
            ),
          ),
          NsMetricValue(
            value,
            unit: unit,
            metric: metric,
            size: NsMetricSize.small,
          ),
          if (value != null && t != null)
            NsTrendLabel(
              direction: nsTrendOf(t).direction,
              tone: nsTrendOf(t).tone,
              text: _words,
            )
          else if (_note.isNotEmpty)
            Text(
              _note,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.mutedColor,
              ),
            ),
        ],
      ),
    );
  }
}

/// Title of a state without a score.
class _StateTitle extends StatelessWidget {
  const _StateTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: theme.colorScheme.onSurface,
      ),
    );
  }
}

class _Tags extends StatelessWidget {
  const _Tags(this.tags);

  final List<String> tags;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [for (final t in tags) NsTag(t)],
  );
}
