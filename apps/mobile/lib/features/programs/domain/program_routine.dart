/// Routine rules (ADR-0019): a program is an ordered list of unique workouts.
/// Pure Dart, no storage.
library;

/// Non-null entries of [week] in order, repeats dropped (first spelling kept,
/// compared case-insensitively), then every [workoutIds] entry not already
/// present appended in order. Matches `contracts/program_backup/v2/conversion`.
List<String> routineFromWeek(List<String?> week, List<String> workoutIds) {
  final seen = <String>{};
  final out = <String>[];
  for (final id in [...week.whereType<String>(), ...workoutIds]) {
    if (seen.add(id.toLowerCase())) out.add(id);
  }
  return out;
}

/// The workout after [lastPlanUuid] in [routine], wrapping around. The first
/// workout when [lastPlanUuid] is null or no longer in the routine; null for
/// an empty routine. Matching is case-insensitive.
String? nextRoutinePlan(List<String> routine, String? lastPlanUuid) {
  if (routine.isEmpty) return null;
  if (lastPlanUuid == null) return routine.first;
  final last = lastPlanUuid.toLowerCase();
  final index = routine.indexWhere((id) => id.toLowerCase() == last);
  if (index < 0) return routine.first;
  return routine[(index + 1) % routine.length];
}

/// `yyyy-MM-dd` for the local calendar date.
String localDateKey(DateTime localDate) {
  final y = localDate.year.toString().padLeft(4, '0');
  final m = localDate.month.toString().padLeft(2, '0');
  final d = localDate.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}
