import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/card_title.dart';
import '../../core/design/fact_grid.dart';
import '../../core/design/layout.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/metric_value.dart';
import '../../core/design/page_header.dart';
import '../../core/formats.dart';
import '../health/application/health_overview.dart';
import '../health/application/health_summary_controller.dart';
import '../health/application/workout_heart_rate.dart';
import '../health/domain/health_types.dart';
import '../health/domain/outside_workouts.dart';
import '../health/health_format.dart';
import '../health/widgets/outside_workout_ui.dart';
import 'finished_workout_format.dart';
import 'workout_history_state.dart';

/// Read-only detail of a workout another app saved to the health platform.
/// Looked up in the in-memory overview; never stored.
class OutsideWorkoutDetailPage extends ConsumerWidget {
  const OutsideWorkoutDetailPage({
    required this.workoutId,
    this.embedded = false,
    super.key,
  });

  final String workoutId;

  /// Shown inside Progress's detail pane: no back button.
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(healthOverviewProvider);
    final overview = async.value;
    final owner = ref.watch(healthOwnerIdProvider);
    OutsideWorkout? workout;
    if (overview != null && overview.ownerId == owner) {
      if (overview.workouts case SectionData(:final value)) {
        for (final w in value.outside) {
          if (w.id == workoutId) workout = w;
        }
      }
    }
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: embedded ? null : const NsBackButton(),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: workout == null
              ? (overview == null && async.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : const Center(
                        child: Text('This workout is no longer available.'),
                      ))
              : _Detail(workout: workout, platform: overview!.platform),
        ),
      ),
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.workout, required this.platform});

  final OutsideWorkout workout;
  final HealthPlatformKind platform;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final start = workout.start;
    final end = workout.end;
    final hr = ref
        .watch(workoutAverageHrProvider((start: start, end: end)))
        .value;
    final nowLocal = ref.watch(progressNowProvider).toLocal();
    final today = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
    final headline = outsideHeadline(workout);
    final elapsed = end.difference(start);
    final km = workout.distanceMeters;
    final kcal = workout.activeKcal;
    final ios = platform == HealthPlatformKind.appleHealth;
    final name = outsideWorkoutName(workout.kind);
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, navClearedBottomPadding(context)),
      children: [
        Row(
          children: [
            Icon(
              outsideWorkoutIcon(workout.kind),
              size: 28,
              color: theme.colorScheme.onSurface,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(name, style: theme.textTheme.titleLarge),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        NsMetricValue(
          headline.value,
          unit: headline.unit,
          metric: headline.metric,
          size: NsMetricSize.large,
        ),
        const SizedBox(height: 6),
        Text(
          quietWhenLine(
            startUtc: start,
            endUtc: end,
            recordedOffset: start.toLocal().timeZoneOffset,
            phoneOffsetAtEnd: start.toLocal().timeZoneOffset,
            today: today,
            use24h: MediaQuery.alwaysUse24HourFormatOf(context),
            source: workout.source,
          ),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const NsCardTitle('Workout details'),
                const SizedBox(height: 12),
                NsFactGrid(
                  facts: [
                    NsFact(
                      label: 'Workout time',
                      value: formatElapsedClock(
                        elapsed.isNegative ? Duration.zero : elapsed,
                      ),
                      metric: NsMetric.time,
                    ),
                    if (km != null)
                      NsFact(
                        label: 'Distance',
                        value: formatDistanceValue(km.round()),
                        unit: 'km',
                        metric: NsMetric.distance,
                      ),
                    if (kcal != null)
                      NsFact(
                        label: ios ? 'Active energy' : 'Calories',
                        value: '${kcal.round()}',
                        unit: 'kcal',
                        metric: NsMetric.activity,
                      ),
                    if (hr != null)
                      NsFact(
                        label: 'Avg heart rate',
                        value: '${hr.round()}',
                        unit: 'bpm',
                        metric: NsMetric.heart,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Read from ${healthPlatformName(platform)}. '
                  'Read only and not saved in BeyondRep.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.mutedColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
