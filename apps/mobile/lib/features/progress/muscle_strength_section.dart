import 'package:flutter/material.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/charts/multi_line_chart.dart';
import '../../core/design/inputs.dart';
import '../../core/design/metric_colors.dart';
import '../../core/units/load_units.dart';
import '../workouts/domain/muscles.dart';
import '../workouts/domain/workout_models.dart';
import 'domain/muscle_strength.dart';
import 'domain/workout_history_models.dart';

const _maxLines = 4;
const _maxChips = 7;

/// Monthly strength change per muscle, inside the Trends card. Always the last
/// [strengthMonths] months, whichever Trends tab is open: strength moves too
/// slowly for weeks, and a muscle is rarely trained every week.
class MuscleStrengthSection extends StatefulWidget {
  const MuscleStrengthSection({
    required this.sessions,
    required this.today,
    required this.unit,
    required this.monthLabels,
    this.bodyGrams,
    super.key,
  });

  final List<WorkoutSessionRecord> sessions;

  /// A UTC date holding the device's local calendar day.
  final DateTime today;
  final LoadUnit unit;

  /// One label per month of the window, oldest first.
  final List<String> monthLabels;
  final int? bodyGrams;

  @override
  State<MuscleStrengthSection> createState() => _MuscleStrengthSectionState();
}

class _MuscleStrengthSectionState extends State<MuscleStrengthSection> {
  /// Muscles the person picked, oldest pick first; null until they pick.
  List<String>? _picked;

  String get _unitLabel => widget.unit == LoadUnit.lb ? 'lb' : 'kg';

  String _load(int grams) =>
      '${formatLoadAmount(grams, widget.unit)} $_unitLabel';

  void _toggle(String muscle, List<String> shown) {
    final next = [...shown];
    if (!next.remove(muscle)) {
      next.add(muscle);
      if (next.length > _maxLines) next.removeAt(0);
    }
    setState(() => _picked = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.mutedColor;
    final all = muscleStrength(
      today: widget.today,
      sessions: widget.sessions,
      bodyGrams: widget.bodyGrams,
    );
    final byName = {for (final m in all) m.muscle: m};
    final eligible = [
      for (final m in all)
        if (m.hasTrend) m,
    ]..sort((a, b) => b.entries.compareTo(a.entries));
    final shown = [
      for (final name
          in _picked ?? [for (final m in eligible.take(_maxLines)) m.muscle])
        if (byName[name]!.hasTrend) name,
    ];
    final chips = [
      ...eligible.take(_maxChips).map((m) => m.muscle),
      for (final name in shown)
        if (!eligible.take(_maxChips).any((m) => m.muscle == name)) name,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 2,
          children: [
            Text(
              'Strength change',
              style: theme.textTheme.labelMedium?.copyWith(color: muted),
            ),
            Text(
              'Monthly · last $strengthMonths months',
              style: theme.textTheme.labelMedium,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (eligible.isEmpty)
          Text(
            'Not enough strength data yet. Log a muscle’s exercises with '
            'weight in 2 different months to see its change.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          )
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final name in chips)
                NsChip(
                  label: muscleDisplayName(name),
                  selected: shown.contains(name),
                  onSelected: (_) => _toggle(name, shown),
                ),
            ],
          ),
          const SizedBox(height: 10),
          NsMultiSelectField<String>(
            label: 'All ${muscleDisplayOrder.length} muscles',
            maxSelected: _maxLines,
            options: [
              for (final name in muscleDisplayOrder)
                NsOption(
                  name,
                  byName[name]!.hasTrend
                      ? '${muscleDisplayName(name)}  ${_percent(byName[name]!.latestPercent!)}'
                      : '${muscleDisplayName(name)}  · not enough data',
                ),
            ],
            selected: shown,
            disabled: {
              for (final m in all)
                if (!m.hasTrend) m.muscle,
            },
            // The sheet reports body order; keep the pick order so the oldest line
            // is the one a fifth pick replaces, and colours stay put.
            onChanged: (value) => setState(
              () => _picked = [
                for (final name in shown)
                  if (value.contains(name)) name,
                for (final name in value)
                  if (!shown.contains(name)) name,
              ],
            ),
          ),
          const SizedBox(height: 12),
          NsMultiLineChart(
            series: [
              for (final (i, name) in shown.indexed)
                NsLineSeries(
                  color: theme.seriesColor(i),
                  values: byName[name]!.percent,
                ),
            ],
            labels: widget.monthLabels,
            semanticsLabel: [
              'Strength change by month',
              for (final name in shown)
                '${muscleDisplayName(name)}: ${[for (final (i, p) in byName[name]!.percent.indexed) '${widget.monthLabels[i]} ${p == null ? 'no workout' : _percent(p)}'].join(', ')}',
            ].join('. '),
          ),
          for (final (i, name) in shown.indexed) ...[
            const SizedBox(height: 12),
            _muscleBlock(theme, byName[name]!, theme.seriesColor(i)),
          ],
        ],
        const SizedBox(height: 6),
        Text(
          'Best working-set load each month against your first month. A dotted '
          'line means no workout for that muscle in the month between. An '
          'exercise counts for its main muscles. Logged loads, not an '
          'estimated 1-rep maximum.',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }

  Widget _muscleBlock(ThemeData theme, MuscleStrength m, Color color) {
    final muted = theme.mutedColor;
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  muscleDisplayName(m.muscle),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Text(
                _percent(m.latestPercent!),
                // Green only for a gain; a drop is plain text, not an alarm.
                style: theme.textTheme.titleSmall?.copyWith(
                  color: m.latestPercent!.round() > 0
                      ? theme.metricColor(NsMetric.activity)
                      : null,
                ),
              ),
            ],
          ),
          for (final e in m.exercises)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 2,
                children: [
                  Text(
                    e.name,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  Text(
                    e.percent == null
                        ? 'logged in 1 month only'
                        : '${_load(e.firstGrams)} → ${_load(e.latestGrams)}  ${_percent(e.percent!)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _percent(double v) {
  final r = v.round();
  return r > 0 ? '+$r%' : '$r%';
}
