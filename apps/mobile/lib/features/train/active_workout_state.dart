import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ids/uuid_factory.dart';
import '../catalog/domain/catalog_models.dart';
import '../catalog/domain/exercise_choices.dart';
import '../catalog/domain/exercise_swap.dart';
import '../programs/data/objectbox_program_repository.dart';
import '../programs/domain/program_models.dart';
import '../programs/domain/program_repository.dart';
import '../programs/domain/program_schedule.dart';
import '../programs/domain/program_status.dart';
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
  /// effort of 1 to 10.
  WorkoutSessionRecord finishActivity(
    WorkoutSessionRecord session, {
    required DateTime finishedAtUtc,
    int? distanceMeters,
    int? effort,
  });
  WorkoutSessionRecord startPlan(String planUuid);

  /// Starts the workout scheduled for the current local date (read now, at
  /// the call), recording which program day it was for. [expectedPlanUuid] is
  /// the plan the screen showed; if today's plan differs (the day rolled over
  /// or the schedule changed) nothing starts and [ProgramDayChanged] is
  /// thrown. A rest day throws [StateError], and so does a program that is
  /// not active (only the active program schedules).
  ///
  /// With [missedDate] it starts that earlier day of the current week: the
  /// date is re-checked against the clock, the schedule and the finished
  /// sessions at the call, must still be missed with [expectedPlanUuid] as its
  /// plan, otherwise [ProgramDayChanged]. The session records that date.
  ///
  /// With [swapPlanUuid] (only valid without [missedDate], else
  /// [ArgumentError]) today must be a training day equal to
  /// [expectedPlanUuid], otherwise [ProgramDayChanged]; the session then
  /// starts that other workout of the program as today's session. A workout
  /// the program does not own throws [StateError].
  WorkoutSessionRecord startProgramDay(
    TrainingProgramRecord program, {
    required String? expectedPlanUuid,
    DateTime? missedDate,
    String? swapPlanUuid,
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
  WorkoutSessionRecord pause(WorkoutSessionRecord session);
  WorkoutSessionRecord resume(WorkoutSessionRecord session);
  WorkoutSessionRecord finish(WorkoutSessionRecord session);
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

/// Today's schedule changed between showing a program day and starting it.
class ProgramDayChanged extends StateError {
  ProgramDayChanged() : super('The program day changed');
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

  /// Re-read at every program-day start: the caller's record may be stale.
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
  }) => engine.finishActivity(
    session.uuid,
    expectedRevision: session.revision,
    finishedAtUtc: finishedAtUtc.toUtc(),
    distanceMeters: distanceMeters,
    effort: effort,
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
  WorkoutSessionRecord startProgramDay(
    TrainingProgramRecord program, {
    required String? expectedPlanUuid,
    DateTime? missedDate,
    String? swapPlanUuid,
  }) {
    if (swapPlanUuid != null && missedDate != null) {
      throw ArgumentError('A swap only replaces today\'s workout');
    }
    // The stored program decides, not the record the screen was built with.
    final stored = programs.getProgram(program.uuid);
    if (stored == null || stored.archivedAtMs != null || !stored.isActive) {
      throw StateError('Program is not active');
    }
    program = stored;
    final localNow = clock();
    final String planUuid;
    final DateTime day;
    if (missedDate == null) {
      final today = dayFor(program, localNow).planUuid;
      if (swapPlanUuid != null) {
        if (today == null || today != expectedPlanUuid) {
          throw ProgramDayChanged();
        }
        if (!programs
            .programPlans(program.uuid)
            .any((p) => p.uuid == swapPlanUuid)) {
          throw StateError('Workout is not part of this program');
        }
        planUuid = swapPlanUuid;
      } else {
        if (today != expectedPlanUuid) throw ProgramDayChanged();
        if (today == null) throw StateError('Today is a rest day');
        planUuid = today;
      }
      day = localNow;
    } else {
      final target = DateTime(
        missedDate.year,
        missedDate.month,
        missedDate.day,
      );
      final available = {
        for (final d in program.days)
          if (d.planUuid != null && library.getPlan(d.planUuid!) != null)
            d.planUuid!,
      };
      final row = programWeekStatus(
        program: program,
        localToday: localNow,
        sessions: repository.listProgramSessions(program.uuid),
        availablePlanUuids: available,
      ).where((r) => r.date == target).firstOrNull;
      if (row == null ||
          row.status != ProgramDayStatus.missed ||
          row.day.planUuid != expectedPlanUuid) {
        throw ProgramDayChanged();
      }
      planUuid = row.day.planUuid!;
      day = target;
    }
    return engine.startWorkout(
      sessionUuid: ids.newId(),
      planUuid: planUuid,
      programDay: (programUuid: program.uuid, localDate: localDateKey(day)),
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
  void addExercise(WorkoutSessionRecord session, ExerciseRecord definition) {
    if (definition.archivedAtMs != null ||
        !library.listExercises().any((e) => e.uuid == definition.uuid)) {
      throw StateError('Exercise is no longer available');
    }
    if (session.status != WorkoutStatus.inProgress &&
        session.status != WorkoutStatus.paused) {
      throw StateError('Workout is not editable');
    }
    repository.addExercise(
      WorkoutExerciseRecord(
        uuid: ids.newId(),
        sessionUuid: session.uuid,
        definitionUuid: definition.uuid,
        nameSnapshot: definition.name,
        muscleSnapshot: definition.muscleGroup,
        equipmentSnapshot: definition.equipment,
        // After the last position, not the count: a removed exercise leaves
        // a gap.
        position: session.exercises.isEmpty
            ? 0
            : session.exercises.map((e) => e.position).reduce(math.max) + 1,
        primaryMusclesSnapshot: definition.primaryMuscles,
        secondaryMusclesSnapshot: definition.secondaryMuscles,
      ),
    );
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
  WorkoutSessionRecord finish(WorkoutSessionRecord session) =>
      engine.finishWorkout(
        session.uuid,
        expectedRevision: session.revision,
        finishedAtUtc: DateTime.now().toUtc(),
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
