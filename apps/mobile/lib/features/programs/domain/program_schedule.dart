import 'program_models.dart';
import 'program_routine.dart';

export 'program_routine.dart' show localDateKey;

/// Program day (0 to 6) for [localDate]: `(isoWeekday - firstDayWeekday) mod 7`.
int programDayIndex(DateTime localDate, int firstDayWeekday) =>
    (localDate.weekday - firstDayWeekday) % 7;

ProgramDayRecord dayFor(TrainingProgramRecord program, DateTime localDate) {
  final index = programDayIndex(localDate, program.firstDayWeekday);
  return program.days.firstWhere((day) => day.dayIndex == index);
}

/// The seven days in program order, each with the ISO weekday it falls on.
List<({int weekday, ProgramDayRecord day})> calendarWeek(
  TrainingProgramRecord program,
) {
  final days = [...program.days]
    ..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
  return [
    for (final day in days)
      (weekday: (program.firstDayWeekday - 1 + day.dayIndex) % 7 + 1, day: day),
  ];
}
