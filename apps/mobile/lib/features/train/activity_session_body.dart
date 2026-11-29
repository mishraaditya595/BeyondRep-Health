import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../../core/design/status_line.dart';
import '../progress/domain/progress_overview.dart';
import '../workouts/domain/activity.dart';
import '../workouts/domain/activity_format.dart';
import '../workouts/domain/workout_models.dart';
import 'active_workout_state.dart';
import 'outdoor_route_recorder.dart';

/// Runs one local write for the logger page (busy flag, error text, cache
/// invalidation, uploader kick). True once it committed.
typedef ActivityPerform = Future<bool> Function(
  void Function(WorkoutActions actions) action, {
  bool leaveOnSuccess,
  String? completedWorkoutUuid,
});

/// Moving time so far, from the stored fields only: the time since the start
/// minus the pauses, counting a pause still open at [nowUtc].
Duration activityMovingTime(WorkoutSessionRecord session, DateTime nowUtc) {
  final activity = session.activity!;
  final openPause = activity.pausedAtUtc == null
      ? Duration.zero
      : nowUtc.difference(activity.pausedAtUtc!);
  final moving =
      nowUtc.difference(session.startedAtUtc) -
      Duration(milliseconds: activity.pausedMs) -
      (openPause.isNegative ? Duration.zero : openPause);
  return moving.isNegative ? Duration.zero : moving;
}

/// The logger body for a phone activity: name, ticking time, Pause or Resume,
/// Finish (distance and effort) and Discard. Outdoors it also shows the GPS
/// distance, pace and signal from [outdoorRecorderProvider].
class ActivitySessionBody extends ConsumerStatefulWidget {
  const ActivitySessionBody({
    required this.session,
    required this.busy,
    required this.error,
    required this.perform,
    required this.onReload,
    super.key,
  });

  final WorkoutSessionRecord session;
  final bool busy;
  final String? error;
  final ActivityPerform perform;
  final VoidCallback onReload;

  @override
  ConsumerState<ActivitySessionBody> createState() =>
      _ActivitySessionBodyState();
}

class _ActivitySessionBodyState extends ConsumerState<ActivitySessionBody> {
  Timer? _ticker;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await _finishOnce();
    } finally {
      _finishing = false;
    }
  }

  Future<void> _finishOnce() async {
    final session = widget.session;
    final outdoor = !session.activity!.indoor;
    // The tap sets the finish time; a cancelled sheet discards it.
    final finishedAtUtc = ref.read(workoutClockProvider)().toUtc();
    // Outdoors the recorder stops counting at the tap. Every way out that
    // does not save releases it, so recording carries on.
    OutdoorRouteRecorder? recorder;
    int? gpsMeters;
    if (outdoor) {
      final held = ref.read(outdoorRecorderProvider.notifier);
      recorder = held;
      try {
        await held.hold(finishedAtUtc);
      } catch (_) {
        // The route checkpoint could not be written: no finish this time.
        held.release();
        return;
      }
      if (!mounted) {
        held.release();
        return;
      }
      // What the engine will save: nothing under 1 m, capped at the maximum.
      final meters = ref.read(outdoorRecorderProvider)?.distanceMeters;
      gpsMeters = meters == null || meters < 1
          ? null
          : meters > maxActivityDistanceMeters
          ? maxActivityDistanceMeters
          : meters;
    }
    final result = await showNsSheet<ActivityFinish>(
      context,
      heightFactor: 0.85,
      builder: (_) => ActivityFinishSheet(
        kind: session.activity!.kind,
        outdoor: outdoor,
        gpsDistanceMeters: gpsMeters,
      ),
    );
    if (result == null || !mounted) {
      recorder?.release();
      return;
    }
    final messenger = nsMessengerOf(context);
    final saved = await widget.perform(
      (a) => a.finishActivity(
        session,
        finishedAtUtc: finishedAtUtc,
        distanceMeters: result.distanceMeters,
        effort: result.effort,
      ),
      leaveOnSuccess: true,
      completedWorkoutUuid: session.uuid,
    );
    if (saved) {
      showNsMessageOn(messenger, 'Activity saved.');
    } else {
      recorder?.release();
    }
  }

  Future<void> _discard() async {
    final yes = await showNsConfirm(
      context,
      title: 'Discard activity?',
      message: 'This session will not appear in your completed history.',
      cancelLabel: 'Keep going',
      confirmLabel: 'Discard activity',
    );
    if (!yes || !mounted) return;
    final session = widget.session;
    await widget.perform((a) => a.discard(session), leaveOnSuccess: true);
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final paused = session.status == WorkoutStatus.paused;
    final theme = Theme.of(context);
    final muted = theme.extension<BeyondRepColors>()!.muted;
    final now = ref.read(workoutClockProvider)().toUtc();
    final kind = session.activity!.kind;
    final outdoor = !session.activity!.indoor;
    final live = outdoor ? ref.watch(outdoorRecorderProvider) : null;
    var moving = activityMovingTime(session, now);
    if (live != null) {
      moving -= Duration(milliseconds: live.autoPausedMs);
      if (moving.isNegative) moving = Duration.zero;
    }
    final elapsed = now.difference(session.startedAtUtc);
    Widget stat(String value, String label) => MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(label, style: TextStyle(color: muted)),
        ],
      ),
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        40 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          session.name,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          paused
              ? 'PAUSED · SAVED ON DEVICE'
              : outdoor
              ? 'RECORDING ROUTE ON THIS PHONE'
              : 'RECORDING LOCALLY · NO CONNECTION NEEDED',
          style: theme.textTheme.labelSmall?.copyWith(
            color: muted,
            letterSpacing: 1.1,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 22),
        // One screen-reader stop per clock: the value read with its label.
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatDurationClock(moving),
                  key: const Key('activity-moving-clock'),
                  style: theme.textTheme.displayMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: -2,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Text('Moving time', style: TextStyle(color: muted)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                formatDurationClock(
                  elapsed.isNegative ? Duration.zero : elapsed,
                ),
                key: const Key('activity-elapsed-clock'),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text('Elapsed', style: TextStyle(color: muted)),
            ],
          ),
        ),
        if (outdoor) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 28,
            runSpacing: 14,
            children: [
              stat(formatDistanceKm(live?.distanceMeters), 'Distance'),
              stat(
                formatLivePace(kind, live?.currentSpeedMps) ?? '—',
                paceLabel(kind),
              ),
              stat(
                formatAveragePace(kind, live?.distanceMeters, moving) ?? '—',
                'Average ${paceLabel(kind).toLowerCase()}',
              ),
            ],
          ),
          if (!paused && live != null) NsStatusLine(_gpsText(live)),
        ],
        const SizedBox(height: 22),
        if (widget.error != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  TextButton(
                    onPressed: widget.onReload,
                    child: const Text('Reload latest'),
                  ),
                ],
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: widget.busy
                  ? null
                  : () => widget.perform(
                      (a) => paused ? a.resume(session) : a.pause(session),
                    ),
              icon: Icon(paused ? Icons.play_arrow : Icons.pause),
              label: Text(paused ? 'Resume' : 'Pause'),
            ),
            FilledButton.icon(
              onPressed: widget.busy ? null : _finish,
              icon: const Icon(Icons.check),
              label: const Text('Finish'),
            ),
            IconButton(
              tooltip: 'Discard activity',
              onPressed: widget.busy ? null : _discard,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Saved on this device. Time keeps counting if the app closes.',
          textAlign: TextAlign.center,
          style: TextStyle(color: muted),
        ),
      ],
    );
  }
}

String _gpsText(OutdoorLiveState live) {
  if (live.signal == GpsSignal.unavailable) {
    return 'GPS unavailable. Time is still recording.';
  }
  if (live.autoPaused) return 'Auto-paused';
  return switch (live.signal) {
    GpsSignal.waiting => 'Waiting for GPS. You can start moving.',
    GpsSignal.good => 'GPS good',
    GpsSignal.weak || GpsSignal.unavailable => 'Weak GPS signal',
  };
}

/// What the finish sheet returns.
typedef ActivityFinish = ({int? distanceMeters, int? effort});

/// Distance in km (not for sports) and an effort of 1 to 10, both optional.
/// [outdoor] shows the GPS distance, and a typed one replaces it.
class ActivityFinishSheet extends StatefulWidget {
  const ActivityFinishSheet({
    required this.kind,
    this.outdoor = false,
    this.gpsDistanceMeters,
    super.key,
  });
  final ActivityKind kind;
  final bool outdoor;
  final int? gpsDistanceMeters;

  @override
  State<ActivityFinishSheet> createState() => _ActivityFinishSheetState();
}

class _ActivityFinishSheetState extends State<ActivityFinishSheet> {
  String _distance = '';
  int? _effort;
  String? _error;
  bool _done = false;

  void _save() {
    if (_done) return;
    int? meters;
    if (widget.kind.takesDistance && _distance.trim().isNotEmpty) {
      meters = parseDistanceKm(_distance);
      if (meters == null) {
        setState(
          () => _error = 'Enter a distance from 0.01 to 1000 km, like 5.2.',
        );
        return;
      }
    }
    _done = true;
    Navigator.pop(context, (distanceMeters: meters, effort: _effort));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.extension<BeyondRepColors>()!.muted;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Text(
          'Save activity',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        if (widget.kind.takesDistance) ...[
          if (widget.outdoor) ...[
            const SizedBox(height: 12),
            Text(
              widget.gpsDistanceMeters == null
                  ? 'No GPS distance'
                  : 'GPS distance ${formatDistanceKm(widget.gpsDistanceMeters)}',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 16),
          NsTextField(
            label: widget.outdoor
                ? 'Type the distance instead'
                : 'Distance (km, optional)',
            hint: widget.outdoor ? 'In km, for example 5.2' : 'For example 5.2',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            maxLength: 10,
            onChanged: (value) {
              _distance = value;
              if (_error != null) setState(() => _error = null);
            },
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
        ],
        const SizedBox(height: 16),
        Text('How hard was it? (optional)', style: TextStyle(color: muted)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var n = 1; n <= 10; n++)
              NsChip(
                label: '$n',
                selected: _effort == n,
                onSelected: (on) => setState(() => _effort = on ? n : null),
              ),
          ],
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
