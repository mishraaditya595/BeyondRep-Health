import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/design/page_header.dart';
import '../../core/design/dialogs.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/card_title.dart';
import '../../core/design/fact_grid.dart';
import '../../core/design/layout.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/metric_value.dart';
import '../../core/formats.dart';
import '../../core/design/section.dart';
import '../../core/design/beyondrep_theme.dart';
import '../train/exercise_name_link.dart';
import '../train/train_library_state.dart';
import '../watch/domain/watch_platform.dart';
import '../health/application/body_weight.dart';
import '../health/application/own_workout_health.dart';
import '../health/application/workout_health_export_controller.dart';
import '../health/data/health_workout_writer.dart';
import 'activity_route_map.dart';
import 'edit_reflection_sheet.dart';
import 'activity_route_state.dart';
import 'activity_splits_card.dart';
import 'finished_workout_format.dart';
import 'muscle_map.dart';
import 'muscle_recovery.dart';
import 'workout_heart_rate_card.dart';
import '../../core/units/load_units.dart';
import '../workouts/data/objectbox_workout_outbox.dart';
import '../sync/workout_upload_coordinator.dart';
import '../workouts/domain/activity_format.dart';
import '../workouts/domain/durations.dart';
import '../workouts/domain/non_training.dart';
import '../workouts/domain/activity.dart';
import '../workouts/domain/workout_library_models.dart';
import '../workouts/domain/workout_models.dart';
import 'domain/set_pr_badges.dart';
import 'domain/workout_history_models.dart';
import 'workout_history_state.dart';

class WorkoutHistoryDetailPage extends ConsumerWidget {
  const WorkoutHistoryDetailPage({
    required this.sessionUuid,
    this.embedded = false,
    super.key,
  });
  final String sessionUuid;

  /// Shown inside Progress's detail pane: no back button.
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(completedWorkoutHistoryProvider);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: embedded ? null : const NsBackButton(),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: state.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: InsightCard(
                  icon: Icons.error_outline,
                  text: const TextSpan(
                    text:
                        "Couldn't load this workout. "
                        'Your workout was not changed.',
                  ),
                  actionLabel: 'Try again',
                  onAction: () =>
                      ref.invalidate(completedWorkoutHistoryProvider),
                ),
              ),
            ),
            data: (history) {
              WorkoutSessionRecord? chosen;
              for (final session in history.sessions) {
                if (session.uuid == sessionUuid) {
                  chosen = session;
                  break;
                }
              }
              if (chosen == null) {
                return const Center(
                  child: Text('This completed workout is unavailable.'),
                );
              }
              return _detail(
                context,
                history,
                chosen,
                ref.watch(workoutSyncFlagsProvider)[chosen.uuid],
                ref,
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _detail(
    BuildContext context,
    WorkoutHistorySnapshot history,
    WorkoutSessionRecord session,
    WorkoutSyncFlag? syncFlag,
    WidgetRef ref,
  ) {
    final finished = session.completedAtUtc!;
    final sets = session.sets
        .where((s) => s.status == WorkoutSetStatus.completed)
        .toList();
    final theme = Theme.of(context);
    final summary = calculateWorkoutHistory([
      session,
    ], bodyGrams: ref.watch(bodyWeightGramsProvider).value);
    final elapsed = finished.difference(session.startedAtUtc);
    final nowLocal = ref.watch(progressNowProvider).toLocal();
    final today = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
    final use24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final lb = sets.any(
      (s) => s.loadGrams != null && s.inputUnit == LoadUnit.lb,
    );
    final unit = lb ? LoadUnit.lb : LoadUnit.kg;
    // Stored definitions decide what is a warm-up or stretch; without one
    // (restored or watch-imported workouts) the logged shape does.
    final nonTraining = nonTrainingByDefinitionOf(
      ref.watch(trainLibraryProvider).asData?.value.exercises ?? const [],
    );
    final volume = summary.loadedWorkingSets == 0
        ? null
        : formatLoadAmount(summary.loadedVolumeGramReps, unit);
    final activity = session.activity;
    final headline = sessionHeadline(
      session,
      unit,
      bodyGrams: ref.watch(bodyWeightGramsProvider).value,
    );
    final writer = ref.watch(healthWorkoutWriterProvider);
    // iOS: any workout with a receipt holds an HKWorkout the watch saved:
    // its own, or the one it saved while following this phone workout.
    // Android: only a watch workout has heart rate and calories in Health
    // Connect; a phone workout's entry has none and an overlapping watch
    // workout's values must not show on it.
    final health = !writer.isIos && session.origin != WorkoutOrigin.watch
        ? null
        : ref
              .watch(
                ownWorkoutHealthProvider((
                  workoutUuid: session.uuid,
                  start: session.startedAtUtc,
                  end: finished,
                )),
              )
              .value;
    final kcal = health?.activeKcal;
    // Computed once for the card and its visibility; none for an activity.
    final muscles = activity == null
        ? MuscleRecovery.fromWorkouts([session], finished)
        : null;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, navClearedBottomPadding(context)),
      children: [
        Row(
          children: [
            if (activity != null) ...[
              Icon(
                activityKindIcon(activity.kind),
                size: 28,
                color: theme.colorScheme.onSurface,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Semantics(
                header: true,
                child: Text(session.name, style: theme.textTheme.titleLarge),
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
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              quietWhenLine(
                startUtc: session.startedAtUtc,
                endUtc: finished,
                recordedOffset: Duration(
                  minutes: session.originalOffsetMinutes,
                ),
                phoneOffsetAtEnd: finished.toLocal().timeZoneOffset,
                today: today,
                use24h: use24h,
                source: session.origin == WorkoutOrigin.watch
                    ? null
                    : phoneSourceName(defaultTargetPlatform),
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.mutedColor,
              ),
            ),
            if (session.origin == WorkoutOrigin.watch)
              NsTag(watchName(defaultTargetPlatform)),
            if (syncFlag != null) NsTag(syncFlag.label, warning: true),
          ],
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
                if (activity != null)
                  NsFactGrid(
                    facts: [
                      NsFact(
                        label: 'Workout time',
                        value: formatElapsedClock(
                          elapsed.isNegative ? Duration.zero : elapsed,
                        ),
                        metric: NsMetric.time,
                      ),
                      ..._activityFacts(activity),
                    ],
                  )
                else
                  NsResponsiveGrid(
                    minItemWidth: 96,
                    spacing: 10,
                    children: [
                      NsFact(
                        label: 'Volume',
                        value: volume,
                        unit: volume == null ? null : (lb ? 'lb' : 'kg'),
                        metric: NsMetric.training,
                      ),
                      NsFact(
                        label: 'Working sets',
                        value: '${countWorkingSets(session)}',
                        metric: NsMetric.training,
                      ),
                      NsFact(
                        label: 'Exercises',
                        value: '${session.exercises.length}',
                      ),
                    ],
                  ),
                if (activity == null) ...[
                  const SizedBox(height: 12),
                  NsFact(
                    label: 'Workout time',
                    value: formatElapsedClock(
                      elapsed.isNegative ? Duration.zero : elapsed,
                    ),
                    metric: NsMetric.time,
                  ),
                ],
                if (kcal != null) ...[
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  _energyRow(theme, writer.isIos, kcal),
                  const SizedBox(height: 12),
                  Text(
                    writer.isIos ? 'From Apple Health' : 'From Health Connect',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.mutedColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (session.activity != null &&
            !session.activity!.indoor &&
            session.activity!.kind.hasRoute)
          ..._routeSection(
            context,
            ref,
            session.uuid,
            session.name,
            session.activity!,
          ),
        if (muscles != null && muscles.groups.isNotEmpty) ...[
          const SizedBox(height: 10),
          WorkoutMusclesCard(muscles),
        ],
        if (hasHeartRateGraph(health)) ...[
          const SizedBox(height: 10),
          WorkoutHeartRateCard(health: health!, ios: writer.isIos),
        ],
        ..._reflectionSection(context, ref, session, syncFlag),
        if (session.activity == null) ...[
          const SizedBox(height: 24),
          const SectionHeading('Exercises'),
          if (session.exercises.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Text('No exercises were recorded in this session.'),
              ),
            ),
          for (final exercise in session.exercises) ...[
            _exerciseCard(
              theme,
              exercise,
              session.sets
                  .where((set) => set.exerciseUuid == exercise.uuid)
                  .toList(),
              setPrBadges(
                history: history,
                session: session,
                exercise: exercise,
              ),
              nonTraining,
            ),
            const SizedBox(height: 10),
          ],
        ],
        const SizedBox(height: 24),
        TextButton.icon(
          onPressed: () => _confirmDelete(context, ref, session),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete workout'),
        ),
      ],
    );
  }

  /// How it felt: the rating and note that were saved, or a way to add them.
  /// Nothing is shown for a missing rating, never 0.
  List<Widget> _reflectionSection(
    BuildContext context,
    WidgetRef ref,
    WorkoutSessionRecord session,
    WorkoutSyncFlag? syncFlag,
  ) {
    final theme = Theme.of(context);
    final isActivity = session.activity != null;
    final rating = isActivity ? session.activity!.effort : session.feel;
    final note = session.note;
    final empty = rating == null && note == null;
    final blocked = syncFlag == WorkoutSyncFlag.needsReview
        ? 'Resolve the backup conflict first'
        : ref.watch(workoutUntrackedProvider).contains(session.uuid)
        ? 'This older workout has no backup record, so it cannot be edited.'
        : null;
    final edit = blocked == null ? () => _edit(context, ref, session) : null;
    return [
      const SizedBox(height: 10),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: NsCardTitle('How it felt')),
                  if (!empty)
                    IconButton(
                      tooltip: 'Edit how it felt',
                      icon: const Icon(Icons.edit_outlined),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: edit,
                    ),
                ],
              ),
              if (rating != null)
                Text(
                  isActivity ? 'Effort $rating/10' : 'Felt $rating/10',
                  style: theme.textTheme.titleMedium,
                ),
              if (note != null) ...[
                if (rating != null) const SizedBox(height: 6),
                Text(note),
              ],
              if (empty)
                TextButton(
                  onPressed: edit,
                  child: const Text('Add how it felt'),
                ),
              if (blocked != null)
                Text(
                  blocked,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.mutedColor,
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    WorkoutSessionRecord session,
  ) async {
    final saved = await showEditReflectionSheet(context, session: session);
    // The sheet pops true only after the local commit.
    if (saved != true) return;
    ref.invalidate(completedWorkoutHistoryProvider);
    ref.invalidate(workoutSyncFlagsProvider);
    ref.invalidate(workoutUntrackedProvider);
    try {
      ref.read(workoutUploadCoordinatorProvider).kick();
    } catch (_) {
      // The durable outbox keeps the change; the next foreground retry
      // uploads it.
    }
    if (context.mounted) showNsMessage(context, 'Saved.');
  }

  /// Moving time, distance, pace or speed and effort: only what was saved.
  List<NsFact> _activityFacts(ActivitySummary activity) {
    final pace = paceParts(formatPace(activity));
    final meters = activity.distanceMeters;
    return [
      if (activity.movingSeconds != null)
        NsFact(
          label: 'Moving time',
          value: formatElapsedClock(Duration(seconds: activity.movingSeconds!)),
          metric: NsMetric.time,
        ),
      if (activity.kind.takesDistance)
        NsFact(
          label: 'Distance',
          value: meters == null ? null : formatDistanceValue(meters),
          unit: meters == null ? null : 'km',
          metric: NsMetric.distance,
        ),
      if (pace != null)
        NsFact(
          label: paceLabel(activity.kind),
          value: pace.value,
          unit: pace.unit,
          metric: NsMetric.distance,
        ),
      if (activity.effort != null)
        NsFact(
          label: 'Effort',
          value: '${activity.effort}',
          unit: '/10',
          semanticsLabel: 'Effort, ${activity.effort} out of 10',
        ),
    ];
  }

  /// The stored GPS route and its splits; an outdoor activity only.
  List<Widget> _routeSection(
    BuildContext context,
    WidgetRef ref,
    String uuid,
    String title,
    ActivitySummary activity,
  ) {
    final muted = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).mutedColor);
    final route = ref.watch(
      activityRouteProvider((sessionUuid: uuid, kind: activity.kind)),
    );
    if (route == null) {
      if (activity.distanceSource != DistanceSource.gps) return const [];
      return [
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const NsCardTitle('Route'),
                const SizedBox(height: 10),
                Text(
                  'No local route for this activity. A surviving paired '
                  'device may restore it when route transfer is enabled.',
                  style: muted,
                ),
              ],
            ),
          ),
        ),
      ];
    }
    return [
      const SizedBox(height: 10),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const NsCardTitle('Route'),
              const SizedBox(height: 10),
              // The map rounds its own corners.
              ActivityRouteMap(
                segments: route.segments,
                pace: route.pace,
                title: title,
                height: isWideWindow(context) ? 320 : 220,
              ),
              const SizedBox(height: 8),
              Text(
                'Your route is kept on your devices, not in BeyondRep backup.',
                style: muted,
              ),
            ],
          ),
        ),
      ),
      if (activity.distanceSource == DistanceSource.gps &&
          route.splits.length >= 2) ...[
        const SizedBox(height: 10),
        ActivitySplitsCard(kind: activity.kind, splits: route.splits),
      ],
    ];
  }

  /// Active energy (Calories on Android) with a heart icon, full width.
  /// Only built when health data has energy.
  Widget _energyRow(ThemeData theme, bool ios, double kcal) {
    final label = ios ? 'Active energy' : 'Calories';
    final value = '${kcal.round()}';
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$label, $value kcal',
      child: Row(
        children: [
          Icon(
            Icons.favorite,
            size: 22,
            color: theme.metricColor(NsMetric.heart),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
          const SizedBox(width: 8),
          Flexible(
            child: NsMetricValue(
              value,
              unit: 'kcal',
              metric: NsMetric.activity,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    WorkoutSessionRecord session,
  ) async {
    final confirmed = await showNsConfirm(
      context,
      title: 'Delete completed workout?',
      message:
          'This removes the workout from this device. If it was backed up, '
          'a cloud deletion will be queued for your other devices. '
          'Offline backup or conflicts may delay that deletion. '
          'This cannot be undone.',
      confirmLabel: 'Delete workout',
    );
    if (!confirmed || !context.mounted) return;
    late final CompletedWorkoutDeleteResult outcome;
    try {
      outcome = ref
          .read(workoutOutboxProvider)
          .deleteCompletedWorkout(
            sessionUuid: session.uuid,
            expectedLocalRevision: session.revision,
          );
      if (outcome == CompletedWorkoutDeleteResult.alreadyDeleted) {
        ref.invalidate(completedWorkoutHistoryProvider);
        showNsMessage(context, 'This workout was already deleted.');
        return;
      }
    } catch (_) {
      if (context.mounted) {
        showNsMessage(
          context,
          'Couldn\'t delete this workout. Your workout was not changed.',
        );
      }
      return;
    }
    // The local transaction has *already committed*. A provider or trigger
    // error cannot make the UI claim the workout is still present.
    ref.invalidate(completedWorkoutHistoryProvider);
    ref.invalidate(workoutSyncFlagsProvider);
    ref.read(healthExportKickProvider)();
    if (outcome == CompletedWorkoutDeleteResult.cloudDeleteQueued) {
      try {
        ref.read(workoutUploadCoordinatorProvider).kick();
      } catch (_) {
        // Durable outbox remains; the next authenticated foreground retry
        // handles the pending cloud delete.
      }
    }
    if (context.mounted) {
      showNsMessage(
        context,
        outcome == CompletedWorkoutDeleteResult.cloudDeleteQueued
            ? 'Workout deleted. It will be removed from your backup too.'
            : 'Workout deleted.',
      );
      Navigator.of(context).maybePop();
    }
  }

  Widget _exerciseCard(
    ThemeData theme,
    WorkoutExerciseRecord exercise,
    List<WorkoutSetRecord> sets,
    Map<String, List<PrKind>> badges,
    Map<String, bool> nonTrainingByDefinition,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExerciseHeader(
              name: exercise.nameSnapshot,
              definitionUuid: exercise.definitionUuid,
              equipment: exercise.equipmentSnapshot,
              thumbnailSize: 44,
            ),
            const SizedBox(height: 10),
            for (final set in sets)
              _setRow(
                theme,
                set,
                badges[set.uuid] ?? const [],
                // A warm-up or stretch: numbered sets, never "Warm-up".
                nonTraining: isNonTrainingExercise(
                  exercise,
                  sets,
                  nonTrainingByDefinition: nonTrainingByDefinition,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _setRow(
    ThemeData theme,
    WorkoutSetRecord set,
    List<PrKind> records, {
    bool nonTraining = false,
  }) {
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor);
    final number = '${set.position + 1}';
    final warmup = set.kind == WorkoutSetKind.warmup && !nonTraining;
    final leading = switch (set.kind) {
      _ when nonTraining => Text(number, style: theme.textTheme.bodyMedium),
      WorkoutSetKind.warmup => Text('Warm-up', style: muted),
      WorkoutSetKind.working => Text(number, style: theme.textTheme.bodyMedium),
      _ => Text.rich(
        TextSpan(
          text: number,
          style: theme.textTheme.bodyMedium,
          children: [TextSpan(text: ' Unknown', style: muted)],
        ),
      ),
    };
    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          '${warmup ? 'Warm-up' : 'Set $number'}, '
          '${_label(set)}'
          '${records.isEmpty ? '' : ', ${records.map((r) => r.label).join(', ')}'}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 64),
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: leading,
              ),
            ),
            Expanded(child: _setValue(theme, set, records.isNotEmpty)),
            if (records.isNotEmpty) Flexible(child: NsTag(records.first.label)),
          ],
        ),
      ),
    );
  }

  Widget _setValue(ThemeData theme, WorkoutSetRecord set, bool best) {
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor);
    if (set.status != WorkoutSetStatus.completed) {
      return Text(_label(set), style: muted);
    }
    final seconds = set.durationSeconds;
    final load = set.loadGrams;
    final Widget value;
    if (seconds != null) {
      value = NsMetricValue(
        formatDurationSeconds(seconds),
        size: NsMetricSize.small,
        metric: best ? NsMetric.training : null,
      );
    } else if (load == null) {
      value = NsMetricValue(
        '${set.reps ?? '?'}',
        unit: 'reps',
        size: NsMetricSize.small,
      );
    } else {
      value = NsMetricValue(
        '${set.reps ?? '?'} × ${_load(load, set.inputUnit)}',
        unit: set.inputUnit == LoadUnit.lb ? 'lb' : 'kg',
        size: NsMetricSize.small,
        metric: best ? NsMetric.training : null,
      );
    }
    // Keep effort and drop information in predictable rows below the
    // performance value. A trailing PR tag must never change where RPE wraps.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        value,
        if (set.rpe != null) Text('RPE ${set.rpe}', style: muted),
        if (set.drops.isNotEmpty)
          Text(
            '↓ ${set.drops.map((d) => '${_load(d.loadGrams, set.inputUnit)} × ${d.reps}').join(', ')}',
            style: muted,
          ),
      ],
    );
  }

  String _label(WorkoutSetRecord set) {
    if (set.status == WorkoutSetStatus.planned) {
      return 'Not recorded';
    }
    if (set.status == WorkoutSetStatus.skipped) {
      return 'Skipped';
    }
    if (set.status != WorkoutSetStatus.completed) {
      return 'Unsupported set status';
    }
    final effort = set.rpe == null ? '' : ' · RPE ${set.rpe}';
    final seconds = set.durationSeconds;
    if (seconds != null) return '${formatDurationSeconds(seconds)}$effort';
    final load = set.loadGrams == null
        ? 'bodyweight / no logged load'
        : '${_load(set.loadGrams!, set.inputUnit)} '
              '${set.inputUnit == LoadUnit.lb ? 'lb' : 'kg'}';
    return '${set.reps ?? '?'} reps × $load$effort';
  }

  String _load(int grams, LoadUnit unit) {
    final amount = LoadUnits.fromGrams(
      grams,
      unit == LoadUnit.unknown ? LoadUnit.kg : unit,
    );
    final decimals = unit == LoadUnit.lb ? 5 : 3;
    for (var n = 1; n <= decimals; n++) {
      final text = amount.toStringAsFixed(n);
      if (LoadUnits.toGrams(
            double.parse(text),
            unit == LoadUnit.unknown ? LoadUnit.kg : unit,
          ) ==
          grams) {
        return text;
      }
    }
    return amount.toStringAsFixed(decimals);
  }
}
