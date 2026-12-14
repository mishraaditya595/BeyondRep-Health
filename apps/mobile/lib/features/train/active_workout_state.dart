import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ids/uuid_factory.dart';
import '../catalog/domain/catalog_models.dart';
import '../catalog/domain/exercise_choices.dart';
import '../catalog/domain/exercise_swap.dart';
import '../programs/data/objectbox_program_repository.dart';
import '../programs/domain/program_repository.dart';
import '../programs/domain/program_routine.dart';
import '../workouts/data/objectbox_live_workout_engine.dart';
import '../workouts/data/objectbox_workout_library_repository.dart';
import '../workouts/data/objectbox_workout_repository.dart';
import '../workouts/domain/activity.dart';
import '../workouts/domain/live_workout_engine.dart';
import '../workouts/domain/workout_library_models.dart';
import '../workouts/domain/workout_library_repository.dart';
import '../workouts/domain/workout_models.dart';
import '../workouts/domain/workout_repository.dart';
import 'program_swaps.dart';

/// Reload on foreground/re-entry and after each acknowledged local commit.
/// No polling or network; the database is always the durable source.
class ActiveWorkoutView {
  const ActiveWorkoutView(this.session, this.checkpoint);
  final WorkoutSessionRecord session;
  final WorkoutRecoveryCheckpoint checkpoint;
}

/// ObjectBox reads are synchronous. Return an explicit AsyncValue to keep
/// recoverability errors visible without introducing transient loading states
/// or destroying in-progress form controls after each saved set.
final activeWorkoutProvider = Provider<AsyncValue<ActiveWorkoutView?>>((ref) {
  try {
    final engine = ref.watch(liveWorkoutEngineProvider);
    final session = engine.recoverActiveWorkout();
    if (session == null) {
      return const AsyncData<ActiveWorkoutView?>(null);
    }
    final checkpoint = engine.readCheckpoint(session.uuid);
    if (checkpoint == null ||
        checkpoint.checkpointRevision != session.revision) {
      throw StateError('Recovery checkpoint is missing or outdated');
    }
    return AsyncData<ActiveWorkoutView?>(
      ActiveWorkoutView(session, checkpoint),
    );
  } catch (error, trace) {
    return AsyncError<ActiveWorkoutView?>(error, trace);
  }
});

abstract interface class WorkoutActions {
  WorkoutSessionRecord startQuick(String name);

  /// Starts a phone activity (no exercises, sets, plan or program day).
  /// [name] is required for [ActivityKind.otherSport].
  WorkoutSessionRecord startActivity(
    ActivityKind kind, {
    required bool indoor,
    String? name,
  });

  /// Finishes the activity [session] at [finishedAtUtc] (the moment Finish
  /// was tapped) with an optional typed distance in metres and an optional
  /// effort of 1 to 10 and note.
  WorkoutSessionRecord finishActivity(
    WorkoutSessionRecord session, {
    required DateTime finishedAtUtc,
    int? distanceMeters,
    int? effort,
    String? note,
  });
  WorkoutSessionRecord startPlan(String planUuid);

  /// Starts [planUuid] from the active program [programUuid], recording the
  /// program and the local date of the start ([now], else the clock). The
  /// stored program decides: if it is archived or not active this throws
  /// [StateError], and if [planUuid] is no longer in its routine nothing
  /// starts and [ProgramWorkoutChanged] is thrown.
  WorkoutSessionRecord startProgramWorkout({
    required String programUuid,
    required String planUuid,
    DateTime? now,
  });

  /// Materializes the template's exercises, then starts an unsaved workout
  /// from its rows. Throws the usual "finish or discard" [StateError] and
  /// changes nothing while another workout is unfinished.
  WorkoutSessionRecord startTemplate(
    String name,
    List<TemplateRowInput> rows,
    int release,
  );
  void addExercise(WorkoutSessionRecord session, ExerciseRecord definition);

  /// Adds [definitions] in order after the last existing position. Validates
  /// all exercises and the session before writing anything (throws
  /// [StateError] on a bad pick), then writes each exercise in its own
  /// commit, so a storage failure part way leaves the earlier ones added.
  void addExercises(
    WorkoutSessionRecord session,
    List<ExerciseRecord> definitions,
  );

  /// Replaces [current] with the catalogue exercise [choice] (same input
  /// mode). Throws [StateError] unless [session] is a strength session in
  /// progress or paused and [current] can be swapped.
  void swapExercise(
    WorkoutSessionRecord session,
    WorkoutExerciseRecord current,
    CatalogExercise choice,
    int release,
  );

  /// Swaps of [session] that its saved program workout can still take over.
  List<ProgramSwap> programSwaps(WorkoutSessionRecord session);

  /// Updates the program workout with [swaps]; returns the rows changed, 0
  /// when nothing applied or the update failed.
  int keepSwapsInProgram(WorkoutSessionRecord session, List<ProgramSwap> swaps);
  void addPlannedSet(
    WorkoutSessionRecord session,
    WorkoutExerciseRecord exercise,
  );
  void saveSet(
    WorkoutSessionRecord session,
    WorkoutSetRecord set, {
    int? restSeconds,
  });
  void removeSet(WorkoutSessionRecord session, WorkoutSetRecord set);
  void removeExercise(
    WorkoutSessionRecord session,
    WorkoutExerciseRecord exercise,
  );

  /// Stores [orderedExerciseUuids] as the order of [session]'s exercises.
  /// Throws [StateError] unless [session] is a strength session in progress
  /// or paused.
  void reorderExercises(
    WorkoutSessionRecord session,
    List<String> orderedExerciseUuids,
  );
  WorkoutSessionRecord pause(WorkoutSessionRecord session);
  WorkoutSessionRecord resume(WorkoutSessionRecord session);
  WorkoutSessionRecord finish(
    WorkoutSessionRecord session, {
    int? feel,
    String? note,
  });
  WorkoutSessionRecord discard(WorkoutSessionRecord session);
  WorkoutRecoveryCheckpoint startRest(
    WorkoutSessionRecord session,
    WorkoutRecoveryCheckpoint checkpoint,
    int seconds,
  );
  WorkoutRecoveryCheckpoint clearRest(
    WorkoutSessionRecord session,
    WorkoutRecoveryCheckpoint checkpoint,
  );
}

/// The program's routine changed between showing a workout and starting it.
class ProgramWorkoutChanged extends StateError {
  ProgramWorkoutChanged() : super('The program workout changed');
}

final workoutActionsProvider = Provider<WorkoutActions>(
  (ref) => RepositoryWorkoutActions(
    ref.watch(liveWorkoutEngineProvider),
    ref.watch(workoutRepositoryProvider),
    ref.watch(workoutLibraryRepositoryProvider),
    SecureUuidFactory(),
    programs: ref.watch(programRepositoryProvider),
    clock: ref.watch(workoutClockProvider),
  ),
);

/// The wall clock for starting workouts; tests override it.
final workoutClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class RepositoryWorkoutActions implements WorkoutActions {
  RepositoryWorkoutActions(
    this.engine,
    this.repository,
    this.library,
    this.ids, {
    required this.programs,
    this.clock = DateTime.now,
  });

  final LiveWorkoutEngine engine;
  final WorkoutRepository repository;
  final WorkoutLibraryRepository library;
  final UuidFactory ids;

  /// Re-read at every program workout start: the caller's record may be stale.
  final ProgramRepository programs;
  final DateTime Function() clock;

  @override
  WorkoutSessionRecord startQuick(String name) {
    final now = DateTime.now();
    return engine.startWorkout(
      sessionUuid: ids.newId(),
      quickName: name,
      startedAtUtc: now.toUtc(),
      originalOffsetMinutes: now.timeZoneOffset.inMinutes,
    );
  }

  @override
  WorkoutSessionRecord startActivity(
    ActivityKind kind, {
    required bool indoor,
    String? name,
  }) {
    final now = clock();
    return engine.startActivity(
      sessionUuid: ids.newId(),
      kind: kind,
      indoor: indoor,
      name: name,
      startedAtUtc: now.toUtc(),
      originalOffsetMinutes: now.timeZoneOffset.inMinutes,
    );
  }

  @override
  WorkoutSessionRecord finishActivity(
    WorkoutSessionRecord session, {
    required DateTime finishedAtUtc,
    int? distanceMeters,
    int? effort,
    String? note,
  }) => engine.finishActivity(
    session.uuid,
    expectedRevision: session.revision,
    finishedAtUtc: finishedAtUtc.toUtc(),
    distanceMeters: distanceMeters,
    effort: effort,
    note: note,
  );

  @override
  WorkoutSessionRecord startPlan(String planUuid) {
    final now = DateTime.now();
    return engine.startWorkout(
      sessionUuid: ids.newId(),
      planUuid: planUuid,
      startedAtUtc: now.toUtc(),
      originalOffsetMinutes: now.timeZoneOffset.inMinutes,
    );
  }

  @override
  WorkoutSessionRecord startProgramWorkout({
    required String programUuid,
    required String planUuid,
    DateTime? now,
  }) {
    // The stored program decides, not the record the screen was built with.
    final stored = programs.getProgram(programUuid);
    if (stored == null || stored.archivedAtMs != null || !stored.isActive) {
      throw StateError('Program is not active');
    }
    if (!stored.routine.contains(planUuid)) throw ProgramWorkoutChanged();
    final localNow = now ?? clock();
    return engine.startWorkout(
      sessionUuid: ids.newId(),
      planUuid: planUuid,
      programDay: (programUuid: stored.uuid, localDate: localDateKey(localNow)),
      startedAtUtc: localNow.toUtc(),
      originalOffsetMinutes: localNow.timeZoneOffset.inMinutes,
    );
  }

  @override
  WorkoutSessionRecord startTemplate(
    String name,
    List<TemplateRowInput> rows,
    int release,
  ) {
    if (engine.recoverActiveWorkout() != null) {
      throw StateError('Finish or discard the existing workout first');
    }
    // Each exercise is copied in its own transaction before the session
    // starts. That is safe: the rows are the catalogue's own definitions, the
    // copy is idempotent, and an exercise left behind by a failed start is
    // only an unused library entry, never a plan or a workout.
    for (final row in rows) {
      final e = row.exercise;
      library.materializeCatalogExercise(
        id: e.id,
        name: e.name,
        muscleGroup: e.muscleGroup,
        equipment: e.equipment,
        category: e.category,
        mode: e.mode,
        release: release,
        primaryMuscles: e.primaryMuscles,
        secondaryMuscles: e.secondaryMuscles,
      );
    }
    final now = DateTime.now();
    return engine.startTemplateWorkout(
      sessionUuid: ids.newId(),
      name: name,
      rows: [
        for (var i = 0; i < rows.length; i++)
          PlanExerciseRecord(
            uuid: ids.newId(),
            exerciseUuid: rows[i].exercise.id,
            position: i,
            targetSets: rows[i].sets,
            targetRepsMin: rows[i].repsMin,
            targetRepsMax: rows[i].repsMax,
            targetDurationSeconds: rows[i].durationSeconds,
            restSeconds: rows[i].restSeconds,
            notes: rows[i].note,
          ),
      ],
      startedAtUtc: now.toUtc(),
      originalOffsetMinutes: now.timeZoneOffset.inMinutes,
    );
  }

  @override
  void addExercise(WorkoutSessionRecord session, ExerciseRecord definition) =>
      addExercises(session, [definition]);

  @override
  void addExercises(
    WorkoutSessionRecord session,
    List<ExerciseRecord> definitions,
  ) {
    // Validate everything before the first write so a bad pick adds nothing.
    final available = {for (final e in library.listExercises()) e.uuid};
    for (final definition in definitions) {
      if (definition.archivedAtMs != null ||
          !available.contains(definition.uuid)) {
        throw StateError('Exercise is no longer available');
      }
    }
    if (session.status != WorkoutStatus.inProgress &&
        session.status != WorkoutStatus.paused) {
      throw StateError('Workout is not editable');
    }
    // After the last position, not the count: a removed exercise leaves a gap.
    final base = session.exercises.isEmpty
        ? 0
        : session.exercises.map((e) => e.position).reduce(math.max) + 1;
    for (var i = 0; i < definitions.length; i++) {
      final definition = definitions[i];
      repository.addExercise(
        WorkoutExerciseRecord(
          uuid: ids.newId(),
          sessionUuid: session.uuid,
          definitionUuid: definition.uuid,
          nameSnapshot: definition.name,
          muscleSnapshot: definition.muscleGroup,
          equipmentSnapshot: definition.equipment,
          position: base + i,
          primaryMusclesSnapshot: definition.primaryMuscles,
          secondaryMusclesSnapshot: definition.secondaryMuscles,
        ),
      );
    }
  }

  @override
  void swapExercise(
    WorkoutSessionRecord session,
    WorkoutExerciseRecord current,
    CatalogExercise choice,
    int release,
  ) {
    if (session.activity != null ||
        (session.status != WorkoutStatus.inProgress &&
            session.status != WorkoutStatus.paused)) {
      throw StateError('Workout is not editable');
    }
    final subject = swapSubjectFor(
      definitionUuid: current.definitionUuid,
      local: library.listExercises(includeArchived: true),
    );
    if (subject == null || subject.mode != choice.mode) {
      throw StateError('This exercise cannot be swapped');
    }
    final definition = library.materializeCatalogExercise(
      id: choice.id,
      name: choice.name,
      muscleGroup: choice.muscleGroup,
      equipment: equipmentLabel(choice.equipment),
      category: categoryLabel(choice.category),
      mode: choice.mode,
      release: release,
      primaryMuscles: choice.primaryMuscles,
      secondaryMuscles: choice.secondaryMuscles,
    );
    repository.swapExercise(
      sessionUuid: session.uuid,
      oldExerciseUuid: current.uuid,
      expectedRevision: session.revision,
      replacement: WorkoutExerciseRecord(
        uuid: ids.newId(),
        sessionUuid: session.uuid,
        definitionUuid: definition.uuid,
        nameSnapshot: definition.name,
        muscleSnapshot: definition.muscleGroup,
        equipmentSnapshot: definition.equipment,
        position: current.position,
        primaryMusclesSnapshot: definition.primaryMuscles,
        secondaryMusclesSnapshot: definition.secondaryMuscles,
      ),
    );
  }

  @override
  List<ProgramSwap> programSwaps(WorkoutSessionRecord session) {
    final planUuid = session.planUuid;
    if (planUuid == null) return const [];
    final names = {
      for (final e in library.listExercises(includeArchived: true))
        e.uuid: e.name,
    };
    return programSwapsFor(
      session,
      library.getPlan(planUuid),
      nameOf: (uuid) => names[uuid] ?? '',
    );
  }

  @override
  int keepSwapsInProgram(
    WorkoutSessionRecord session,
    List<ProgramSwap> swaps,
  ) {
    final planUuid = session.planUuid;
    if (planUuid == null) return 0;
    try {
      final plan = library.getPlan(planUuid);
      if (plan == null) return 0;
      // Only swaps whose row is still as the session left it: a row the user
      // edited since the Finish sheet is not overwritten.
      final current = programSwapsFor(session, plan);
      final still = [
        for (final s in swaps)
          if (current.any(
            (c) =>
                c.planExerciseUuid == s.planExerciseUuid &&
                c.toDefinitionUuid == s.toDefinitionUuid,
          ))
            s,
      ];
      return applyProgramSwaps(library, plan, still);
    } catch (_) {
      return 0;
    }
  }

  @override
  void addPlannedSet(
    WorkoutSessionRecord session,
    WorkoutExerciseRecord exercise,
  ) {
    final matching = session.sets.where((s) => s.exerciseUuid == exercise.uuid);
    repository.saveSet(
      sessionUuid: session.uuid,
      expectedRevision: session.revision,
      set: WorkoutSetRecord(
        uuid: ids.newId(),
        exerciseUuid: exercise.uuid,
        position: matching.length,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.planned,
      ),
    );
  }

  @override
  void saveSet(
    WorkoutSessionRecord session,
    WorkoutSetRecord set, {
    int? restSeconds,
  }) {
    if (session.status != WorkoutStatus.inProgress &&
        session.status != WorkoutStatus.paused) {
      throw StateError('Workout is not editable');
    }
    repository.saveSet(
      sessionUuid: session.uuid,
      expectedRevision: session.revision,
      set: set,
      restSeconds: restSeconds,
    );
  }

  @override
  void removeSet(WorkoutSessionRecord session, WorkoutSetRecord set) {
    if (session.status != WorkoutStatus.inProgress &&
        session.status != WorkoutStatus.paused) {
      throw StateError('Workout is not editable');
    }
    repository.removeSet(
      sessionUuid: session.uuid,
      setUuid: set.uuid,
      expectedRevision: session.revision,
    );
  }

  @override
  void removeExercise(
    WorkoutSessionRecord session,
    WorkoutExerciseRecord exercise,
  ) {
    if (session.status != WorkoutStatus.inProgress &&
        session.status != WorkoutStatus.paused) {
      throw StateError('Workout is not editable');
    }
    repository.removeExercise(
      sessionUuid: session.uuid,
      exerciseUuid: exercise.uuid,
      expectedRevision: session.revision,
    );
  }

  @override
  void reorderExercises(
    WorkoutSessionRecord session,
    List<String> orderedExerciseUuids,
  ) {
    if (session.activity != null ||
        (session.status != WorkoutStatus.inProgress &&
            session.status != WorkoutStatus.paused)) {
      throw StateError('Workout is not editable');
    }
    repository.reorderExercises(
      sessionUuid: session.uuid,
      orderedExerciseUuids: orderedExerciseUuids,
      expectedRevision: session.revision,
    );
  }

  @override
  WorkoutSessionRecord pause(WorkoutSessionRecord session) =>
      engine.pauseWorkout(
        session.uuid,
        expectedRevision: session.revision,
        atUtc: clock().toUtc(),
      );

  @override
  WorkoutSessionRecord resume(WorkoutSessionRecord session) =>
      engine.resumeWorkout(
        session.uuid,
        expectedRevision: session.revision,
        atUtc: clock().toUtc(),
      );

  @override
  WorkoutSessionRecord finish(
    WorkoutSessionRecord session, {
    int? feel,
    String? note,
  }) => engine.finishWorkout(
    session.uuid,
    expectedRevision: session.revision,
    finishedAtUtc: DateTime.now().toUtc(),
    feel: feel,
    note: note,
  );

  @override
  WorkoutSessionRecord discard(WorkoutSessionRecord session) =>
      engine.discardWorkout(session.uuid, expectedRevision: session.revision);

  @override
  WorkoutRecoveryCheckpoint startRest(
    WorkoutSessionRecord session,
    WorkoutRecoveryCheckpoint checkpoint,
    int seconds,
  ) => engine.startRestTimer(
    session.uuid,
    expectedRevision: session.revision,
    expectedCheckpointSavedAtMs: checkpoint.savedAtMs,
    seconds: seconds,
  );

  @override
  WorkoutRecoveryCheckpoint clearRest(
    WorkoutSessionRecord session,
    WorkoutRecoveryCheckpoint checkpoint,
  ) => engine.clearRestTimer(
    session.uuid,
    expectedRevision: session.revision,
    expectedCheckpointSavedAtMs: checkpoint.savedAtMs,
  );
}

WorkoutSetRecord skippedSet(WorkoutSetRecord previous) => WorkoutSetRecord(
  uuid: previous.uuid,
  exerciseUuid: previous.exerciseUuid,
  position: previous.position,
  kind: previous.kind,
  status: WorkoutSetStatus.skipped,
);
