import 'dart:async';

import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/rest_alerts/rest_alert_channel.dart';
import 'package:beyondrep/features/train/rest_alerts/rest_alert_controller.dart';
import 'package:beyondrep/features/train/rest_alerts/rest_alert_rule.dart';
import 'package:beyondrep/features/train/rest_alerts/rest_vibration_setting.dart';
import 'package:beyondrep/features/watch/application/live_watch_workout.dart';
import 'package:beyondrep/features/watch/application/phone_live_session.dart';
import 'package:beyondrep/features/watch/application/watch_status_provider.dart';
import 'package:beyondrep/features/watch/domain/live_watch_workout.dart';
import 'package:beyondrep/features/watch/domain/watch_status.dart';
import 'package:beyondrep/features/workouts/domain/live_workout_engine.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _session = 'dddddddd-dddd-4ddd-8ddd-dddddddddd01';

class _FakeChannel extends RestAlertChannel {
  final calls = <String>[];
  final scheduled = <List<RestAlert>>[];
  var permissionRequests = 0;

  @override
  Future<void> schedule(List<RestAlert> alerts) async {
    calls.add('schedule');
    scheduled.add(alerts);
  }

  @override
  Future<void> cancelAll() async => calls.add('cancelAll');

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return true;
  }
}

class _FakeHaptics implements RestHaptics {
  final events = <String>[];
  @override
  void warning() => events.add('warning');
  @override
  void end() => events.add('end');
}

class _View extends Notifier<ActiveWorkoutView?> {
  @override
  ActiveWorkoutView? build() => null;
  void set(ActiveWorkoutView? view) => state = view;
}

final _viewProvider = NotifierProvider<_View, ActiveWorkoutView?>(_View.new);

class _Live extends PhoneLiveSessionController {
  @override
  PhoneLiveSessionState build() => const PhoneLiveSessionState();
  void join(String? id, DateTime? until) => state = PhoneLiveSessionState(
    joinedSessionId: id,
    watchFollowingUntil: until,
  );
}

class _Watch extends LiveWatchWorkoutController {
  @override
  LiveWatchState build() => const LiveWatchState();
  void run(bool on) => state = LiveWatchState(
    workout: on
        ? LiveWatchWorkout(
            sessionId: _session,
            messageId: 'm',
            sentAt: DateTime.utc(2026, 12, 9),
            name: 'Synthetic day',
            status: 'in_progress',
            startedAt: DateTime.utc(2026, 12, 9),
            lastSequence: 1,
            exercises: const [],
          )
        : null,
  );
}

ActiveWorkoutView _view({
  int? deadlineMs,
  WorkoutStatus status = WorkoutStatus.inProgress,
}) => ActiveWorkoutView(
  WorkoutSessionRecord(
    uuid: _session,
    name: 'Synthetic day',
    status: status,
    startedAtUtc: DateTime.utc(2026, 12, 9),
    originalOffsetMinutes: 0,
    revision: 1,
    exercises: const [],
    sets: const [],
  ),
  WorkoutRecoveryCheckpoint(
    sessionUuid: _session,
    checkpointRevision: 1,
    restState: deadlineMs == null ? 'idle' : 'running',
    restDeadlineUtcMs: deadlineMs,
  ),
);

class _Rig {
  _Rig(this.tester) {
    container = ProviderContainer(
      overrides: [
        restAlertChannelProvider.overrideWithValue(channel),
        restHapticsProvider.overrideWithValue(haptics),
        wallClockProvider.overrideWithValue(() => now),
        activeWorkoutProvider.overrideWith(
          (ref) => AsyncData(ref.watch(_viewProvider)),
        ),
        phoneLiveSessionProvider.overrideWith(_Live.new),
        liveWatchWorkoutProvider.overrideWith(_Watch.new),
      ],
    );
    container.read(restAlertControllerProvider);
  }

  final WidgetTester tester;
  var _elapsed = Duration.zero;
  final t0 = DateTime.utc(2026, 12, 9, 12);
  final channel = _FakeChannel();
  final haptics = _FakeHaptics();
  late final ProviderContainer container;

  DateTime get now => t0.add(_elapsed);

  int ms(Duration after) => t0.add(after).millisecondsSinceEpoch;

  Future<void> show(ActiveWorkoutView? view) async {
    container.read(_viewProvider.notifier).set(view);
    container.read(activeWorkoutProvider);
    await tester.pump();
  }

  void lifecycle(AppLifecycleState state) {
    container.read(restAlertControllerProvider.notifier).handleLifecycle(state);
  }

  Future<void> elapse(Duration d) async {
    _elapsed += d;
    await tester.pump(d);
  }
}

void _run(String name, Future<void> Function(_Rig rig) body) {
  testWidgets(name, (tester) async {
    final rig = _Rig(tester);
    await body(rig);
    rig.container.dispose();
  });
}

void main() {
  _run('foreground buzzes 10 s before the end and at the end', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    await r.elapse(const Duration(seconds: 49));
    expect(r.haptics.events, isEmpty);
    await r.elapse(const Duration(seconds: 1));
    expect(r.haptics.events, ['warning']);
    await r.elapse(const Duration(seconds: 10));
    expect(r.haptics.events, ['warning', 'end']);
    expect(r.channel.calls, isNot(contains('schedule')));
    await r.elapse(const Duration(minutes: 1));
    expect(r.haptics.events, ['warning', 'end']);
  });

  _run('background schedules native alerts; resume swaps to in-app', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    expect(r.channel.scheduled.single, [
      RestAlert(
        kind: RestAlertKind.warning,
        atUtc: r.t0.add(const Duration(seconds: 50)),
      ),
      RestAlert(
        kind: RestAlertKind.end,
        atUtc: r.t0.add(const Duration(seconds: 60)),
      ),
    ]);
    await r.elapse(const Duration(seconds: 70));
    expect(r.haptics.events, isEmpty);
    r.channel.calls.clear();
    r.lifecycle(AppLifecycleState.resumed);
    expect(r.channel.calls, ['cancelAll']);
  });

  _run('resume mid-rest restarts in-app timers', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    await r.elapse(const Duration(seconds: 20));
    r.lifecycle(AppLifecycleState.resumed);
    await r.elapse(const Duration(seconds: 30));
    expect(r.haptics.events, ['warning']);
    await r.elapse(const Duration(seconds: 10));
    expect(r.haptics.events, ['warning', 'end']);
  });

  _run('a changed deadline in the background reschedules', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    r.channel.calls.clear();
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 75))));
    expect(r.channel.calls, ['cancelAll', 'schedule']);
    expect(
      r.channel.scheduled.last.last.atUtc,
      r.t0.add(const Duration(seconds: 75)),
    );
  });

  _run('an unchanged input does not churn the channel', (r) async {
    final view = _view(deadlineMs: r.ms(const Duration(seconds: 60)));
    await r.show(view);
    r.lifecycle(AppLifecycleState.paused);
    r.channel.calls.clear();
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    expect(r.channel.calls, isEmpty);
  });

  _run('a paused workout cancels and stays quiet', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    r.channel.calls.clear();
    await r.show(
      _view(
        deadlineMs: r.ms(const Duration(seconds: 60)),
        status: WorkoutStatus.paused,
      ),
    );
    expect(r.channel.calls, ['cancelAll']);
    r.lifecycle(AppLifecycleState.resumed);
    await r.elapse(const Duration(minutes: 2));
    expect(r.haptics.events, isEmpty);
  });

  _run('a cleared rest cancels in-app timers', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    await r.show(_view());
    await r.elapse(const Duration(minutes: 2));
    expect(r.haptics.events, isEmpty);
  });

  _run('no active workout cancels native alerts and in-app timers', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    r.channel.calls.clear();
    await r.show(null);
    expect(r.channel.calls, ['cancelAll']);
    r.lifecycle(AppLifecycleState.resumed);
    await r.elapse(const Duration(minutes: 2));
    expect(r.haptics.events, isEmpty);
  });

  _run('turning the switch off mid-rest cancels', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    r.channel.calls.clear();
    unawaited(
      r.container.read(restVibrationEnabledProvider.notifier).setEnabled(false),
    );
    await r.tester.pump();
    expect(r.channel.calls, ['cancelAll']);
    r.lifecycle(AppLifecycleState.resumed);
    await r.elapse(const Duration(minutes: 2));
    expect(r.haptics.events, isEmpty);
  });

  _run('a workout on the watch keeps the phone quiet', (r) async {
    (r.container.read(liveWatchWorkoutProvider.notifier) as _Watch).run(true);
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    expect(r.channel.scheduled, isEmpty);
    r.lifecycle(AppLifecycleState.resumed);
    await r.elapse(const Duration(minutes: 2));
    expect(r.haptics.events, isEmpty);
  });

  void follow(_Rig r, Duration until) =>
      (r.container.read(phoneLiveSessionProvider.notifier) as _Live).join(
        _session.toUpperCase(),
        r.t0.add(until),
      );

  _run('a following watch takes the buzz until its lease lapses', (r) async {
    follow(r, const Duration(seconds: 90));
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 200))));
    r.lifecycle(AppLifecycleState.paused);
    expect(r.channel.scheduled, isEmpty);
    await r.elapse(const Duration(seconds: 89));
    expect(r.channel.scheduled, isEmpty);
    await r.elapse(const Duration(seconds: 2));
    expect(r.channel.scheduled, hasLength(1));
  });

  _run('the phone takes over in the foreground when the lease lapses', (
    r,
  ) async {
    follow(r, const Duration(seconds: 90));
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 200))));
    await r.elapse(const Duration(seconds: 91));
    await r.elapse(const Duration(seconds: 99));
    expect(r.haptics.events, ['warning']);
    await r.elapse(const Duration(seconds: 10));
    expect(r.haptics.events, ['warning', 'end']);
  });

  _run('a renewed lease keeps the phone quiet', (r) async {
    follow(r, const Duration(seconds: 90));
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 200))));
    r.lifecycle(AppLifecycleState.paused);
    await r.elapse(const Duration(seconds: 60));
    follow(r, const Duration(seconds: 150));
    await r.tester.pump();
    await r.elapse(const Duration(seconds: 31));
    expect(r.channel.scheduled, isEmpty);
    await r.elapse(const Duration(seconds: 60));
    expect(r.channel.scheduled, hasLength(1));
  });

  _run('watch reachability no longer matters', (r) async {
    r.container
        .read(watchLinkStateProvider.notifier)
        .update(
          const WatchLinkState(
            device: WatchDeviceStatus(
              supported: true,
              paired: true,
              installed: true,
              reachable: false,
            ),
          ),
        );
    follow(r, const Duration(seconds: 90));
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    expect(r.channel.scheduled, isEmpty);
  });

  _run('permission waits for the foreground when the rest starts in the '
      'background', (r) async {
    r.lifecycle(AppLifecycleState.paused);
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    expect(r.channel.scheduled, hasLength(1));
    expect(r.channel.permissionRequests, 0);
    r.lifecycle(AppLifecycleState.resumed);
    expect(r.channel.permissionRequests, 1);
    await r.show(_view());
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 90))));
    expect(r.channel.permissionRequests, 1);
  });

  _run('a provider emission just after a background end does not re-buzz', (
    r,
  ) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    expect(r.channel.scheduled, hasLength(1));
    await r.elapse(const Duration(seconds: 62));
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    expect(r.channel.scheduled, hasLength(1));
  });

  _run('inactive keeps the in-app timers', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.channel.calls.clear();
    r.lifecycle(AppLifecycleState.inactive);
    expect(r.channel.calls, isEmpty);
    await r.elapse(const Duration(seconds: 50));
    expect(r.haptics.events, ['warning']);
    await r.elapse(const Duration(seconds: 10));
    expect(r.haptics.events, ['warning', 'end']);
  });

  _run('an alert already handed to native does not buzz again on resume', (
    r,
  ) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.lifecycle(AppLifecycleState.paused);
    await r.elapse(const Duration(seconds: 62));
    r.channel.calls.clear();
    r.lifecycle(AppLifecycleState.resumed);
    await r.elapse(const Duration(seconds: 10));
    expect(r.channel.calls, ['cancelAll']);
    expect(r.haptics.events, isEmpty);
  });

  _run('permission is asked while the app is in the foreground', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    expect(r.channel.permissionRequests, 1);
    r.lifecycle(AppLifecycleState.paused);
    expect(r.channel.permissionRequests, 1);
  });

  _run('a finished rest forgets fired alerts so the next one buzzes', (
    r,
  ) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 10))));
    await r.elapse(const Duration(seconds: 10));
    expect(r.haptics.events, ['end']);
    await r.show(_view());
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 10 + 10))));
    await r.elapse(const Duration(seconds: 10));
    expect(r.haptics.events, ['end', 'end']);
  });

  _run('disposing the container cancels in-app timers', (r) async {
    await r.show(_view(deadlineMs: r.ms(const Duration(seconds: 60))));
    r.container.dispose();
    await r.elapse(const Duration(minutes: 2));
    expect(r.haptics.events, isEmpty);
  });
}
