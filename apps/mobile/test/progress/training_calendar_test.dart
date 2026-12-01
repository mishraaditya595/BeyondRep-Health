import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/features/health/domain/outside_workouts.dart';
import 'package:beyondrep/features/progress/domain/progress_overview.dart';
import 'package:beyondrep/features/progress/domain/training_calendar.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';

WorkoutSessionRecord session(
  String id,
  DateTime finished, {
  int minutes = 30,
  int offset = 0,
}) => WorkoutSessionRecord(
  uuid: id,
  name: id,
  status: WorkoutStatus.completed,
  startedAtUtc: finished.subtract(Duration(minutes: minutes)),
  completedAtUtc: finished,
  originalOffsetMinutes: offset,
  revision: 1,
);

OutsideWorkout outside(String id, DateTime end, {int minutes = 30}) =>
    OutsideWorkout(
      id: id,
      kind: OutsideWorkoutKind.running,
      start: end.subtract(Duration(minutes: minutes)),
      end: end,
      source: 'Other app',
    );

WorkoutHistorySnapshot snap(List<WorkoutSessionRecord> s) =>
    WorkoutHistorySnapshot(sessions: s);

void main() {
  final october = DateTime.utc(2026, 10);
  final today = DateTime.utc(2026, 10, 24); // Saturday, week 18-24 Oct

  group('trainingLevel', () {
    test('levels at the boundaries', () {
      expect(trainingLevel(0, trained: false), 0);
      expect(trainingLevel(1, trained: true), 1);
      expect(trainingLevel(29, trained: true), 1);
      expect(trainingLevel(30, trained: true), 2);
      expect(trainingLevel(59, trained: true), 2);
      expect(trainingLevel(60, trained: true), 3);
      expect(trainingLevel(0, trained: true), 1);
    });
  });

  group('trainingCalendar', () {
    test('two workouts on one day add minutes', () {
      final days = trainingCalendar(
        snap([
          session('a', DateTime.utc(2026, 10, 3, 9), minutes: 20),
          session('b', DateTime.utc(2026, 10, 3, 18), minutes: 25),
        ]),
        const [],
        october,
      );
      expect(days.keys, [3]);
      expect(days[3]!.minutes, 45);
      expect(days[3]!.sessions, 2);
      expect(days[3]!.outside, 0);
      expect(days[3]!.workouts, 2);
      expect(days[3]!.level, 2);
    });

    test('session crossing midnight counts on the day it ended', () {
      final days = trainingCalendar(
        snap([session('a', DateTime.utc(2026, 10, 4, 0, 10), minutes: 40)]),
        const [],
        october,
      );
      expect(days.keys, [4]);
    });

    test('uses the original offset of the session', () {
      // 23:30 UTC on the 3rd is already the 4th at +02:00.
      final days = trainingCalendar(
        snap([session('a', DateTime.utc(2026, 10, 3, 23, 30), offset: 120)]),
        const [],
        october,
      );
      expect(days.keys, [4]);
    });

    test('each session keeps its own offset across a clock change', () {
      // Clocks go back in Europe on 25 Oct 2026; the offset is stored per
      // session, so both late-evening UTC sessions land on the 25th.
      final days = trainingCalendar(
        snap([
          session('a', DateTime.utc(2026, 10, 24, 22, 30), offset: 120),
          session('b', DateTime.utc(2026, 10, 25, 22, 30), offset: 60),
        ]),
        const [],
        october,
      );
      expect(days.keys, [25]);
      expect(days[25]!.sessions, 2);
    });

    test('sub-minute workout is level 1 and negative minutes clamp', () {
      final days = trainingCalendar(
        snap([
          WorkoutSessionRecord(
            uuid: 'x',
            name: 'x',
            status: WorkoutStatus.completed,
            startedAtUtc: DateTime.utc(2026, 10, 5, 10),
            completedAtUtc: DateTime.utc(2026, 10, 5, 9),
            originalOffsetMinutes: 0,
            revision: 1,
          ),
        ]),
        const [],
        october,
      );
      expect(days[5]!.minutes, 0);
      expect(days[5]!.level, 1);
    });

    test('other months and unfinished sessions are ignored', () {
      final days = trainingCalendar(
        snap([
          session('a', DateTime.utc(2026, 9, 30, 12)),
          session('b', DateTime.utc(2026, 11, 1, 12)),
          WorkoutSessionRecord(
            uuid: 'c',
            name: 'c',
            status: WorkoutStatus.inProgress,
            startedAtUtc: DateTime.utc(2026, 10, 6, 10),
            originalOffsetMinutes: 0,
            revision: 1,
          ),
        ]),
        const [],
        october,
      );
      expect(days, isEmpty);
    });

    test('outside workout uses its local end day', () {
      final end = DateTime.utc(2026, 10, 10, 12);
      final local = end.toLocal();
      expect(
        outsideLocalDay(outside('o', end)),
        DateTime.utc(local.year, local.month, local.day),
      );
      final days = trainingCalendar(snap([]), [
        outside('o', end, minutes: 61),
      ], october);
      expect(days.keys, [local.day]);
      expect(days[local.day]!.outside, 1);
      expect(days[local.day]!.sessions, 0);
      expect(days[local.day]!.minutes, 61);
      expect(days[local.day]!.level, 3);
    });

    test('merged outside workout counts once', () {
      final s = session('a', DateTime.utc(2026, 10, 10, 12), minutes: 45);
      final o = outside('o', DateTime.utc(2026, 10, 10, 12), minutes: 45);
      final merge = mergeWorkouts([s], [o]);
      expect(merge.standalone, isEmpty);
      final days = trainingCalendar(snap([s]), merge.standalone, october);
      expect(days[10]!.sessions, 1);
      expect(days[10]!.outside, 0);
      expect(days[10]!.minutes, 45);
    });
  });

  group('trainingDayLabel', () {
    test('describes the day', () {
      expect(
        trainingDayLabel(
          DateTime.utc(2026, 12, 3),
          const TrainingDay(minutes: 45, sessions: 1, outside: 1),
        ),
        '3 December, 45 minutes, 2 workouts, 1 from another app',
      );
      expect(
        trainingDayLabel(
          DateTime.utc(2026, 12, 3),
          const TrainingDay(minutes: 1, sessions: 1, outside: 0),
        ),
        '3 December, 1 minute, 1 workout',
      );
      expect(
        trainingDayLabel(DateTime.utc(2026, 12, 3), null),
        '3 December, no workout',
      );
    });
  });

  group('totals with outside workouts', () {
    test('no outside list gives today\'s numbers', () {
      final s = snap([session('a', DateTime.utc(2026, 10, 20, 12))]);
      final a = weekOverview(s, today);
      final b = weekOverview(s, today, outside: const []);
      expect(a.workoutTime, b.workoutTime);
      expect(a.sessions, b.sessions);
      expect(
        monthConsistency(s, today, october).totalSessions,
        monthConsistency(s, today, october, outside: const []).totalSessions,
      );
    });

    test('workout time adds outside minutes and volume does not', () {
      final s = snap([
        session('a', DateTime.utc(2026, 10, 20, 12), minutes: 30),
      ]);
      final base = weekOverview(s, today);
      final o = weekOverview(
        s,
        today,
        outside: [
          outside('o1', DateTime.utc(2026, 10, 21, 12), minutes: 20),
          outside('o2', DateTime.utc(2026, 10, 14, 12), minutes: 15),
        ],
      );
      expect(o.workoutTime, base.workoutTime + const Duration(minutes: 20));
      expect(
        o.previousWorkoutTime,
        base.previousWorkoutTime + const Duration(minutes: 15),
      );
      expect(o.sessions, base.sessions + 1);
      expect(o.volumeGramReps, base.volumeGramReps);
      expect(o.previousVolumeGramReps, base.previousVolumeGramReps);
    });

    test('workout time keeps the seconds of outside workouts', () {
      final end = DateTime.utc(2026, 10, 21, 12);
      final w = OutsideWorkout(
        id: 'o1',
        kind: OutsideWorkoutKind.running,
        start: end.subtract(const Duration(minutes: 20, seconds: 40)),
        end: end,
        source: 'Other app',
      );
      final s = snap(const []);
      final o = weekOverview(s, today, outside: [w]);
      expect(o.workoutTime, const Duration(minutes: 20, seconds: 40));
    });

    test('total sessions and trained days add outside', () {
      final s = snap([session('a', DateTime.utc(2026, 10, 20, 12))]);
      final c = monthConsistency(
        s,
        today,
        october,
        outside: [
          outside('o', DateTime.utc(2026, 10, 12, 12)),
          outside('p', DateTime.utc(2026, 9, 12, 12)),
        ],
      );
      expect(c.totalSessions, 3);
      expect(c.trainedDays.contains(20), isTrue);
      expect(
        c.trainedDays.contains(
          outsideLocalDay(outside('o', DateTime.utc(2026, 10, 12, 12))).day,
        ),
        isTrue,
      );
    });

    test(
      'week streak continues through a week with only an outside workout',
      () {
        final s = snap([
          session('a', DateTime.utc(2026, 10, 20, 12)),
          session('b', DateTime.utc(2026, 10, 7, 12)),
        ]);
        expect(monthConsistency(s, today, october).weekStreak, 1);
        final c = monthConsistency(
          s,
          today,
          october,
          outside: [outside('o', DateTime.utc(2026, 10, 14, 12))],
        );
        expect(c.weekStreak, 3);
      },
    );
  });
}
