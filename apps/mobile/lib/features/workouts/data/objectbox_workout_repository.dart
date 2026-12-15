import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/objectbox_store_provider.dart';
import '../../../core/units/load_units.dart';
import '../../../objectbox.g.dart';
import '../domain/exercise_measure.dart';
import '../domain/non_training.dart';
import '../domain/workout_models.dart';
import '../domain/workout_reflection.dart';
import '../domain/workout_repository.dart';
import '../domain/workout_status_codec.dart';
import 'activity_entity_mapper.dart';
import 'unfinished_workout_query.dart';
import 'objectbox_workout_outbox.dart';
import 'workout_entities.dart';

final workoutRepositoryProvider = Provider<WorkoutRepository>(
  (ref) => ObjectBoxWorkoutRepository(
    ref.watch(objectBoxStoreProvider),
    outbox: ref.watch(workoutOutboxProvider),
  ),
);

class ObjectBoxWorkoutRepository implements WorkoutRepository {
  ObjectBoxWorkoutRepository(this._store, {this.outbox})
    : _sessions = _store.box<WorkoutSessionEntity>(),
      _exercises = _store.box<WorkoutExerciseEntity>(),
      _sets = _store.box<WorkoutSetEntity>(),
      _definitions = _store.box<ExerciseDefinitionEntity>(),
      _checkpoints = _store.box<WorkoutSessionStateEntity>();

  final Store _store;
  final ObjectBoxWorkoutOutbox? outbox;
  final Box<WorkoutSessionEntity> _sessions;
  final Box<WorkoutExerciseEntity> _exercises;
  final Box<WorkoutSetEntity> _sets;
  final Box<ExerciseDefinitionEntity> _definitions;
  final Box<WorkoutSessionStateEntity> _checkpoints;

  T? _one<T>(Box<T> box, QueryStringProperty<T> property, String value) {
    final query = box.query(property.equals(value)).build();
    try {
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  List<T> _matching<T>(
    Box<T> box,
    QueryStringProperty<T> property,
    String value,
  ) {
    final query = box.query(property.equals(value)).build();
    try {
      return query.find();
    } finally {
      query.close();
    }
  }

  /// Whether [definitionUuid] names a stored non-training definition.
  bool _nonTraining(String? definitionUuid) {
    if (definitionUuid == null) return false;
    final d = _one(
      _definitions,
      ExerciseDefinitionEntity_.uuid,
      definitionUuid,
    );
    return d != null &&
        isNonTrainingDefinition(
          isBuiltIn: d.isBuiltIn,
          movementCategory: d.movementCategory,
        );
  }

  @override
  WorkoutSessionRecord createSession({
    required String uuid,
    required String name,
    DateTime? startedAtUtc,
    String? planUuid,
    int? originalOffsetMinutes,
  }) {
    if (uuid.isEmpty || name.trim().isEmpty || name.length > 160) {
      throw ArgumentError('Session requires UUID and valid name');
    }
    final localNow = DateTime.now();
    final at = (startedAtUtc ?? localNow).toUtc();
    final offset = originalOffsetMinutes ?? localNow.timeZoneOffset.inMinutes;
    if (offset < -840 || offset > 840) {
      throw ArgumentError.value(offset, 'originalOffsetMinutes');
    }
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    _store.runInTransaction(TxMode.write, () {
      final existing = _one(_sessions, WorkoutSessionEntity_.uuid, uuid);
      if (existing != null) {
        if (existing.deletedAtMs != null ||
            existing.name != name.trim() ||
            existing.planUuid != planUuid ||
            (startedAtUtc != null &&
                existing.startedAtMs != at.millisecondsSinceEpoch) ||
            (originalOffsetMinutes != null &&
                existing.originalOffsetMinutes != offset)) {
          throw StateError('Conflicting session UUID');
        }
        return; // Duplicate create command is idempotent.
      }
      // All call paths must honor a single unfinished workout. This older
      // primitive remains for tests; production starts use LiveWorkoutEngine.
      if (queryUnfinishedWorkoutSessions(_sessions).isNotEmpty) {
        throw StateError('Finish or discard the existing workout first');
      }
      _sessions.put(
        WorkoutSessionEntity(
          uuid: uuid,
          name: name.trim(),
          planUuid: planUuid,
          startedAtMs: at.millisecondsSinceEpoch,
          updatedAtMs: nowMs,
          originalOffsetMinutes: offset,
        ),
      );
      _checkpoints.put(
        WorkoutSessionStateEntity(sessionUuid: uuid, savedAtMs: nowMs),
      );
    });
    return getSession(uuid)!;
  }

  @override
  WorkoutSessionRecord? getSession(String uuid) {
    return _store.runInTransaction(TxMode.read, () {
      final s = _one(_sessions, WorkoutSessionEntity_.uuid, uuid);
      if (s == null || s.deletedAtMs != null) return null;
      final children = _matching(
        _exercises,
        WorkoutExerciseEntity_.sessionUuid,
        uuid,
      )..sort((a, b) => a.position.compareTo(b.position));
      final exercises = children
          .map(
            (e) => WorkoutExerciseRecord(
              uuid: e.uuid,
              sessionUuid: e.sessionUuid,
              definitionUuid: e.definitionUuid,
              nameSnapshot: e.nameSnapshot,
              muscleSnapshot: e.muscleSnapshot,
              equipmentSnapshot: e.equipmentSnapshot,
              position: e.position,
              primaryMusclesSnapshot: List.unmodifiable(
                e.primaryMusclesSnapshot,
              ),
              secondaryMusclesSnapshot: List.unmodifiable(
                e.secondaryMusclesSnapshot,
              ),
              restSeconds: e.restSeconds,
              swappedFromDefinitionUuid: e.swappedFromDefinitionUuid,
              planExerciseUuid: e.planExerciseUuid,
              addedSequence: e.id,
            ),
          )
          .toList(growable: false);
      final sets = <WorkoutSetRecord>[];
      for (final child in children) {
        final entries = _matching(
          _sets,
          WorkoutSetEntity_.exerciseUuid,
          child.uuid,
        )..sort((a, b) => a.position.compareTo(b.position));
        for (final entry in entries) {
          sets.add(
            WorkoutSetRecord(
              uuid: entry.uuid,
              exerciseUuid: entry.exerciseUuid,
              position: entry.position,
              kind: workoutSetKindFromStorage(entry.kind),
              status: workoutSetStatusFromStorage(entry.status),
              reps: entry.reps,
              durationSeconds: entry.durationSeconds,
              distanceMeters: entry.distanceMeters,
              loadGrams: entry.loadGrams,
              inputUnit: loadUnitFromStorage(entry.inputUnit),
              rpe: entry.rpe,
              drops: decodeSetDrops(entry.dropsText),
              completedAtUtc: entry.completedAtMs == null
                  ? null
                  : DateTime.fromMillisecondsSinceEpoch(
                      entry.completedAtMs!,
                      isUtc: true,
                    ),
            ),
          );
        }
      }
      return WorkoutSessionRecord(
        uuid: s.uuid,
        name: s.name,
        status: workoutStatusFromStorage(s.status),
        startedAtUtc: DateTime.fromMillisecondsSinceEpoch(
          s.startedAtMs,
          isUtc: true,
        ),
        originalOffsetMinutes: s.originalOffsetMinutes,
        revision: s.revision,
        planUuid: s.planUuid,
        completedAtUtc: s.completedAtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                s.completedAtMs!,
                isUtc: true,
              ),
        exercises: exercises,
        sets: sets,
        programUuid: s.programUuid,
        programDayLocalDate: s.programDayLocalDate,
        activity: activitySummaryOf(s),
        feel: s.feel == 0 ? null : s.feel,
        note: s.note.isEmpty ? null : s.note,
      );
    });
  }

  @override
  List<WorkoutSessionRecord> listProgramSessions(String programUuid) {
    // programUuid is not indexed: the session table is small and the scan
    // runs natively, so an index (a model change) is not worth it.
    final entities = _matching(
      _sessions,
      WorkoutSessionEntity_.programUuid,
      programUuid,
    );
    // Most recently completed first: the first entry decides what is Next.
    entities.sort(
      (a, b) => (b.completedAtMs ?? b.startedAtMs).compareTo(
        a.completedAtMs ?? a.startedAtMs,
      ),
    );
    return [
      for (final s in entities)
        if (s.deletedAtMs == null && s.status == WorkoutStatus.completed.name)
          WorkoutSessionRecord(
            uuid: s.uuid,
            name: s.name,
            status: WorkoutStatus.completed,
            startedAtUtc: DateTime.fromMillisecondsSinceEpoch(
              s.startedAtMs,
              isUtc: true,
            ),
            originalOffsetMinutes: s.originalOffsetMinutes,
            revision: s.revision,
            planUuid: s.planUuid,
            completedAtUtc: s.completedAtMs == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(
                    s.completedAtMs!,
                    isUtc: true,
                  ),
            programUuid: s.programUuid,
            programDayLocalDate: s.programDayLocalDate,
            activity: activitySummaryOf(s),
            feel: s.feel == 0 ? null : s.feel,
            note: s.note.isEmpty ? null : s.note,
          ),
    ];
  }

  @override
  void addExercise(WorkoutExerciseRecord exercise) {
    if (exercise.uuid.isEmpty ||
        exercise.nameSnapshot.trim().isEmpty ||
        exercise.position < 0) {
      throw ArgumentError('Invalid exercise');
    }
    _store.runInTransaction(TxMode.write, () {
      final session = _one(
        _sessions,
        WorkoutSessionEntity_.uuid,
        exercise.sessionUuid,
      );
      if (session == null || session.deletedAtMs != null) {
        throw StateError('Session does not exist or was deleted');
      }
      // A non-training exercise keeps no muscles in its snapshot, so nothing
      // derived from it can count it as training.
      final nonTraining = _nonTraining(exercise.definitionUuid);
      final muscle = nonTraining ? '' : exercise.muscleSnapshot;
      final primary = nonTraining
          ? const <String>[]
          : exercise.primaryMusclesSnapshot;
      final secondary = nonTraining
          ? const <String>[]
          : exercise.secondaryMusclesSnapshot;
      final previous = _one(
        _exercises,
        WorkoutExerciseEntity_.uuid,
        exercise.uuid,
      );
      if (previous != null) {
        if (previous.sessionUuid == exercise.sessionUuid &&
            previous.nameSnapshot == exercise.nameSnapshot.trim() &&
            previous.definitionUuid == exercise.definitionUuid &&
            previous.position == exercise.position &&
            previous.muscleSnapshot == muscle &&
            previous.equipmentSnapshot == exercise.equipmentSnapshot &&
            listEquals(previous.primaryMusclesSnapshot, primary) &&
            listEquals(previous.secondaryMusclesSnapshot, secondary)) {
          return; // Exact retransmission.
        }
        throw StateError('Conflicting exercise UUID');
      }
      if (session.status != WorkoutStatus.inProgress.name &&
          session.status != WorkoutStatus.paused.name) {
        throw StateError('No editable session');
      }
      if (_matching(
        _exercises,
        WorkoutExerciseEntity_.sessionUuid,
        exercise.sessionUuid,
      ).any((e) => e.position == exercise.position)) {
        throw StateError('Exercise position is already occupied');
      }
      final checkpoint = _one(
        _checkpoints,
        WorkoutSessionStateEntity_.sessionUuid,
        exercise.sessionUuid,
      );
      if (checkpoint == null) throw StateError('Missing checkpoint');
      _exercises.put(
        WorkoutExerciseEntity(
          uuid: exercise.uuid,
          sessionUuid: exercise.sessionUuid,
          definitionUuid: exercise.definitionUuid,
          nameSnapshot: exercise.nameSnapshot.trim(),
          muscleSnapshot: muscle,
          equipmentSnapshot: exercise.equipmentSnapshot,
          position: exercise.position,
          primaryMusclesSnapshot: List.of(primary),
          secondaryMusclesSnapshot: List.of(secondary),
          restSeconds: exercise.restSeconds,
          swappedFromDefinitionUuid: exercise.swappedFromDefinitionUuid,
          planExerciseUuid: exercise.planExerciseUuid,
        ),
      );
      _touch(session);
      checkpoint.checkpointRevision = session.revision;
      checkpoint.savedAtMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      _checkpoints.put(checkpoint);
    });
  }

  @override
  void saveSet({
    required String sessionUuid,
    required WorkoutSetRecord set,
    required int expectedRevision,
    int? restSeconds,
  }) {
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    if (restSeconds != null && (restSeconds < 0 || restSeconds > 1800)) {
      throw ArgumentError.value(restSeconds, 'restSeconds');
    }
    set.validate();
    _store.runInTransaction(TxMode.write, () {
      final session = _one(_sessions, WorkoutSessionEntity_.uuid, sessionUuid);
      if (session == null || session.deletedAtMs != null) {
        throw StateError('Session does not exist or was deleted');
      }
      final exercise = _one(
        _exercises,
        WorkoutExerciseEntity_.uuid,
        set.exerciseUuid,
      );
      if (exercise == null || exercise.sessionUuid != sessionUuid) {
        throw StateError('Set exercise does not belong to session');
      }
      final definitionUuid = exercise.definitionUuid;
      final definition = definitionUuid == null
          ? null
          : _one(_definitions, ExerciseDefinitionEntity_.uuid, definitionUuid);
      // Non-training sets are always warm-up sets with no load or effort,
      // normalised before the exact-retry comparison below.
      if (definition != null &&
          isNonTrainingDefinition(
            isBuiltIn: definition.isBuiltIn,
            movementCategory: definition.movementCategory,
          )) {
        set = asNonTrainingSet(set);
      }
      if (definition != null) {
        switch (measureForMode(definition.inputMode)) {
          case ExerciseMeasure.reps
              when set.durationSeconds != null || set.distanceMeters != null:
            throw ArgumentError('Rep exercise takes reps only');
          case ExerciseMeasure.seconds
              when set.reps != null || set.distanceMeters != null:
            throw ArgumentError('Timed exercise takes seconds only');
          case ExerciseMeasure.metres when set.reps != null:
            throw ArgumentError('Distance exercise takes metres, not reps');
          default:
        }
      }
      final requiresLoad = definition == null
          ? set.reps != null &&
                exerciseRequiresExternalLoad(
                  inputMode: 'reps_load',
                  equipment: exercise.equipmentSnapshot,
                )
          : exerciseRequiresExternalLoad(
              inputMode: definition.inputMode,
              equipment: definition.equipment,
            );
      if (requiresLoad &&
          set.status == WorkoutSetStatus.completed &&
          set.reps != null &&
          (set.loadGrams == null || set.loadGrams! <= 0)) {
        throw ArgumentError(
          'Weighted exercise requires a positive recorded load',
        );
      }
      final prior = _one(_sets, WorkoutSetEntity_.uuid, set.uuid);
      if (prior != null && prior.exerciseUuid != set.exerciseUuid) {
        throw StateError('Set UUID already belongs to another exercise');
      }
      final same =
          prior != null &&
          prior.position == set.position &&
          prior.kind == set.kind.name &&
          prior.status == set.status.name &&
          prior.reps == set.reps &&
          prior.durationSeconds == set.durationSeconds &&
          prior.distanceMeters == set.distanceMeters &&
          prior.loadGrams == set.loadGrams &&
          prior.inputUnit == set.inputUnit.name &&
          prior.rpe == set.rpe &&
          prior.dropsText == encodeSetDrops(set.drops) &&
          prior.completedAtMs ==
              set.completedAtUtc?.toUtc().millisecondsSinceEpoch;
      if (same) return; // Exact retry after a committed save.
      if (session.status != WorkoutStatus.inProgress.name &&
          session.status != WorkoutStatus.paused.name) {
        throw StateError('No editable session');
      }
      if (session.revision != expectedRevision) {
        throw WorkoutRevisionConflict(expectedRevision, session.revision);
      }
      if (_matching(
        _sets,
        WorkoutSetEntity_.exerciseUuid,
        set.exerciseUuid,
      ).any((e) => e.position == set.position && e.uuid != set.uuid)) {
        throw StateError('Set position is already occupied');
      }
      _sets.put(
        WorkoutSetEntity(
          id: prior?.id ?? 0,
          uuid: set.uuid,
          exerciseUuid: set.exerciseUuid,
          position: set.position,
          kind: set.kind.name,
          status: set.status.name,
          reps: set.reps,
          durationSeconds: set.durationSeconds,
          distanceMeters: set.distanceMeters,
          loadGrams: set.loadGrams,
          inputUnit: set.inputUnit.name,
          rpe: set.rpe,
          dropsText: encodeSetDrops(set.drops),
          completedAtMs: set.completedAtUtc?.toUtc().millisecondsSinceEpoch,
          updatedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
        ),
      );
      _touch(session);
      // If the checkpoint is missing, this late guard throws after writes:
      // ObjectBox must roll back the set AND session revision together.
      final checkpoint = _one(
        _checkpoints,
        WorkoutSessionStateEntity_.sessionUuid,
        sessionUuid,
      );
      if (checkpoint == null) throw StateError('Missing checkpoint');
      checkpoint.selectedExerciseUuid = set.exerciseUuid;
      checkpoint.selectedSetUuid = set.uuid;
      checkpoint.checkpointRevision = session.revision;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      if (set.status == WorkoutSetStatus.completed &&
          restSeconds != null &&
          restSeconds > 0 &&
          session.status == WorkoutStatus.inProgress.name) {
        checkpoint.restState = 'running';
        checkpoint.restDeadlineUtcMs = now + restSeconds * 1000;
        checkpoint.restRemainingMsWhenPaused = null;
      }
      checkpoint.savedAtMs = now > checkpoint.savedAtMs
          ? now
          : checkpoint.savedAtMs + 1;
      _checkpoints.put(checkpoint);
    });
  }

  @override
  WorkoutSessionRecord updateWorkoutReflection({
    required String sessionUuid,
    required int expectedRevision,
    int? feel,
    int? effort,
    String? note,
  }) {
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    final checkedFeel = checkFeel(feel);
    final checkedEffort = checkFeel(effort);
    final checkedNote = normalizeWorkoutNote(note) ?? '';
    _store.runInTransaction(TxMode.write, () {
      final s = _one(_sessions, WorkoutSessionEntity_.uuid, sessionUuid);
      if (s == null ||
          s.deletedAtMs != null ||
          s.status != WorkoutStatus.completed.name) {
        throw StateError('Only a completed workout can be rated');
      }
      final isActivity = s.activityKind != null;
      if (isActivity && checkedFeel != null) {
        throw ArgumentError('An activity is rated with its effort');
      }
      if (!isActivity && checkedEffort != null) {
        throw ArgumentError('Only an activity has an effort');
      }
      if (s.revision != expectedRevision) {
        throw WorkoutRevisionConflict(expectedRevision, s.revision);
      }
      final unchanged =
          s.note == checkedNote &&
          (isActivity
              ? s.activityEffort == checkedEffort
              : s.feel == (checkedFeel ?? 0));
      if (unchanged) return;
      if (isActivity) {
        s.activityEffort = checkedEffort;
      } else {
        s.feel = checkedFeel ?? 0;
      }
      s.note = checkedNote;
      // The revision moves for sync, but updatedAtMs does not: the Health
      // export versions on it, and no rating value is exported to Health.
      s.revision += 1;
      _sessions.put(s);
      outbox?.enqueueCompletedInTransaction(sessionUuid, requireValid: true);
    });
    return getSession(sessionUuid)!;
  }

  @override
  void finishSession(
    String uuid, {
    required int expectedRevision,
    required DateTime finishedAtUtc,
  }) {
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    _store.runInTransaction(TxMode.write, () {
      final session = _one(_sessions, WorkoutSessionEntity_.uuid, uuid);
      if (session == null || session.deletedAtMs != null) {
        throw StateError('Session does not exist or was deleted');
      }
      // This deprecated entry point must never bypass the same
      // optimistic-concurrency contract enforced by LiveWorkoutEngine.
      if (session.revision != expectedRevision) {
        throw WorkoutRevisionConflict(expectedRevision, session.revision);
      }
      if (session.status != WorkoutStatus.inProgress.name &&
          session.status != WorkoutStatus.paused.name) {
        throw StateError('Session is not active');
      }
      final endMs = finishedAtUtc.toUtc().millisecondsSinceEpoch;
      if (endMs < session.startedAtMs) {
        throw ArgumentError('End before start');
      }
      final checkpoint = _one(
        _checkpoints,
        WorkoutSessionStateEntity_.sessionUuid,
        uuid,
      );
      if (checkpoint == null ||
          checkpoint.checkpointRevision != session.revision) {
        throw StateError('Missing or outdated checkpoint');
      }
      session.status = WorkoutStatus.completed.name;
      session.completedAtMs = endMs;
      _touch(session);
      _checkpoints.remove(checkpoint.id);
      outbox?.enqueueCompletedInTransaction(uuid);
    });
  }

  @override
  void removeSet({
    required String sessionUuid,
    required String setUuid,
    required int expectedRevision,
  }) {
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    _store.runInTransaction(TxMode.write, () {
      final session = _one(_sessions, WorkoutSessionEntity_.uuid, sessionUuid);
      if (session == null || session.deletedAtMs != null) {
        throw StateError('Session does not exist or was deleted');
      }
      final prior = _one(_sets, WorkoutSetEntity_.uuid, setUuid);
      if (prior == null) return; // Exact retry after a committed removal.
      final exercise = _one(
        _exercises,
        WorkoutExerciseEntity_.uuid,
        prior.exerciseUuid,
      );
      if (exercise == null || exercise.sessionUuid != sessionUuid) {
        throw StateError('Set does not belong to session');
      }
      if (session.status != WorkoutStatus.inProgress.name &&
          session.status != WorkoutStatus.paused.name) {
        throw StateError('No editable session');
      }
      if (session.revision != expectedRevision) {
        throw WorkoutRevisionConflict(expectedRevision, session.revision);
      }
      _sets.remove(prior.id);
      final siblings = _matching(
        _sets,
        WorkoutSetEntity_.exerciseUuid,
        prior.exerciseUuid,
      )..sort((a, b) => a.position.compareTo(b.position));
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      for (var i = 0; i < siblings.length; i++) {
        if (siblings[i].position == i) continue;
        siblings[i].position = i;
        siblings[i].updatedAtMs = now;
        _sets.put(siblings[i]);
      }
      _touch(session);
      final checkpoint = _one(
        _checkpoints,
        WorkoutSessionStateEntity_.sessionUuid,
        sessionUuid,
      );
      if (checkpoint == null) throw StateError('Missing checkpoint');
      if (checkpoint.selectedSetUuid == setUuid) {
        checkpoint.selectedSetUuid = null;
      }
      checkpoint.checkpointRevision = session.revision;
      checkpoint.savedAtMs = now > checkpoint.savedAtMs
          ? now
          : checkpoint.savedAtMs + 1;
      _checkpoints.put(checkpoint);
    });
  }

  @override
  void removeExercise({
    required String sessionUuid,
    required String exerciseUuid,
    required int expectedRevision,
  }) {
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    _store.runInTransaction(TxMode.write, () {
      final session = _one(_sessions, WorkoutSessionEntity_.uuid, sessionUuid);
      if (session == null || session.deletedAtMs != null) {
        throw StateError('Session does not exist or was deleted');
      }
      final exercise = _one(
        _exercises,
        WorkoutExerciseEntity_.uuid,
        exerciseUuid,
      );
      if (exercise == null || exercise.sessionUuid != sessionUuid) {
        throw StateError('Exercise does not belong to session');
      }
      if (session.status != WorkoutStatus.inProgress.name &&
          session.status != WorkoutStatus.paused.name) {
        throw StateError('No editable session');
      }
      if (session.revision != expectedRevision) {
        throw WorkoutRevisionConflict(expectedRevision, session.revision);
      }
      final sets = _matching(
        _sets,
        WorkoutSetEntity_.exerciseUuid,
        exerciseUuid,
      );
      final removedSetUuids = {for (final set in sets) set.uuid};
      _sets.removeMany([for (final set in sets) set.id]);
      _exercises.remove(exercise.id);
      _touch(session);
      final checkpoint = _one(
        _checkpoints,
        WorkoutSessionStateEntity_.sessionUuid,
        sessionUuid,
      );
      if (checkpoint == null) throw StateError('Missing checkpoint');
      if (removedSetUuids.contains(checkpoint.selectedSetUuid)) {
        checkpoint.selectedSetUuid = null;
      }
      if (checkpoint.selectedExerciseUuid == exerciseUuid) {
        checkpoint.selectedExerciseUuid = null;
      }
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      checkpoint.checkpointRevision = session.revision;
      checkpoint.savedAtMs = now > checkpoint.savedAtMs
          ? now
          : checkpoint.savedAtMs + 1;
      _checkpoints.put(checkpoint);
    });
  }

  @override
  void reorderExercises({
    required String sessionUuid,
    required List<String> orderedExerciseUuids,
    required int expectedRevision,
  }) {
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    _store.runInTransaction(TxMode.write, () {
      final session = _one(_sessions, WorkoutSessionEntity_.uuid, sessionUuid);
      if (session == null || session.deletedAtMs != null) {
        throw StateError('Session does not exist or was deleted');
      }
      final exercises = _matching(
        _exercises,
        WorkoutExerciseEntity_.sessionUuid,
        sessionUuid,
      )..sort((a, b) => a.position.compareTo(b.position));
      final byUuid = {for (final e in exercises) e.uuid: e};
      if (orderedExerciseUuids.length != exercises.length ||
          orderedExerciseUuids.toSet().length != exercises.length ||
          !orderedExerciseUuids.every(byUuid.containsKey)) {
        throw StateError('Order does not match the session exercises');
      }
      var unchanged = true;
      for (var i = 0; i < exercises.length; i++) {
        if (exercises[i].uuid != orderedExerciseUuids[i]) unchanged = false;
      }
      if (unchanged) return; // Exact retry or no change.
      if (session.status != WorkoutStatus.inProgress.name &&
          session.status != WorkoutStatus.paused.name) {
        throw StateError('No editable session');
      }
      if (session.revision != expectedRevision) {
        throw WorkoutRevisionConflict(expectedRevision, session.revision);
      }
      for (var i = 0; i < orderedExerciseUuids.length; i++) {
        final exercise = byUuid[orderedExerciseUuids[i]]!;
        if (exercise.position == i) continue;
        exercise.position = i;
        _exercises.put(exercise);
      }
      _touch(session);
      final checkpoint = _one(
        _checkpoints,
        WorkoutSessionStateEntity_.sessionUuid,
        sessionUuid,
      );
      if (checkpoint == null) throw StateError('Missing checkpoint');
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      checkpoint.checkpointRevision = session.revision;
      checkpoint.savedAtMs = now > checkpoint.savedAtMs
          ? now
          : checkpoint.savedAtMs + 1;
      _checkpoints.put(checkpoint);
    });
  }

  @override
  void swapExercise({
    required String sessionUuid,
    required String oldExerciseUuid,
    required WorkoutExerciseRecord replacement,
    required int expectedRevision,
  }) {
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    if (replacement.uuid.isEmpty ||
        replacement.nameSnapshot.trim().isEmpty ||
        replacement.sessionUuid != sessionUuid) {
      throw ArgumentError('Invalid exercise');
    }
    _store.runInTransaction(TxMode.write, () {
      final session = _one(_sessions, WorkoutSessionEntity_.uuid, sessionUuid);
      if (session == null || session.deletedAtMs != null) {
        throw StateError('Session does not exist or was deleted');
      }
      final existing = _one(
        _exercises,
        WorkoutExerciseEntity_.uuid,
        replacement.uuid,
      );
      if (existing != null) {
        if (existing.sessionUuid == sessionUuid &&
            existing.definitionUuid == replacement.definitionUuid) {
          // The caller mints a fresh replacement uuid per swap, so uuid plus
          // definition identify a retry of a committed swap.
          return;
        }
        throw StateError('Replacement UUID already in use');
      }
      final old = _one(
        _exercises,
        WorkoutExerciseEntity_.uuid,
        oldExerciseUuid,
      );
      if (old == null || old.sessionUuid != sessionUuid) {
        throw StateError('Exercise does not belong to session');
      }
      final nonTraining = _nonTraining(replacement.definitionUuid);
      if (_nonTraining(old.definitionUuid) != nonTraining) {
        throw StateError('A swap keeps training and non-training apart');
      }
      if (session.status != WorkoutStatus.inProgress.name &&
          session.status != WorkoutStatus.paused.name) {
        throw StateError('No editable session');
      }
      if (session.revision != expectedRevision) {
        throw WorkoutRevisionConflict(expectedRevision, session.revision);
      }
      final checkpoint = _one(
        _checkpoints,
        WorkoutSessionStateEntity_.sessionUuid,
        sessionUuid,
      );
      if (checkpoint == null) throw StateError('Missing checkpoint');

      final oldSets = _matching(
        _sets,
        WorkoutSetEntity_.exerciseUuid,
        oldExerciseUuid,
      )..sort((a, b) => a.position.compareTo(b.position));
      final keep = [
        for (final e in oldSets)
          if (e.status == WorkoutSetStatus.completed.name) e,
      ];
      final move = [
        for (final e in oldSets)
          if (e.status != WorkoutSetStatus.completed.name) e,
      ];
      final replaceOld = keep.isEmpty;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;

      final original = old.swappedFromDefinitionUuid ?? old.definitionUuid;
      final newPosition = replaceOld ? old.position : old.position + 1;
      if (replaceOld) {
        _exercises.remove(old.id);
      } else {
        for (final e in _matching(
          _exercises,
          WorkoutExerciseEntity_.sessionUuid,
          sessionUuid,
        )) {
          if (e.position > old.position) {
            e.position += 1;
            _exercises.put(e);
          }
        }
      }
      _exercises.put(
        WorkoutExerciseEntity(
          uuid: replacement.uuid,
          sessionUuid: sessionUuid,
          definitionUuid: replacement.definitionUuid,
          nameSnapshot: replacement.nameSnapshot.trim(),
          muscleSnapshot: nonTraining ? '' : replacement.muscleSnapshot,
          equipmentSnapshot: replacement.equipmentSnapshot,
          position: newPosition,
          primaryMusclesSnapshot: nonTraining
              ? []
              : List.of(replacement.primaryMusclesSnapshot),
          secondaryMusclesSnapshot: nonTraining
              ? []
              : List.of(replacement.secondaryMusclesSnapshot),
          restSeconds: replacement.restSeconds ?? old.restSeconds,
          swappedFromDefinitionUuid: original == replacement.definitionUuid
              ? null
              : original,
          planExerciseUuid: old.planExerciseUuid,
        ),
      );
      for (var i = 0; i < move.length; i++) {
        move[i].exerciseUuid = replacement.uuid;
        move[i].position = i;
        move[i].updatedAtMs = now;
        _sets.put(move[i]);
      }
      for (var i = 0; i < keep.length; i++) {
        if (keep[i].position == i) continue;
        keep[i].position = i;
        keep[i].updatedAtMs = now;
        _sets.put(keep[i]);
      }
      _touch(session);
      if (checkpoint.selectedExerciseUuid == oldExerciseUuid) {
        checkpoint.selectedExerciseUuid = replacement.uuid;
      }
      final selectedSet = checkpoint.selectedSetUuid;
      if (selectedSet != null &&
          oldSets.any((e) => e.uuid == selectedSet) &&
          !move.any((e) => e.uuid == selectedSet)) {
        checkpoint.selectedSetUuid = null;
      }
      checkpoint.checkpointRevision = session.revision;
      checkpoint.savedAtMs = now > checkpoint.savedAtMs
          ? now
          : checkpoint.savedAtMs + 1;
      _checkpoints.put(checkpoint);
    });
  }

  void _touch(WorkoutSessionEntity session) {
    session.revision += 1;
    session.updatedAtMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    _sessions.put(session);
  }
}
