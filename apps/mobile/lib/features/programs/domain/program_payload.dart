import 'dart:convert';

import '../../workouts/domain/exercise_measure.dart';
import 'program_models.dart';
import 'program_routine.dart';

/// Cloud program payload, schema version 2 (ADR-0019): an ordered routine.
/// The server authority is `northstar_private.validate_program_v2`; this codec
/// mirrors its shape. A v1 payload (seven weekday `days`) is still read and
/// converted, never written.
const programPayloadSchemaVersion = 2;

/// The server refuses a payload over 512 KiB, so the phone never saves one.
const programPayloadMaxBytes = 524288;

/// What the person sees when a save is refused for size.
const programTooBigMessage =
    'This program is too big to back up. Remove some notes or exercises.';

/// A program snapshot would pass [programPayloadMaxBytes]; the save is refused.
class ProgramTooLargeToBackUp implements Exception {
  const ProgramTooLargeToBackUp();

  @override
  String toString() => programTooBigMessage;
}

/// A payload whose only fault is an exercise `input_mode` this build does not
/// know but that is well formed (lowercase letters and underscores, other
/// than the retired `timed` and the unused `reps`): a later build's mode, so
/// the feed reports `newer_schema` and an update lifts the pause.
class NewerProgramInputMode extends FormatException {
  const NewerProgramInputMode() : super('Program uses a newer input mode');
}

final _wellFormedMode = RegExp(r'^[a-z_]{1,64}$');

/// Full exercise copy carried by every row, so a restore never depends on the
/// catalogue being present.
class ExerciseSnapshot {
  const ExerciseSnapshot({
    required this.exerciseId,
    required this.name,
    required this.muscleGroup,
    required this.equipment,
    required this.movementCategory,
    required this.inputMode,
    required this.primaryMuscles,
    required this.secondaryMuscles,
    required this.isBuiltIn,
  });

  final String exerciseId, name, muscleGroup, equipment, movementCategory;
  final String inputMode;
  final List<String> primaryMuscles, secondaryMuscles;
  final bool isBuiltIn;
}

class ProgramRowSnapshot {
  const ProgramRowSnapshot({
    required this.rowId,
    required this.position,
    required this.targetSets,
    required this.repsMin,
    required this.repsMax,
    required this.durationSeconds,
    required this.restSeconds,
    required this.notes,
    required this.exercise,
  });

  final String rowId;
  final int position, targetSets;
  final int? repsMin, repsMax, durationSeconds, restSeconds;
  final String notes;
  final ExerciseSnapshot exercise;
}

class ProgramWorkoutSnapshot {
  const ProgramWorkoutSnapshot({
    required this.workoutId,
    required this.name,
    required this.description,
    required this.rows,
  });

  final String workoutId, name, description;
  final List<ProgramRowSnapshot> rows;
}

class ProgramSnapshot {
  const ProgramSnapshot({
    required this.programId,
    required this.name,
    required this.description,
    required this.sourceId,
    required this.sourceRelease,
    required this.order,
    required this.workouts,
  });

  final String programId, name, description, sourceId;
  final int sourceRelease;

  /// Workout ids in routine order, each spelled exactly as in [workouts]
  /// (the wire form is lowercase).
  final List<String> order;
  final List<ProgramWorkoutSnapshot> workouts;
}

/// Builds the v2 payload. Every workout in [snapshot] is in `order`.
Map<String, Object?> encodeProgramPayload(ProgramSnapshot snapshot) => {
  'schema_version': programPayloadSchemaVersion,
  'program_id': snapshot.programId,
  'name': snapshot.name,
  'description': snapshot.description,
  'source_id': snapshot.sourceId,
  'source_release': snapshot.sourceRelease,
  'order': [for (final id in snapshot.order) id.toLowerCase()],
  'workouts': [
    for (final w in snapshot.workouts)
      {
        'workout_id': w.workoutId,
        'name': w.name,
        'description': w.description,
        'exercises': [
          for (final r in w.rows)
            {
              'row_id': r.rowId,
              'position': r.position,
              'target_sets': r.targetSets,
              'target_reps_min': r.repsMin,
              'target_reps_max': r.repsMax,
              'target_duration_seconds': r.durationSeconds,
              'rest_seconds': r.restSeconds,
              'notes': r.notes,
              'exercise': {
                'exercise_id': r.exercise.exerciseId,
                'name': r.exercise.name,
                'muscle_group': r.exercise.muscleGroup,
                'equipment': r.exercise.equipment,
                'movement_category': r.exercise.movementCategory,
                'input_mode': r.exercise.inputMode,
                'primary_muscles': r.exercise.primaryMuscles,
                'secondary_muscles': r.exercise.secondaryMuscles,
                'is_built_in': r.exercise.isBuiltIn,
              },
            },
        ],
      },
  ],
};

/// UTF-8 length of `jsonEncode(payload)` (compact JSON).
int programPayloadBytes(Map<String, Object?> payload) =>
    utf8.encode(jsonEncode(payload)).length;

/// UTF-8 length of the payload as Postgres renders `payload::text` (a space
/// after every `:` and `,`), which is what the server's 512 KiB cap measures.
/// The save check uses this so a program the phone accepts is never refused
/// by the server.
int programPayloadServerBytes(Object? payload) {
  var bytes = 0;
  void walk(Object? v) {
    if (v is Map) {
      bytes += 2; // { }
      var first = true;
      v.forEach((k, value) {
        if (!first) bytes += 2; // ", "
        first = false;
        bytes += utf8.encode(jsonEncode(k)).length + 2; // "key":
        walk(value);
      });
    } else if (v is List) {
      bytes += 2; // [ ]
      var first = true;
      for (final item in v) {
        if (!first) bytes += 2;
        first = false;
        walk(item);
      }
    } else {
      bytes += utf8.encode(jsonEncode(v)).length;
    }
  }

  walk(payload);
  return bytes;
}

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

Never _bad(String why) =>
    throw FormatException('Invalid program payload: $why');

Map<String, Object?> _object(Object? v, Set<String> keys, String where) {
  if (v is! Map) _bad('$where is not an object');
  final map = Map<String, Object?>.from(v);
  if (map.length != keys.length || !keys.every(map.containsKey)) {
    _bad('$where has missing or unsupported fields');
  }
  return map;
}

List<Object?> _list(Object? v, String where, {int? min, int? max, int? exact}) {
  if (v is! List) _bad('$where is not a list');
  if ((exact != null && v.length != exact) ||
      (min != null && v.length < min) ||
      (max != null && v.length > max)) {
    _bad('$where has a wrong length');
  }
  return v;
}

String _string(Object? v, String where, {int min = 0, required int max}) {
  if (v is! String || v.runes.length < min || v.runes.length > max) {
    _bad(where);
  }
  return v;
}

int _int(Object? v, String where, {required int min, required int max}) {
  if (v is! int || v < min || v > max) _bad(where);
  return v;
}

int? _nullableInt(
  Object? v,
  String where, {
  required int min,
  required int max,
}) => v == null ? null : _int(v, where, min: min, max: max);

String _id(Object? v, String where) {
  final s = _string(v, where, min: 1, max: 36);
  if (!_uuid.hasMatch(s)) _bad(where);
  return s;
}

List<String> _muscles(Object? v, String where) {
  final list = _list(v, where, max: 12);
  return [for (final m in list) _string(m, where, max: 64)];
}

/// Strict decode of a v2 payload, or of a v1 one converted to a routine.
/// Throws [FormatException] on any shape violation. `order` ids are matched
/// to `workouts` case-insensitively (ADR-0019 (b)) and returned in the
/// spelling `workouts` uses.
ProgramSnapshot decodeProgramPayload(Map<String, Object?> json) {
  final version = json['schema_version'];
  if (version != 1 && version != 2) _bad('unsupported schema version');
  final p = _object(json, {
    'schema_version',
    'program_id',
    'name',
    'description',
    'source_id',
    'source_release',
    if (version == 1) ...['first_day_weekday', 'days'] else 'order',
    'workouts',
  }, 'program');
  final workouts = <ProgramWorkoutSnapshot>[];
  final workoutIds = <String>{};
  final rowIds = <String>{};
  var newerMode = false;
  for (final raw in _list(
    p['workouts'],
    'workouts',
    min: 0,
    max: maxProgramWorkouts,
  )) {
    final w = _object(raw, const {
      'workout_id',
      'name',
      'description',
      'exercises',
    }, 'workout');
    final workoutId = _id(w['workout_id'], 'workout_id');
    if (!workoutIds.add(workoutId.toLowerCase())) _bad('duplicate workout id');
    final rows = <ProgramRowSnapshot>[];
    for (final rawRow in _list(w['exercises'], 'exercises', min: 1, max: 100)) {
      final r = _object(rawRow, const {
        'row_id',
        'position',
        'target_sets',
        'target_reps_min',
        'target_reps_max',
        'target_duration_seconds',
        'rest_seconds',
        'notes',
        'exercise',
      }, 'exercise row');
      final rowId = _id(r['row_id'], 'row_id');
      if (!rowIds.add(rowId.toLowerCase())) _bad('duplicate row id');
      var repsMin = _nullableInt(
        r['target_reps_min'],
        'target_reps_min',
        min: 1,
        max: 1000,
      );
      var repsMax = _nullableInt(
        r['target_reps_max'],
        'target_reps_max',
        min: 1,
        max: 1000,
      );
      var duration = _nullableInt(
        r['target_duration_seconds'],
        'target_duration_seconds',
        min: 1,
        max: 3600,
      );
      if (repsMin != null && repsMax != null && repsMax < repsMin) {
        _bad('reps maximum below minimum');
      }
      if (duration != null && (repsMin != null || repsMax != null)) {
        _bad('row has both reps and duration');
      }
      final x = _object(r['exercise'], const {
        'exercise_id',
        'name',
        'muscle_group',
        'equipment',
        'movement_category',
        'input_mode',
        'primary_muscles',
        'secondary_muscles',
        'is_built_in',
      }, 'exercise snapshot');
      final mode = x['input_mode'];
      if (!exerciseInputModes.contains(mode)) {
        if (mode is! String ||
            mode == 'timed' ||
            mode == 'reps' ||
            !_wellFormedMode.hasMatch(mode)) {
          _bad('input_mode');
        }
        // Decoding goes on, so a newer mode never hides another fault.
        newerMode = true;
      } else {
        // The server takes any targets on any mode; a row whose targets do
        // not fit its mode (checkTargetsFit) could not be saved here, so
        // those targets are dropped and the sets and rest kept.
        final measure = measureForMode(mode as String);
        if (measure != ExerciseMeasure.reps) repsMin = repsMax = null;
        if (measure != ExerciseMeasure.seconds) duration = null;
      }
      if (x['is_built_in'] is! bool) _bad('is_built_in');
      rows.add(
        ProgramRowSnapshot(
          rowId: rowId,
          position: _int(r['position'], 'position', min: 0, max: 10000),
          targetSets: _int(r['target_sets'], 'target_sets', min: 1, max: 30),
          repsMin: repsMin,
          repsMax: repsMax,
          durationSeconds: duration,
          restSeconds: _nullableInt(
            r['rest_seconds'],
            'rest_seconds',
            min: 0,
            max: 3600,
          ),
          notes: _string(r['notes'], 'notes', max: 1000),
          exercise: ExerciseSnapshot(
            exerciseId: _string(
              x['exercise_id'],
              'exercise_id',
              min: 1,
              max: 128,
            ),
            name: _string(x['name'], 'exercise name', min: 1, max: 100),
            muscleGroup: _string(x['muscle_group'], 'muscle_group', max: 64),
            equipment: _string(x['equipment'], 'equipment', max: 64),
            movementCategory: _string(
              x['movement_category'],
              'movement_category',
              max: 64,
            ),
            inputMode: mode,
            primaryMuscles: _muscles(x['primary_muscles'], 'primary_muscles'),
            secondaryMuscles: _muscles(
              x['secondary_muscles'],
              'secondary_muscles',
            ),
            isBuiltIn: x['is_built_in']! as bool,
          ),
        ),
      );
    }
    workouts.add(
      ProgramWorkoutSnapshot(
        workoutId: workoutId,
        name: _string(w['name'], 'workout name', min: 1, max: 100),
        description: _string(
          w['description'],
          'workout description',
          max: 1000,
        ),
        rows: rows,
      ),
    );
  }
  final spelling = {
    for (final w in workouts) w.workoutId.toLowerCase(): w.workoutId,
  };
  final List<String> order;
  if (version == 1) {
    _int(p['first_day_weekday'], 'first_day_weekday', min: 1, max: 7);
    final week = List<String?>.filled(7, null);
    final seen = <int>{};
    for (final raw in _list(p['days'], 'days', exact: 7)) {
      final d = _object(raw, const {'day_index', 'workout_id'}, 'day');
      final index = _int(d['day_index'], 'day_index', min: 0, max: 6);
      if (!seen.add(index)) _bad('duplicate day_index');
      final id = d['workout_id'];
      if (id != null) {
        final s = _id(id, 'day workout_id');
        final known = spelling[s.toLowerCase()];
        if (known == null) _bad('day names an unknown workout');
        week[index] = known;
      }
    }
    order = routineFromWeek(week, [for (final w in workouts) w.workoutId]);
  } else {
    final list = _list(p['order'], 'order', max: maxProgramWorkouts);
    final seen = <String>{};
    final spelled = <String>[];
    for (final raw in list) {
      final s = _id(raw, 'order id');
      final key = s.toLowerCase();
      if (!seen.add(key)) _bad('duplicate order id');
      final known = spelling[key];
      if (known == null) _bad('order names an unknown workout');
      spelled.add(known);
    }
    if (seen.length != spelling.length) _bad('order misses a workout');
    order = spelled;
  }
  final snapshot = ProgramSnapshot(
    programId: _id(p['program_id'], 'program_id'),
    name: _string(p['name'], 'name', min: 1, max: 100),
    description: _string(p['description'], 'description', max: 1000),
    sourceId: _string(p['source_id'], 'source_id', min: 1, max: 100),
    sourceRelease: _int(
      p['source_release'],
      'source_release',
      min: 0,
      max: 100000,
    ),
    order: order,
    workouts: workouts,
  );
  if (newerMode) throw const NewerProgramInputMode();
  return snapshot;
}
