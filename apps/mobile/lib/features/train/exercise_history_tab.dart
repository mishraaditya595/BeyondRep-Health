import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/card_title.dart';
import '../../core/design/page_header.dart';
import '../../core/formats.dart';
import '../../core/units/load_units.dart';
import '../progress/domain/exercise_performance.dart';
import '../progress/domain/workout_history_models.dart';
import '../progress/exercise_performance_state.dart';
import '../progress/workout_history_state.dart';
import '../workouts/domain/exercise_measure.dart';
import '../workouts/domain/workout_models.dart';

/// Past sessions of one exercise, read from the completed-workout history. Its
/// loading and failure states never block the page.
class ExerciseHistoryView extends ConsumerWidget {
  const ExerciseHistoryView({
    required this.exerciseId,
    this.nonTraining = false,
    super.key,
  });

  final String exerciseId;

  /// A warm-up or stretch: its sets are numbered, never "Warm-up".
  final bool nonTraining;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(exercisePerformanceProvider(exerciseId));
    return async.when(
      data: (performance) => ExerciseHistoryTab(
        performance: performance,
        nonTraining: nonTraining,
      ),
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => InsightCard(
        icon: Icons.warning_amber_outlined,
        text: const TextSpan(text: "Couldn't load your history."),
        actionLabel: 'Try again',
        onAction: () => ref.invalidate(completedWorkoutHistoryProvider),
      ),
    );
  }
}

/// One card per past session, newest first: its name, when it happened and
/// the sets of this exercise. Warm-ups are labelled, drops sit under their
/// set, and a tap opens the whole workout.
class ExerciseHistoryTab extends ConsumerWidget {
  const ExerciseHistoryTab({
    required this.performance,
    this.nonTraining = false,
    super.key,
  });

  final ExercisePerformance performance;

  /// A warm-up or stretch: timed sets numbered, never "Warm-up".
  final bool nonTraining;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    if (performance.isEmpty) {
      return Text(
        'No sets logged yet.',
        style: TextStyle(color: theme.mutedColor),
      );
    }
    final today = ref.watch(progressNowProvider).toLocal();
    final use24h = MediaQuery.alwaysUse24HourFormatOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in performance.sessions) ...[
          _SessionCard(
            entry: entry,
            nonTraining: nonTraining,
            when:
                '${formatDayLabel(_recorded(entry), today: today)} · '
                '${formatTimeOfDay(_recorded(entry), use24h: use24h)}',
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  /// The wall-clock time the workout was logged in, not the phone's today.
  static DateTime _recorded(ExerciseSessionEntry entry) => entry.completedAtUtc
      .toUtc()
      .add(Duration(minutes: entry.originalOffsetMinutes));
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.entry,
    required this.when,
    required this.nonTraining,
  });

  final ExerciseSessionEntry entry;
  final String when;
  final bool nonTraining;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => context.push('/progress/workouts/${entry.sessionUuid}'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NsCardTitle(entry.sessionName, onTap: () {}),
                Text(when, style: muted),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SizedBox(width: 64, child: Text('Set', style: muted)),
                    Expanded(
                      child: Text(
                        nonTraining
                            ? 'Time'
                            : switch (measureForMode(null, sets: entry.sets)) {
                                ExerciseMeasure.reps => 'Weight & reps',
                                ExerciseMeasure.seconds => 'Time',
                                ExerciseMeasure.metres => 'Distance',
                              },
                        style: muted,
                      ),
                    ),
                  ],
                ),
                for (final set in entry.sets)
                  _SetRow(set: set, nonTraining: nonTraining),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow({required this.set, required this.nonTraining});

  final WorkoutSetRecord set;
  final bool nonTraining;

  String _load(int grams) => formatLoadAmount(grams, set.inputUnit);

  String get _unit => set.inputUnit == LoadUnit.lb ? 'lb' : 'kg';

  String get _value {
    final measured = formatTimedOrDistanceSet(set);
    if (measured != null) return measured;
    final load = set.loadGrams;
    final reps = set.reps ?? 0;
    if (load == null || load == 0) return '$reps reps';
    return '${_load(load)} $_unit × $reps';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor);
    final warmup = set.kind == WorkoutSetKind.warmup && !nonTraining;
    final drops = set.drops
        .map((d) => 'drop ${_load(d.loadGrams)} $_unit × ${d.reps}')
        .join(', ');
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [
        warmup ? 'Warm-up' : 'Set ${set.position + 1}',
        _value,
        if (drops.isNotEmpty) drops,
      ].join(', '),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 64,
                  child: warmup
                      ? Text('Warm-up', style: muted)
                      : Text(
                          '${set.position + 1}',
                          style: theme.textTheme.bodyMedium,
                        ),
                ),
                Expanded(child: Text(_value)),
              ],
            ),
            if (set.drops.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 64, top: 2),
                child: Text(
                  '↓ ${set.drops.map((d) => '${_load(d.loadGrams)} × ${d.reps}').join(', ')}',
                  style: muted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
