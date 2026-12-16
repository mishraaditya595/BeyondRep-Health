import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/clock.dart';
import '../../../core/formats.dart';
import '../../../core/design/beyondrep_theme.dart';
import '../../../core/design/dialogs.dart';
import '../../../core/design/layout.dart';
import '../../../core/design/metric_colors.dart';
import '../../../core/design/metric_value.dart';
import '../../../core/design/page_header.dart';
import '../../../core/design/status_line.dart';
import '../../../core/units/load_units.dart';
import '../../../core/units/weight_unit_setting.dart';
import '../../train/active_workout_page.dart' show AddSetButton, SetEditorTile;
import '../../train/active_workout_state.dart' show activeWorkoutProvider;
import '../../train/train_library_state.dart' show trainLibraryProvider;
import '../../workouts/domain/workout_library_models.dart';
import '../../workouts/domain/workout_models.dart';
import '../application/live_watch_workout.dart';
import '../domain/live_watch_workout.dart';
import '../domain/watch_platform.dart';

/// Follows and controls a workout that runs on the Apple Watch. The watch owns
/// it: every change here is a command, shown as "Saving…" until the watch
/// lists it as applied. Nothing on this page is stored on the phone.
class WatchWorkoutMirrorPage extends ConsumerStatefulWidget {
  const WatchWorkoutMirrorPage({super.key});

  @override
  ConsumerState<WatchWorkoutMirrorPage> createState() =>
      _WatchWorkoutMirrorPageState();
}

class _WatchWorkoutMirrorPageState
    extends ConsumerState<WatchWorkoutMirrorPage> {
  late DateTime _now = ref.read(wallClockProvider)().toUtc();
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // A plain once-a-second redraw of the clock text; nothing animates.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = ref.read(wallClockProvider)().toUtc());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  LiveWatchWorkoutController get _live =>
      ref.read(liveWatchWorkoutProvider.notifier);

  void _onEnded(LiveWatchEnd end) {
    _live.acknowledgeEnd();
    showNsMessage(
      context,
      end.completed
          ? 'Saved on your ${watchNameInSentence(defaultTargetPlatform)}'
          : 'Workout discarded on your ${watchNameInSentence(defaultTargetPlatform)}',
    );
    // Back to where the person came from; a page opened without a stack
    // (a restored route) goes to Train.
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/train');
    }
  }

  Future<void> _confirmFinish() async {
    final yes = await showNsConfirm(
      context,
      title: 'Finish workout?',
      message: ref.read(liveWatchWorkoutProvider).workout?.activity != null
          ? 'Save the activity recorded on your ${watchNameInSentence(defaultTargetPlatform)}.'
          : 'Only recorded sets count toward workout history.',
      cancelLabel: 'Keep training',
      confirmLabel: 'Finish workout',
    );
    if (yes && mounted) _live.finish();
  }

  Future<void> _confirmDiscard() async {
    final yes = await showNsConfirm(
      context,
      title: 'Discard workout?',
      message: 'This session will not appear in your completed history.',
      cancelLabel: 'Keep training',
      confirmLabel: 'Discard workout',
    );
    if (yes && mounted) _live.discard();
  }

  /// Maps what the shared set row saved to a command. A set type change (a
  /// warm-up toggle) is not sent: the watch owns the plan.
  void _save(WorkoutSetRecord updated) {
    switch (updated.status) {
      case WorkoutSetStatus.completed:
        _live.logSet(
          updated.uuid,
          reps: updated.reps,
          durationSeconds: updated.durationSeconds,
          loadGrams: updated.loadGrams,
          rpe: updated.rpe,
          inputUnit: updated.inputUnit == LoadUnit.lb ? 'lb' : 'kg',
        );
      case WorkoutSetStatus.skipped:
        _live.skipSet(updated.uuid);
      case WorkoutSetStatus.planned:
      case WorkoutSetStatus.unknown:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveWatchWorkoutProvider.select((s) => s.ended), (_, ended) {
      if (ended != null) _onEnded(ended);
    });
    final state = ref.watch(liveWatchWorkoutProvider);
    final workout = state.workout;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: const NsBackButton(),
        title: Text('${watchName(defaultTargetPlatform)} workout'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: workout == null
              ? _Empty(onBack: () => context.go('/train'))
              : _body(state, workout),
        ),
      ),
    );
  }

  Widget _body(LiveWatchState state, LiveWatchWorkout workout) {
    final enabled = state.isLive && !workout.isPaused;
    final phoneWorkout = ref.watch(activeWorkoutProvider).value;
    final exerciseDefinitions = <String, ExerciseRecord>{
      for (final definition
          in ref.watch(trainLibraryProvider).asData?.value.exercises ??
              const <ExerciseRecord>[])
        definition.uuid: definition,
    };
    final top = <Widget>[
      _Header(workout: workout, now: _now, stale: state.stale),
      if (phoneWorkout != null) ...[
        const SizedBox(height: 12),
        NsListCard(
          icon: Icons.phone_iphone,
          title: 'A workout is also in progress on this phone',
          subtitle: phoneWorkout.session.name,
          onTap: () => context.push('/train/workout'),
        ),
      ],
      const SizedBox(height: 12),
      _Controls(
        workout: workout,
        live: state.isLive,
        onPauseResume: () => workout.isPaused ? _live.resume() : _live.pause(),
        onFinish: _confirmFinish,
        onDiscard: _confirmDiscard,
      ),
      if (workout.activity case final activity?)
        _ActivityMetrics(activity: activity)
      else
        _Rest(
          workout: workout,
          now: _now,
          live: state.isLive,
          onStart: () => _live.startRest(workout.restSecondsToStart),
          onSkip: _live.clearRest,
        ),
      _CommandNotes(
        commands: [
          for (final c in state.commands)
            if (c.setId == null) c,
        ],
        onRetry: _live.retry,
        onDismiss: _live.dismiss,
      ),
    ];
    var working = 0;
    final exercises = <Widget>[
      for (final exercise in workout.exercises) ...[
        _ExerciseCard(
          exercise: exercise,
          workout: workout,
          state: state,
          enabled: enabled,
          firstWorkingNumber: working + 1,
          nonTraining: _nonTraining(exercise, exerciseDefinitions),
          requiresLoad:
              !exercise.isTimed &&
              exerciseRequiresExternalLoad(
                inputMode:
                    exerciseDefinitions[exercise.exerciseId]?.inputMode ??
                    'reps_load',
                equipment:
                    exerciseDefinitions[exercise.exerciseId]?.equipment ?? '',
              ),
          onSave: _save,
          onAddSet: () => _live.addSet(exercise.exerciseId),
          onRetry: _live.retry,
          onDismiss: _live.dismiss,
        ),
        const SizedBox(height: 12),
      ],
    ];
    for (final exercise in workout.exercises) {
      working += exercise.sets.where((s) => !s.isWarmup).length;
    }
    final gutter = MediaQuery.sizeOf(context).width < 360 ? 8.0 : 16.0;
    final padding = EdgeInsets.fromLTRB(
      gutter,
      16,
      gutter,
      32 + MediaQuery.paddingOf(context).bottom,
    );
    if (workout.activity != null) {
      return ListView(padding: padding, children: top);
    }
    if (isWideWindow(context)) {
      return ListView(
        padding: padding,
        children: [
          NsSplitColumns(mainFlex: 3, sideFlex: 2, main: exercises, side: top),
        ],
      );
    }
    return ListView(
      padding: padding,
      children: [...top, const SizedBox(height: 16), ...exercises],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No workout is running on your ${watchNameInSentence(defaultTargetPlatform)}.',
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: onBack,
                  child: const Text('Return to Train'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

String _clock(Duration d) {
  final total = d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

class _Header extends StatelessWidget {
  const _Header({
    required this.workout,
    required this.now,
    required this.stale,
  });

  final LiveWatchWorkout workout;
  final DateTime now;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(workout.name, style: theme.textTheme.titleLarge),
            NsTag(watchName(defaultTargetPlatform)),
            if (workout.isPaused) const NsTag('Paused'),
          ],
        ),
        const SizedBox(height: 6),
        MergeSemantics(
          child: Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Elapsed',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.mutedColor,
                ),
              ),
              NsMetricValue(
                _clock(workout.elapsed(now)),
                metric: NsMetric.time,
                size: NsMetricSize.small,
              ),
            ],
          ),
        ),
        if (stale) ...[
          const SizedBox(height: 8),
          NsTag(
            '${watchName(defaultTargetPlatform)} out of reach',
            warning: true,
          ),
          const NsStatusLine('Showing the last update. Changes are off.'),
        ],
      ],
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.workout,
    required this.live,
    required this.onPauseResume,
    required this.onFinish,
    required this.onDiscard,
  });

  final LiveWatchWorkout workout;
  final bool live;
  final VoidCallback onPauseResume;
  final VoidCallback onFinish;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      OutlinedButton.icon(
        onPressed: live ? onPauseResume : null,
        icon: Icon(workout.isPaused ? Icons.play_arrow : Icons.pause),
        label: Text(workout.isPaused ? 'Resume' : 'Pause'),
      ),
      FilledButton.icon(
        onPressed: live ? onFinish : null,
        icon: const Icon(Icons.check),
        label: const Text('Finish'),
      ),
      IconButton(
        tooltip: 'Discard workout',
        onPressed: live ? onDiscard : null,
        icon: const Icon(Icons.delete_outline),
      ),
    ],
  );
}

class _ActivityMetrics extends StatelessWidget {
  const _ActivityMetrics({required this.activity});

  final LiveWatchActivity activity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.mutedColor;
    final distance = activity.distanceMeters;
    final moving = activity.movingSeconds;
    final pace = activity.paceSecondsPerKm;
    final speed = activity.speedMetersPerSecond;
    // One screen-reader stop per metric, as on the phone's own live activity.
    Widget stat(String label, Widget value) => MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 2),
          value,
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(activity.indoor ? 'Indoor activity' : 'Outdoor activity'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 28,
                runSpacing: 14,
                children: [
                  stat(
                    'Distance',
                    NsMetricValue(
                      distance == null ? null : formatDistanceValue(distance),
                      unit: distance == null ? null : 'km',
                      metric: NsMetric.distance,
                      semanticsLabel: distance == null
                          ? 'Distance unavailable'
                          : 'Distance '
                                '${formatDistanceValue(distance)} kilometres',
                    ),
                  ),
                  if (moving != null)
                    stat(
                      'Moving time',
                      NsMetricValue(
                        _clock(Duration(seconds: moving)),
                        metric: NsMetric.time,
                      ),
                    ),
                  if (pace != null)
                    stat(
                      'Pace',
                      NsMetricValue(
                        _clock(Duration(seconds: pace)),
                        unit: '/km',
                        metric: NsMetric.distance,
                        semanticsLabel:
                            'Pace ${_clock(Duration(seconds: pace))} '
                            'per kilometre',
                      ),
                    ),
                  if (speed != null)
                    stat(
                      'Speed',
                      NsMetricValue(
                        (speed * 3.6).toStringAsFixed(1),
                        unit: 'km/h',
                        metric: NsMetric.distance,
                        semanticsLabel:
                            'Speed ${(speed * 3.6).toStringAsFixed(1)} '
                            'kilometres per hour',
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Rest extends StatelessWidget {
  const _Rest({
    required this.workout,
    required this.now,
    required this.live,
    required this.onStart,
    required this.onSkip,
  });

  final LiveWatchWorkout workout;
  final DateTime now;
  final bool live;
  final VoidCallback onStart;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final remaining = workout.restRemaining(now);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (remaining == null)
                Text(
                  'No rest running',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.mutedColor,
                  ),
                )
              else
                MergeSemantics(
                  child: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Rest',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.mutedColor,
                        ),
                      ),
                      NsMetricValue(
                        _clock(remaining),
                        metric: NsMetric.time,
                        size: NsMetricSize.medium,
                      ),
                    ],
                  ),
                ),
              if (remaining != null)
                TextButton(
                  onPressed: live ? onSkip : null,
                  child: const Text('Skip rest'),
                )
              else
                TextButton(
                  onPressed: live && !workout.isPaused ? onStart : null,
                  child: Text('Start ${workout.restSecondsToStart} s rest'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _reasonText(String? reason) => switch (reason) {
  'unknown_session' => 'That workout is no longer running on your watch.',
  'unknown_set' => 'That set is not in the workout on your watch.',
  'invalid_values' => 'Your watch did not accept those values.',
  _ => 'Your watch cannot do that right now.',
};

/// Saving, not saved and refused notes for commands that are not about one set.
class _CommandNotes extends StatelessWidget {
  const _CommandNotes({
    required this.commands,
    required this.onRetry,
    required this.onDismiss,
  });

  final List<LiveCommand> commands;
  final void Function(String id) onRetry;
  final void Function(String id) onDismiss;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [for (final c in commands) _CommandNote(c, onRetry, onDismiss)],
  );
}

class _CommandNote extends StatelessWidget {
  const _CommandNote(this.command, this.onRetry, this.onDismiss);

  final LiveCommand command;
  final void Function(String id) onRetry;
  final void Function(String id) onDismiss;

  @override
  Widget build(BuildContext context) {
    final error = TextStyle(color: Theme.of(context).colorScheme.error);
    switch (command.phase) {
      case LiveCommandPhase.pending:
        return const NsStatusLine('Saving…');
      // The buttons wrap below the text rather than squeeze it: two 44 dp
      // targets and large text do not fit one row on a small phone.
      case LiveCommandPhase.failed:
        return _NoteRow(
          text: 'Not saved on your watch',
          style: error,
          buttons: [
            TextButton(
              onPressed: () => onRetry(command.id),
              child: const Text('Try again'),
            ),
            TextButton(
              onPressed: () => onDismiss(command.id),
              child: const Text('Dismiss'),
            ),
          ],
        );
      case LiveCommandPhase.rejected:
        return _NoteRow(
          text: _reasonText(command.reason),
          style: error,
          buttons: [
            TextButton(
              onPressed: () => onDismiss(command.id),
              child: const Text('Dismiss'),
            ),
          ],
        );
    }
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({
    required this.text,
    required this.style,
    required this.buttons,
  });

  final String text;
  final TextStyle style;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      Text(text, style: style),
      ...buttons,
    ],
  );
}

/// A warm-up or stretch, as the phone logger shows it: by its definition, or
/// without one (the watch's own exercise) a timed exercise whose sets are
/// all warm-ups.
bool _nonTraining(
  LiveExercise exercise,
  Map<String, ExerciseRecord> definitions,
) =>
    definitions[exercise.exerciseId]?.isNonTraining ??
    (exercise.isTimed &&
        exercise.sets.isNotEmpty &&
        exercise.sets.every((s) => s.isWarmup));

class _ExerciseCard extends ConsumerWidget {
  const _ExerciseCard({
    required this.exercise,
    required this.workout,
    required this.state,
    required this.enabled,
    required this.firstWorkingNumber,
    required this.nonTraining,
    required this.requiresLoad,
    required this.onSave,
    required this.onAddSet,
    required this.onRetry,
    required this.onDismiss,
  });

  final LiveExercise exercise;
  final LiveWatchWorkout workout;
  final LiveWatchState state;
  final bool enabled;
  final int firstWorkingNumber;

  /// A warm-up or stretch: its sets are numbered 1, 2, ... and offer no set
  /// type, load unit or effort, as on the phone logger.
  final bool nonTraining;
  final bool requiresLoad;
  final void Function(WorkoutSetRecord updated) onSave;
  final VoidCallback onAddSet;
  final void Function(String id) onRetry;
  final void Function(String id) onDismiss;

  WorkoutSetRecord _record(LiveSet s) => WorkoutSetRecord(
    uuid: s.setId,
    exerciseUuid: exercise.exerciseId,
    position: s.position,
    kind: s.isWarmup ? WorkoutSetKind.warmup : WorkoutSetKind.working,
    status: s.isCompleted
        ? WorkoutSetStatus.completed
        : s.isSkipped
        ? WorkoutSetStatus.skipped
        : WorkoutSetStatus.planned,
    reps: s.reps,
    durationSeconds: s.durationSeconds,
    loadGrams: s.loadGrams,
    inputUnit: s.inputUnit == 'lb' ? LoadUnit.lb : LoadUnit.kg,
    rpe: s.rpe?.toDouble(),
    completedAtUtc: s.isCompleted ? DateTime.utc(1970) : null,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final done = exercise.sets.where((s) => s.isCompleted).length;
    var working = firstWorkingNumber - 1;
    final numbers = <String, int>{};
    for (final (index, s) in exercise.sets.indexed) {
      if (nonTraining) {
        numbers[s.setId] = index + 1;
      } else if (!s.isWarmup) {
        numbers[s.setId] = ++working;
      }
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        // The set row needs 264 dp: like the logger, narrow phones get less.
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 360 ? 8 : 16,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    exercise.name,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                NsTag('$done/${exercise.sets.length}'),
              ],
            ),
            const SizedBox(height: 10),
            for (final set in exercise.sets) ...[
              _SetRow(
                key: ValueKey('live-set-${set.setId}'),
                current: set.setId == workout.currentSetId,
                child: SetEditorTile(
                  key: ValueKey(set.setId),
                  record: _record(set),
                  preferredUnit: ref.watch(weightUnitProvider),
                  number: numbers[set.setId],
                  enabled: enabled,
                  timed: nonTraining || exercise.isTimed,
                  nonTraining: nonTraining,
                  requiresLoad: !nonTraining && requiresLoad,
                  restSeconds: 0,
                  allowDrops: false,
                  onSave: (updated, _) => onSave(updated),
                ),
              ),
              for (final c in state.commandsForSet(set.setId))
                _CommandNote(c, onRetry, onDismiss),
            ],
            const SizedBox(height: 8),
            AddSetButton(onPressed: enabled ? onAddSet : null),
          ],
        ),
      ),
    );
  }
}

/// Marks the set the watch is on: a tag above it and a label for screen
/// readers.
class _SetRow extends StatelessWidget {
  const _SetRow({required this.current, required this.child, super.key});

  final bool current;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!current) return child;
    return Semantics(
      label:
          'Current set on your ${watchNameInSentence(defaultTargetPlatform)}',
      child: Column(
        key: const ValueKey('live-current-set'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ExcludeSemantics(child: NsTag('On your watch')),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}
