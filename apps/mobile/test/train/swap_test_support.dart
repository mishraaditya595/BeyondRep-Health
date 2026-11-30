import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';

/// Synthetic data only.
CatalogDefinitionInput swapDef(String id, {String mode = 'reps_load'}) => (
  id: id,
  name: 'Name of $id',
  muscleGroup: 'Chest',
  equipment: 'Barbell',
  category: 'push_horizontal',
  mode: mode,
  primaryMuscles: const ['chest'],
  secondaryMuscles: const ['triceps'],
);

TemplateRowInput swapRow(String id, {bool timed = false}) => (
  exercise: swapDef(id, mode: timed ? 'duration' : 'reps_load'),
  sets: 3,
  repsMin: timed ? null : 6,
  repsMax: timed ? null : 8,
  durationSeconds: timed ? 45 : null,
  restSeconds: 150,
  note: 'Slow',
);

CatalogExercise swapChoice(String id, {String mode = 'reps_load'}) =>
    CatalogExercise(
      id: id,
      name: 'Name of $id',
      aliases: const [],
      muscleGroup: 'Chest',
      primaryMuscles: const ['chest'],
      secondaryMuscles: const [],
      equipment: const ['dumbbell'],
      category: 'push_horizontal',
      mode: mode,
      cues: const [],
      retired: false,
    );

/// Imports a one-workout program with rows for [ids] and returns its plan
/// uuid.
String importSwapProgram(
  ObjectBoxProgramRepository programs,
  List<String> ids, {
  Set<String> timedIds = const {},
}) {
  final program = programs.importProgram(
    requestUuid: '00000000-0000-4000-8000-000000000001',
    program: CatalogProgram(
      id: 'prog.synthetic',
      name: 'Synthetic split',
      description: 'Synthetic description.',
      goals: const ['general'],
      level: 'beginner',
      daysPerWeek: 1,
      estimatedMinutes: 45,
      equipment: const ['barbell'],
      week: const ['tpl.a', null, null, null, null, null, null],
    ),
    templateRows: {
      'tpl.a': [
        for (final id in ids) swapRow(id, timed: timedIds.contains(id)),
      ],
    },
    templateNames: const {'tpl.a': 'Day A'},
    release: 4,
    firstDayWeekday: 1,
    makeActive: false,
    localToday: DateTime(2026, 11, 25),
  );
  return programs.programPlans(program.uuid).single.uuid;
}
