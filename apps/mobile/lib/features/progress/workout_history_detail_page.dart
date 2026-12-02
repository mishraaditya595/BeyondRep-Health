import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/design/page_header.dart';
import '../../core/design/dialogs.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/layout.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/metric_value.dart';
import '../../core/design/stats.dart';
import '../../core/formats.dart';
import '../../core/design/section.dart';
import '../../core/design/beyondrep_theme.dart';
import '../watch/domain/watch_platform.dart';
import '../health/application/own_workout_health.dart';
import '../health/application/workout_health_export_controller.dart';
import '../health/data/health_workout_writer.dart';
import '../health/domain/own_workout_health.dart';
import 'activity_route_map.dart';
import 'edit_reflection_sheet.dart';
import 'activity_route_state.dart';
import 'activity_splits_card.dart';
import '../../core/units/load_units.dart';
import '../workouts/data/objectbox_workout_outbox.dart';
import '../sync/workout_upload_coordinator.dart';
import '../workouts/domain/activity_format.dart';
import '../workouts/domain/durations.dart';
import '../workouts/domain/activity.dart';
import '../workouts/domain/workout_models.dart';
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
        title: const Text('Workout details'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: state.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Could not load local workout history.'),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(completedWorkoutHistoryProvider),
                    child: const Text('Retry'),
                  ),
                ],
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
    WorkoutSessionRecord session,
    WorkoutSyncFlag? syncFlag,
    WidgetRef ref,
  ) {
    final finished = session.completedAtUtc!;
    final day = originalLocalDay(session);
    final sets = session.sets
        .where((s) => s.status == WorkoutSetStatus.completed)
        .toList();
    final theme = Theme.of(context);
    final summary = calculateWorkoutHistory([session]);
    final duration = finished.difference(session.startedAtUtc);
    final started = session.startedAtUtc.toUtc().add(
      Duration(minutes: session.originalOffsetMinutes),
    );
    final nowLocal = ref.watch(progressNowProvider).toLocal();
    final today = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
    final use24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final lb = sets.any(
      (s) => s.loadGrams != null && s.inputUnit == LoadUnit.lb,
    );
    final unit = lb ? LoadUnit.lb : LoadUnit.kg;
    final volume = summary.loadedWorkingSets == 0
        ? null
        : formatLoadAmount(summary.loadedVolumeGramReps, unit);
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, navClearedBottomPadding(context)),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            NsTag('started at ${formatTimeOfDay(started, use24h: use24h)}'),
            if (session.activity != null) NsTag(session.activity!.kind.label),
            if (session.origin == WorkoutOrigin.watch)
              NsTag(watchName(defaultTargetPlatform)),
            if (syncFlag != null) NsTag(syncFlag.label, warning: true),
          ],
        ),
        const SizedBox(height: 10),
        NsMetricValue(
          formatElapsedClock(duration.isNegative ? Duration.zero : duration),
          size: NsMetricSize.large,
          metric: NsMetric.time,
        ),
        const SizedBox(height: 4),
        Text(
          session.name,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          formatDayLabel(day, today: today),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor),
        ),
        const SizedBox(height: 2),
        Text(
          _friendlyFinish(
            finished,
            session.originalOffsetMinutes,
            use24h: use24h,
            phoneOffset: finished.toLocal().timeZoneOffset,
          ),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor),
        ),
        const SizedBox(height: 18),
        if (session.activity != null)
          ..._activityFacts(session.activity!)
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: StatTile(
                  label: 'Volume',
                  value: volume ?? '—',
                  unit: volume == null ? null : (lb ? 'lb' : 'kg'),
                  metric: NsMetric.training,
                  caption: volume == null ? 'No loaded sets' : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  label: 'Sets',
                  value: '${sets.length}',
                  metric: NsMetric.training,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  label: 'Exercises',
                  value: '${session.exercises.length}',
                ),
              ),
            ],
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
        // iOS: any workout with a receipt holds an HKWorkout the watch saved:
        // its own, or the one it saved while following this phone workout.
        // Android: only a watch workout has heart rate and calories in Health
        // Connect; a phone workout's entry has none and an overlapping watch
        // workout's values must not show on it.
        ..._healthSection(
          theme,
          ref.watch(healthWorkoutWriterProvider).isIos,
          !ref.watch(healthWorkoutWriterProvider).isIos &&
                  session.origin != WorkoutOrigin.watch
              ? null
              : ref
                    .watch(
                      ownWorkoutHealthProvider((
                        workoutUuid: session.uuid,
                        start: session.startedAtUtc,
                        end: finished,
                      )),
                    )
                    .value,
        ),
        ..._reflectionSection(context, ref, session, syncFlag),
        if (session.activity == null) ...[
          const SizedBox(height: 24),
          SectionHeading(
            '${session.exercises.length} '
            '${session.exercises.length == 1 ? 'exercise' : 'exercises'}',
          ),
          if (session.exercises.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Text('No exercises were recorded in this session.'),
              ),
            ),
          for (final exercise in session.exercises) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exercise.nameSnapshot,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (exercise.equipmentSnapshot.isNotEmpty)
                      Text(
                        exercise.equipmentSnapshot,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.mutedColor,
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Text('Set', style: _head(theme)),
                        ),
                        Expanded(
                          child: Text('Performance', style: _head(theme)),
                        ),
                        Text('Type', style: _head(theme)),
                      ],
                    ),
                    const Divider(height: 14),
                    for (final set in session.sets.where(
                      (set) => set.exerciseUuid == exercise.uuid,
                    )) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 44,
                              child: Text(
                                set.kind == WorkoutSetKind.warmup
                                    ? 'W'
                                    : '${set.position + 1}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: set.kind == WorkoutSetKind.warmup
                                      ? (theme.brightness == Brightness.dark
                                            ? BeyondRepPalette.amberDark
                                            : BeyondRepPalette.amberLight)
                                      : theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                            Expanded(child: Text(_label(set))),
                            Text(
                              set.kind == WorkoutSetKind.warmup
                                  ? 'Warm-up'
                                  : set.kind == WorkoutSetKind.working
                                  ? 'Working'
                                  : 'Unknown',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.mutedColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          const InsightCard(
            icon: Icons.info_outline,
            text: TextSpan(
              text:
                  'Historical snapshots are read-only. '
                  'Edits to the original exercise catalog or workout '
                  'cannot rewrite a completed workout.',
            ),
          ),
        ],
        const SizedBox(height: 14),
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
      const SizedBox(height: 24),
      const SectionHeading('How it felt'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (rating != null)
                Text(
                  isActivity ? 'Effort $rating/10' : 'Felt $rating/10',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              if (note != null) ...[
                if (rating != null) const SizedBox(height: 6),
                Text(note),
              ],
              if (!empty) const SizedBox(height: 4),
              TextButton(
                onPressed: edit,
                child: Text(empty ? 'Add how it felt' : 'Edit'),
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

  /// Distance, pace or speed, moving time and effort: only what was saved.
  List<Widget> _activityFacts(ActivitySummary activity) {
    final pace = formatPace(activity);
    final tiles = [
      if (activity.kind.takesDistance)
        StatTile(
          label: 'Distance',
          value: formatDistanceKm(activity.distanceMeters),
          metric: NsMetric.distance,
        ),
      if (pace != null)
        StatTile(
          label: paceLabel(activity.kind),
          value: pace,
          metric: NsMetric.distance,
        ),
      if (activity.movingSeconds != null)
        StatTile(
          label: 'Moving time',
          value: formatElapsedClock(Duration(seconds: activity.movingSeconds!)),
          metric: NsMetric.time,
        ),
      if (activity.effort != null)
        StatTile(label: 'Effort', value: '${activity.effort} / 10'),
    ];
    return [
      for (var i = 0; i < tiles.length; i += 2) ...[
        if (i > 0) const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: tiles[i]),
            const SizedBox(width: 10),
            Expanded(
              child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox(),
            ),
          ],
        ),
      ],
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
        const SizedBox(height: 24),
        Text(
          'No route on this phone. A route stays on the phone that recorded it.',
          style: muted,
        ),
      ];
    }
    return [
      const SizedBox(height: 24),
      const SectionHeading('Route'),
      ActivityRouteMap(
        segments: route.segments,
        pace: route.pace,
        title: title,
        height: isWideWindow(context) ? 320 : 220,
      ),
      const SizedBox(height: 6),
      Text('Your route is kept only on this phone.', style: muted),
      if (activity.distanceSource == DistanceSource.gps &&
          route.splits.length >= 2) ...[
        const SizedBox(height: 24),
        SectionHeading('Splits', action: paceLabel(activity.kind)),
        ActivitySplitsCard(kind: activity.kind, splits: route.splits),
      ],
    ];
  }

  /// Optional detail: nothing while loading, on failure or without a value.
  List<Widget> _healthSection(
    ThemeData theme,
    bool ios,
    OwnWorkoutHealth? health,
  ) {
    if (health == null) return const [];
    final rows = [
      if (health.averageBpm != null)
        ('Average heart rate', '${health.averageBpm} bpm'),
      if (health.maxBpm != null) ('Max heart rate', '${health.maxBpm} bpm'),
      if (health.activeKcal != null)
        (
          ios ? 'Active energy' : 'Calories',
          '${health.activeKcal!.round()} kcal',
        ),
    ];
    return [
      const SizedBox(height: 24),
      SectionHeading(ios ? 'From Apple Health' : 'From Health Connect'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              for (final (label, value) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(label)),
                      const SizedBox(width: 12),
                      Text(
                        value,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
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
          'Could not delete this workout. Your workout was not changed.',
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

  TextStyle? _head(ThemeData theme) => theme.textTheme.labelSmall?.copyWith(
    color: theme.mutedColor,
    fontWeight: FontWeight.w800,
  );

  /// "Finished at 6:05 PM"; the "(UTC±hh:mm)" suffix only when the workout was
  /// saved in a different offset than the phone's at that moment.
  String _friendlyFinish(
    DateTime finished,
    int offsetMinutes, {
    required bool use24h,
    required Duration phoneOffset,
  }) {
    final local = finished.toUtc().add(Duration(minutes: offsetMinutes));
    final time = formatTimeOfDay(local, use24h: use24h);
    final suffix = timeZoneSuffix(
      recordedOffset: Duration(minutes: offsetMinutes),
      phoneOffsetAtThatTime: phoneOffset,
    );
    return suffix == null ? 'Finished at $time' : 'Finished at $time $suffix';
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
