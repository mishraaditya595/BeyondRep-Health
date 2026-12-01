import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clock.dart';
import '../../core/ids/uuid_factory.dart';
import '../programs/application/program_providers.dart';
import '../programs/data/objectbox_program_repository.dart';
import '../programs/domain/program_models.dart';
import '../programs/domain/program_payload.dart';
import '../workouts/data/objectbox_workout_library_repository.dart';
import '../workouts/domain/workout_library_models.dart';
import 'program_builder_state.dart';

const programLimitText = 'Up to $maxProgramWorkouts workouts';
const programChangedText =
    'This program changed on another phone. Reopen it to edit.';
const programReloadedText =
    'This program changed on another phone. It has been reloaded.';

/// The stored program as a clean draft, or null when it is missing or archived.
({TrainingProgramRecord program, ProgramBuilderDraft draft})? loadProgramDraft(
  WidgetRef ref,
  String programUuid,
  UuidFactory ids,
) {
  final repository = ref.read(programRepositoryProvider);
  final program = repository.getProgram(programUuid);
  if (program == null || program.archivedAtMs != null) return null;
  final plans = repository.programPlans(programUuid);
  return (
    program: program,
    draft: ProgramBuilderDraft.loaded(
      ids: ids,
      name: program.name,
      description: program.description,
      workouts: [
        for (final p in plans)
          BuilderWorkout(
            planUuid: p.uuid,
            name: p.name,
            description: p.description,
            rows: p.exercises,
          ),
      ],
    ),
  );
}

/// Saves the whole draft with saveRoutine and refreshes the program lists.
/// Returns null on success, else the message to show.
String? saveProgramDraft(
  WidgetRef ref, {
  required String programUuid,
  required ProgramBuilderDraft draft,
  required int expectedUpdatedAtMs,
}) {
  try {
    ref
        .read(programRepositoryProvider)
        .saveRoutine(
          programUuid: programUuid,
          isNew: false,
          name: draft.name,
          description: draft.description,
          workouts: draft.toRoutine(),
          expectedUpdatedAtMs: expectedUpdatedAtMs,
          localToday: ref.read(localNowProvider),
        );
    invalidatePrograms(ref);
    return null;
  } on ProgramChanged {
    return programChangedText;
  } on ProgramWorkoutLimit {
    return programLimitText;
  } on ProgramTooLargeToBackUp {
    return programTooBigMessage;
  } on Object {
    return 'Could not save this program. Nothing was saved.';
  }
}

/// Exercise definitions by uuid, archived included.
Map<String, ExerciseRecord> loadExerciseDefinitions(WidgetRef ref) => {
  for (final e
      in ref
          .read(workoutLibraryRepositoryProvider)
          .listExercises(includeArchived: true))
    e.uuid: e,
};
