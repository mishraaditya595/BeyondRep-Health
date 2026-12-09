import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/clock.dart';
import '../../watch/application/live_watch_workout.dart';
import '../../watch/application/phone_live_session.dart';
import '../../workouts/domain/workout_models.dart';
import '../active_workout_state.dart';
import 'rest_alert_channel.dart';
import 'rest_alert_rule.dart';
import 'rest_vibration_setting.dart';

/// The two buzzes the phone makes while the app is in the foreground.
abstract interface class RestHaptics {
  void warning();
  void end();
}

class FlutterRestHaptics implements RestHaptics {
  const FlutterRestHaptics();

  @override
  void warning() => unawaited(HapticFeedback.lightImpact());

  @override
  void end() {
    unawaited(HapticFeedback.vibrate());
    unawaited(HapticFeedback.heavyImpact());
  }
}

final restHapticsProvider = Provider<RestHaptics>(
  (ref) => const FlutterRestHaptics(),
);

/// Buzzes before and at the end of rest. In the foreground it fires in-app
/// timers; in the background the native channel schedules notifications.
/// Only one is ever active, and none while a watch takes over the buzz.
class RestAlertController extends Notifier<void> with WidgetsBindingObserver {
  late final RestAlertChannel _channel;
  late final RestHaptics _haptics;
  final _timers = <Timer>[];
  Timer? _leaseTimer;
  final _fired = <RestAlert>{};
  List<RestAlert>? _applied;
  bool? _appliedForeground;
  var _foreground = true;
  var _permissionAsked = false;

  @override
  void build() {
    _channel = ref.read(restAlertChannelProvider);
    _haptics = ref.read(restHapticsProvider);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      _cancelTimers();
      _leaseTimer?.cancel();
      if (_applied?.isNotEmpty == true && !_foreground) {
        unawaited(_channel.cancelAll());
      }
    });
    void refresh(Object? _, Object? _) => _refresh();
    ref.listen(activeWorkoutProvider, refresh);
    ref.listen(restVibrationEnabledProvider, refresh);
    ref.listen(phoneLiveSessionProvider, refresh);
    ref.listen(
      liveWatchWorkoutProvider.select((s) => s.workout != null),
      refresh,
    );
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      handleLifecycle(state);

  @visibleForTesting
  void handleLifecycle(AppLifecycleState state) {
    final foreground =
        state != AppLifecycleState.paused &&
        state != AppLifecycleState.hidden &&
        state != AppLifecycleState.detached;
    if (foreground && !_foreground) {
      // What the native side was given and is now due has already buzzed.
      _markDeliveredAsFired(ref.read(wallClockProvider)().toUtc());
    }
    _foreground = foreground;
    _refresh();
  }

  void _markDeliveredAsFired(DateTime now) => _fired.addAll(
    (_applied ?? const <RestAlert>[]).where((a) => !a.atUtc.isAfter(now)),
  );

  void _cancelTimers() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }

  List<RestAlert> _compute(DateTime now) {
    final view = ref.read(activeWorkoutProvider).value;
    if (view == null) {
      _fired.clear();
      _leaseTimer?.cancel();
      _leaseTimer = null;
      return const [];
    }
    final live = ref.read(phoneLiveSessionProvider);
    final joined = live.joinedSessionId;
    final until = live.watchFollowingUntil;
    final following =
        joined != null &&
        joined.toLowerCase() == view.session.uuid.toLowerCase() &&
        until != null &&
        now.isBefore(until);
    // The phone takes over the moment the lease lapses, with no other change.
    _leaseTimer?.cancel();
    _leaseTimer = following ? Timer(until.difference(now), _refresh) : null;
    final should = phoneShouldAlert(
      enabled: ref.read(restVibrationEnabledProvider),
      watchOwnsWorkout: ref.read(liveWatchWorkoutProvider).workout != null,
      watchFollowing: following,
    );
    if (!should) return const [];
    final due = restAlertsFor(
      deadlineUtcMs: view.checkpoint.restDeadlineUtcMs,
      status: view.checkpoint.restStatus,
      workoutPaused: view.session.status == WorkoutStatus.paused,
      nowUtc: now,
    );
    if (due.isEmpty) _fired.clear();
    return [
      for (final alert in due)
        if (!_fired.contains(alert)) alert,
    ];
  }

  void _refresh() {
    final now = ref.read(wallClockProvider)().toUtc();
    // Native alerts that are due have already buzzed; never schedule them again.
    if (!_foreground) _markDeliveredAsFired(now);
    final alerts = _compute(now);
    if (_applied != null &&
        _appliedForeground == _foreground &&
        listEquals(alerts, _applied)) {
      return;
    }
    _applied = alerts;
    _appliedForeground = _foreground;
    _cancelTimers();
    unawaited(_channel.cancelAll());
    if (alerts.isNotEmpty && !_permissionAsked && _foreground) {
      // Asked on the first alerts computed in the foreground, where the system
      // can show the prompt; a rest that starts in the background waits for the
      // next foreground refresh.
      _permissionAsked = true;
      unawaited(_channel.requestPermission());
    }
    if (_foreground) {
      for (final alert in alerts) {
        final delay = alert.atUtc.difference(now);
        _timers.add(
          Timer(delay.isNegative ? Duration.zero : delay, () => _fire(alert)),
        );
      }
    } else if (alerts.isNotEmpty) {
      unawaited(_channel.schedule(alerts));
    }
  }

  void _fire(RestAlert alert) {
    _fired.add(alert);
    switch (alert.kind) {
      case RestAlertKind.warning:
        _haptics.warning();
      case RestAlertKind.end:
        _haptics.end();
    }
  }
}

final restAlertControllerProvider = NotifierProvider<RestAlertController, void>(
  RestAlertController.new,
);
