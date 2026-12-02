/// Records the GPS route of the outdoor activity in progress: feeds location
/// fixes to a [RouteTracker], checkpoints accepted points to the phone-only
/// route store and publishes live distance, speed and signal. Route data
/// never leaves the phone and nothing here logs a coordinate.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../workouts/data/activity_route_store.dart';
import '../workouts/data/location_feed.dart';
import '../workouts/domain/activity.dart';
import '../workouts/domain/route_tracking.dart';
import '../workouts/domain/workout_models.dart';
import 'active_workout_state.dart';

enum GpsSignal { waiting, good, weak, unavailable }

class OutdoorLiveState {
  const OutdoorLiveState({
    required this.signal,
    required this.distanceMeters,
    required this.autoPaused,
    required this.autoPausedMs,
    required this.currentSpeedMps,
  });

  final GpsSignal signal;

  /// Null until the first accepted fix: missing is never zero.
  final int? distanceMeters;
  final bool autoPaused;
  final int autoPausedMs;
  final double? currentSpeedMps;

  @override
  bool operator ==(Object other) =>
      other is OutdoorLiveState &&
      other.signal == signal &&
      other.distanceMeters == distanceMeters &&
      other.autoPaused == autoPaused &&
      other.autoPausedMs == autoPausedMs &&
      other.currentSpeedMps == currentSpeedMps;

  @override
  int get hashCode => Object.hash(
    signal,
    distanceMeters,
    autoPaused,
    autoPausedMs,
    currentSpeedMps,
  );
}

/// Null when no outdoor activity is in progress or paused.
final outdoorRecorderProvider =
    NotifierProvider<OutdoorRouteRecorder, OutdoorLiveState?>(
      OutdoorRouteRecorder.new,
    );

class OutdoorRouteRecorder extends Notifier<OutdoorLiveState?> {
  static const _checkpointEvery = Duration(seconds: 15);
  static const _checkpointPoints = 20;
  static const _goodForMs = 10000;
  static const _staleFixMs = 10000;

  String? _sessionUuid;
  ActivityKind? _kind;
  RouteTracker? _tracker;
  bool _hasDistance = false;
  int _startedAtMs = 0;

  /// Accepted points not yet checkpointed, each with the tracker state from
  /// before it, so [hold] can rewind past a fix stamped after the tap.
  final List<({RoutePoint point, RouteTrackerSnapshot before})> _pending = [];
  StreamSubscription<RouteFix>? _feed;
  Timer? _checkpointTimer;
  Timer? _ticker;
  bool _recording = false;
  bool _held = false;
  bool _unavailable = false;
  bool _lastInaccurate = false;
  int? _lastGoodAtMs;
  bool _built = false;

  @override
  OutdoorLiveState? build() {
    final lifecycle = AppLifecycleListener(onResume: _retryFeed);
    ref.onDispose(() {
      lifecycle.dispose();
      _stopRecording();
    });
    ref.listen<AsyncValue<ActiveWorkoutView?>>(
      activeWorkoutProvider,
      (_, next) => _sync(next.value),
      fireImmediately: true,
    );
    _built = true;
    return _live();
  }

  /// Only the recorder for this session can supply its live metrics.
  OutdoorLiveState? snapshotFor(String sessionUuid) =>
      _sessionUuid == sessionUuid ? state : null;

  /// Stops counting at [finishTappedAtUtc]: drops points stamped after it,
  /// counts the tail, writes the checkpoint the finish reads, and ignores
  /// fixes until [release]. If the write throws, it releases and rethrows.
  Future<void> hold(DateTime finishTappedAtUtc) async {
    final tracker = _tracker;
    if (tracker == null) return;
    final atMs = finishTappedAtUtc.toUtc().millisecondsSinceEpoch;
    final late = _pending.indexWhere((p) => p.point.fix.timeMs > atMs);
    if (late >= 0) {
      final before = _pending[late].before;
      _pending.removeRange(late, _pending.length);
      _tracker = RouteTracker(tracker.tuning, restored: before);
      _hasDistance = before.lastAccepted != null;
    } else {
      final before = tracker.snapshot();
      tracker.settle();
      _collect(before);
    }
    _held = true;
    try {
      await flush();
    } catch (_) {
      // No finish follows a failed write: record again.
      release();
      rethrow;
    }
    if (ref.mounted) _publish();
  }

  /// The finish was cancelled: record again from a new segment, so the held
  /// gap is never bridged.
  void release() {
    final tracker = _tracker;
    if (!ref.mounted || !_held || tracker == null) return;
    _held = false;
    final before = tracker.snapshot();
    tracker.breakSegment();
    _collect(before);
    _publish();
  }

  /// Writes pending points and the tracker state. A refused write (the
  /// session is no longer an outdoor activity in progress) stops recording.
  Future<void> flush() async => _checkpoint();

  void _sync(ActiveWorkoutView? view) {
    final session = view?.session;
    final activity = session?.activity;
    final outdoor =
        session != null &&
        activity != null &&
        !activity.indoor &&
        _hasRoute(activity.kind) &&
        (session.status == WorkoutStatus.inProgress ||
            session.status == WorkoutStatus.paused);
    if (_sessionUuid != null && (!outdoor || session.uuid != _sessionUuid)) {
      _end();
    }
    if (!outdoor) {
      _publish();
      return;
    }
    if (_sessionUuid == null) {
      _begin(session.uuid, activity.kind, session.startedAtUtc);
    }
    final inProgress = session.status == WorkoutStatus.inProgress;
    if (inProgress && !_recording) {
      _startRecording();
    } else if (!inProgress && _recording) {
      _checkpoint();
      _stopRecording();
    }
    _publish();
  }

  static bool _hasRoute(ActivityKind kind) => switch (kind) {
    ActivityKind.walk ||
    ActivityKind.run ||
    ActivityKind.cycle ||
    ActivityKind.hike => true,
    _ => false,
  };

  void _begin(String sessionUuid, ActivityKind kind, DateTime startedAtUtc) {
    final restored = ref
        .read(activityRouteStoreProvider)
        .readSnapshot(sessionUuid);
    _sessionUuid = sessionUuid;
    _kind = kind;
    _startedAtMs = startedAtUtc.toUtc().millisecondsSinceEpoch;
    _tracker = RouteTracker(RouteTuning.forKind(kind), restored: restored);
    _hasDistance = restored?.lastAccepted != null;
    _pending.clear();
    _held = false;
    _unavailable = false;
    _lastInaccurate = false;
    _lastGoodAtMs = null;
  }

  void _end() {
    if (_recording) _checkpoint();
    _forget();
  }

  void _forget() {
    _stopRecording();
    _sessionUuid = null;
    _kind = null;
    _tracker = null;
    _pending.clear();
    _hasDistance = false;
    _held = false;
  }

  void _startRecording() {
    final tracker = _tracker!;
    // A resume or a restore: no distance joins the next fix to the last one.
    final before = tracker.snapshot();
    tracker.breakSegment();
    _collect(before);
    _recording = true;
    _subscribe();
    _checkpointTimer = Timer.periodic(_checkpointEvery, (_) => _checkpoint());
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _publish());
  }

  void _stopRecording() {
    _recording = false;
    _cancelFeed();
    _checkpointTimer?.cancel();
    _checkpointTimer = null;
    _ticker?.cancel();
    _ticker = null;
  }

  void _subscribe() {
    _unavailable = false;
    late final StreamSubscription<RouteFix> feed;
    // An error or an ended feed while recording: unavailable until a resume
    // subscribes again. A stale callback from an older feed is ignored.
    void lost() {
      if (_feed != feed) return;
      _unavailable = true;
      _cancelFeed();
      _publish();
    }

    feed = ref
        .read(locationFeedProvider)
        .fixes(_kind!)
        .listen(_onFix, onError: (Object _) => lost(), onDone: lost);
    _feed = feed;
  }

  void _cancelFeed() {
    unawaited(_feed?.cancel());
    _feed = null;
  }

  void _retryFeed() {
    if (!_recording || _feed != null) return;
    _subscribe();
    _publish();
  }

  void _onFix(RouteFix fix) {
    final tracker = _tracker;
    if (_held || tracker == null) return;
    // A cached location from before the start, or one that is already old,
    // is not where the person is now.
    if (fix.timeMs < _startedAtMs || fix.timeMs < _nowMs() - _staleFixMs) {
      return;
    }
    final before = tracker.snapshot();
    final verdict = tracker.add(fix);
    _collect(before);
    switch (verdict) {
      case RouteFixVerdict.inaccurate:
        _lastInaccurate = true;
      case RouteFixVerdict.accepted || RouteFixVerdict.jitter:
        _lastInaccurate = false;
        _lastGoodAtMs = _nowMs();
      case RouteFixVerdict.implausible:
        break;
    }
    if (_pending.length >= _checkpointPoints) _checkpoint();
    _publish();
  }

  void _collect(RouteTrackerSnapshot before) {
    for (final point in _tracker!.takeAccepted()) {
      _pending.add((point: point, before: before));
      _hasDistance = true;
    }
  }

  void _checkpoint() {
    final sessionUuid = _sessionUuid;
    final tracker = _tracker;
    if (sessionUuid == null || tracker == null) return;
    final written = ref
        .read(activityRouteStoreProvider)
        .appendCheckpoint(
          sessionUuid,
          points: [for (final p in _pending) p.point],
          snapshot: tracker.snapshot(),
        );
    if (written) {
      _pending.clear();
    } else {
      _forget();
      _publish();
    }
  }

  int _nowMs() =>
      ref.read(workoutClockProvider)().toUtc().millisecondsSinceEpoch;

  void _publish() {
    if (_built) state = _live();
  }

  OutdoorLiveState? _live() {
    final tracker = _tracker;
    if (_sessionUuid == null || tracker == null) return null;
    final now = _nowMs();
    final lastGood = _lastGoodAtMs;
    final signal = _unavailable
        ? GpsSignal.unavailable
        : _lastInaccurate
        ? GpsSignal.weak
        : lastGood == null
        ? GpsSignal.waiting
        : now - lastGood <= _goodForMs
        ? GpsSignal.good
        : GpsSignal.weak;
    return OutdoorLiveState(
      signal: signal,
      distanceMeters: _hasDistance ? tracker.distanceMeters.round() : null,
      autoPaused: tracker.autoPaused,
      autoPausedMs: tracker.autoPausedMsAt(now),
      currentSpeedMps: tracker.currentSpeedMps(now),
    );
  }
}
