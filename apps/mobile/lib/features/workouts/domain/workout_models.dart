/// Immutable domain values: never expose ObjectBox IDs to presentation.
library;

import '../../../core/units/load_units.dart';
import 'activity.dart';

/// Where a completed workout was logged. `wire` is the cloud payload value.
enum WorkoutOrigin {
  phone('northstar_phone'),
  watch('beyondrep_watch');

  const WorkoutOrigin(this.wire);
  final String wire;

  /// Null for anything that is not exactly one of the two wire values.
  static WorkoutOrigin? fromWire(Object? value) {
    for (final origin in values) {
      if (origin.wire == value) return origin;
    }
    return null;
  }
}

enum WorkoutStatus { inProgress, paused, completed, discarded, unknown }

enum WorkoutSetKind { warmup, working, unknown }

enum WorkoutSetStatus { planned, completed, skipped, unknown }

/// Whether a rep-based exercise requires an explicitly recorded external load.
/// Bodyweight movements remain valid without an added load; timed exercises
/// never require one.
bool exerciseRequiresExternalLoad({
  required String inputMode,
  required String equipment,
}) {
  if (inputMode != 'reps_load') return false;
  final equipmentItems = equipment
      .split(',')
      .map((item) => item.trim().toLowerCase());
  return !equipmentItems.contains('bodyweight');
}

/// A lighter load lifted straight after the main reps of the same set, with
/// no rest. It shares the set's input unit and is never a set of its own.
class SetDrop {
  const SetDrop({required this.loadGrams, required this.reps});

  final int loadGrams;
  final int reps;

  @override
  bool operator ==(Object other) =>
      other is SetDrop && other.loadGrams == loadGrams && other.reps == reps;

  @override
  int get hashCode => Object.hash(loadGrams, reps);
}

const maxSetDrops = 5;

/// Compact disk text, for example `50000x4,42500x3`; null when no drops.
String? encodeSetDrops(List<SetDrop> drops) => drops.isEmpty
    ? null
    : drops.map((d) => '${d.loadGrams}x${d.reps}').join(',');

/// Unreadable text (a future format) reads as no drops, never a crash.
List<SetDrop> decodeSetDrops(String? text) {
  if (text == null || text.isEmpty) return const [];
  final result = <SetDrop>[];
  for (final part in text.split(',')) {
    final pieces = part.split('x');
    final load = pieces.length == 2 ? int.tryParse(pieces[0]) : null;
    final reps = pieces.length == 2 ? int.tryParse(pieces[1]) : null;
    if (load == null || reps == null) return const [];
    result.add(SetDrop(loadGrams: load, reps: reps));
  }
  return List.unmodifiable(result);
}

class WorkoutSetRecord {
  const WorkoutSetRecord({
    required this.uuid,
    required this.exerciseUuid,
    required this.position,
    required this.kind,
    required this.status,
    this.reps,
    this.durationSeconds,
    this.distanceMeters,
    this.loadGrams,
    this.inputUnit = LoadUnit.kg,
    this.rpe,
    this.completedAtUtc,
    this.drops = const [],
  });

  final String uuid;
  final String exerciseUuid;
  final int position;
  final WorkoutSetKind kind;
  final WorkoutSetStatus status;
  final int? reps;

  /// Seconds for a timed exercise. A set carries reps or seconds, never both.
  final int? durationSeconds;

  /// Whole metres, 1..100000, for a distance exercise (carries, sleds,
  /// sprints). Never with reps; seconds may sit next to it.
  final int? distanceMeters;
  final int? loadGrams;
  final LoadUnit inputUnit;
  final double? rpe;
  final DateTime? completedAtUtc;

  /// Lighter loads lifted straight after the main reps, still this one set.
  final List<SetDrop> drops;

  /// Load times reps of the main entry plus every drop, in gram-reps.
  int get volumeGrams =>
      (loadGrams ?? 0) * (reps ?? 0) +
      drops.fold(0, (sum, d) => sum + d.loadGrams * d.reps);

  void validate() {
    if (uuid.isEmpty || exerciseUuid.isEmpty || position < 0) {
      throw ArgumentError(
        'Set must have identity, exercise and valid position',
      );
    }
    if (reps != null && (reps! < 0 || reps! > 10000)) {
      throw ArgumentError.value(reps, 'reps');
    }
    if (durationSeconds != null &&
        (durationSeconds! < 1 || durationSeconds! > 86400)) {
      throw ArgumentError.value(durationSeconds, 'durationSeconds');
    }
    if (reps != null && durationSeconds != null) {
      throw ArgumentError('Set cannot have both reps and seconds');
    }
    if (distanceMeters != null &&
        (distanceMeters! < 1 || distanceMeters! > 100000)) {
      throw ArgumentError.value(distanceMeters, 'distanceMeters');
    }
    if (reps != null && distanceMeters != null) {
      throw ArgumentError('Set cannot have both reps and metres');
    }
    if (loadGrams != null && (loadGrams! < 0 || loadGrams! > 100000000)) {
      throw ArgumentError.value(loadGrams, 'loadGrams');
    }
    if (inputUnit == LoadUnit.unknown) {
      throw ArgumentError.value(inputUnit, 'inputUnit');
    }
    if (rpe != null &&
        (!rpe!.isFinite || rpe! < 0 || rpe! > 10 || (rpe! * 2) % 1 != 0)) {
      throw ArgumentError.value(rpe, 'rpe');
    }
    if (drops.isNotEmpty && (kind != WorkoutSetKind.working || reps == null)) {
      throw ArgumentError('Only a working set with reps can have drops');
    }
    if (drops.length > maxSetDrops) {
      throw ArgumentError.value(drops.length, 'drops');
    }
    for (final d in drops) {
      if (d.reps < 1 ||
          d.reps > 10000 ||
          d.loadGrams < 0 ||
          d.loadGrams > 100000000) {
        throw ArgumentError.value(d, 'drops');
      }
    }
    if (status == WorkoutSetStatus.unknown || kind == WorkoutSetKind.unknown) {
      throw ArgumentError(
        'Unknown persisted set status/kind cannot be written',
      );
    }
    if (status == WorkoutSetStatus.completed &&
        ((reps == null && durationSeconds == null && distanceMeters == null) ||
            completedAtUtc == null)) {
      throw ArgumentError(
        'Completed set requires reps, seconds or metres and timestamp',
      );
    }
  }
}

class WorkoutExerciseRecord {
  const WorkoutExerciseRecord({
    required this.uuid,
    required this.sessionUuid,
    required this.nameSnapshot,
    required this.position,
    this.definitionUuid,
    this.muscleSnapshot = '',
    this.equipmentSnapshot = '',
    this.primaryMusclesSnapshot = const [],
    this.secondaryMusclesSnapshot = const [],
    this.restSeconds,
    this.swappedFromDefinitionUuid,
    this.planExerciseUuid,
    this.addedSequence = 0,
  });
  final String uuid;
  final String sessionUuid;
  final String? definitionUuid;
  final String nameSnapshot;
  final String muscleSnapshot;
  final String equipmentSnapshot;
  final int position;

  /// Specific muscles copied when the exercise joined the workout; empty for
  /// custom exercises and workouts logged before muscles existed.
  final List<String> primaryMusclesSnapshot;
  final List<String> secondaryMusclesSnapshot;

  /// Rest planned for this exercise by its plan or template row, or null
  /// (quick workouts, added exercises). Local only, never synced.
  final int? restSeconds;

  /// The exercise this one replaced during the workout, or null. Local only,
  /// never synced, exported or restored.
  final String? swappedFromDefinitionUuid;

  /// The plan row this exercise was started from, or null (quick workouts,
  /// templates, added exercises). Local only, never synced.
  final String? planExerciseUuid;

  /// The order in which the exercise joined the workout on this phone: its
  /// local ObjectBox id, which only grows. 0 when unknown. Local only, never
  /// synced.
  final int addedSequence;
}

class WorkoutSessionRecord {
  const WorkoutSessionRecord({
    required this.uuid,
    required this.name,
    required this.status,
    required this.startedAtUtc,
    required this.originalOffsetMinutes,
    required this.revision,
    this.planUuid,
    this.completedAtUtc,
    this.exercises = const [],
    this.sets = const [],
    this.programUuid,
    this.programDayLocalDate,
    this.origin = WorkoutOrigin.phone,
    this.activity,
    this.feel,
    this.note,
  });
  final String uuid;
  final String name;
  final WorkoutStatus status;
  final DateTime startedAtUtc;
  final int originalOffsetMinutes;
  final int revision;
  final String? planUuid;
  final DateTime? completedAtUtc;
  final List<WorkoutExerciseRecord> exercises;
  final List<WorkoutSetRecord> sets;

  /// Program day this session was started for (`yyyy-MM-dd`). Local only.
  final String? programUuid;
  final String? programDayLocalDate;

  /// Which device logged the workout.
  final WorkoutOrigin origin;

  /// Set for a phone activity; null for strength.
  final ActivitySummary? activity;

  /// How the workout felt, 1..10; null when not set.
  final int? feel;

  /// Trimmed note, 1..500 characters; null when none.
  final String? note;
}
