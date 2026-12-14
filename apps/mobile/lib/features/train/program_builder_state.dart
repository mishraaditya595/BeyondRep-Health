import '../../core/ids/uuid_factory.dart';
import '../programs/domain/program_models.dart';
import '../workouts/domain/exercise_measure.dart';
import '../workouts/domain/workout_library_models.dart';

/// One workout the builder holds: a program-owned plan and its rows.
class BuilderWorkout {
  const BuilderWorkout({
    required this.planUuid,
    required this.name,
    required this.description,
    required this.rows,
  });

  final String planUuid;
  final String name;
  final String description;
  final List<PlanExerciseRecord> rows;

  BuilderWorkout _with({String? name, List<PlanExerciseRecord>? rows}) =>
      BuilderWorkout(
        planUuid: planUuid,
        name: name ?? this.name,
        description: description,
        rows: rows ?? this.rows,
      );
}

/// The program the builder edits, as an immutable value. Every operation
/// returns a new draft; nothing is written until the page calls
/// `saveRoutine` with [toRoutine].
class ProgramBuilderDraft {
  ProgramBuilderDraft._(
    this._ids,
    this._baseline, {
    required this.name,
    required this.description,
    required this.workouts,
  });

  /// A new, empty program.
  factory ProgramBuilderDraft.blank({required UuidFactory ids}) =>
      ProgramBuilderDraft.loaded(
        ids: ids,
        name: '',
        description: '',
        workouts: const [],
      );

  /// An existing program; it is clean until something changes.
  factory ProgramBuilderDraft.loaded({
    required UuidFactory ids,
    required String name,
    required String description,
    required List<BuilderWorkout> workouts,
  }) {
    final list = List<BuilderWorkout>.unmodifiable(workouts);
    return ProgramBuilderDraft._(
      ids,
      _signature(name, description, list),
      name: name,
      description: description,
      workouts: list,
    );
  }

  final String name;
  final String description;
  final List<BuilderWorkout> workouts;
  final UuidFactory _ids;
  final String _baseline;

  bool get isDirty => _signature(name, description, workouts) != _baseline;

  static String _signature(
    String name,
    String description,
    List<BuilderWorkout> workouts,
  ) => [
    name.trim(),
    description.trim(),
    for (final w in workouts) ...[
      w.planUuid,
      w.name,
      for (final r in w.rows)
        [
          r.uuid,
          r.exerciseUuid,
          r.targetSets,
          r.targetRepsMin,
          r.targetRepsMax,
          r.targetDurationSeconds,
          r.restSeconds,
          r.notes,
        ].join('/'),
    ],
  ].join('|');

  ProgramBuilderDraft _copy({
    String? name,
    String? description,
    List<BuilderWorkout>? workouts,
  }) => ProgramBuilderDraft._(
    _ids,
    _baseline,
    name: name ?? this.name,
    description: description ?? this.description,
    workouts: List.unmodifiable(workouts ?? this.workouts),
  );

  ProgramBuilderDraft rename(String value) => _copy(name: value);

  ProgramBuilderDraft withDescription(String value) =>
      _copy(description: value);

  /// Appends an empty workout; does nothing at [maxProgramWorkouts].
  ProgramBuilderDraft addWorkout(String name) =>
      addWorkoutWithRows(name, '', []);

  /// Appends a workout with ready rows (a template or a saved workout).
  /// Rows get new UUIDs and positions.
  ProgramBuilderDraft addWorkoutWithRows(
    String name,
    String description,
    List<PlanExerciseRecord> rows,
  ) {
    if (workouts.length >= maxProgramWorkouts) return this;
    return _copy(
      workouts: [
        ...workouts,
        BuilderWorkout(
          planUuid: _ids.newId(),
          name: name,
          description: description,
          rows: _renewed(rows),
        ),
      ],
    );
  }

  List<PlanExerciseRecord> _renewed(List<PlanExerciseRecord> rows) => [
    for (var i = 0; i < rows.length; i++)
      PlanExerciseRecord(
        uuid: _ids.newId(),
        exerciseUuid: rows[i].exerciseUuid,
        position: i,
        targetSets: rows[i].targetSets,
        targetRepsMin: rows[i].targetRepsMin,
        targetRepsMax: rows[i].targetRepsMax,
        targetDurationSeconds: rows[i].targetDurationSeconds,
        restSeconds: rows[i].restSeconds,
        notes: rows[i].notes,
      ),
  ];

  ProgramBuilderDraft _setWorkout(
    int i,
    BuilderWorkout Function(BuilderWorkout) f,
  ) => _copy(
    workouts: [
      for (var k = 0; k < workouts.length; k++)
        k == i ? f(workouts[k]) : workouts[k],
    ],
  );

  ProgramBuilderDraft renameWorkout(int i, String value) =>
      _setWorkout(i, (w) => w._with(name: value));

  /// Inserts a copy named `<name> copy` after workout [i].
  ProgramBuilderDraft duplicateWorkout(int i) {
    if (workouts.length >= maxProgramWorkouts) return this;
    final source = workouts[i];
    final copy = BuilderWorkout(
      planUuid: _ids.newId(),
      name: '${source.name} copy',
      description: source.description,
      rows: _renewed(source.rows),
    );
    return _copy(workouts: [...workouts]..insert(i + 1, copy));
  }

  ProgramBuilderDraft removeWorkout(int i) =>
      _copy(workouts: [...workouts]..removeAt(i));

  /// Moves workout [from] so that it ends at index [to].
  ProgramBuilderDraft moveWorkout(int from, int to) {
    final list = [...workouts];
    list.insert(to, list.removeAt(from));
    return _copy(workouts: list);
  }

  /// Appends [exercises] with the usual targets: 3 x 8-12, 3 x 30 s for a
  /// timed exercise (loaded or not), or 3 sets for a distance exercise, which
  /// has no distance target; rest 90 s.
  ProgramBuilderDraft addExercises(int i, List<ExerciseRecord> exercises) =>
      _setWorkout(i, (w) {
        final rows = [...w.rows];
        for (final e in exercises) {
          final measure = measureForMode(e.inputMode);
          final reps = measure == ExerciseMeasure.reps;
          rows.add(
            PlanExerciseRecord(
              uuid: _ids.newId(),
              exerciseUuid: e.uuid,
              position: rows.length,
              targetSets: 3,
              targetRepsMin: reps ? 8 : null,
              targetRepsMax: reps ? 12 : null,
              targetDurationSeconds: measure == ExerciseMeasure.seconds
                  ? 30
                  : null,
              restSeconds: 90,
            ),
          );
        }
        return w._with(rows: rows);
      });

  ProgramBuilderDraft _setRow(
    int i,
    String rowUuid,
    PlanExerciseRecord Function(PlanExerciseRecord) f,
  ) => _setWorkout(
    i,
    (w) =>
        w._with(rows: [for (final r in w.rows) r.uuid == rowUuid ? f(r) : r]),
  );

  /// Replaces the targets of one row. Pass [durationSeconds] for a timed
  /// exercise and the rep range otherwise.
  ProgramBuilderDraft setTargets(
    int i,
    String rowUuid, {
    required int sets,
    int? repsMin,
    int? repsMax,
    int? durationSeconds,
    int? restSeconds,
  }) => _setRow(
    i,
    rowUuid,
    (r) => PlanExerciseRecord(
      uuid: r.uuid,
      exerciseUuid: r.exerciseUuid,
      position: r.position,
      targetSets: sets,
      targetRepsMin: repsMin,
      targetRepsMax: repsMax,
      targetDurationSeconds: durationSeconds,
      restSeconds: restSeconds,
      notes: r.notes,
    ),
  );

  ProgramBuilderDraft setNote(int i, String rowUuid, String note) => _setRow(
    i,
    rowUuid,
    (r) => PlanExerciseRecord(
      uuid: r.uuid,
      exerciseUuid: r.exerciseUuid,
      position: r.position,
      targetSets: r.targetSets,
      targetRepsMin: r.targetRepsMin,
      targetRepsMax: r.targetRepsMax,
      targetDurationSeconds: r.targetDurationSeconds,
      restSeconds: r.restSeconds,
      notes: note,
    ),
  );

  /// Another exercise in the same row; the targets stay.
  ProgramBuilderDraft swapExercise(
    int i,
    String rowUuid,
    ExerciseRecord definition,
  ) => _setRow(
    i,
    rowUuid,
    (r) => PlanExerciseRecord(
      uuid: r.uuid,
      exerciseUuid: definition.uuid,
      position: r.position,
      targetSets: r.targetSets,
      targetRepsMin: r.targetRepsMin,
      targetRepsMax: r.targetRepsMax,
      targetDurationSeconds: r.targetDurationSeconds,
      restSeconds: r.restSeconds,
      notes: r.notes,
    ),
  );

  ProgramBuilderDraft removeExercise(int i, String rowUuid) => _setWorkout(
    i,
    (w) => w._with(
      rows: _positioned([
        for (final r in w.rows)
          if (r.uuid != rowUuid) r,
      ]),
    ),
  );

  /// Moves row [from] so that it ends at index [to].
  ProgramBuilderDraft moveExercise(int i, int from, int to) =>
      _setWorkout(i, (w) {
        final rows = [...w.rows];
        rows.insert(to, rows.removeAt(from));
        return w._with(rows: _positioned(rows));
      });

  List<PlanExerciseRecord> _positioned(List<PlanExerciseRecord> rows) => [
    for (var k = 0; k < rows.length; k++) rows[k].withPosition(k),
  ];

  List<RoutineWorkoutDraft> toRoutine() => [
    for (final w in workouts)
      RoutineWorkoutDraft(
        planUuid: w.planUuid,
        name: w.name,
        description: w.description,
        rows: w.rows,
      ),
  ];
}
