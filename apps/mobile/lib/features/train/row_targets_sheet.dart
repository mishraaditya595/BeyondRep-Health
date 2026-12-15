import '../workouts/domain/workout_library_models.dart';

/// The targets of one exercise row, as the exercise sheet returns them.
typedef RowTargets = ({
  int sets,
  int? repsMin,
  int? repsMax,
  int? durationSeconds,
  int? restSeconds,
});

/// "1:30" for 90 seconds.
String restClock(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// "3 sets × 8–12 reps · rest 1:30" ("1 set", "3 sets × 30 s" when timed,
/// "3 sets" for a distance row, which has no distance target).
String rowTargetsLabel(PlanExerciseRecord row) {
  final seconds = row.targetDurationSeconds;
  final min = row.targetRepsMin;
  final max = row.targetRepsMax;
  final sets = '${row.targetSets} ${row.targetSets == 1 ? 'set' : 'sets'}';
  final String what;
  if (seconds != null) {
    what = '$sets × $seconds s';
  } else if (min != null && max != null) {
    final top = min > max ? min : max;
    what = '$sets × ${min == max ? '$min' : '$min–$max'} ${_reps(top)}';
  } else if (min != null || max != null) {
    final reps = (min ?? max)!;
    what = '$sets × $reps ${_reps(reps)}';
  } else {
    what = sets;
  }
  final rest = row.restSeconds;
  return rest == null ? what : '$what · rest ${restClock(rest)}';
}

String _reps(int count) => count == 1 ? 'rep' : 'reps';
