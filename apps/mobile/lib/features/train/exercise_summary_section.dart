import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/card_title.dart';
import '../../core/design/charts/line_chart.dart';
import '../../core/design/inputs.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/metric_value.dart';
import '../../core/design/page_header.dart';
import '../../core/date_labels.dart';
import '../../core/units/load_units.dart';
import '../progress/domain/exercise_performance.dart';
import '../progress/exercise_performance_state.dart';
import '../progress/workout_history_state.dart';
import '../workouts/domain/durations.dart';
import '../workouts/domain/set_distance.dart';

enum _Range {
  month('1M', 30),
  quarter('3M', 91),
  half('6M', 182),
  year('1Y', 365),
  all('All', null);

  const _Range(this.label, this.days);
  final String label;
  final int? days;
}

/// Reads one exercise's history and shows [ExercisePerformanceSection] once it
/// is there. [leading] (the muscles) shows in every state, so the page never
/// blocks on the history.
class ExercisePerformanceView extends ConsumerWidget {
  const ExercisePerformanceView({
    required this.exerciseId,
    this.leading,
    super.key,
  });

  final String exerciseId;
  final Widget? leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(exercisePerformanceProvider(exerciseId));
    return async.when(
      data: (performance) => ExercisePerformanceSection(
        performance: performance,
        leading: leading,
      ),
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?leading,
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      ),
      error: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?leading,
          InsightCard(
            icon: Icons.warning_amber_outlined,
            text: const TextSpan(text: "Couldn't load your history."),
            actionLabel: 'Try again',
            onAction: () => ref.invalidate(completedWorkoutHistoryProvider),
          ),
        ],
      ),
    );
  }
}

/// Progress chart, personal records and set records of one exercise. On a
/// wide window the chart and records are the left column and [leading] with
/// the set records the right one.
class ExercisePerformanceSection extends ConsumerStatefulWidget {
  const ExercisePerformanceSection({
    required this.performance,
    this.leading,
    super.key,
  });

  final ExercisePerformance performance;
  final Widget? leading;

  @override
  ConsumerState<ExercisePerformanceSection> createState() =>
      _ExercisePerformanceSectionState();
}

class _ExercisePerformanceSectionState
    extends ConsumerState<ExercisePerformanceSection> {
  _Range _range = _Range.quarter;
  ExerciseMetric _metric = ExerciseMetric.heaviestWeight;
  bool _setRecordsOpen = true;

  ExercisePerformance get _p => widget.performance;

  String get _unit => _p.unit == LoadUnit.lb ? 'lb' : 'kg';

  /// At most one decimal, no trailing zero, thousands separated.
  String _number(double v) {
    var text = v.abs() >= 1000 ? v.round().toString() : v.toStringAsFixed(1);
    if (text.contains('.')) {
      text = text.replaceFirst(RegExp(r'\.?0+$'), '');
    }
    final parts = text.split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return parts.length > 1 ? '$whole.${parts[1]}' : whole;
  }

  String _grams(int grams) => '${_number(_p.toDisplay(grams))} $_unit';

  String _day(DateTime at) => shortDateLabel(at.toLocal());

  String _metricName(ExerciseMetric m) => switch (m) {
    ExerciseMetric.heaviestWeight => 'Heaviest weight',
    ExerciseMetric.oneRepMax => 'One rep max',
    ExerciseMetric.bestSetVolume => 'Best set volume',
  };

  ({String value, String? unit}) _headlineValue(double v) => switch (_p.kind) {
    ExerciseKind.timed => (value: formatDurationSeconds(v.round()), unit: null),
    ExerciseKind.distance => (value: formatSetDistance(v.round()), unit: null),
    ExerciseKind.bodyweight => (value: _number(v), unit: 'reps'),
    ExerciseKind.weighted => (value: _number(v), unit: _unit),
  };

  Widget _card(List<Widget> children) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Widget _row(
    String key,
    String label,
    String value, {
    String? semanticsLabel,
  }) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: semanticsLabel ?? '$label, $value',
      child: Padding(
        key: ValueKey(key),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 8),
            Text(value, style: theme.textTheme.titleSmall),
          ],
        ),
      ),
    );
  }

  Widget _chartBlock() {
    final theme = Theme.of(context);
    final now = ref.watch(progressNowProvider);
    final days = _range.days;
    final metric = _p.kind == ExerciseKind.weighted
        ? _metric
        : ExerciseMetric.heaviestWeight;
    final points = _p.series(
      metric,
      since: days == null ? null : now.subtract(Duration(days: days)),
    );
    final name = switch (_p.kind) {
      ExerciseKind.timed => 'Best time',
      ExerciseKind.distance => 'Best distance',
      ExerciseKind.bodyweight => 'Most reps',
      ExerciseKind.weighted => _metricName(metric),
    };
    final latest = points.isEmpty ? null : points.last;
    final shown = latest == null ? null : _headlineValue(latest.value);
    final first = points.isEmpty ? null : _headlineValue(points.first.value);
    String join(({String value, String? unit}) v) =>
        v.unit == null ? v.value : '${v.value} ${v.unit}';
    final summary = latest == null
        ? '$name: no sessions in this range'
        : points.length == 1
        ? '$name: ${join(shown!)} on ${_day(latest.at)}'
        : '$name: ${join(first!)} on ${_day(points.first.at)} to '
              '${join(shown!)} on ${_day(latest.at)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            NsMetricValue(
              shown?.value,
              unit: shown?.unit,
              metric: NsMetric.training,
              size: NsMetricSize.large,
            ),
            const SizedBox(width: 10),
            if (latest != null)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    _day(latest.at),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.mutedColor,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        NsChoicePills<_Range>(
          options: [for (final r in _Range.values) NsPill(r, r.label)],
          selected: _range,
          onSelected: (r) => setState(() => _range = r),
        ),
        const SizedBox(height: 8),
        if (points.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No sessions in this range.',
              style: TextStyle(color: theme.mutedColor),
            ),
          )
        else
          NsLineChart(
            values: [for (final p in points) p.value],
            semanticsLabel: summary,
            color: theme.metricColor(NsMetric.training),
            dots: true,
            startLabel: _day(points.first.at),
            endLabel: _day(points.last.at),
          ),
        if (_p.kind == ExerciseKind.weighted) ...[
          const SizedBox(height: 8),
          NsChoicePills<ExerciseMetric>(
            options: [
              for (final m in ExerciseMetric.values) NsPill(m, _metricName(m)),
            ],
            selected: _metric,
            onSelected: (m) => setState(() => _metric = m),
          ),
        ],
      ],
    );
  }

  Widget _recordsCard() {
    final rows = <Widget>[];
    switch (_p.kind) {
      case ExerciseKind.weighted:
        final heaviest = _p.heaviestGrams;
        final oneRm = _p.bestOneRepMaxGrams;
        final set = _p.bestSet;
        final session = _p.bestSessionVolumeGrams;
        if (heaviest != null) {
          rows.add(
            _row('record-heaviest', 'Heaviest weight', _grams(heaviest)),
          );
        }
        if (oneRm != null) {
          rows.add(_row('record-1rm', 'Best est. 1RM', _grams(oneRm.round())));
        }
        if (set != null) {
          rows.add(
            _row(
              'record-set-volume',
              'Best set volume',
              '${_grams(set.loadGrams)} × ${set.reps}'
                  '${set.drops == 0 ? '' : ' + ${set.drops} ${set.drops == 1 ? 'drop' : 'drops'}'}',
            ),
          );
        }
        if (session != null) {
          rows.add(
            _row(
              'record-session-volume',
              'Best session volume',
              _grams(session),
            ),
          );
        }
      case ExerciseKind.timed:
        final longest = _p.longestSeconds;
        final total = _p.bestSessionSeconds;
        final heaviest = _p.heaviestGrams;
        if (longest != null) {
          rows.add(
            _row(
              'record-longest',
              'Longest time',
              formatDurationSeconds(longest),
            ),
          );
        }
        if (total != null) {
          rows.add(
            _row(
              'record-session-time',
              'Best session time',
              formatDurationSeconds(total),
            ),
          );
        }
        if (heaviest != null) {
          rows.add(
            _row('record-heaviest', 'Heaviest weight', _grams(heaviest)),
          );
        }
      case ExerciseKind.distance:
        final longest = _p.longestMeters;
        final total = _p.bestSessionMeters;
        final heaviest = _p.heaviestGrams;
        if (longest != null) {
          rows.add(
            _row(
              'record-longest-distance',
              'Longest distance',
              formatSetDistance(longest),
            ),
          );
        }
        if (total != null) {
          rows.add(
            _row(
              'record-session-distance',
              'Best session distance',
              formatSetDistance(total),
            ),
          );
        }
        if (heaviest != null) {
          rows.add(
            _row('record-heaviest', 'Heaviest weight', _grams(heaviest)),
          );
        }
      case ExerciseKind.bodyweight:
        final most = _p.mostReps;
        final inSession = _p.mostRepsInSession;
        if (most != null) {
          rows.add(_row('record-most-reps', 'Most reps', '$most'));
        }
        if (inSession != null) {
          rows.add(
            _row(
              'record-most-reps-session',
              'Most reps in a session',
              '$inSession',
            ),
          );
        }
    }
    return _card([
      const NsCardTitle('Personal records'),
      const SizedBox(height: 8),
      if (rows.isEmpty)
        Text(
          'No working sets yet.',
          style: TextStyle(color: Theme.of(context).mutedColor),
        )
      else
        ...rows,
    ]);
  }

  Widget? _setRecordsCard() {
    final records = _p.setRecords;
    if (records.isEmpty) return null;
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelMedium?.copyWith(
      color: theme.mutedColor,
    );
    return _card([
      Semantics(
        button: true,
        expanded: _setRecordsOpen,
        child: InkWell(
          onTap: () => setState(() => _setRecordsOpen = !_setRecordsOpen),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                const Expanded(child: NsCardTitle('Set records')),
                Icon(
                  _setRecordsOpen ? Icons.expand_less : Icons.expand_more,
                  color: theme.mutedColor,
                ),
              ],
            ),
          ),
        ),
      ),
      if (_setRecordsOpen) ...[
        Row(
          children: [
            Expanded(child: Text('Reps', style: muted)),
            Text('Best', style: muted),
          ],
        ),
        for (final entry in records.entries)
          _row(
            'set-record-${entry.key}',
            '${entry.key}',
            _grams(entry.value),
            semanticsLabel:
                '${entry.key} ${entry.key == 1 ? 'rep' : 'reps'}, '
                '${_grams(entry.value)}',
          ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final leading = widget.leading;
    if (_p.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?leading,
          Text(
            'No sets logged yet.',
            style: TextStyle(color: Theme.of(context).mutedColor),
          ),
        ],
      );
    }
    const gap = SizedBox(height: 16);
    final setRecords = _setRecordsCard();
    // Two columns by the width the section really has (a list's detail pane
    // is narrow in a wide window), not by the window.
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [_chartBlock(), gap, _recordsCard()],
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [?leading, ?setRecords],
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?leading,
            _chartBlock(),
            gap,
            _recordsCard(),
            if (setRecords != null) ...[gap, setRecords],
          ],
        );
      },
    );
  }
}
