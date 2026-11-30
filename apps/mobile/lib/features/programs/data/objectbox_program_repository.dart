import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ids/uuid_factory.dart';
import '../../../core/storage/objectbox_store_provider.dart';
import '../../../objectbox.g.dart';
import '../../catalog/domain/catalog_models.dart';
import '../../workouts/data/objectbox_workout_library_repository.dart';
import '../../workouts/data/workout_entities.dart';
import '../../workouts/domain/workout_library_models.dart';
import '../domain/program_models.dart';
import '../domain/program_repository.dart';
import '../domain/program_routine.dart';
import 'objectbox_program_outbox.dart';

final programRepositoryProvider = Provider<ProgramRepository>((ref) {
  return ObjectBoxProgramRepository(ref.watch(objectBoxStoreProvider));
});

class ObjectBoxProgramRepository implements ProgramRepository {
  ObjectBoxProgramRepository(
    this._store, {
    UuidFactory? uuidFactory,
    ObjectBoxProgramOutbox? programOutbox,
    bool backup = true,
  }) : _ids = uuidFactory ?? SecureUuidFactory(),
       _outbox =
           programOutbox ?? (backup ? ObjectBoxProgramOutbox(_store) : null),
       _library = ObjectBoxWorkoutLibraryRepository(
         _store,
         uuidFactory: uuidFactory,
       ),
       _programs = _store.box<TrainingProgramEntity>(),
       _days = _store.box<ProgramDayEntity>(),
       _plans = _store.box<WorkoutPlanEntity>(),
       _items = _store.box<PlanExerciseEntity>();

  final Store _store;
  final UuidFactory _ids;
  final ObjectBoxWorkoutLibraryRepository _library;

  /// Null only for a store that predates program backup (migration tests).
  final ObjectBoxProgramOutbox? _outbox;
  final Box<TrainingProgramEntity> _programs;
  final Box<ProgramDayEntity> _days;
  final Box<WorkoutPlanEntity> _plans;
  final Box<PlanExerciseEntity> _items;

  /// Called after each import step: `exercises`, `plans`, `rows`, `program`,
  /// `days`. A throw rolls the whole import back.
  @visibleForTesting
  void Function(String step)? debugImportHook;

  TrainingProgramEntity? _byUuid(String uuid) {
    final query = _programs
        .query(TrainingProgramEntity_.uuid.equals(uuid))
        .build();
    try {
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  List<ProgramDayEntity> _daysOf(String programUuid) {
    final query = _days
        .query(ProgramDayEntity_.programUuid.equals(programUuid))
        .build();
    try {
      return query.find()..sort((a, b) => a.dayIndex.compareTo(b.dayIndex));
    } finally {
      query.close();
    }
  }

  bool _planExists(String planUuid) {
    final query = _plans
        .query(WorkoutPlanEntity_.uuid.equals(planUuid))
        .build();
    try {
      return query.count() > 0;
    } finally {
      query.close();
    }
  }

  List<PlanExerciseEntity> _itemsOf(String planUuid) {
    final query = _items
        .query(PlanExerciseEntity_.planUuid.equals(planUuid))
        .build();
    try {
      return query.find();
    } finally {
      query.close();
    }
  }

  List<WorkoutPlanEntity> _plansOf(String programUuid) {
    final query = _plans
        .query(WorkoutPlanEntity_.programUuid.equals(programUuid))
        .build();
    try {
      return query.find();
    } finally {
      query.close();
    }
  }

  TrainingProgramRecord _record(TrainingProgramEntity p) =>
      TrainingProgramRecord(
        uuid: p.uuid,
        name: p.name,
        description: p.description,
        sourceId: p.sourceId,
        sourceRelease: p.sourceRelease,
        isActive: p.isActive,
        updatedAtMs: p.updatedAtMs,
        archivedAtMs: p.archivedAtMs,
        routine: List.unmodifiable([
          for (final d in _daysOf(p.uuid))
            if (d.planUuid != null) d.planUuid!,
        ]),
      );

  int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;

  TrainingProgramEntity _live(String programUuid) {
    final program = _byUuid(programUuid);
    if (program == null || program.archivedAtMs != null) {
      throw StateError('Unknown or archived program');
    }
    return program;
  }

  @override
  TrainingProgramRecord importProgram({
    required String requestUuid,
    required CatalogProgram program,
    required Map<String, List<TemplateRowInput>> templateRows,
    required Map<String, String> templateNames,
    Map<String, String> templateDescriptions = const {},
    required int release,
    required bool makeActive,
    required DateTime localToday,
  }) {
    final label = program.name.trim();
    if (requestUuid.isEmpty ||
        label.isEmpty ||
        label.length > 100 ||
        program.workouts.isEmpty ||
        program.workouts.length > maxProgramWorkouts) {
      throw ArgumentError('Invalid program import');
    }
    final templateIds = <String>{...program.workouts}.toList();
    final items = <String, List<PlanExerciseRecord>>{};
    for (final id in templateIds) {
      final rows = templateRows[id];
      final name = templateNames[id]?.trim();
      if (rows == null ||
          rows.isEmpty ||
          rows.length > 100 ||
          name == null ||
          name.isEmpty ||
          name.length > 100) {
        throw ArgumentError('Program template is missing');
      }
      items[id] = _library.planItemsFromRows(rows);
    }
    return _store.runInTransaction(TxMode.write, () {
      final existing = _byUuid(requestUuid);
      if (existing != null) return _record(existing);
      for (final id in templateIds) {
        for (final row in templateRows[id]!) {
          _library.materializeInTransaction(row.exercise, release);
        }
      }
      debugImportHook?.call('exercises');
      final now = _now();
      final planUuids = {for (final id in templateIds) id: _ids.newId()};
      for (final id in templateIds) {
        _plans.put(
          WorkoutPlanEntity(
            uuid: planUuids[id]!,
            name: templateNames[id]!.trim(),
            description: _clip(templateDescriptions[id] ?? ''),
            createdAtMs: now,
            updatedAtMs: now,
            programUuid: requestUuid,
          ),
        );
      }
      debugImportHook?.call('plans');
      for (final id in templateIds) {
        for (final item in items[id]!) {
          _items.put(
            PlanExerciseEntity(
              uuid: item.uuid,
              planUuid: planUuids[id]!,
              exerciseUuid: item.exerciseUuid,
              position: item.position,
              targetSets: item.targetSets,
              targetRepsMin: item.targetRepsMin,
              targetRepsMax: item.targetRepsMax,
              targetDurationSeconds: item.targetDurationSeconds,
              restSeconds: item.restSeconds,
              notes: item.notes.trim(),
            ),
          );
        }
      }
      debugImportHook?.call('rows');
      final unique = _uniqueName(label);
      if (makeActive) _deactivateAll(now);
      final entity = TrainingProgramEntity(
        uuid: requestUuid,
        name: unique,
        description: program.description,
        sourceId: program.id,
        sourceRelease: release,
        firstDayWeekday: 1,
        routineVersion: 1,
        isActive: makeActive,
        activatedLocalDate: makeActive ? localDateKey(localToday) : null,
        createdAtMs: now,
        updatedAtMs: now,
      );
      _programs.put(entity);
      debugImportHook?.call('program');
      for (var i = 0; i < templateIds.length; i++) {
        _days.put(
          ProgramDayEntity(
            uuid: _ids.newId(),
            programUuid: requestUuid,
            dayIndex: i,
            planUuid: planUuids[templateIds[i]],
          ),
        );
      }
      debugImportHook?.call('days');
      _outbox?.enqueueInTransaction(requestUuid);
      debugImportHook?.call('outbox');
      return _record(entity);
    });
  }

  /// [label] made unique among live program names by adding " (n)".
  String _uniqueName(String label, {String? exceptUuid}) {
    final taken = {
      for (final p in _programs.getAll())
        if (p.archivedAtMs == null && p.uuid != exceptUuid)
          p.name.trim().toLowerCase(),
    };
    var unique = label;
    for (var n = 2; taken.contains(unique.toLowerCase()); n++) {
      final suffix = ' ($n)';
      final room = 100 - suffix.length;
      unique =
          '${label.length > room ? label.substring(0, room).trimRight() : label}$suffix';
    }
    return unique;
  }

  /// A source's name and description, checked before any write.
  ({String name, String description}) _sourceText(ProgramWorkoutSource s) {
    final (name, description) = switch (s) {
      DraftWorkoutSource() => (s.name, s.description),
      TemplateWorkoutSource() => (s.name, s.description),
      CopyWorkoutSource() => ('', ''),
    };
    return (name: name.trim(), description: _clip(description));
  }

  /// Validates a row and its exercise: it exists and the targets match its
  /// input mode (seconds for timed exercises, reps otherwise).
  void _checkRow(PlanExerciseRecord r) {
    r.validate();
    final definition = _store
        .box<ExerciseDefinitionEntity>()
        .query(ExerciseDefinitionEntity_.uuid.equals(r.exerciseUuid))
        .build();
    final ExerciseDefinitionEntity? found;
    try {
      found = definition.findFirst();
    } finally {
      definition.close();
    }
    if (found == null) {
      throw StateError('Workout refers to an unknown exercise');
    }
    final timed = found.inputMode == 'duration';
    if (timed && (r.targetRepsMin != null || r.targetRepsMax != null)) {
      throw ArgumentError('Timed exercise targets seconds, not reps');
    }
    if (!timed && r.targetDurationSeconds != null) {
      throw ArgumentError('Rep exercise targets reps, not seconds');
    }
  }

  /// True when [exerciseUuid] is a timed (duration) exercise.
  bool _isTimed(String exerciseUuid) {
    final q = _store
        .box<ExerciseDefinitionEntity>()
        .query(ExerciseDefinitionEntity_.uuid.equals(exerciseUuid))
        .build();
    try {
      return q.findFirst()?.inputMode == 'duration';
    } finally {
      q.close();
    }
  }

  /// Rows of [s] ready to write under a new plan. Runs inside the write
  /// transaction: template exercises are materialized, copies read the live
  /// source plan. Returns the plan name and description too.
  ({String name, String description, List<PlanExerciseRecord> items}) _resolve(
    ProgramWorkoutSource s,
  ) {
    switch (s) {
      case DraftWorkoutSource():
        final text = _sourceText(s);
        if (text.name.isEmpty ||
            text.name.length > 100 ||
            s.rows.length > 100) {
          throw ArgumentError('Invalid workout name or size');
        }
        final items = <PlanExerciseRecord>[];
        for (var i = 0; i < s.rows.length; i++) {
          final r = s.rows[i];
          _checkRow(r);
          items.add(
            PlanExerciseRecord(
              uuid: _ids.newId(),
              exerciseUuid: r.exerciseUuid,
              position: i,
              targetSets: r.targetSets,
              targetRepsMin: r.targetRepsMin,
              targetRepsMax: r.targetRepsMax,
              targetDurationSeconds: r.targetDurationSeconds,
              restSeconds: r.restSeconds,
              notes: r.notes.trim(),
            ),
          );
        }
        return (name: text.name, description: text.description, items: items);
      case TemplateWorkoutSource():
        final text = _sourceText(s);
        if (text.name.isEmpty ||
            text.name.length > 100 ||
            s.rows.isEmpty ||
            s.rows.length > 100) {
          throw ArgumentError('Invalid template workout');
        }
        final items = _library.planItemsFromRows(s.rows);
        for (final row in s.rows) {
          _library.materializeInTransaction(row.exercise, s.release);
        }
        return (name: text.name, description: text.description, items: items);
      case CopyWorkoutSource():
        final source = _library.getPlan(s.planUuid);
        if (source == null) throw ArgumentError('Workout to copy is missing');
        return (
          name: source.name,
          description: source.description,
          items: [
            for (final row in source.exercises)
              () {
                // Rows saved before timed sets carry rep targets on a timed
                // exercise: use the editor's 30 s default for them.
                final legacy =
                    row.targetDurationSeconds == null &&
                    _isTimed(row.exerciseUuid);
                final copy = PlanExerciseRecord(
                  uuid: _ids.newId(),
                  exerciseUuid: row.exerciseUuid,
                  position: row.position,
                  targetSets: row.targetSets,
                  targetRepsMin: legacy ? null : row.targetRepsMin,
                  targetRepsMax: legacy ? null : row.targetRepsMax,
                  targetDurationSeconds: legacy
                      ? 30
                      : row.targetDurationSeconds,
                  restSeconds: row.restSeconds,
                  notes: row.notes,
                );
                _checkRow(copy);
                return copy;
              }(),
          ],
        );
    }
  }

  void _putPlan(
    String uuid,
    String programUuid,
    String name,
    String text,
    int now,
  ) {
    _plans.put(
      WorkoutPlanEntity(
        uuid: uuid,
        name: name,
        description: text,
        createdAtMs: now,
        updatedAtMs: now,
        programUuid: programUuid,
      ),
    );
  }

  void _putItems(String planUuid, List<PlanExerciseRecord> items) {
    for (final item in items) {
      _items.put(
        PlanExerciseEntity(
          uuid: item.uuid,
          planUuid: planUuid,
          exerciseUuid: item.exerciseUuid,
          position: item.position,
          targetSets: item.targetSets,
          targetRepsMin: item.targetRepsMin,
          targetRepsMax: item.targetRepsMax,
          targetDurationSeconds: item.targetDurationSeconds,
          restSeconds: item.restSeconds,
          notes: item.notes.trim(),
        ),
      );
    }
  }

  @override
  TrainingProgramRecord createProgram({
    required String requestUuid,
    required String name,
    required String description,
    required List<ProgramWorkoutSource> workouts,
    required bool makeActive,
    required DateTime localToday,
  }) {
    final label = name.trim();
    if (requestUuid.isEmpty || label.isEmpty || label.length > 100) {
      throw ArgumentError('Invalid program');
    }
    if (workouts.length > maxProgramWorkouts) {
      throw const ProgramWorkoutLimit();
    }
    return _store.runInTransaction(TxMode.write, () {
      final existing = _byUuid(requestUuid);
      if (existing != null) return _record(existing);
      final resolved = [for (final w in workouts) _resolve(w)];
      debugImportHook?.call('exercises');
      final now = _now();
      final planUuids = [for (final _ in resolved) _ids.newId()];
      for (var i = 0; i < resolved.length; i++) {
        _putPlan(
          planUuids[i],
          requestUuid,
          resolved[i].name,
          resolved[i].description,
          now,
        );
      }
      debugImportHook?.call('plans');
      for (var i = 0; i < resolved.length; i++) {
        _putItems(planUuids[i], resolved[i].items);
      }
      debugImportHook?.call('rows');
      final unique = _uniqueName(label);
      if (makeActive) _deactivateAll(now);
      final entity = TrainingProgramEntity(
        uuid: requestUuid,
        name: unique,
        description: _clip(description),
        sourceId: customProgramSourceId,
        sourceRelease: 0,
        firstDayWeekday: 1,
        routineVersion: 1,
        isActive: makeActive,
        activatedLocalDate: makeActive ? localDateKey(localToday) : null,
        createdAtMs: now,
        updatedAtMs: now,
      );
      _programs.put(entity);
      debugImportHook?.call('program');
      for (var i = 0; i < planUuids.length; i++) {
        _days.put(
          ProgramDayEntity(
            uuid: _ids.newId(),
            programUuid: requestUuid,
            dayIndex: i,
            planUuid: planUuids[i],
          ),
        );
      }
      debugImportHook?.call('days');
      _outbox?.enqueueInTransaction(requestUuid);
      debugImportHook?.call('outbox');
      return _record(entity);
    });
  }

  @override
  TrainingProgramRecord saveRoutine({
    required String programUuid,
    required bool isNew,
    required String name,
    required String description,
    required List<RoutineWorkoutDraft> workouts,
    int? expectedUpdatedAtMs,
    required DateTime localToday,
  }) {
    final label = name.trim();
    if (programUuid.isEmpty || label.isEmpty || label.length > 100) {
      throw ArgumentError('Invalid program');
    }
    if (workouts.length > maxProgramWorkouts) {
      throw const ProgramWorkoutLimit();
    }
    if (workouts.map((w) => w.planUuid).toSet().length != workouts.length) {
      throw ArgumentError('A workout appears twice');
    }
    for (final w in workouts) {
      final n = w.name.trim();
      if (w.planUuid.isEmpty ||
          n.isEmpty ||
          n.length > 100 ||
          w.rows.isEmpty ||
          w.rows.length > 100) {
        throw ArgumentError('Invalid workout');
      }
    }
    return _store.runInTransaction(TxMode.write, () {
      final existing = _byUuid(programUuid);
      if (isNew && existing != null) return _record(existing);
      final now = _now();
      final TrainingProgramEntity program;
      if (isNew) {
        program = TrainingProgramEntity(
          uuid: programUuid,
          name: _uniqueName(label),
          description: _clip(description),
          sourceId: customProgramSourceId,
          sourceRelease: 0,
          firstDayWeekday: 1,
          routineVersion: 1,
          isActive: !_programs.getAll().any(
            (p) => p.isActive && p.archivedAtMs == null,
          ),
          activatedLocalDate: localDateKey(localToday),
          createdAtMs: now,
          updatedAtMs: now,
        );
      } else {
        program = _live(programUuid);
        if (expectedUpdatedAtMs != null &&
            expectedUpdatedAtMs != program.updatedAtMs) {
          throw const ProgramChanged();
        }
        program
          ..name = _uniqueName(label, exceptUuid: programUuid)
          ..description = _clip(description);
      }
      final owned = {for (final p in _plansOf(programUuid)) p.uuid: p};
      for (final draft in workouts) {
        final plan = owned[draft.planUuid];
        if (plan == null && _planExists(draft.planUuid)) {
          throw ArgumentError('Workout belongs to another program');
        }
        final entity =
            plan ??
            WorkoutPlanEntity(
              uuid: draft.planUuid,
              name: draft.name.trim(),
              createdAtMs: now,
              updatedAtMs: now,
              programUuid: programUuid,
            );
        entity
          ..name = draft.name.trim()
          ..description = _clip(draft.description)
          ..programUuid = programUuid
          ..archivedAtMs = null
          ..updatedAtMs = now;
        _plans.put(entity);
        final keep = <String>{};
        for (var i = 0; i < draft.rows.length; i++) {
          final r = draft.rows[i].withPosition(i);
          _checkRow(r);
          keep.add(r.uuid);
          final clash = _items
              .query(PlanExerciseEntity_.uuid.equals(r.uuid))
              .build();
          final PlanExerciseEntity? found;
          try {
            found = clash.findFirst();
          } finally {
            clash.close();
          }
          if (found != null && found.planUuid != draft.planUuid) {
            throw ArgumentError('Exercise row belongs to another workout');
          }
          final item =
              found ??
              PlanExerciseEntity(
                uuid: r.uuid,
                planUuid: draft.planUuid,
                exerciseUuid: r.exerciseUuid,
                position: i,
              );
          item
            ..exerciseUuid = r.exerciseUuid
            ..position = i
            ..targetSets = r.targetSets
            ..targetRepsMin = r.targetRepsMin
            ..targetRepsMax = r.targetRepsMax
            ..targetDurationSeconds = r.targetDurationSeconds
            ..restSeconds = r.restSeconds
            ..notes = r.notes.trim();
          _items.put(item);
        }
        _items.removeMany([
          for (final item in _itemsOf(draft.planUuid))
            if (!keep.contains(item.uuid)) item.id,
        ]);
      }
      final wanted = {for (final w in workouts) w.planUuid};
      for (final plan in owned.values) {
        if (!wanted.contains(plan.uuid) && plan.archivedAtMs == null) {
          plan.archivedAtMs = now;
          plan.updatedAtMs = now;
          _plans.put(plan);
        }
      }
      _days.removeMany([for (final d in _daysOf(programUuid)) d.id]);
      for (var i = 0; i < workouts.length; i++) {
        _days.put(
          ProgramDayEntity(
            uuid: _ids.newId(),
            programUuid: programUuid,
            dayIndex: i,
            planUuid: workouts[i].planUuid,
          ),
        );
      }
      program.updatedAtMs = now;
      _programs.put(program);
      _outbox?.enqueueInTransaction(programUuid);
      return _record(program);
    });
  }

  @override
  void updateDetails(
    String programUuid, {
    required String name,
    required String description,
  }) {
    final label = name.trim();
    if (label.isEmpty || label.length > 100) {
      throw ArgumentError('Invalid program name');
    }
    _store.runInTransaction(TxMode.write, () {
      final program = _live(programUuid);
      program.name = _uniqueName(label, exceptUuid: programUuid);
      program.description = _clip(description);
      program.updatedAtMs = _now();
      _programs.put(program);
      _outbox?.enqueueInTransaction(programUuid);
    });
  }

  @override
  String addWorkout(
    String programUuid,
    ProgramWorkoutSource source, {
    required String requestUuid,
  }) {
    return _store.runInTransaction(TxMode.write, () {
      final program = _live(programUuid);
      // A repeated request returns the workout it already made.
      if (_plansOf(programUuid).any((p) => p.uuid == requestUuid)) {
        return requestUuid;
      }
      final slots = _daysOf(programUuid);
      if (slots.length >= maxProgramWorkouts) {
        throw const ProgramWorkoutLimit();
      }
      final resolved = _resolve(source);
      final now = _now();
      _putPlan(
        requestUuid,
        programUuid,
        resolved.name,
        resolved.description,
        now,
      );
      _putItems(requestUuid, resolved.items);
      _days.put(
        ProgramDayEntity(
          uuid: _ids.newId(),
          programUuid: programUuid,
          dayIndex: slots.length,
          planUuid: requestUuid,
        ),
      );
      program.updatedAtMs = now;
      _programs.put(program);
      _outbox?.enqueueInTransaction(programUuid);
      return requestUuid;
    });
  }

  void _archivePlan(String programUuid, String planUuid, int now) {
    for (final plan in _plansOf(programUuid)) {
      if (plan.uuid == planUuid && plan.archivedAtMs == null) {
        plan.archivedAtMs = now;
        plan.updatedAtMs = now;
        _plans.put(plan);
      }
    }
  }

  @override
  void replaceWorkout(String programUuid, int position, String planUuid) {
    _store.runInTransaction(TxMode.write, () {
      final program = _live(programUuid);
      final slots = _daysOf(programUuid);
      if (position < 0 || position >= slots.length) {
        throw ArgumentError('Invalid position');
      }
      if (!_plansOf(programUuid)
          .any((p) => p.uuid == planUuid && p.archivedAtMs == null)) {
        throw ArgumentError('Workout does not belong to this program');
      }
      if (slots.any((d) => d.planUuid == planUuid)) {
        throw ArgumentError('Workout is already in the routine');
      }
      final now = _now();
      final slot = slots[position];
      final old = slot.planUuid;
      slot.planUuid = planUuid;
      _days.put(slot);
      if (old != null) _archivePlan(programUuid, old, now);
      program.updatedAtMs = now;
      _programs.put(program);
      _outbox?.enqueueInTransaction(programUuid);
    });
  }

  @override
  void moveWorkout(String programUuid, int from, int to) {
    _store.runInTransaction(TxMode.write, () {
      final program = _live(programUuid);
      final slots = _daysOf(programUuid);
      if (from < 0 || from >= slots.length || to < 0 || to >= slots.length) {
        throw ArgumentError('Invalid position');
      }
      if (from == to) return;
      slots.insert(to, slots.removeAt(from));
      for (var i = 0; i < slots.length; i++) {
        slots[i].dayIndex = i;
      }
      _days.putMany(slots);
      program.updatedAtMs = _now();
      _programs.put(program);
      _outbox?.enqueueInTransaction(programUuid);
    });
  }

  @override
  void removeWorkout(String programUuid, String planUuid) {
    _store.runInTransaction(TxMode.write, () {
      final program = _live(programUuid);
      final slots = _daysOf(programUuid);
      final slot = slots.where((d) => d.planUuid == planUuid).firstOrNull;
      if (slot == null) throw ArgumentError('Workout is not in the routine');
      slots.remove(slot);
      _days.remove(slot.id);
      for (var i = 0; i < slots.length; i++) {
        slots[i].dayIndex = i;
      }
      _days.putMany(slots);
      final now = _now();
      _archivePlan(programUuid, planUuid, now);
      program.updatedAtMs = now;
      _programs.put(program);
      _outbox?.enqueueInTransaction(programUuid);
    });
  }

  /// At most 1000 characters, never splitting a surrogate pair.
  String _clip(String text) {
    var cut = text.length > 1000 ? 1000 : text.length;
    if (cut < text.length &&
        cut > 0 &&
        (text.codeUnitAt(cut - 1) & 0xFC00) == 0xD800) {
      cut--;
    }
    return text.substring(0, cut).trim();
  }

  void _deactivateAll(int now, {String? except}) {
    for (final other in _programs.getAll()) {
      if (other.isActive && other.uuid != except) {
        other.isActive = false;
        other.updatedAtMs = now;
        _programs.put(other);
      }
    }
  }

  @override
  void setActive(String programUuid, bool active, DateTime localToday) {
    _store.runInTransaction(TxMode.write, () {
      final program = _live(programUuid);
      final now = _now();
      if (active) {
        _deactivateAll(now, except: programUuid);
        program.activatedLocalDate = localDateKey(localToday);
      }
      program.isActive = active;
      program.updatedAtMs = now;
      _programs.put(program);
    });
  }

  @override
  List<WorkoutPlanRecord> programPlans(String programUuid) {
    return _store.runInTransaction(TxMode.read, () {
      final live = {
        for (final p in _plansOf(programUuid))
          if (p.archivedAtMs == null) p.uuid: p,
      };
      // Only the routine's slots: a stray owned plan is not part of the
      // program (it never reaches Next, the builder or a kept-both copy).
      final ordered = [
        for (final d in _daysOf(programUuid)) ?live.remove(d.planUuid),
      ];
      return [for (final plan in ordered) ?_library.getPlan(plan.uuid)];
    });
  }

  @override
  void archiveProgram(String programUuid, int nowMs) {
    _store.runInTransaction(TxMode.write, () {
      final program = _byUuid(programUuid);
      if (program == null) throw StateError('Unknown program');
      if (program.archivedAtMs != null) return;
      for (final plan in _plansOf(programUuid)) {
        plan.archivedAtMs ??= nowMs;
        _plans.put(plan);
      }
      program
        ..archivedAtMs = nowMs
        ..isActive = false
        ..updatedAtMs = nowMs;
      _programs.put(program);
      _outbox?.enqueueInTransaction(programUuid);
    });
  }

  @override
  TrainingProgramRecord? getProgram(String programUuid) {
    return _store.runInTransaction(TxMode.read, () {
      final program = _byUuid(programUuid);
      return program == null ? null : _record(program);
    });
  }

  @override
  List<TrainingProgramRecord> listPrograms() {
    return _store.runInTransaction(TxMode.read, () {
      final list = _programs.getAll()
        ..removeWhere((p) => p.archivedAtMs != null)
        ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      return list.map(_record).toList(growable: false);
    });
  }

  @override
  Stream<List<TrainingProgramRecord>> watchPrograms() {
    return _programs
        .query()
        .watch(triggerImmediately: true)
        .map((_) => listPrograms());
  }

  @override
  TrainingProgramRecord? activeProgram() {
    return _store.runInTransaction(TxMode.read, () {
      for (final p in _programs.getAll()) {
        if (p.isActive && p.archivedAtMs == null) return _record(p);
      }
      return null;
    });
  }
}
