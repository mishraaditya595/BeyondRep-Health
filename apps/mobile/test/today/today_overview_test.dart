import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/core/date_labels.dart';
import 'package:beyondrep/features/progress/domain/progress_overview.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/today/today_overview.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';

WorkoutSessionRecord finished(
  String id,
  DateTime at, {
  String? plan,
  WorkoutStatus status = WorkoutStatus.completed,
}) => WorkoutSessionRecord(
  uuid: id,
  name: id,
  status: status,
  startedAtUtc: at.subtract(const Duration(minutes: 30)),
  completedAtUtc: status == WorkoutStatus.completed ? at : null,
  originalOffsetMinutes: 0,
  revision: 1,
  planUuid: plan,
);

void main() {
  group('date labels', () {
    test('Train heading names the weekday and month', () {
      expect(longDayLabel(DateTime(2026, 11, 24)), 'Tuesday, 24 November');
    });
  });

  group('weekDays and sessionsPerDay', () {
    // Tuesday 24 Nov 2026. Weeks run Sunday to Saturday, like Progress.
    final today = DateTime.utc(2026, 11, 24);

    test('lists the Sunday-to-Saturday week holding today', () {
      final days = weekDays(today);
      expect(days.first, DateTime.utc(2026, 11, 22));
      expect(days.last, DateTime.utc(2026, 11, 28));
      expect(days, hasLength(7));
    });

    test('counts finished sessions on their original local day only', () {
      final counts = sessionsPerDay(
        WorkoutHistorySnapshot(
          sessions: [
            finished('a', DateTime.utc(2026, 11, 22, 9)),
            finished('b', DateTime.utc(2026, 11, 24, 7)),
            finished('c', DateTime.utc(2026, 11, 24, 18)),
            finished('last-week', DateTime.utc(2026, 11, 21, 9)),
            finished(
              'paused',
              DateTime.utc(2026, 11, 23, 9),
              status: WorkoutStatus.paused,
            ),
          ],
        ),
        today,
      );
      expect(counts, [1, 0, 2, 0, 0, 0, 0]);
    });
  });

  group('timePerWeek', () {
    final today = DateTime.utc(2026, 11, 24);

    test('sums this week finished sessions, skipping other weeks', () {
      final time = timePerWeek(
        WorkoutHistorySnapshot(
          sessions: [
            finished('a', DateTime.utc(2026, 11, 22, 9)),
            finished('b', DateTime.utc(2026, 11, 24, 7)),
            finished('last-week', DateTime.utc(2026, 11, 21, 9)),
          ],
        ),
        today,
      );
      expect(time, const Duration(minutes: 60));
    });

    test('ignores unfinished sessions', () {
      final time = timePerWeek(
        WorkoutHistorySnapshot(
          sessions: [
            finished(
              'paused',
              DateTime.utc(2026, 11, 23, 9),
              status: WorkoutStatus.paused,
            ),
          ],
        ),
        today,
      );
      expect(time, Duration.zero);
    });

    test('a session that ends before it starts counts as zero', () {
      final at = DateTime.utc(2026, 11, 24, 9);
      final backwards = WorkoutSessionRecord(
        uuid: 'backwards',
        name: 'backwards',
        status: WorkoutStatus.completed,
        startedAtUtc: at,
        completedAtUtc: at.subtract(const Duration(minutes: 30)),
        originalOffsetMinutes: 0,
        revision: 1,
      );
      final time = timePerWeek(
        WorkoutHistorySnapshot(
          sessions: [backwards, finished('ok', DateTime.utc(2026, 11, 23, 9))],
        ),
        today,
      );
      expect(time, const Duration(minutes: 30));
    });
  });
}
