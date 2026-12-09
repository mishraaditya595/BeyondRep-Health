import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/train/rest_alerts/rest_alert_rule.dart';
import 'package:beyondrep/features/workouts/domain/live_workout_engine.dart';

void main() {
  final now = DateTime.utc(2026, 12, 9, 12);

  int deadlineIn(Duration offset) => now.add(offset).millisecondsSinceEpoch;

  List<RestAlert> alertsFor({
    required int? deadlineUtcMs,
    RestTimerStatus status = RestTimerStatus.running,
    bool workoutPaused = false,
  }) => restAlertsFor(
    deadlineUtcMs: deadlineUtcMs,
    status: status,
    workoutPaused: workoutPaused,
    nowUtc: now,
  );

  group('restAlertsFor', () {
    test('running rest 60 s away gives a warning at 10 s left and an end', () {
      final deadline = deadlineIn(const Duration(seconds: 60));

      expect(alertsFor(deadlineUtcMs: deadline), [
        RestAlert(
          kind: RestAlertKind.warning,
          atUtc: now.add(const Duration(seconds: 50)),
        ),
        RestAlert(
          kind: RestAlertKind.end,
          atUtc: now.add(const Duration(seconds: 60)),
        ),
      ]);
    });

    test('deadline 10 s away gives only the end (no warning in the past)', () {
      final deadline = deadlineIn(const Duration(seconds: 10));

      expect(alertsFor(deadlineUtcMs: deadline), [
        RestAlert(
          kind: RestAlertKind.end,
          atUtc: now.add(const Duration(seconds: 10)),
        ),
      ]);
    });

    test('deadline 11 s away gives both the warning and the end', () {
      final deadline = deadlineIn(const Duration(seconds: 11));

      expect(alertsFor(deadlineUtcMs: deadline), [
        RestAlert(
          kind: RestAlertKind.warning,
          atUtc: now.add(const Duration(seconds: 1)),
        ),
        RestAlert(
          kind: RestAlertKind.end,
          atUtc: now.add(const Duration(seconds: 11)),
        ),
      ]);
    });

    test('deadline 3 s in the past fires the end at the deadline now', () {
      final deadline = deadlineIn(const Duration(seconds: -3));

      expect(alertsFor(deadlineUtcMs: deadline), [
        RestAlert(
          kind: RestAlertKind.end,
          atUtc: now.add(const Duration(seconds: -3)),
        ),
      ]);
    });

    test('deadline 6 s in the past gives nothing (stale on relaunch)', () {
      final deadline = deadlineIn(const Duration(seconds: -6));

      expect(alertsFor(deadlineUtcMs: deadline), isEmpty);
    });

    test('paused status gives nothing', () {
      final deadline = deadlineIn(const Duration(seconds: 60));

      expect(
        alertsFor(deadlineUtcMs: deadline, status: RestTimerStatus.paused),
        isEmpty,
      );
    });

    test('idle status gives nothing', () {
      final deadline = deadlineIn(const Duration(seconds: 60));

      expect(
        alertsFor(deadlineUtcMs: deadline, status: RestTimerStatus.idle),
        isEmpty,
      );
    });

    test('workout paused gives nothing even while running', () {
      final deadline = deadlineIn(const Duration(seconds: 60));

      expect(alertsFor(deadlineUtcMs: deadline, workoutPaused: true), isEmpty);
    });

    test('null deadline gives nothing', () {
      expect(alertsFor(deadlineUtcMs: null), isEmpty);
    });
  });

  group('phoneShouldAlert', () {
    test('false when the setting is off', () {
      expect(
        phoneShouldAlert(
          enabled: false,
          watchOwnsWorkout: false,
          watchJoinedThisSession: false,
          watchReachable: false,
        ),
        isFalse,
      );
    });

    test('false when the watch owns the workout', () {
      expect(
        phoneShouldAlert(
          enabled: true,
          watchOwnsWorkout: true,
          watchJoinedThisSession: false,
          watchReachable: false,
        ),
        isFalse,
      );
    });

    test('false when a watch joined and is reachable', () {
      expect(
        phoneShouldAlert(
          enabled: true,
          watchOwnsWorkout: false,
          watchJoinedThisSession: true,
          watchReachable: true,
        ),
        isFalse,
      );
    });

    test('true when a watch joined but is no longer reachable', () {
      expect(
        phoneShouldAlert(
          enabled: true,
          watchOwnsWorkout: false,
          watchJoinedThisSession: true,
          watchReachable: false,
        ),
        isTrue,
      );
    });

    test('true when no watch joined', () {
      expect(
        phoneShouldAlert(
          enabled: true,
          watchOwnsWorkout: false,
          watchJoinedThisSession: false,
          watchReachable: false,
        ),
        isTrue,
      );
    });
  });
}
