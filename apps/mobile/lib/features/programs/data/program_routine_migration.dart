import '../../../objectbox.g.dart';
import '../../workouts/data/workout_entities.dart';
import '../domain/program_routine.dart';

/// Turns every weekly program (`routineVersion == 0`, archived ones too) into
/// an ordered routine (ADR-0019), in one write transaction: a crash leaves
/// the store untouched and a second run changes nothing. Returns the number
/// of programs changed.
///
/// The program's day rows become one row per routine slot (`dayIndex` is the
/// position, `planUuid` is always set); rows of rest days and repeated
/// workouts are deleted. Nothing is appended: the phone's v1 backups listed
/// only the workouts a day used, so this matches what the server converted.
/// Owned workouts the routine no longer lists are archived for a live
/// program. `updatedAtMs` is kept and no outbox entry is written, so a stored
/// v1 entry stays byte for byte as it was (ADR-0019 (a)).
int migrateProgramsToRoutines(Store store) {
  return store.runInTransaction(TxMode.write, () {
    final programs = store.box<TrainingProgramEntity>();
    final days = store.box<ProgramDayEntity>();
    final plans = store.box<WorkoutPlanEntity>();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    var changed = 0;
    for (final program in programs.getAll()) {
      if (program.routineVersion != 0) continue;
      final rows = days
          .query(ProgramDayEntity_.programUuid.equals(program.uuid))
          .build();
      final List<ProgramDayEntity> week;
      try {
        week = rows.find()..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
      } finally {
        rows.close();
      }
      final routine = routineFromWeek([for (final d in week) d.planUuid], []);
      final position = <String, int>{
        for (var i = 0; i < routine.length; i++) routine[i].toLowerCase(): i,
      };
      final kept = <String>{};
      for (final day in week) {
        final plan = day.planUuid;
        final key = plan?.toLowerCase();
        if (key != null && kept.add(key)) {
          day.dayIndex = position[key]!;
          days.put(day);
        } else {
          days.remove(day.id);
        }
      }
      if (program.archivedAtMs == null) {
        final owned = plans
            .query(WorkoutPlanEntity_.programUuid.equals(program.uuid))
            .build();
        try {
          for (final plan in owned.find()) {
            if (plan.archivedAtMs == null &&
                !kept.contains(plan.uuid.toLowerCase())) {
              plan.archivedAtMs = now;
              plan.updatedAtMs = now;
              plans.put(plan);
            }
          }
        } finally {
          owned.close();
        }
      }
      program.routineVersion = 1;
      programs.put(program);
      changed++;
    }
    return changed;
  });
}
