import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/clock.dart';
import '../../../core/ids/uuid_factory.dart';
import '../../../core/units/load_units.dart';
import '../../../core/units/weight_unit_setting.dart';
import '../../account/account_auth_provider.dart';
import '../../programs/application/program_providers.dart';
import '../../progress/workout_history_state.dart';
import '../../sync/workout_upload_coordinator.dart';
import '../../train/active_workout_state.dart';
import '../../train/outdoor_route_recorder.dart';
import '../../workouts/domain/activity.dart';
import '../../workouts/data/objectbox_workout_library_repository.dart';
import '../../workouts/data/objectbox_workout_outbox.dart';
import '../../workouts/data/objectbox_workout_repository.dart';
import '../../workouts/domain/live_workout_engine.dart';
import '../../workouts/domain/workout_library_models.dart';
import '../../workouts/domain/workout_models.dart';
import '../../workouts/domain/workout_repository.dart';
import '../data/watch_live_link.dart';
import '../domain/watch_status.dart';
import '../domain/watch_account_key.dart';
import '../domain/watch_exercise_modes.dart';
import '../domain/watch_message.dart';
import 'live_watch_workout.dart';
import 'watch_status_provider.dart';
import 'watch_sync_controller.dart' show watchMessageIdsProvider;

/// The phone broadcasts its workout this often while a watch is linked.
const phoneStateEvery = Duration(seconds: 30);
const phoneActivityStateEvery = Duration(seconds: 15);

/// Applied command ids kept in memory per session (the state echoes 20).
const _appliedMemory = 50;

/// An ended state is sent again for this long, so a watch that was out of
/// reach for a moment still learns how the workout ended.
const _endedResendFor = Duration(minutes: 2);

/// Whole milliseconds: the watch's date parser is only sure of three
/// fractional digits.
String _utc(DateTime t) => DateTime.fromMillisecondsSinceEpoch(
  t.millisecondsSinceEpoch,
  isUtc: true,
).toIso8601String();

/// The uuid of the set an `add_set` command creates: derived from the command
/// id (UUIDv5 in a fixed namespace), so the same command taken again after a
/// phone relaunch finds its set and adds nothing.
String addedSetUuid(String commandId) {
  const namespace = '6ba7b810-9dad-11d1-80b4-00c04fd430c8';
  List<int> bytes(String uuid) {
    final hex = uuid.replaceAll('-', '');
    return [
      for (var i = 0; i < 32; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
  }

  final digest = sha1.convert([
    ...bytes(namespace),
    ...utf8.encode('beyondrep.watch.add_set:${commandId.toLowerCase()}'),
  ]).bytes;
  final b = digest.sublist(0, 16);
  b[6] = (b[6] & 0x0f) | 0x50;
  b[8] = (b[8] & 0x3f) | 0x80;
  final hex = [for (final v in b) v.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String _cap(String text, int max) {
  final runes = text.runes;
  return runes.length <= max ? text : String.fromCharCodes(runes.take(max));
}

/// Turns the phone's active workout into a `session_state` with owner
/// `phone`. Pure: ids, time and the timed-exercise rule are passed in. The
/// workout's ObjectBox revision is its `last_sequence`. Nothing here is a
/// health value. Exercises [leftOut] decides are phone-only (carries, sleds,
/// loaded holds) are not sent, and none of their sets is the current set.
SessionState buildPhoneSessionState({
  required String accountKey,
  required ActiveWorkoutView view,
  required bool Function(
    WorkoutExerciseRecord exercise,
    List<WorkoutSetRecord> sets,
  )
  isTimed,
  required bool Function(
    WorkoutExerciseRecord exercise,
    List<WorkoutSetRecord> sets,
  )
  leftOut,
  required DateTime nowUtc,
  required String messageId,
  DateTime? pausedAt,
  int pausedSeconds = 0,
  List<String> appliedCommandIds = const [],
  List<({String commandId, String reason})> rejectedCommands = const [],
  String? endReason,
  OutdoorLiveState? outdoor,
  LoadUnit unloadedUnit = LoadUnit.kg,
}) {
  final session = view.session;
  final activity = session.activity;
  final paused = session.status == WorkoutStatus.paused;
  final all = [...session.exercises]
    ..sort((a, b) => a.position.compareTo(b.position));
  final byExercise = <String, List<WorkoutSetRecord>>{
    for (final e in all)
      e.uuid: [
        for (final s in session.sets)
          if (s.exerciseUuid == e.uuid) s,
      ]..sort((a, b) => a.position.compareTo(b.position)),
  };
  final exercises = [
    for (final e in all)
      if (!leftOut(e, byExercise[e.uuid]!)) e,
  ];
  String? current;
  for (final e in exercises) {
    for (final s in byExercise[e.uuid]!) {
      if (s.status == WorkoutSetStatus.planned) {
        current ??= s.uuid;
      }
    }
  }
  final deadlineMs = view.checkpoint.restDeadlineUtcMs;
  final restRunning =
      !paused &&
      endReason == null &&
      view.checkpoint.restStatus == RestTimerStatus.running &&
      deadlineMs != null;
  final applied = appliedCommandIds.length > 20
      ? appliedCommandIds.sublist(appliedCommandIds.length - 20)
      : appliedCommandIds;
  final rejected = rejectedCommands.length > 20
      ? rejectedCommands.sublist(rejectedCommands.length - 20)
      : rejectedCommands;
  final activityEnd = session.completedAtUtc ?? nowUtc;
  final openPause = activity?.pausedAtUtc == null
      ? 0
      : activityEnd.difference(activity!.pausedAtUtc!).inMilliseconds;
  final activityPause = activity == null
      ? 0
      : activity.pausedMs + (openPause > 0 ? openPause : 0);
  final moving = activity == null
      ? null
      : activity.movingSeconds ??
            ((activityEnd.difference(session.startedAtUtc).inMilliseconds -
                        activityPause -
                        (outdoor?.autoPausedMs ?? 0)) ~/
                    1000)
                .clamp(0, maxMovingSeconds)
                .toInt();
  final distance = activity == null
      ? null
      : (endReason == null ? outdoor?.distanceMeters : null) ??
            activity.distanceMeters;
  final measuredSpeed = outdoor?.currentSpeedMps;
  final speed =
      endReason == null &&
          !paused &&
          distance != null &&
          distance > 0 &&
          measuredSpeed != null &&
          measuredSpeed.isFinite &&
          measuredSpeed > 0 &&
          measuredSpeed <= 100
      ? measuredSpeed
      : null;
  final pace = speed != null && activity?.kind != ActivityKind.cycle
      ? (1000 / speed).clamp(1, 9999999).round()
      : null;
  return SessionState(
    messageId: messageId,
    sentAtUtc: _utc(nowUtc),
    accountKey: accountKey,
    sessionId: session.uuid,
    owner: 'phone',
    status: endReason != null
        ? 'ended'
        : paused
        ? 'paused'
        : 'active',
    name: _cap(session.name, 120),
    startedAtUtc: _utc(session.startedAtUtc),
    lastSequence: session.revision,
    currentSetId: endReason == null ? current : null,
    restDeadlineUtc: restRunning
        ? _utc(DateTime.fromMillisecondsSinceEpoch(deadlineMs, isUtc: true))
        : null,
    endReason: endReason,
    pausedAtUtc: paused && endReason == null
        ? (activity?.pausedAtUtc ?? pausedAt) == null
              ? null
              : _utc((activity?.pausedAtUtc ?? pausedAt)!)
        : null,
    pausedSeconds: activity == null
        ? (pausedSeconds > 0 ? pausedSeconds : null)
        : ((activity.pausedMs ~/ 1000) > 0 ? activity.pausedMs ~/ 1000 : null),
    activity: activity == null
        ? null
        : {
            'kind': activity.kind.wire,
            'indoor': activity.indoor,
            if (distance != null)
              'distance_meters': distance
                  .clamp(0, maxActivityDistanceMeters)
                  .toInt(),
            'moving_seconds': ?moving,
            'pace_seconds_per_km': ?pace,
            if (speed != null && activity.kind == ActivityKind.cycle)
              'speed_meters_per_second': speed,
          },
    appliedCommandIds: applied,
    rejectedCommands: rejected,
    exercises: [
      for (final e in exercises.take(120))
        {
          'exercise_id': _cap(e.uuid, 128),
          'name': _cap(e.nameSnapshot, 120),
          'kind': isTimed(e, byExercise[e.uuid]!) ? 'duration' : 'reps',
          'sets': [
            for (final s in byExercise[e.uuid]!.take(300))
              _setJson(s, e.restSeconds, unloadedUnit),
          ],
        },
    ],
  );
}

/// A set with no load yet goes in [unloadedUnit] (the Weight unit setting,
/// ADR-0028), so a watch typing its weight starts in that unit.
Map<String, Object?> _setJson(
  WorkoutSetRecord s,
  int? exerciseRest,
  LoadUnit unloadedUnit,
) {
  final status = switch (s.status) {
    WorkoutSetStatus.completed => 'completed',
    WorkoutSetStatus.skipped => 'skipped',
    _ => 'planned',
  };
  final unit = (s.loadGrams == null ? unloadedUnit : s.inputUnit) == LoadUnit.lb
      ? 'lb'
      : 'kg';
  return {
    'set_id': s.uuid,
    'position': s.position,
    'kind': s.kind == WorkoutSetKind.warmup ? 'warmup' : 'working',
    'status': status,
    // A skipped set has a kind and no values.
    if (status != 'skipped') ...{
      'input_unit': unit,
      if (s.reps != null && (status == 'completed' || s.reps! > 0))
        'reps': s.reps,
      if (s.durationSeconds != null && s.durationSeconds! > 0)
        'duration_seconds': s.durationSeconds,
      if (s.loadGrams != null && s.loadGrams! > 0) 'load_grams': s.loadGrams,
      if (s.rpe != null) 'rpe': s.rpe,
    },
    if (status == 'planned' &&
        exerciseRest != null &&
        exerciseRest >= 1 &&
        exerciseRest <= 3600)
      'rest_seconds': exerciseRest,
  };
}

@immutable
class PhoneLiveSessionState {
  const PhoneLiveSessionState({
    this.pendingDiscard = false,
    this.joinedSessionId,
    this.watchFollowingUntil,
  });

  /// The watch asked to discard the workout and the phone must confirm.
  final bool pendingDiscard;

  /// The running session a watch last joined or commanded, until it ends.
  final String? joinedSessionId;

  /// When that watch counts as gone: 90 s after its last join or command (the
  /// watch re-joins every 30 s while following, so three joins were missed).
  final DateTime? watchFollowingUntil;

  PhoneLiveSessionState copyWith({
    bool? pendingDiscard,
    String? joinedSessionId,
    DateTime? watchFollowingUntil,
    bool clearJoined = false,
  }) => PhoneLiveSessionState(
    pendingDiscard: pendingDiscard ?? this.pendingDiscard,
    joinedSessionId: clearJoined
        ? null
        : joinedSessionId ?? this.joinedSessionId,
    watchFollowingUntil: clearJoined
        ? null
        : watchFollowingUntil ?? this.watchFollowingUntil,
  );
}

/// How long a watch's join or command keeps it following the workout.
const _followLease = Duration(seconds: 90);

/// Broadcasts the phone's own workout to the watch and applies the watch's
/// `session_command` messages to it. The ObjectBox engine stays the only
/// authority: every command goes through [WorkoutActions], nothing is stored
/// here, and a command is shown as applied only when its effect committed.
///
/// Idempotency is by effect (a set already holding the same values, a session
/// already paused, a rest not running), so a phone that lost the in-memory
/// command ids can take any command again. The ids of the newest [_appliedMemory]
/// commands are kept per session so `start_rest` and `add_set` are not repeated.
class PhoneLiveSessionController extends Notifier<PhoneLiveSessionState> {
  late final WatchLiveLink _link;
  var _built = false;
  late final UuidFactory _ids;
  late final DateTime Function() _clock;
  Timer? _timer;
  Duration? _timerInterval;
  DateTime? _lastActivitySentAt;
  String? _finishingActivity;
  String? _lastUser;

  /// The last workout seen, to say how it ended.
  ActiveWorkoutView? _lastView;
  bool _seenNull = false;

  /// Memory of the session below.
  String? _sessionId;
  final List<String> _applied = [];
  final List<({String commandId, String reason})> _rejected = [];
  DateTime? _pausedAt;
  int _pausedSeconds = 0;
  String? _lastSignature;
  final Set<String> _launched = {};

  /// The ended state and when to stop sending it.
  String? _endedJson;
  DateTime? _endedUntil;

  /// The discard the watch asked for, until the phone answers.
  String? _discardId;
  String? _discardSession;

  @override
  PhoneLiveSessionState build() {
    _link = ref.read(watchLiveLinkProvider);
    _ids = ref.read(watchMessageIdsProvider);
    _clock = ref.read(wallClockProvider);
    final auth = ref.read(accountAuthControllerProvider);
    _lastUser = auth?.userId;
    void onAuth() {
      final user = auth?.userId;
      if (user == _lastUser) return;
      _lastUser = user;
      _forgetAll();
    }

    auth?.addListener(onAuth);
    final messages = _link.messages.listen(_onMessage);
    ref.onDispose(() {
      auth?.removeListener(onAuth);
      unawaited(messages.cancel());
      _timer?.cancel();
    });
    ref.listen<AsyncValue<ActiveWorkoutView?>>(
      activeWorkoutProvider,
      (_, next) => _onActive(next.value),
      fireImmediately: true,
    );
    // The watch app was just installed or paired: tell it what is running.
    ref.listen<bool>(
      watchLinkStateProvider.select((s) => _isLinked(s.device)),
      (was, now) {
        _syncTimer();
        if (now && was != true) _broadcast(force: true);
      },
    );
    // A workout the watch owns stops the phone's own beat, and its end starts
    // it again.
    ref.listen<bool>(
      liveWatchWorkoutProvider.select((s) => s.workout != null),
      (_, _) => _syncTimer(),
    );
    _built = true;
    return const PhoneLiveSessionState();
  }

  static bool _isLinked(WatchDeviceStatus d) =>
      d.supported && d.paired && d.installed;

  bool get _linked => _isLinked(ref.read(watchLinkStateProvider).device);

  String? get _accountKey {
    final user = _lastUser;
    return user == null ? null : watchAccountKey(user);
  }

  /// No state while a workout the watch owns is live: one owner at a time.
  bool get _watchOwnsAWorkout =>
      ref.read(liveWatchWorkoutProvider).workout != null;

  bool get _canSend => _accountKey != null && _linked && !_watchOwnsAWorkout;

  void _forgetAll() {
    _lastView = null;
    _lastActivitySentAt = null;
    _finishingActivity = null;
    _sessionId = null;
    _applied.clear();
    _rejected.clear();
    _pausedAt = null;
    _pausedSeconds = 0;
    _lastSignature = null;
    _endedJson = null;
    _endedUntil = null;
    _discardId = null;
    _discardSession = null;
    _launched.clear();
    state = const PhoneLiveSessionState();
    _syncTimer();
  }

  // MARK: The phone's workout

  /// Swimming remains phone-only. Strength and other activity kinds follow.
  static ActiveWorkoutView? _supported(ActiveWorkoutView? view) =>
      view?.session.activity?.kind == ActivityKind.swim ? null : view;

  Future<bool> _launch(WorkoutSessionRecord session) => _link.startWatchApp(
    activityKind: session.activity?.kind.wire,
    indoor: session.activity?.indoor,
  );

  /// Forgets the joined session; nothing to forget while building.
  void _clearJoined() {
    if (_built && state.joinedSessionId != null) {
      state = state.copyWith(clearJoined: true);
    }
  }

  void _onActive(ActiveWorkoutView? incoming) {
    final view = _supported(incoming);
    if (view == null) {
      final last = _lastView;
      _lastView = null;
      _seenNull = true;
      _clearJoined();
      if (last != null) _onEnded(last);
      _syncTimer();
      return;
    }
    final newSession = view.session.uuid != _sessionId;
    final previousStatus = _lastView?.session.status;
    if (newSession) {
      _sessionId = view.session.uuid;
      _clearJoined();
      _applied.clear();
      _rejected.clear();
      _pausedAt = null;
      _pausedSeconds = 0;
      _lastSignature = null;
      _endedJson = null;
      _endedUntil = null;
      // A workout that was already there when the app started (or came back
      // after a relaunch) is broadcast but never launches the watch app.
      if (_seenNull && view.session.status == WorkoutStatus.inProgress) {
        if (_canSend && _launched.add(view.session.uuid)) {
          unawaited(_launch(view.session));
        }
      }
    }
    _lastView = view;
    _syncTimer();
    if (view.session.activity == null ||
        newSession ||
        previousStatus != view.session.status) {
      _broadcast(force: view.session.activity != null);
    }
  }

  /// The workout is gone from the active slot: finished or discarded.
  void _onEnded(ActiveWorkoutView last) {
    final stored = _storedStatus(last.session.uuid);
    final reason = switch (stored) {
      WorkoutStatus.completed => 'completed',
      WorkoutStatus.discarded => 'discarded',
      _ => null,
    };
    if (reason == null) return;
    _trackPause(last);
    if (_accountKey == null) return;
    final completed = last.session.activity == null
        ? null
        : _stored(last.session.uuid);
    final terminal = completed == null
        ? last
        : ActiveWorkoutView(completed, last.checkpoint);
    final json = _stateJson(terminal, endReason: reason);
    _endedJson = json;
    _endedUntil = _clock().add(_endedResendFor);
    _lastSignature = null;
    if (_canSend) unawaited(_link.sendState(json));
  }

  WorkoutSessionRecord? _stored(String uuid) {
    try {
      return ref.read(workoutRepositoryProvider).getSession(uuid);
    } catch (_) {
      return null;
    }
  }

  WorkoutStatus? _storedStatus(String uuid) => _stored(uuid)?.status;

  /// A watch asked about a session that is no longer the active one (it
  /// missed the end): answers with an `ended` state built from the stored
  /// workout. A session the phone does not know, or one still unfinished, is
  /// not answered.
  void _answerEnded(String sessionId) {
    final stored = _stored(sessionId.toLowerCase());
    if (stored == null || stored.activity?.kind == ActivityKind.swim) return;
    final reason = switch (stored.status) {
      WorkoutStatus.completed => 'completed',
      WorkoutStatus.discarded => 'discarded',
      _ => null,
    };
    if (reason == null || !_canSend) return;
    final view = ActiveWorkoutView(
      stored,
      WorkoutRecoveryCheckpoint(
        sessionUuid: stored.uuid,
        checkpointRevision: stored.revision,
      ),
    );
    unawaited(_link.sendState(_stateJson(view, endReason: reason)));
  }

  /// Pause time lives in memory: the engine records none. After a relaunch the
  /// running pause starts counting again from the first state built.
  void _trackPause(ActiveWorkoutView view) {
    final now = _clock();
    if (view.session.status == WorkoutStatus.paused) {
      _pausedAt ??= now;
    } else if (_pausedAt != null) {
      _pausedSeconds += now.difference(_pausedAt!).inSeconds;
      _pausedAt = null;
    }
  }

  /// The stored definitions by uuid; empty when they cannot be read, so the
  /// sets themselves decide.
  Map<String, ExerciseRecord> _definitions() {
    try {
      return {
        for (final e
            in ref
                .read(workoutLibraryRepositoryProvider)
                .listExercises(includeArchived: true))
          e.uuid: e,
      };
    } catch (_) {
      return const {};
    }
  }

  static bool _isTimed(
    Map<String, ExerciseRecord> definitions,
    WorkoutExerciseRecord exercise,
    List<WorkoutSetRecord> sets,
  ) {
    final definition = definitions[exercise.definitionUuid];
    if (definition != null) return definition.inputMode == 'duration';
    return sets.any((s) => s.durationSeconds != null);
  }

  /// Carries, sleds and loaded holds stay on the phone ([isLeftOffWatch]).
  static bool _isLeftOut(
    Map<String, ExerciseRecord> definitions,
    WorkoutExerciseRecord exercise,
    List<WorkoutSetRecord> sets,
  ) => isLeftOffWatch(definitions[exercise.definitionUuid]?.inputMode, sets);

  String _stateJson(ActiveWorkoutView view, {String? endReason}) {
    final key = _accountKey!;
    var now = _clock().toUtc();
    final activity = view.session.activity;
    OutdoorLiveState? outdoor;
    if (activity != null) {
      final previous = _lastActivitySentAt;
      if (previous != null && !now.isAfter(previous)) {
        now = previous.add(const Duration(milliseconds: 1));
      }
      _lastActivitySentAt = now;
      if (endReason == null && !activity.indoor && activity.kind.hasRoute) {
        outdoor = ref
            .read(outdoorRecorderProvider.notifier)
            .snapshotFor(view.session.uuid);
      }
    }
    final definitions = _definitions();
    final state = buildPhoneSessionState(
      accountKey: key,
      view: view,
      isTimed: (e, sets) => _isTimed(definitions, e, sets),
      leftOut: (e, sets) => _isLeftOut(definitions, e, sets),
      nowUtc: now,
      outdoor: outdoor,
      messageId: _ids.newId(),
      pausedAt: _pausedAt,
      pausedSeconds: _pausedSeconds,
      appliedCommandIds: List.unmodifiable(_applied),
      rejectedCommands: List.unmodifiable(_rejected),
      endReason: endReason,
      unloadedUnit: ref.read(weightUnitProvider),
    );
    return jsonEncode(state.toJson());
  }

  /// Sends the state when a watch is linked. Unchanged states are skipped
  /// unless [force] (the 30 s beat, a join, a repeated command).
  void _broadcast({bool force = false}) {
    final view = _lastView;
    if (view == null || !_canSend) return;
    _trackPause(view);
    final json = _stateJson(view);
    // Message id and send time change on every build; the rest is the state.
    final body = (jsonDecode(json) as Map<String, Object?>)['body'];
    final signature = jsonEncode(body);
    if (!force && signature == _lastSignature) return;
    _lastSignature = signature;
    unawaited(_link.sendState(json));
  }

  void _syncTimer() {
    // No watch to send to (or one that owns a workout): no beat, no refresh.
    final session = _lastView?.session;
    final interval = !_canSend
        ? null
        : session?.activity != null
        ? (session!.status == WorkoutStatus.paused
              ? phoneStateEvery
              : phoneActivityStateEvery)
        : (session != null || _endedJson != null ? phoneStateEvery : null);
    if (interval == _timerInterval) return;
    _timer?.cancel();
    _timer = null;
    _timerInterval = interval;
    if (interval != null) {
      _timer = Timer.periodic(interval, (_) => _tick());
    }
  }

  void _tick() {
    if (!_canSend) {
      _syncTimer();
      return;
    }
    final ended = _endedJson;
    if (ended != null) {
      final until = _endedUntil;
      if (until == null || !_clock().isBefore(until)) {
        _endedJson = null;
        _endedUntil = null;
        _syncTimer();
        return;
      }
      if (_canSend) unawaited(_link.sendState(ended));
    }
    if (_lastView != null) {
      // Pick up changes the page made without a provider notification.
      ref.invalidate(activeWorkoutProvider);
      // A workout that ended meanwhile is handled by the provider listener.
      final value = _supported(ref.read(activeWorkoutProvider).value);
      if (value == null) return;
      _lastView = value;
      _broadcast(force: true);
    }
  }

  // MARK: Opening the watch app

  /// The "Open on Apple Watch" action: launches the watch app for the running
  /// workout and sends its state. Silent when it cannot.
  Future<void> openOnWatch() async {
    final view = _fresh();
    if (!_linked || view == null) return;
    try {
      await _launch(view.session);
    } catch (_) {
      // The workout goes on as before.
    }
    _broadcast(force: true);
  }

  // MARK: Incoming

  void _onMessage(String json) {
    final WatchMessage message;
    try {
      message = WatchMessage.fromJson(jsonDecode(json) as Map<String, Object?>);
    } catch (_) {
      return;
    }
    final key = _accountKey;
    if (key == null || message.accountKey != key) return;
    if (message is JoinMessage) {
      final view = _fresh();
      final asked = message.sessionId?.toLowerCase();
      if (view != null &&
          (asked == null || view.session.uuid.toLowerCase() == asked)) {
        _renewLease(view);
        _broadcast(force: true);
      } else if (asked != null) {
        _answerEnded(asked);
      }
    } else if (message is SessionCommand) {
      _onCommand(message);
    }
  }

  void _renewLease(ActiveWorkoutView view) {
    state = state.copyWith(
      joinedSessionId: view.session.uuid,
      watchFollowingUntil: _clock().add(_followLease),
    );
  }

  ActiveWorkoutView? _fresh() {
    ref.invalidate(activeWorkoutProvider);
    final value = _supported(ref.read(activeWorkoutProvider).value);
    if (value != null) _lastView = value;
    return value;
  }

  void _onCommand(SessionCommand c) {
    final view = _fresh();
    if (view == null ||
        view.session.uuid.toLowerCase() != c.sessionId.toLowerCase()) {
      return;
    }
    _renewLease(view);
    final id = c.commandId.toLowerCase();
    if (_applied.contains(id) || _rejected.any((r) => r.commandId == id)) {
      // Said again: the watch did not see the answer.
      _broadcast(force: true);
      return;
    }
    if (view.session.activity != null) {
      if (!const {'pause', 'resume', 'finish', 'discard'}.contains(c.command)) {
        _settle(id, 'not_allowed');
        return;
      }
      if (_finishingActivity != null) return;
      if (c.command == 'finish') {
        unawaited(_finishActivity(view, id));
        return;
      }
    }
    if (c.command == 'discard') {
      if (_discardId != null) return;
      _discardId = id;
      _discardSession = view.session.uuid;
      state = state.copyWith(pendingDiscard: true);
      return;
    }
    _settle(id, _apply(view, c));
  }

  /// Finish through the activity-specific engine; hold and checkpoint GPS
  /// before commit just as the phone finish flow does. Optional typed distance,
  /// effort and note are not collected by a remote Finish command.
  Future<void> _finishActivity(ActiveWorkoutView view, String id) async {
    final account = _accountKey;
    final uuid = view.session.uuid;
    final at = _clock().toUtc();
    _finishingActivity = id;
    OutdoorRouteRecorder? recorder;
    var committed = false;
    try {
      if (!view.session.activity!.indoor &&
          view.session.activity!.kind.hasRoute) {
        final held = ref.read(outdoorRecorderProvider.notifier);
        recorder = held;
        await held.hold(at);
      }
      if (!ref.mounted || _accountKey != account || _finishingActivity != id) {
        return;
      }
      final latest = _stored(uuid);
      if (latest == null || latest.revision != view.session.revision) {
        _settle(id, 'not_allowed');
        return;
      }
      final result = _run(() {
        ref
            .read(workoutActionsProvider)
            .finishActivity(latest, finishedAtUtc: at);
        return null;
      });
      committed = result == null;
      _settle(id, result);
    } catch (_) {
      if (ref.mounted && _accountKey == account && _finishingActivity == id) {
        _settle(id, 'transient');
      }
    } finally {
      if (ref.mounted && _accountKey == account && _finishingActivity == id) {
        _finishingActivity = null;
        if (!committed && recorder?.snapshotFor(uuid) != null) {
          recorder?.release();
        }
      }
    }
  }

  /// The phone's answer to a discard the watch asked for.
  void resolveDiscard(bool confirmed) {
    final id = _discardId;
    final sessionId = _discardSession;
    _discardId = null;
    _discardSession = null;
    if (state.pendingDiscard) state = state.copyWith(pendingDiscard: false);
    if (id == null || sessionId == null) return;
    final view = _fresh();
    if (view == null || view.session.uuid != sessionId) return;
    if (!confirmed) {
      _settle(id, 'not_allowed');
      return;
    }
    _settle(
      id,
      _run(() {
        ref.read(workoutActionsProvider).discard(view.session);
        return null;
      }),
    );
  }

  /// Records the outcome (null applied, else a reject reason), refreshes the
  /// phone's own screens and sends the state with the outcome in it.
  void _settle(String id, String? rejection) {
    if (rejection == null) {
      _applied.add(id);
      if (_applied.length > _appliedMemory) _applied.removeAt(0);
    } else if (rejection != 'transient') {
      _rejected.add((commandId: id, reason: rejection));
      if (_rejected.length > 20) _rejected.removeAt(0);
    }
    ref.invalidate(activeWorkoutProvider);
    ref.invalidate(programRoutineProvider);
    final value = _supported(ref.read(activeWorkoutProvider).value);
    if (value == null) {
      // The workout ended: the page's own finish and discard refresh these.
      ref.invalidate(completedWorkoutHistoryProvider);
      ref.invalidate(blockedWorkoutCountProvider);
      ref.read(workoutUploadKickProvider)?.call();
      final last = _lastView;
      _lastView = null;
      if (last != null) {
        _seenNull = true;
        _onEnded(last);
        _syncTimer();
      }
      return;
    }
    _lastView = value;
    _syncTimer();
    _broadcast(force: true);
  }

  /// Runs one change. Null: applied. A reason: refused. `transient`: it did
  /// not commit and says nothing, so the watch sends it again.
  String? _run(String? Function() change) {
    try {
      return change();
    } on ArgumentError {
      return 'invalid_values';
    } on StateError {
      return 'not_allowed';
    } on WorkoutRevisionConflict {
      return 'not_allowed';
    } catch (_) {
      return 'transient';
    }
  }

  String? _apply(ActiveWorkoutView view, SessionCommand c) {
    final actions = ref.read(workoutActionsProvider);
    final session = view.session;
    final checkpoint = view.checkpoint;
    final paused = session.status == WorkoutStatus.paused;
    WorkoutSetRecord? setOf(String? id) {
      for (final s in session.sets) {
        if (s.uuid == id) return s;
      }
      return null;
    }

    // The watch is never sent a carry, sled or loaded hold, so it has no
    // business changing one.
    bool leftOut(String exerciseUuid) {
      final exercise = session.exercises
          .where((e) => e.uuid == exerciseUuid)
          .firstOrNull;
      return exercise != null &&
          _isLeftOut(_definitions(), exercise, [
            for (final s in session.sets)
              if (s.exerciseUuid == exerciseUuid) s,
          ]);
    }

    switch (c.command) {
      case 'log_set':
      case 'correct_set':
        final raw = c.set;
        final stored = setOf(raw?['set_id'] as String?);
        if (raw == null || stored == null) return 'unknown_set';
        if (leftOut(stored.exerciseUuid)) return 'not_allowed';
        final reps = (raw['reps'] as num?)?.toInt();
        final seconds = (raw['duration_seconds'] as num?)?.toInt();
        final load = (raw['load_grams'] as num?)?.toInt();
        final rpe = (raw['rpe'] as num?)?.toDouble();
        final unit = raw['input_unit'] == 'lb' ? LoadUnit.lb : LoadUnit.kg;
        if (reps == null && seconds == null) return 'invalid_values';
        if (stored.status == WorkoutSetStatus.completed &&
            stored.reps == reps &&
            stored.durationSeconds == seconds &&
            (stored.loadGrams ?? 0) == (load ?? 0) &&
            stored.rpe == rpe &&
            stored.inputUnit == unit) {
          return null; // the same values on the same set: a duplicate
        }
        final wasCompleted = stored.status == WorkoutSetStatus.completed;
        final exercise = session.exercises
            .where((e) => e.uuid == stored.exerciseUuid)
            .firstOrNull;
        return _run(() {
          actions.saveSet(
            session,
            WorkoutSetRecord(
              uuid: stored.uuid,
              exerciseUuid: stored.exerciseUuid,
              position: stored.position,
              kind: stored.kind,
              status: WorkoutSetStatus.completed,
              reps: reps,
              durationSeconds: seconds,
              loadGrams: load != null && load > 0 ? load : null,
              inputUnit: unit,
              rpe: rpe,
              // Drops are logged on the phone only for now: a watch entry
              // for the same reps keeps them.
              drops: reps == null ? const [] : stored.drops,
              completedAtUtc: wasCompleted
                  ? stored.completedAtUtc
                  : _clock().toUtc(),
            ),
            // A correction never starts another rest.
            restSeconds: wasCompleted ? null : (exercise?.restSeconds ?? 90),
          );
          return null;
        });
      case 'skip_set':
        final stored = setOf(c.set?['set_id'] as String?);
        if (stored == null) return 'unknown_set';
        if (leftOut(stored.exerciseUuid)) return 'not_allowed';
        if (stored.status == WorkoutSetStatus.skipped) return null;
        if (stored.status == WorkoutSetStatus.completed) return 'not_allowed';
        return _run(() {
          actions.saveSet(session, skippedSet(stored));
          return null;
        });
      case 'add_set':
        final exercise = session.exercises
            .where((e) => e.uuid == c.exerciseId)
            .firstOrNull;
        if (exercise == null) return 'unknown_set';
        if (leftOut(exercise.uuid)) return 'not_allowed';
        final uuid = addedSetUuid(c.commandId);
        // The same command taken again (after a relaunch) finds its set.
        if (setOf(uuid) != null) return null;
        return _run(() {
          actions.saveSet(
            session,
            WorkoutSetRecord(
              uuid: uuid,
              exerciseUuid: exercise.uuid,
              position: session.sets
                  .where((s) => s.exerciseUuid == exercise.uuid)
                  .length,
              kind: WorkoutSetKind.working,
              status: WorkoutSetStatus.planned,
            ),
          );
          return null;
        });
      case 'start_rest':
        if (paused) return 'not_allowed';
        final seconds = c.restSeconds;
        if (seconds == null) return 'invalid_values';
        return _run(() {
          actions.startRest(session, checkpoint, seconds);
          return null;
        });
      case 'clear_rest':
        final running =
            checkpoint.restStatus == RestTimerStatus.running ||
            checkpoint.restStatus == RestTimerStatus.paused;
        if (!running) return null;
        return _run(() {
          actions.clearRest(session, checkpoint);
          return null;
        });
      case 'pause':
        if (paused) return null;
        return _run(() {
          actions.pause(session);
          return null;
        });
      case 'resume':
        if (!paused) return null;
        return _run(() {
          actions.resume(session);
          return null;
        });
      case 'finish':
        return _run(() {
          actions.finish(session);
          return null;
        });
    }
    return 'not_allowed';
  }
}

final phoneLiveSessionProvider =
    NotifierProvider<PhoneLiveSessionController, PhoneLiveSessionState>(
      PhoneLiveSessionController.new,
    );
