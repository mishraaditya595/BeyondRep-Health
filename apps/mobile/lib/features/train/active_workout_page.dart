import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../../core/design/section.dart';
import '../../core/design/beyondrep_theme.dart';
import '../../core/design/page_header.dart';
import '../../core/formats.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/units/load_units.dart';
import '../../core/units/weight_unit_setting.dart';
import '../workouts/domain/durations.dart';
import '../workouts/domain/effort_choice.dart';
import '../workouts/domain/exercise_measure.dart';
import '../workouts/domain/set_distance.dart';
import '../workouts/domain/workout_library_models.dart';
import '../workouts/domain/live_workout_engine.dart';
import '../workouts/domain/workout_models.dart';
import '../programs/application/program_providers.dart';
import '../progress/domain/bodyweight_volume.dart';
import '../progress/workout_history_state.dart';
import '../watch/application/phone_live_session.dart';
import '../watch/application/watch_status_provider.dart';
import '../workouts/domain/workout_repository.dart';
import '../workouts/data/objectbox_workout_outbox.dart';
import '../sync/workout_upload_coordinator.dart';
import '../health/application/workout_health_export_controller.dart';
import 'previous_sets.dart';
import 'timed_sets.dart';
import 'program_swaps.dart';
import 'train_library_state.dart';
import 'active_workout_state.dart';
import 'exercise_name_link.dart';
import 'session_stats_strip.dart';
import 'rest_bar.dart';
import 'reorder_exercises_sheet.dart';
import 'finish_reflection_fields.dart';
import 'finish_swaps_sheet.dart';
import 'swap_exercise_sheet.dart';
import '../catalog/application/catalog_providers.dart';
import '../catalog/application/exercise_choices_provider.dart';
import '../catalog/application/exercise_image_providers.dart';
import '../catalog/domain/exercise_swap.dart';
import 'activity_session_body.dart';
import 'exercise_picker_sheet.dart';

class ActiveWorkoutPage extends ConsumerStatefulWidget {
  const ActiveWorkoutPage({super.key});

  @override
  ConsumerState<ActiveWorkoutPage> createState() => _ActiveWorkoutPageState();
}

class _ActiveWorkoutPageState extends ConsumerState<ActiveWorkoutPage> {
  bool _busy = false;
  bool _activityFinishing = false;
  String? _error;
  final _prefetched = <String>{};

  /// Warms the drawing cache for this workout's exercises, so they still show
  /// when the phone has no signal.
  void _prefetchImages(WorkoutSessionRecord? session) {
    if (session == null) return;
    final ids = {
      for (final e in session.exercises)
        if (e.definitionUuid != null) e.definitionUuid!,
    }..removeAll(_prefetched);
    if (ids.isEmpty) return;
    _prefetched.addAll(ids);
    unawaited(
      prefetchExerciseImages(
        ref.read(exerciseImageRepositoryProvider.future),
        ids,
      ),
    );
  }

  /// Runs one local write. Returns true once it committed.
  Future<bool> _perform(
    void Function(WorkoutActions actions) action, {
    bool leaveOnSuccess = false,
    String? completedWorkoutUuid,
    VoidCallback? afterCommit,
  }) async {
    if (_busy) {
      return false;
    }
    var committed = false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      action(ref.read(workoutActionsProvider));
      committed = true;
      ref.invalidate(activeWorkoutProvider);
      // Finishing or discarding changes which program days are done.
      ref.invalidate(programRoutineProvider);
      if (leaveOnSuccess) {
        ref.invalidate(completedWorkoutHistoryProvider);
        // Re-query this account's ObjectBox blocked receipts after the
        // finish transaction commits, before navigating back to Today.
        ref.invalidate(blockedWorkoutCountProvider);
        // Wake foreground uploader after the local ObjectBox commit.
        ref.read(workoutUploadKickProvider)?.call();
        ref.read(healthExportKickProvider)();
      }
      try {
        afterCommit?.call();
      } catch (_) {
        // The workout is saved; the follow-up must not report a failed save.
      }
      if (completedWorkoutUuid != null &&
          mounted &&
          ref.read(workoutOutboxProvider).isBlocked(completedWorkoutUuid)) {
        showNsMessage(
          context,
          'Workout saved. Couldn\'t prepare it for backup, so it won\'t be '
          'uploaded.',
        );
      }
      if (leaveOnSuccess && mounted) {
        context.go('/train');
      }
    } on WorkoutRevisionConflict {
      if (mounted) {
        setState(
          () => _error =
              "Couldn't save: this workout changed elsewhere. Reload the latest "
              'saved workout and reconcile your edits.',
        );
      }
    } on ArgumentError {
      if (mounted) {
        setState(
          () => _error =
              "Couldn't save this set: it has invalid values. Correct them and try "
              'again.',
        );
      }
    } on StateError {
      if (mounted) {
        setState(
          () => _error =
              "Couldn't save: the workout or rest timer changed. Reload the saved "
              'state before trying again.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              "Couldn't confirm the local save. Reload to verify whether "
              'the change was saved before retrying.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
    return committed;
  }

  Future<void> _confirmEnd(WorkoutSessionRecord workout, bool discard) async {
    var swaps = const <ProgramSwap>[];
    if (!discard) {
      try {
        swaps = ref.read(workoutActionsProvider).programSwaps(workout);
      } on Object {
        // No swap offer; Finish still works with the plain confirm.
      }
    }
    var keepInProgram = false;
    int? feel;
    String? note;
    if (discard) {
      final yes = await showNsConfirm(
        context,
        title: 'Discard workout?',
        message: 'This session will not appear in your completed history.',
        cancelLabel: 'Keep training',
        confirmLabel: 'Discard workout',
      );
      if (!yes || !mounted) {
        return;
      }
    } else if (swaps.isEmpty) {
      final choice = await showFinishWorkoutSheet(context);
      if (choice == null || !mounted) {
        return;
      }
      feel = choice.feel;
      note = choice.note;
    } else {
      final choice = await showFinishWithSwapsSheet(
        context,
        workoutName: workout.name,
        swaps: swaps,
      );
      if (choice == null || !mounted) {
        return;
      }
      keepInProgram = choice.keepInProgram;
      feel = choice.feel;
      note = choice.note;
    }
    await _perform(
      (a) => discard
          ? a.discard(workout)
          : a.finish(workout, feel: feel, note: note),
      leaveOnSuccess: true,
      completedWorkoutUuid: discard ? null : workout.uuid,
      afterCommit: keepInProgram
          ? () {
              final changed = ref
                  .read(workoutActionsProvider)
                  .keepSwapsInProgram(workout, swaps);
              if (changed > 0) {
                invalidatePrograms(ref);
              }
              if (changed == 0 && mounted) {
                showNsMessage(
                  context,
                  'Your workout is saved. The program was not changed.',
                );
              }
            }
          : null,
    );
  }

  /// Opens the swap sheet for [exercise] and applies the choice. Kept in one
  /// place so the entry point can move into a menu later.
  Future<void> _swap(
    WorkoutSessionRecord session,
    WorkoutExerciseRecord exercise,
    SwapSubject subject,
  ) async {
    if (_busy) return;
    final snapshot = safeCatalogState(() => ref.read(catalogStateProvider))
        .snapshot;
    if (snapshot == null) {
      showNsMessage(
        context,
        'Couldn\'t open the exercise library. Try again in a moment.',
      );
      return;
    }
    final choice = await showSwapExerciseSheet(
      context,
      ref,
      exerciseName: exercise.nameSnapshot,
      subject: subject,
      excludeIds: {
        for (final e in session.exercises)
          if (e.definitionUuid != null) e.definitionUuid!,
      },
    );
    if (choice == null || !mounted) return;
    final committed = await _perform(
      (a) => a.swapExercise(session, exercise, choice, snapshot.release),
    );
    // The replacement may be a catalogue exercise the library did not have.
    if (committed) ref.invalidate(trainLibraryProvider);
  }

  Future<void> _reorder(WorkoutSessionRecord session) async {
    if (_busy) return;
    final order = await showReorderExercisesSheet(context, session.exercises);
    if (order == null || !mounted) return;
    final latest = ref.read(activeWorkoutProvider).value?.session;
    if (latest == null ||
        listEquals(order, [for (final e in latest.exercises) e.uuid])) {
      return;
    }
    await _perform((a) => a.reorderExercises(latest, order));
  }

  Future<bool> _removeSet(
    WorkoutSessionRecord workout,
    WorkoutSetRecord set,
  ) async {
    if (set.status == WorkoutSetStatus.completed) {
      final yes = await showNsConfirm(
        context,
        title: 'Remove this set?',
        message: 'This recorded set will be deleted from the workout.',
        cancelLabel: 'Keep set',
        confirmLabel: 'Remove set',
      );
      if (!yes || !mounted) {
        return false;
      }
    }
    return _perform((a) => a.removeSet(workout, set));
  }

  Future<void> _chooseExercise(WorkoutSessionRecord workout) async {
    try {
      final picked = await showExercisesPicker(
        context,
        ref,
        title: 'Add exercises',
      );
      if (picked.isEmpty || !mounted) {
        return;
      }
      await _perform((a) => a.addExercises(workout, picked));
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Couldn\'t open the exercise library. Try again in a moment.',
        );
      }
    }
  }

  Future<void> _removeExercise(
    WorkoutSessionRecord session,
    WorkoutExerciseRecord exercise,
  ) async {
    final recorded = session.sets
        .where(
          (s) =>
              s.exerciseUuid == exercise.uuid &&
              s.status == WorkoutSetStatus.completed,
        )
        .length;
    final yes = await showNsConfirm(
      context,
      title: 'Remove ${exercise.nameSnapshot}?',
      message: recorded == 0
          ? 'It has no recorded sets.'
          : recorded == 1
          ? 'Its 1 recorded set will be removed too.'
          : 'Its $recorded recorded sets will be removed too.',
      cancelLabel: 'Keep exercise',
      confirmLabel: 'Remove exercise',
    );
    if (!yes || !mounted) return;
    await _perform((a) => a.removeExercise(session, exercise));
  }

  Future<void> _finishActivity(WorkoutSessionRecord session) async {
    if (_activityFinishing) return;
    _activityFinishing = true;
    try {
      await finishActivityFlow(context, ref, session, _perform);
    } finally {
      _activityFinishing = false;
    }
  }

  Future<void> _workoutMenu(WorkoutSessionRecord session) async {
    final paused = session.status == WorkoutStatus.paused;
    final activity = session.activity != null;
    final choice = await showNsActionSheet<String>(
      context,
      actions: [
        NsAction(
          value: 'pause',
          label: paused ? 'Resume' : 'Pause',
          icon: paused ? Icons.play_arrow : Icons.pause,
        ),
        if (!activity && _watchAppInstalled)
          NsAction(
            value: 'watch',
            label: defaultTargetPlatform == TargetPlatform.iOS
                ? 'Open on Apple Watch'
                : 'Follow on watch',
            icon: Icons.watch_outlined,
          ),
        NsAction(
          value: 'discard',
          label: activity ? 'Discard activity' : 'Discard workout',
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'pause':
        await _perform((a) => paused ? a.resume(session) : a.pause(session));
      case 'watch':
        ref.read(phoneLiveSessionProvider.notifier).openOnWatch();
      case 'discard':
        if (activity) {
          await discardActivityFlow(context, session, _perform);
        } else {
          await _confirmEnd(session, true);
        }
    }
  }

  PreferredSizeWidget _appBar(WorkoutSessionRecord? session) {
    if (session == null) {
      return AppBar(
        leading: const NsBackButton(),
        title: const Text('Workout in progress'),
      );
    }
    final scale = MediaQuery.textScalerOf(context).scale(48);
    return AppBar(
      leading: const NsBackButton(),
      toolbarHeight: scale < kToolbarHeight ? kToolbarHeight : scale,
      titleSpacing: 0,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            session.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          _ElapsedText(session: session),
        ],
      ),
      actions: [
        NsMoreButton(
          key: const Key('logger-more'),
          tooltip: 'Workout options',
          onPressed: _busy ? null : () => _workoutMenu(session),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: FilledButton(
            key: const Key('logger-finish'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: _busy
                ? null
                : () => session.activity != null
                      ? _finishActivity(session)
                      : _confirmEnd(session, false),
            child: const Text('Finish'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(activeWorkoutProvider);
    _prefetchImages(active.value?.session);
    return Scaffold(
      appBar: _appBar(active.value?.session),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: active.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: InsightCard(
                  icon: Icons.warning_amber_outlined,
                  text: const TextSpan(
                    text:
                        "Couldn't recover your workout. "
                        'No local data was deleted.',
                  ),
                  actionLabel: 'Try again',
                  onAction: () => ref.invalidate(activeWorkoutProvider),
                ),
              ),
            ),
            data: (current) => current == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('No unfinished workout.'),
                              TextButton(
                                onPressed: () => context.go('/train'),
                                child: const Text('Return to Train'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : _workoutBody(current.session, current.checkpoint),
          ),
        ),
      ),
    );
  }

  /// A paired Apple Watch with BeyondRep on it can follow this workout.
  bool get _watchAppInstalled {
    final d = ref.read(watchLinkStateProvider).device;
    return d.supported && d.paired && d.installed;
  }

  Widget _workoutBody(
    WorkoutSessionRecord session,
    WorkoutRecoveryCheckpoint checkpoint,
  ) {
    if (session.activity != null) {
      return ActivitySessionBody(
        session: session,
        error: _error,
        onReload: () {
          setState(() => _error = null);
          ref.invalidate(activeWorkoutProvider);
        },
      );
    }
    final paused = session.status == WorkoutStatus.paused;
    final byExercise = <String, List<WorkoutSetRecord>>{};
    for (final exercise in session.exercises) {
      byExercise[exercise.uuid] =
          session.sets.where((s) => s.exerciseUuid == exercise.uuid).toList()
            ..sort((a, b) => a.position.compareTo(b.position));
    }
    final askEffortSetUuid = _askEffortSetUuid(session.sets);
    final restActive =
        checkpoint.restStatus == RestTimerStatus.running ||
        checkpoint.restStatus == RestTimerStatus.paused;
    final restTimer = RestBar(
      key: ValueKey('${session.uuid}-${checkpoint.savedAtMs}'),
      checkpoint: checkpoint,
      enabled: !_busy && !paused,
      onSetRemaining: (seconds) => _perform(
        (a) => seconds > 0
            ? a.startRest(session, checkpoint, seconds)
            : a.clearRest(session, checkpoint),
      ),
      onSkip: () => _perform((a) => a.clearRest(session, checkpoint)),
    );
    // The set table has fixed column widths; on a 320 dp phone the page and
    // card margins shrink so the columns fit.
    final narrow = MediaQuery.sizeOf(context).width < 360;
    final list = ListView(
      padding: EdgeInsets.fromLTRB(
        narrow ? 8 : 16,
        8,
        narrow ? 8 : 16,
        40 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (_error != null)
          InsightCard(
            icon: Icons.warning_amber_outlined,
            text: TextSpan(text: _error),
            actionLabel: 'Reload latest',
            onAction: () {
              setState(() => _error = null);
              ref.invalidate(activeWorkoutProvider);
            },
          ),
        SessionStatsStrip(session: session),
        for (final exercise in session.exercises) ...[
          _ExerciseCard(
            key: ValueKey(exercise.uuid),
            exercise: exercise,
            sets: byExercise[exercise.uuid]!,
            enabled: !_busy && !paused,
            askEffortSetUuid: askEffortSetUuid,
            onSave: (updated, rest) =>
                _perform((a) => a.saveSet(session, updated, restSeconds: rest)),
            onRemove: (set) => _removeSet(session, set),
            onAddSet: () => _perform((a) => a.addPlannedSet(session, exercise)),
            onSwap: session.activity == null
                ? (subject) => _swap(session, exercise, subject)
                : null,
            onReorder: session.exercises.length > 1
                ? () => _reorder(session)
                : null,
            onRemoveExercise: () => _removeExercise(session, exercise),
          ),
          const SizedBox(height: 12),
        ],
        OutlinedButton.icon(
          onPressed: _busy || paused ? null : () => _chooseExercise(session),
          icon: const Icon(Icons.add_circle_outline),
          label: const Text('Add exercise'),
        ),
        if (session.exercises.isEmpty)
          const Padding(
            padding: EdgeInsets.all(18),
            child: Text('Add an exercise to log your first set.'),
          ),
      ],
    );
    // The list keeps its slot (first child) whether or not the rest bar is
    // shown, so the set rows keep their state.
    return Column(
      children: [
        Expanded(child: list),
        if (restActive)
          SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: restTimer,
            ),
          ),
      ],
    );
  }
}

/// The set to ask "How hard was that?" about: the most recently completed
/// working set (ties: higher position), when it has no effort yet.
String? _askEffortSetUuid(List<WorkoutSetRecord> sets) {
  WorkoutSetRecord? latest;
  for (final set in sets) {
    final at = set.completedAtUtc;
    if (set.status != WorkoutSetStatus.completed ||
        set.kind == WorkoutSetKind.warmup ||
        at == null) {
      continue;
    }
    final best = latest?.completedAtUtc;
    if (best == null ||
        at.isAfter(best) ||
        (at == best && set.position > latest!.position)) {
      latest = set;
    }
  }
  return latest != null && latest.rpe == null ? latest.uuid : null;
}

/// One exercise: header, rest choice, a SET / PREVIOUS / load / reps table and
/// an Add set action.
class _ExerciseCard extends ConsumerStatefulWidget {
  const _ExerciseCard({
    required this.exercise,
    required this.sets,
    required this.enabled,
    required this.askEffortSetUuid,
    required this.onSave,
    required this.onRemove,
    required this.onAddSet,
    this.onSwap,
    this.onReorder,
    required this.onRemoveExercise,
    super.key,
  });

  final WorkoutExerciseRecord exercise;
  final List<WorkoutSetRecord> sets;
  final bool enabled;

  /// The one set in the session that is asked about effort, if any.
  final String? askEffortSetUuid;
  final void Function(WorkoutSetRecord set, int? restSeconds) onSave;
  final Future<bool> Function(WorkoutSetRecord set) onRemove;
  final VoidCallback onAddSet;

  /// Null when the session cannot swap (an activity).
  final void Function(SwapSubject subject)? onSwap;

  /// Null with fewer than two exercises.
  final VoidCallback? onReorder;
  final VoidCallback onRemoveExercise;

  @override
  ConsumerState<_ExerciseCard> createState() => _ExerciseCardState();
}

class _ExerciseCardState extends ConsumerState<_ExerciseCard>
    with AutomaticKeepAliveClientMixin {
  /// Typed set drafts and the rest choice live in this card, so it stays
  /// alive when scrolled or reordered off screen.
  @override
  bool get wantKeepAlive => true;

  /// The planned rest of a plan or template row; 90 s without one.
  late int rest = widget.exercise.restSeconds ?? 90;

  Future<void> _chooseRest() async {
    final chosen = await showNsSheet<int>(
      context,
      heightFactor: 0.5,
      builder: (sheetContext) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          const SectionHeading('Rest after a recorded set'),
          for (final seconds in const [0, 60, 90, 120, 180])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: NsListCard(
                icon: seconds == rest
                    ? Icons.check_circle
                    : Icons.timer_outlined,
                title: seconds == 0 ? 'No rest timer' : '$seconds seconds',
                subtitle: seconds == 0
                    ? 'Do not start a countdown'
                    : 'Starts when you record a new set',
                onTap: () => Navigator.pop(sheetContext, seconds),
              ),
            ),
        ],
      ),
    );
    if (chosen != null && mounted) setState(() => rest = chosen);
  }

  Future<void> _menu(SwapSubject? swapSubject) async {
    // Leave the set fields: a field that is focused when a menu opens gets
    // focus back when it closes, and after a reorder its card may be off
    // screen with no place to scroll to.
    FocusManager.instance.primaryFocus?.unfocus();
    final choice = await showNsActionSheet<String>(
      context,
      title: widget.exercise.nameSnapshot,
      actions: [
        if (swapSubject != null)
          const NsAction(value: 'swap', label: 'Swap', icon: Icons.swap_horiz),
        if (widget.onReorder != null)
          const NsAction(
            value: 'reorder',
            label: 'Reorder exercises',
            icon: Icons.swap_vert,
          ),
        NsAction(
          value: 'rest',
          label: rest == 0 ? 'Rest time · off' : 'Rest time · $rest s',
          icon: Icons.timer_outlined,
        ),
        const NsAction(
          value: 'remove',
          label: 'Remove exercise',
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'swap':
        widget.onSwap!(swapSubject!);
      case 'reorder':
        widget.onReorder!();
      case 'rest':
        await _chooseRest();
      case 'remove':
        widget.onRemoveExercise();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final muted = theme.mutedColor;
    final previous = ref.watch(
      previousSetsProvider(widget.exercise.definitionUuid),
    );
    final definitions = {
      for (final e
          in ref.watch(trainLibraryProvider).asData?.value.exercises ??
              const <ExerciseRecord>[])
        e.uuid: e,
    };
    // A warm-up or stretch, by its definition only: a live exercise with no
    // definition and only warm-up sets may still be a lift.
    final nonTraining =
        definitions[widget.exercise.definitionUuid]?.isNonTraining ?? false;
    // A non-training exercise is timed with no load, whatever its sets hold.
    final measure = nonTraining
        ? ExerciseMeasure.seconds
        : exerciseMeasureOf(widget.exercise, widget.sets, definitions);
    final showsLoad =
        !nonTraining &&
        exerciseShowsLoad(widget.exercise, widget.sets, definitions);
    final timed = measure == ExerciseMeasure.seconds && !showsLoad;
    final swapSubject = widget.onSwap == null
        ? null
        : swapSubjectFor(
            definitionUuid: widget.exercise.definitionUuid,
            local: definitions.values.toList(),
            catalog: safeCatalogState(() => ref.watch(catalogStateProvider))
                .snapshot,
          );
    final clock = ref.watch(timedSetClockProvider);
    final preferredUnit = ref.watch(weightUnitProvider);
    // A set with no load yet will be typed in the Weight unit setting.
    final units = widget.sets
        .map((e) => e.loadGrams == null ? preferredUnit : e.inputUnit)
        .toSet();
    final bodyweight =
        measure == ExerciseMeasure.reps &&
        bodyweightShare(widget.exercise) != null;
    final unitHeader = units.length > 1
        ? 'Load'
        : (units.firstOrNull == LoadUnit.lb ? 'lb' : 'kg');
    // Added weight is optional on bodyweight exercises; the body counts too.
    final loadHeader = bodyweight ? '+$unitHeader' : unitHeader;
    var working = 0;
    final numbers = <String, int>{};
    for (final (index, set) in widget.sets.indexed) {
      if (set.kind != WorkoutSetKind.warmup) working++;
      numbers[set.uuid] = nonTraining
          ? index + 1
          : working == 0
          ? 1
          : working;
    }
    TextStyle? head(BuildContext c) =>
        theme.textTheme.labelMedium?.copyWith(color: muted);
    return Card(
      margin: MediaQuery.sizeOf(context).width < 360 ? EdgeInsets.zero : null,
      child: Padding(
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 360 ? 8 : 16,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExerciseHeader(
              name: widget.exercise.nameSnapshot,
              definitionUuid: widget.exercise.definitionUuid,
              equipment: widget.exercise.equipmentSnapshot,
              trailing: NsMoreButton(
                key: ValueKey('exercise-more-${widget.exercise.uuid}'),
                tooltip: 'Options for ${widget.exercise.nameSnapshot}',
                onPressed: widget.enabled ? () => _menu(swapSubject) : null,
              ),
            ),
            const SizedBox(height: 12),
            if (bodyweight && widget.sets.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(
                  'Added weight is optional. Leave it empty for bodyweight.',
                  key: ValueKey('added-weight-note-${widget.exercise.uuid}'),
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            if (widget.sets.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: SetEditorTile.badgeWidth,
                      child: Center(child: Text('Set', style: head(context))),
                    ),
                    const SizedBox(width: SetEditorTile.gap),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Previous', style: head(context)),
                      ),
                    ),
                    const SizedBox(width: SetEditorTile.gap),
                    SizedBox(
                      width: SetEditorTile.loadWidth,
                      child: Center(
                        child: Text(
                          timed ? 'Timer' : loadHeader,
                          style: head(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: SetEditorTile.gap),
                    SizedBox(
                      width: SetEditorTile.repsWidth,
                      child: Center(
                        child: Text(
                          switch (measure) {
                            ExerciseMeasure.seconds => 'Sec',
                            ExerciseMeasure.metres => 'm',
                            ExerciseMeasure.reps => 'Reps',
                          },
                          // Screen readers say the unit in full.
                          semanticsLabel: switch (measure) {
                            ExerciseMeasure.seconds => 'Seconds',
                            ExerciseMeasure.metres => 'Metres',
                            ExerciseMeasure.reps => null,
                          },
                          style: head(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: SetEditorTile.gap),
                    SizedBox(
                      width: SetEditorTile.checkWidth,
                      child: Icon(Icons.check, size: 16, color: muted),
                    ),
                  ],
                ),
              ),
            for (var index = 0; index < widget.sets.length; index++)
              SetEditorTile(
                key: ValueKey(widget.sets[index].uuid),
                record: widget.sets[index],
                number: numbers[widget.sets[index].uuid]!,
                previous: index < previous.length ? previous[index] : null,
                preferredUnit: preferredUnit,
                enabled: widget.enabled,
                askEffort: widget.sets[index].uuid == widget.askEffortSetUuid,
                effortEditable: true,
                laterSetDone: widget.sets
                    .skip(index + 1)
                    .any((s) => s.status == WorkoutSetStatus.completed),
                measure: measure,
                showsLoad: showsLoad,
                nonTraining: nonTraining,
                requiresLoad:
                    measure == ExerciseMeasure.reps &&
                    exerciseRequiresExternalLoad(
                      inputMode:
                          definitions[widget.exercise.definitionUuid]
                              ?.inputMode ??
                          'reps_load',
                      equipment:
                          definitions[widget.exercise.definitionUuid]
                              ?.equipment ??
                          widget.exercise.equipmentSnapshot,
                    ),
                now: clock,
                restSeconds: rest,
                onSave: widget.onSave,
                onRemove: () => widget.onRemove(widget.sets[index]),
              ),
            const SizedBox(height: 10),
            AddSetButton(onPressed: widget.enabled ? widget.onAddSet : null),
          ],
        ),
      ),
    );
  }
}

/// Full-width outlined "Add set" action under a set table. A null
/// [onPressed] disables it.
class AddSetButton extends StatelessWidget {
  const AddSetButton({required this.onPressed, super.key});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
      onPressed: onPressed,
      icon: const Icon(Icons.add),
      label: const Text('Add set'),
    ),
  );
}

/// One set as a table row: badge (tap for options), previous (tap to reuse),
/// load, reps and a check that records it.
class SetEditorTile extends StatefulWidget {
  const SetEditorTile({
    required this.record,
    required this.enabled,
    required this.onSave,
    this.onRemove,
    this.number,
    this.previous,
    this.restSeconds = 90,
    bool timed = false,
    ExerciseMeasure? measure,
    bool? showsLoad,
    this.nonTraining = false,
    this.requiresLoad = false,
    this.askEffort = false,
    this.effortEditable = false,
    this.allowDrops = true,
    this.laterSetDone = false,
    this.now = DateTime.now,
    this.preferredUnit = LoadUnit.kg,
    super.key,
  }) : measure =
           measure ?? (timed ? ExerciseMeasure.seconds : ExerciseMeasure.reps),
       showsLoad = showsLoad ?? !timed;

  static const badgeWidth = 44.0;
  static const loadWidth = 80.0;
  static const repsWidth = 68.0;
  static const checkWidth = 48.0;
  static const gap = 8.0;

  final WorkoutSetRecord record;
  final bool enabled;
  final void Function(WorkoutSetRecord set, int? restSeconds) onSave;

  /// The Weight unit setting: a set with no load yet is typed in it. A set
  /// with a load keeps the unit it was logged in.
  final LoadUnit preferredUnit;

  /// Deletes the set (asking first when needed); true once it is gone. Null
  /// hides the remove action and disables swiping.
  final Future<bool> Function()? onRemove;

  /// Working-set number shown on the badge; defaults to position + 1.
  final int? number;

  /// Same-position set from the last completed session of this exercise.
  final WorkoutSetRecord? previous;

  /// Countdown started when a not-yet-recorded set is recorded. 0 = none.
  final int restSeconds;

  /// What the set is logged in: reps, seconds (with a stopwatch) or whole
  /// metres. `timed: true` is shorthand for seconds with no load (the watch
  /// mirror).
  final ExerciseMeasure measure;

  /// The set has a load field: reps sets, and loaded time or distance
  /// (`duration_load`, `distance_load`), where the load is optional.
  final bool showsLoad;

  /// Seconds with no load: the stopwatch takes the load's column.
  bool get timed => measure == ExerciseMeasure.seconds && !showsLoad;

  /// A warm-up or stretch: every set is a warm-up, numbered, with no set
  /// type, load unit, effort or drops to choose.
  final bool nonTraining;

  /// A completed rep set for this exercise must carry a positive external load.
  final bool requiresLoad;

  /// Show the optional effort question under this set. Only the logger page
  /// sets it; the watch mirror never asks.
  final bool askEffort;

  /// The effort pills may show and save, and the tag reopens them. Only the
  /// logger page sets it; elsewhere the tag is read-only and nothing asks.
  final bool effortEditable;

  /// Drops may be added to this set. The watch mirror turns it off: a
  /// watch-led set cannot carry drops yet.
  final bool allowDrops;

  /// A later set of the exercise is already done: the person has moved on, so
  /// no new drop is offered on this one (drops it already has stay visible).
  final bool laterSetDone;

  /// Wall-clock source for the stopwatch.
  final DateTime Function() now;

  @override
  State<SetEditorTile> createState() => _SetEditorTileState();
}

/// One drop line being typed: a lighter load lifted straight after the main
/// reps, still part of the same set.
class _DropDraft {
  _DropDraft({String weight = '', String reps = ''})
    : weight = TextEditingController(text: weight),
      reps = TextEditingController(text: reps);

  final TextEditingController weight;
  final TextEditingController reps;

  void dispose() {
    weight.dispose();
    reps.dispose();
  }
}

class _SetEditorTileState extends State<SetEditorTile> {
  late final TextEditingController reps;
  late final TextEditingController seconds;
  late final TextEditingController metres;
  late final TextEditingController weight;
  late final TextEditingController rpe;
  late LoadUnit unit;
  late WorkoutSetKind kind;
  String? error;

  /// Drop lines typed under the set. Drafts until the set is recorded.
  final List<_DropDraft> _drops = [];

  /// The tag was tapped: show the effort chips again.
  bool _effortOpen = false;

  /// A running stopwatch is a draft, like typed values: it is never saved
  /// until the set is recorded.
  Timer? _ticker;
  DateTime? _startedAt;

  @override
  void initState() {
    super.initState();
    final s = widget.record;
    unit = _startUnit(s);
    kind = widget.nonTraining
        ? WorkoutSetKind.warmup
        : s.kind == WorkoutSetKind.unknown
        ? WorkoutSetKind.working
        : s.kind;
    reps = TextEditingController(text: s.reps?.toString() ?? '');
    seconds = TextEditingController(text: s.durationSeconds?.toString() ?? '');
    metres = TextEditingController(text: s.distanceMeters?.toString() ?? '');
    weight = TextEditingController(text: _savedWeightText(s.loadGrams, unit));
    rpe = TextEditingController(text: s.rpe?.toString() ?? '');
    _loadDrops(s.drops);
  }

  void _loadDrops(List<SetDrop> saved) {
    for (final d in _drops) {
      d.dispose();
    }
    _drops
      ..clear()
      ..addAll([
        for (final d in saved)
          _DropDraft(
            weight: _savedWeightText(d.loadGrams, unit),
            reps: d.reps.toString(),
          ),
      ]);
  }

  bool get _canDrop =>
      widget.allowDrops &&
      !widget.nonTraining &&
      !widget.laterSetDone &&
      widget.enabled &&
      widget.measure == ExerciseMeasure.reps &&
      kind == WorkoutSetKind.working &&
      _drops.length < maxSetDrops;

  /// Adds a drop line. Its weight starts at 80% of the line above (the main
  /// weight for the first drop), rounded to a plate step, and is editable.
  void _addDrop() {
    if (!_canDrop) return;
    final above = _drops.isEmpty ? weight.text : _drops.last.weight.text;
    final value = double.tryParse(above.trim());
    var text = '';
    if (value != null && value.isFinite && value > 0) {
      final step = unit == LoadUnit.kg ? 2.5 : 5.0;
      final dropped = ((value * 0.8) / step).round() * step;
      if (dropped > 0) {
        text = _savedWeightText(LoadUnits.toGrams(dropped, unit), unit);
      }
    }
    setState(() {
      _drops.add(_DropDraft(weight: text));
      error = null;
    });
  }

  void _removeDrop(int index) {
    setState(() => _drops.removeAt(index).dispose());
    _autoSaveDrops(immediately: true);
  }

  Timer? _dropSaveTimer;

  /// On a set that is already saved there is no second tick to press for a
  /// drop, so a valid change to the drop lines saves itself (after a short
  /// pause while typing). A half-typed line is left alone, never an error.
  void _autoSaveDrops({bool immediately = false}) {
    _dropSaveTimer?.cancel();
    if (widget.record.status != WorkoutSetStatus.completed) return;
    if (immediately) {
      _record(silent: true);
    } else {
      _dropSaveTimer = Timer(
        const Duration(milliseconds: 700),
        () => mounted ? _record(silent: true) : null,
      );
    }
  }

  /// The drops the lines currently hold; an untouched line is no drop, and
  /// null means a line is half filled in or invalid.
  List<SetDrop>? _parseDrops() {
    final drops = <SetDrop>[];
    for (final d in _drops) {
      final w = d.weight.text.trim();
      final r = d.reps.text.trim();
      if (w.isEmpty && r.isEmpty) continue; // an untouched line is no drop
      final dw = double.tryParse(w);
      final dr = int.tryParse(r);
      if (dw == null || !dw.isFinite || dw < 0 || dr == null || dr < 1) {
        return null;
      }
      drops.add(SetDrop(loadGrams: LoadUnits.toGrams(dw, unit), reps: dr));
    }
    return drops;
  }

  /// "↓ 50 × 4, 40 × 3" for the Previous column; null when none.
  String? _dropsText(WorkoutSetRecord p) {
    if (p.drops.isEmpty) return null;
    final u = p.inputUnit == LoadUnit.lb ? LoadUnit.lb : LoadUnit.kg;
    String load(int grams) {
      var text = _savedWeightText(grams, u);
      if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
      return text;
    }

    return '↓ ${p.drops.map((d) => '${load(d.loadGrams)} × ${d.reps}').join(', ')}';
  }

  /// A set with no load starts in the Weight unit setting; a loaded set in
  /// the unit it was typed in.
  LoadUnit _startUnit(WorkoutSetRecord s) => s.loadGrams == null
      ? widget.preferredUnit
      : s.inputUnit == LoadUnit.unknown
      ? LoadUnit.kg
      : s.inputUnit;

  /// Keep unsaved drafts on unrelated session revisions; only refresh the
  /// editor when this set's committed values actually change.
  @override
  void didUpdateWidget(covariant SetEditorTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The setting loaded or changed: follow it while nothing is typed.
    if (widget.preferredUnit != oldWidget.preferredUnit &&
        widget.record.loadGrams == null &&
        weight.text.trim().isEmpty &&
        _drops.isEmpty) {
      unit = widget.preferredUnit;
    }
    final before = oldWidget.record;
    final after = widget.record;
    final sameValues =
        before.reps == after.reps &&
        before.durationSeconds == after.durationSeconds &&
        before.distanceMeters == after.distanceMeters &&
        before.loadGrams == after.loadGrams &&
        before.rpe == after.rpe &&
        before.status == after.status &&
        before.inputUnit == after.inputUnit &&
        listEquals(before.drops, after.drops) &&
        before.completedAtUtc == after.completedAtUtc;
    if (widget.askEffort != oldWidget.askEffort || before.rpe != after.rpe) {
      _effortOpen = false;
    }
    if (sameValues && before.kind == after.kind) {
      return;
    }
    // Our own drop autosave came back: the lines already show it, so keep
    // them (and any half-typed line below) instead of rebuilding them.
    if (before.status == after.status &&
        before.reps == after.reps &&
        before.durationSeconds == after.durationSeconds &&
        before.distanceMeters == after.distanceMeters &&
        before.loadGrams == after.loadGrams &&
        before.rpe == after.rpe &&
        before.inputUnit == after.inputUnit &&
        before.kind == after.kind &&
        listEquals(_parseDrops(), after.drops)) {
      return;
    }
    if (sameValues) {
      // Only the set type was committed (_changeKind): follow it, but keep
      // whatever the user has typed and not yet saved.
      kind = after.kind == WorkoutSetKind.unknown
          ? WorkoutSetKind.working
          : after.kind;
      return;
    }
    // The committed set changed under a running stopwatch: stop it so a later
    // tick cannot write into the new state.
    _ticker?.cancel();
    _ticker = null;
    _startedAt = null;
    unit = _startUnit(after);
    kind = after.kind == WorkoutSetKind.unknown
        ? WorkoutSetKind.working
        : after.kind;
    reps.text = after.reps?.toString() ?? '';
    seconds.text = after.durationSeconds?.toString() ?? '';
    metres.text = after.distanceMeters?.toString() ?? '';
    weight.text = _savedWeightText(after.loadGrams, unit);
    rpe.text = after.rpe?.toString() ?? '';
    _loadDrops(after.drops);
    error = null;
  }

  static String _savedWeightText(int? grams, LoadUnit unit) {
    if (grams == null) return '';
    // Display the shortest readable value that re-encodes to the exact
    // persisted integer grams. For example, 102058 g becomes 225 lb,
    // not 224.99938 lb. Higher precision is used only when necessary.
    final load = LoadUnits.fromGrams(grams, unit);
    final limit = unit == LoadUnit.kg ? 3 : 5;
    var output = load.toStringAsFixed(limit);
    for (var digits = 1; digits <= limit; digits++) {
      final candidate = load.toStringAsFixed(digits);
      if (LoadUnits.toGrams(double.parse(candidate), unit) == grams) {
        output = candidate;
        break;
      }
    }
    // Keep at least one decimal place for familiar loads like 225.0 lb.
    while (output.contains('.') &&
        output.endsWith('0') &&
        output.split('.').last.length > 1) {
      output = output.substring(0, output.length - 1);
    }
    return output;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _dropSaveTimer?.cancel();
    reps.dispose();
    seconds.dispose();
    metres.dispose();
    weight.dispose();
    rpe.dispose();
    for (final d in _drops) {
      d.dispose();
    }
    super.dispose();
  }

  int _elapsedSeconds() {
    final elapsed = widget.now().difference(_startedAt!).inSeconds;
    return elapsed < 1 ? 1 : elapsed;
  }

  void _startTimer() {
    _startedAt = widget.now();
    seconds.clear();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => seconds.text = _elapsedSeconds().toString());
    });
    setState(() => error = null);
  }

  /// Keeps the elapsed value in the field; at least 1 s, never 0.
  void _stopTimer() {
    if (_startedAt == null) return;
    _ticker?.cancel();
    _ticker = null;
    final value = _elapsedSeconds();
    _startedAt = null;
    setState(() => seconds.text = value.toString());
  }

  void _toggleTimer() => _startedAt == null ? _startTimer() : _stopTimer();

  String _timerTooltip() => _startedAt == null
      ? 'Start timer for set ${widget.record.position + 1}'
      : 'Stop timer for set ${widget.record.position + 1}';

  void _record({bool silent = false}) {
    if (widget.measure != ExerciseMeasure.reps) {
      _recordMeasured();
      return;
    }
    final count = int.tryParse(reps.text.trim());
    final load = weight.text.trim().isEmpty
        ? null
        : double.tryParse(weight.text.trim());
    final effort = rpe.text.trim().isEmpty
        ? null
        : double.tryParse(rpe.text.trim());
    final parsedDrops = _parseDrops();
    final dropsOk = parsedDrops != null;
    final drops = parsedDrops ?? const <SetDrop>[];
    final problem = reps.text.trim().isEmpty
        ? 'Enter the reps.'
        : count == null || count < 0
        ? 'Reps must be a whole number.'
        : widget.requiresLoad && weight.text.trim().isEmpty
        ? 'Enter a weight greater than zero.'
        : weight.text.trim().isNotEmpty &&
              (load == null || !load.isFinite || load < 0)
        ? 'Weight must be a valid number.'
        : widget.requiresLoad && load! <= 0
        ? 'Enter a weight greater than zero.'
        : !dropsOk
        ? 'Give each drop a weight and reps, or remove it.'
        : rpe.text.trim().isNotEmpty && effort == null
        ? 'Effort (RPE) must be a number.'
        : null;
    if (problem != null) {
      if (!silent) setState(() => error = problem);
      return;
    }
    try {
      final s = widget.record;
      final updated = WorkoutSetRecord(
        uuid: s.uuid,
        exerciseUuid: s.exerciseUuid,
        position: s.position,
        kind: kind,
        status: WorkoutSetStatus.completed,
        reps: count,
        loadGrams: load == null ? null : LoadUnits.toGrams(load, unit),
        inputUnit: unit,
        rpe: effort,
        drops: kind == WorkoutSetKind.working ? drops : const [],
        completedAtUtc: s.completedAtUtc ?? DateTime.now().toUtc(),
      );
      updated.validate();
      widget.onSave(
        updated,
        s.status == WorkoutSetStatus.planned && widget.restSeconds > 0
            ? widget.restSeconds
            : null,
      );
    } catch (_) {
      if (!silent) {
        setState(() => error = 'Check that the values are in the valid range.');
      }
    }
  }

  /// Records a set logged in seconds or metres, with the optional load when
  /// the exercise takes one. Seconds and metres never carry drops.
  void _recordMeasured() {
    _stopTimer();
    final inMetres = widget.measure == ExerciseMeasure.metres;
    final field = inMetres ? metres : seconds;
    final count = int.tryParse(field.text.trim());
    final typedWeight = widget.showsLoad ? weight.text.trim() : '';
    final load = typedWeight.isEmpty ? null : double.tryParse(typedWeight);
    final effort = rpe.text.trim().isEmpty
        ? null
        : double.tryParse(rpe.text.trim());
    final problem = field.text.trim().isEmpty
        ? (inMetres ? 'Enter the metres.' : 'Enter the seconds.')
        : count == null || count < 0
        ? (inMetres
              ? 'Metres must be a whole number.'
              : 'Seconds must be a whole number.')
        : typedWeight.isNotEmpty && (load == null || !load.isFinite || load < 0)
        ? 'Weight must be a valid number.'
        : rpe.text.trim().isNotEmpty && effort == null
        ? 'Effort (RPE) must be a number.'
        : null;
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    try {
      final s = widget.record;
      final updated = WorkoutSetRecord(
        uuid: s.uuid,
        exerciseUuid: s.exerciseUuid,
        position: s.position,
        kind: kind,
        status: WorkoutSetStatus.completed,
        durationSeconds: inMetres ? null : count,
        distanceMeters: inMetres ? count : null,
        loadGrams: load == null ? null : LoadUnits.toGrams(load, unit),
        inputUnit: unit,
        rpe: effort,
        completedAtUtc: s.completedAtUtc ?? DateTime.now().toUtc(),
      );
      updated.validate();
      widget.onSave(
        updated,
        s.status == WorkoutSetStatus.planned && widget.restSeconds > 0
            ? widget.restSeconds
            : null,
      );
    } catch (_) {
      setState(() => error = 'Check that the values are in the valid range.');
    }
  }

  /// Saves the committed set with the chosen effort. Unsaved edits in the
  /// fields are not part of it; the committed values replace them.
  void _chooseEffort(EffortChoice choice) {
    final s = widget.record;
    setState(() => _effortOpen = false);
    widget.onSave(
      WorkoutSetRecord(
        uuid: s.uuid,
        exerciseUuid: s.exerciseUuid,
        position: s.position,
        kind: s.kind == WorkoutSetKind.unknown
            ? WorkoutSetKind.working
            : s.kind,
        status: s.status,
        reps: s.reps,
        durationSeconds: s.durationSeconds,
        distanceMeters: s.distanceMeters,
        loadGrams: s.loadGrams,
        inputUnit: s.inputUnit == LoadUnit.unknown ? LoadUnit.kg : s.inputUnit,
        rpe: choice.rpe,
        drops: s.drops,
        completedAtUtc: s.completedAtUtc,
      ),
      null,
    );
  }

  Widget _effort(ThemeData theme) {
    final s = widget.record;
    final label = 'Set ${widget.number ?? s.position + 1} effort';
    final current = EffortChoice.fromRpe(s.rpe);
    // "Reps left" hints mean nothing for a set of seconds or metres.
    final repHints = widget.measure == ExerciseMeasure.reps;
    final open = widget.effortEditable && (widget.askEffort || _effortOpen);
    if (open) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: _effortOpen && !widget.askEffort
                  ? () => setState(() => _effortOpen = false)
                  : null,
              child: Text(
                'How hard was that? (optional)',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.mutedColor,
                ),
              ),
            ),
            const SizedBox(height: 4),
            NsChoicePills<EffortChoice>(
              selected: current,
              onSelected: widget.enabled ? _chooseEffort : null,
              options: [
                for (final choice in EffortChoice.values)
                  NsPill(
                    choice,
                    choice.word,
                    detail: repHints ? choice.hint : null,
                    semanticsLabel: repHints
                        ? '$label: ${choice.word}, ${choice.spokenHint}'
                        : '$label: ${choice.word}',
                  ),
              ],
            ),
          ],
        ),
      );
    }
    final rpeValue = s.rpe;
    if (rpeValue == null) return const SizedBox.shrink();
    final text = !repHints && current != null
        ? current.word
        : effortTagText(rpeValue);
    final spoken = current == null ? text : current.word;
    if (!widget.effortEditable) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: NsTag(text),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: true,
        label: '$label $spoken, change',
        excludeSemantics: true,
        onTap: widget.enabled ? () => setState(() => _effortOpen = true) : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: widget.enabled
              ? () => setState(() => _effortOpen = true)
              : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: NsTag(text),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// "45 s", "20 m", "60kg · 20 m" or "60kg × 8".
  String _previousText(WorkoutSetRecord p) {
    final measured = _measuredText(p);
    if (measured != null) {
      if (p.loadGrams == null) return measured;
      return '${_loadText(p)}${_unitText(p)} · $measured';
    }
    final count = p.reps?.toString() ?? '?';
    if (p.loadGrams == null) return '$count reps';
    return '${_loadText(p)}${_unitText(p)} × $count';
  }

  /// [_previousText] for the narrow Previous cell: without the unit when it
  /// is the one this set is entered in, as the column header names it.
  String _previousCellText(WorkoutSetRecord p) {
    final lb = p.inputUnit == LoadUnit.lb;
    if (p.loadGrams == null || lb != (unit == LoadUnit.lb)) {
      return _previousText(p);
    }
    final measured = _measuredText(p);
    if (measured != null) return '${_loadText(p)} · $measured';
    return '${_loadText(p)} × ${p.reps?.toString() ?? '?'}';
  }

  /// The distance or seconds of [p], null for a reps set. Distance leads, as
  /// in history, because a distance set may also carry seconds.
  static String? _measuredText(WorkoutSetRecord p) {
    final metresValue = p.distanceMeters;
    if (metresValue != null) return formatSetDistance(metresValue);
    final secondsValue = p.durationSeconds;
    return secondsValue == null ? null : formatDurationSeconds(secondsValue);
  }

  static String _unitText(WorkoutSetRecord p) =>
      p.inputUnit == LoadUnit.lb ? 'lb' : 'kg';

  static String _loadText(WorkoutSetRecord p) {
    final load = _savedWeightText(p.loadGrams, p.inputUnit);
    return load.endsWith('.0') ? load.substring(0, load.length - 2) : load;
  }

  void _usePrevious(WorkoutSetRecord p) {
    setState(() {
      unit = p.inputUnit == LoadUnit.unknown ? LoadUnit.kg : p.inputUnit;
      switch (widget.measure) {
        case ExerciseMeasure.seconds:
          _stopTimer();
          seconds.text = p.durationSeconds?.toString() ?? '';
        case ExerciseMeasure.metres:
          metres.text = p.distanceMeters?.toString() ?? '';
        case ExerciseMeasure.reps:
          reps.text = p.reps?.toString() ?? '';
      }
      weight.text = _savedWeightText(p.loadGrams, unit);
      if (widget.measure == ExerciseMeasure.reps &&
          kind == WorkoutSetKind.working) {
        _loadDrops(p.drops);
      }
      error = null;
    });
  }

  /// Warm-up vs working changes the badge and every later working-set number,
  /// so it is saved at once; typed-but-unsaved reps and load stay drafts.
  void _changeKind(WorkoutSetKind next) {
    if (next == kind) return;
    final s = widget.record;
    setState(() {
      kind = next;
      // Only a working set can have drops.
      if (next != WorkoutSetKind.working) _loadDrops(const []);
    });
    widget.onSave(
      WorkoutSetRecord(
        uuid: s.uuid,
        exerciseUuid: s.exerciseUuid,
        position: s.position,
        kind: next,
        status: s.status,
        reps: s.reps,
        durationSeconds: s.durationSeconds,
        distanceMeters: s.distanceMeters,
        loadGrams: s.loadGrams,
        inputUnit: s.inputUnit,
        rpe: s.rpe,
        drops: next == WorkoutSetKind.working ? s.drops : const [],
        completedAtUtc: s.completedAtUtc,
      ),
      null,
    );
  }

  Future<void> _options() async {
    final s = widget.record;
    await showNsSheet<void>(
      context,
      heightFactor: 0.7,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refresh) => Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                children: [
                  SectionHeading('Set ${s.position + 1} options'),
                  if (!widget.nonTraining) ...[
                    NsDropdown<WorkoutSetKind>(
                      value: kind,
                      label: 'Set type',
                      onChanged: (value) {
                        _changeKind(value);
                        refresh(() {});
                      },
                      options: const [
                        NsOption(WorkoutSetKind.working, 'Working'),
                        NsOption(WorkoutSetKind.warmup, 'Warm-up'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    NsDropdown<LoadUnit>(
                      value: unit,
                      label: 'Load unit',
                      onChanged: (next) {
                        if (next == unit) return;
                        final entered = double.tryParse(weight.text.trim());
                        if (entered != null &&
                            entered >= 0 &&
                            entered.isFinite) {
                          final grams = LoadUnits.toGrams(entered, unit);
                          weight.text = _savedWeightText(grams, next);
                        }
                        // Drop weights are typed in the same unit as the set.
                        for (final d in _drops) {
                          final typed = double.tryParse(d.weight.text.trim());
                          if (typed != null && typed >= 0 && typed.isFinite) {
                            d.weight.text = _savedWeightText(
                              LoadUnits.toGrams(typed, unit),
                              next,
                            );
                          }
                        }
                        setState(() => unit = next);
                        refresh(() {});
                      },
                      options: const [
                        NsOption(LoadUnit.kg, 'Kilograms (kg)'),
                        NsOption(LoadUnit.lb, 'Pounds (lb)'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    NsTextField(
                      key: ValueKey('rpe-${s.uuid}'),
                      controller: rpe,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      label: 'Effort (RPE, optional)',
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (s.status == WorkoutSetStatus.planned)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NsListCard(
                        icon: Icons.skip_next_outlined,
                        title: 'Skip set',
                        subtitle: 'Leave it out of this workout\'s totals',
                        onTap: () {
                          Navigator.pop(sheetContext);
                          widget.onSave(skippedSet(s), null);
                        },
                      ),
                    ),
                  if (widget.onRemove != null)
                    NsListCard(
                      icon: Icons.delete_outline,
                      title: 'Remove set',
                      subtitle: 'Delete this set from the workout',
                      onTap: () {
                        Navigator.pop(sheetContext);
                        widget.onRemove!();
                      },
                    ),
                  if (_canDrop)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: NsListCard(
                        icon: Icons.arrow_downward,
                        title: 'Add a drop',
                        subtitle: 'A lighter weight right after, no rest',
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _addDrop();
                        },
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A drop line under the set, its weight and reps aligned with the columns
  /// above and a remove button where the check is.
  Widget _dropRow(ThemeData theme, int index) {
    final s = widget.record;
    final draft = _drops[index];
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          const SizedBox(width: SetEditorTile.badgeWidth + SetEditorTile.gap),
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 32,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Drop',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: SetEditorTile.gap),
          SizedBox(
            width: SetEditorTile.loadWidth,
            child: NsTextField(
              key: ValueKey('drop-weight-${s.uuid}-$index'),
              controller: draft.weight,
              onChanged: (_) => _autoSaveDrops(),
              dense: true,
              tabular: true,
              textAlign: TextAlign.center,
              enabled: widget.enabled,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
          ),
          const SizedBox(width: SetEditorTile.gap),
          SizedBox(
            width: SetEditorTile.repsWidth,
            child: NsTextField(
              key: ValueKey('drop-reps-${s.uuid}-$index'),
              controller: draft.reps,
              onChanged: (_) => _autoSaveDrops(),
              dense: true,
              tabular: true,
              textAlign: TextAlign.center,
              enabled: widget.enabled,
              keyboardType: TextInputType.number,
            ),
          ),
          const SizedBox(width: SetEditorTile.gap),
          SizedBox(
            width: SetEditorTile.checkWidth,
            child: IconButton(
              tooltip: 'Remove drop ${index + 1}',
              onPressed: widget.enabled ? () => _removeDrop(index) : null,
              icon: const Icon(Icons.close, size: 18),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.record;
    final theme = Theme.of(context);
    final done = s.status == WorkoutSetStatus.completed;
    final skipped = s.status == WorkoutSetStatus.skipped;
    final warm = kind == WorkoutSetKind.warmup;
    // A non-training set is a warm-up by kind but is shown by its number.
    final warmBadge = warm && !widget.nonTraining;
    final number = widget.number ?? s.position + 1;
    final badgeColor = warmBadge
        ? theme.cautionColor
        : theme.colorScheme.onSurface;
    final previous = widget.previous;
    final hintStyle = TextStyle(color: theme.mutedColor.withValues(alpha: .6));
    final row = Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      decoration: BoxDecoration(
        color: done ? theme.accentSoftColor : null,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: SetEditorTile.badgeWidth,
                child: Tooltip(
                  message: 'Set ${s.position + 1} options',
                  child: Material(
                    color: theme.colorScheme.onSurface.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: widget.enabled ? _options : null,
                      child: SizedBox(
                        height: 48,
                        child: Center(
                          child: Text(
                            warmBadge ? 'W' : '$number',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: skipped ? theme.mutedColor : badgeColor,
                              decoration: skipped
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: SetEditorTile.gap),
              Expanded(
                child: previous == null
                    ? Center(
                        child: Text(
                          skipped ? 'Skipped' : '—',
                          style: hintStyle,
                        ),
                      )
                    : Tooltip(
                        message: 'Use previous ${_previousText(previous)}',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: widget.enabled
                              ? () => _usePrevious(previous)
                              : null,
                          child: SizedBox(
                            height: 48,
                            // The column is narrow on a phone: shrink a long
                            // value to fit rather than cut it off.
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _previousCellText(previous),
                                      maxLines: 1,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(color: theme.mutedColor),
                                    ),
                                    if (_dropsText(previous) != null)
                                      Text(
                                        _dropsText(previous)!,
                                        maxLines: 1,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(color: theme.mutedColor),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: SetEditorTile.gap),
              SizedBox(
                width: SetEditorTile.loadWidth,
                child: widget.timed
                    ? Center(
                        child: IconButton.filledTonal(
                          tooltip: _timerTooltip(),
                          onPressed: widget.enabled ? _toggleTimer : null,
                          icon: Icon(
                            _startedAt == null ? Icons.play_arrow : Icons.stop,
                          ),
                        ),
                      )
                    : widget.showsLoad
                    ? NsTextField(
                        key: ValueKey('weight-${s.uuid}'),
                        controller: weight,
                        dense: true,
                        tabular: true,
                        textAlign: TextAlign.center,
                        enabled: widget.enabled,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        hint: previous?.loadGrams == null
                            ? null
                            : _savedWeightText(previous!.loadGrams, unit),
                      )
                    : null,
              ),
              const SizedBox(width: SetEditorTile.gap),
              SizedBox(
                width: SetEditorTile.repsWidth,
                child: switch (widget.measure) {
                  ExerciseMeasure.seconds => NsTextField(
                    key: ValueKey('seconds-${s.uuid}'),
                    controller: seconds,
                    dense: true,
                    tabular: true,
                    textAlign: TextAlign.center,
                    enabled: widget.enabled,
                    keyboardType: TextInputType.number,
                    hint: previous?.durationSeconds?.toString(),
                  ),
                  ExerciseMeasure.metres => NsTextField(
                    key: ValueKey('metres-${s.uuid}'),
                    controller: metres,
                    dense: true,
                    tabular: true,
                    textAlign: TextAlign.center,
                    enabled: widget.enabled,
                    keyboardType: TextInputType.number,
                    hint: previous?.distanceMeters?.toString(),
                  ),
                  ExerciseMeasure.reps => NsTextField(
                    key: ValueKey('reps-${s.uuid}'),
                    controller: reps,
                    dense: true,
                    tabular: true,
                    textAlign: TextAlign.center,
                    enabled: widget.enabled,
                    keyboardType: TextInputType.number,
                    hint: previous?.reps?.toString(),
                  ),
                },
              ),
              const SizedBox(width: SetEditorTile.gap),
              SizedBox(
                width: SetEditorTile.checkWidth,
                child: NsCheckButton(
                  checked: done,
                  tooltip: done
                      ? 'Update set ${s.position + 1}'
                      : 'Save set ${s.position + 1}',
                  onPressed: widget.enabled ? _record : null,
                ),
              ),
            ],
          ),
          // Loaded time: the load takes the timer's column, so the stopwatch
          // sits under the row until the set is recorded.
          if (widget.measure == ExerciseMeasure.seconds &&
              widget.showsLoad &&
              (!done || _startedAt != null))
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(
                  left: SetEditorTile.badgeWidth + SetEditorTile.gap,
                ),
                child: Tooltip(
                  message: _timerTooltip(),
                  excludeFromSemantics: true,
                  child: TextButton.icon(
                    onPressed: widget.enabled ? _toggleTimer : null,
                    icon: Icon(
                      _startedAt == null ? Icons.play_arrow : Icons.stop,
                      size: 18,
                    ),
                    label: Text(
                      _startedAt == null ? 'Start timer' : 'Stop timer',
                      semanticsLabel: _timerTooltip(),
                    ),
                  ),
                ),
              ),
            ),
          for (var i = 0; i < _drops.length; i++) _dropRow(theme, i),
          if (_canDrop)
            ListenableBuilder(
              listenable: reps,
              builder: (context, _) =>
                  reps.text.trim().isEmpty && _drops.isEmpty
                  ? const SizedBox.shrink()
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(
                          left: SetEditorTile.badgeWidth + SetEditorTile.gap,
                        ),
                        child: TextButton.icon(
                          onPressed: _addDrop,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add drop'),
                        ),
                      ),
                    ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              child: Text(
                error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (done && !warm) _effort(theme),
        ],
      ),
    );
    final remove = widget.onRemove;
    if (remove == null || !widget.enabled) return row;
    return Dismissible(
      key: ValueKey('swipe-${s.uuid}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.only(right: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: theme.colorScheme.error,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(Icons.delete_outline, color: theme.colorScheme.onError),
      ),
      // The delete happens here. Answering false keeps Dismissible out of the
      // removal: the page re-renders without the row when the commit succeeds,
      // and a failed commit simply snaps the row back.
      confirmDismiss: (_) async {
        await remove();
        return false;
      },
      child: row,
    );
  }
}

/// Wall-clock time since the workout started, ticking each second, or
/// "Paused" while paused.
class _ElapsedText extends ConsumerStatefulWidget {
  const _ElapsedText({required this.session});

  final WorkoutSessionRecord session;

  @override
  ConsumerState<_ElapsedText> createState() => _ElapsedTextState();
}

class _ElapsedTextState extends ConsumerState<_ElapsedText> {
  Timer? _ticker;

  bool get _paused => widget.session.status == WorkoutStatus.paused;

  // The clock only needs a tick while it is counting.
  void _syncTicker() {
    if (_paused) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _ElapsedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final paused = widget.session.status == WorkoutStatus.paused;
    final elapsed = ref
        .read(workoutClockProvider)()
        .toUtc()
        .difference(widget.session.startedAtUtc);
    return Text(
      paused
          ? 'Paused'
          : formatElapsedClock(elapsed.isNegative ? Duration.zero : elapsed),
      key: const Key('logger-elapsed'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).mutedColor,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
