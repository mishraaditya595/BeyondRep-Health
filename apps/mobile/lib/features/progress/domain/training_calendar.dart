import '../../health/domain/outside_workouts.dart';
import 'workout_history_models.dart';
import 'progress_overview.dart';

/// One calendar day's training: BeyondRep sessions plus workouts from other
/// apps. Minutes are whole minutes, never estimated.
class TrainingDay {
  const TrainingDay({
    required this.minutes,
    required this.sessions,
    required this.outside,
  });

  final int minutes;
  final int sessions;
  final int outside;

  int get workouts => sessions + outside;

  /// 1 to 3 for any day built from a workout.
  int get level => trainingLevel(minutes, trained: workouts > 0);
}

/// 0 when nothing was trained, else 1 (under 30 min), 2 (30 to 59 min) or
/// 3 (60 min or more). A trained day is never below 1.
int trainingLevel(int minutes, {required bool trained}) {
  if (!trained) return 0;
  if (minutes >= 60) return 3;
  if (minutes >= 30) return 2;
  return 1;
}

/// The device-local calendar date of the end of [w], as a UTC date. Matches
/// the end-day rule used for BeyondRep sessions, but with the phone's current
/// offset: Health gives no offset at recording, so after travel an outside
/// workout can fall on a different day than a session done at the same time.
DateTime outsideLocalDay(OutsideWorkout w) {
  final local = w.end.toLocal();
  return DateTime.utc(local.year, local.month, local.day);
}

/// Day of [month] to its training, only for days with a workout. Pass
/// `WorkoutMerge.standalone` as [outside]; merged workouts already belong to a
/// session and must not be passed.
Map<int, TrainingDay> trainingCalendar(
  WorkoutHistorySnapshot snapshot,
  List<OutsideWorkout> outside,
  DateTime month,
) {
  final minutes = <int, int>{};
  final sessions = <int, int>{};
  final others = <int, int>{};
  bool inMonth(DateTime d) => d.year == month.year && d.month == month.month;
  for (final s in finishedSessions(snapshot)) {
    final day = originalLocalDay(s);
    if (!inMonth(day)) continue;
    minutes[day.day] = (minutes[day.day] ?? 0) + sessionDuration(s).inMinutes;
    sessions[day.day] = (sessions[day.day] ?? 0) + 1;
  }
  for (final w in outside) {
    final day = outsideLocalDay(w);
    if (!inMonth(day)) continue;
    minutes[day.day] =
        (minutes[day.day] ?? 0) + (w.minutes < 0 ? 0 : w.minutes);
    others[day.day] = (others[day.day] ?? 0) + 1;
  }
  return {
    for (final d in {...sessions.keys, ...others.keys})
      d: TrainingDay(
        minutes: minutes[d] ?? 0,
        sessions: sessions[d] ?? 0,
        outside: others[d] ?? 0,
      ),
  };
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Screen reader label for one calendar day.
String trainingDayLabel(DateTime date, TrainingDay? day) {
  final name = '${date.day} ${_months[date.month - 1]}';
  if (day == null || day.workouts == 0) return '$name, no workout';
  final parts = [
    name,
    '${day.minutes} ${day.minutes == 1 ? 'minute' : 'minutes'}',
    '${day.workouts} ${day.workouts == 1 ? 'workout' : 'workouts'}',
    if (day.outside > 0) '${day.outside} from another app',
  ];
  return parts.join(', ');
}
