import '../../workouts/domain/exercise_measure.dart';
import '../../workouts/domain/muscles.dart';
import '../../workouts/domain/non_training.dart';
import '../../workouts/domain/workout_library_models.dart';
import 'catalog_models.dart';

const _equipmentLabels = {
  'barbell': 'Barbell',
  'dumbbell': 'Dumbbell',
  'kettlebell': 'Kettlebell',
  'machine': 'Machine',
  'cable': 'Cable',
  'band': 'Band',
  'bodyweight': 'Bodyweight',
  'bench': 'Bench',
  'pull_up_bar': 'Pull-up bar',
  'ez_bar': 'EZ bar',
  'trap_bar': 'Trap bar',
  'plate': 'Plate',
  'box': 'Box',
  'rings': 'Rings',
  'foam_roller': 'Foam roller',
  'other': 'Other',
};

/// Equipment labels in catalogue order, for the custom exercise equipment
/// choice.
final equipmentLabelOptions = List<String>.unmodifiable(
  _equipmentLabels.values,
);

const _categoryLabels = {
  'squat': 'Squat',
  'hinge': 'Hinge',
  'lunge': 'Lunge',
  'push_horizontal': 'Push',
  'push_vertical': 'Push',
  'pull_horizontal': 'Pull',
  'pull_vertical': 'Pull',
  'carry': 'Carry',
  'core': 'Core',
  'isolation': 'Isolation',
  'calf': 'Calf',
  'conditioning': 'Conditioning',
  'mobility': 'Mobility',
};

/// Display label stored as the local movement category, matching the labels
/// of the seeded exercises.
String categoryLabel(String category) => _categoryLabels[category] ?? category;

/// First catalogue release whose content uses `duration_load` and
/// `distance_load`. The Codemagic `supabase-database` job applies migrations
/// in order, and release 8's migration comes after
/// `20261215090000_distance_sets_and_carry_modes.sql`, so a live release 8
/// proves the server accepts distance sets and the new program modes
/// (ADR-0027).
const distanceModesRelease = 8;

/// Input modes the logger offers with the cached catalogue at [release]
/// (null without one): all of [exerciseInputModes] from
/// [distanceModesRelease], before that only `reps_load` and `duration`, so
/// nothing this phone logs is refused by a server without the migration.
/// Catalogue exercises in other modes (`reps`, or one a later build adds) are
/// not offered, unless the account already has them locally.
Set<String> loggableModesFor(int? release) =>
    release != null && release >= distanceModesRelease
    ? exerciseInputModes
    : const {'reps_load', 'duration'};

String equipmentLabel(List<String> equipment) =>
    equipment.map((id) => _equipmentLabels[id] ?? id).join(', ');

/// The equipment line of the workout card header (`ExerciseHeader`) only: a
/// stored equipment label (see [equipmentLabel]) without the catch-all
/// `Other` entry, in any case; the rest keep their order. The exercise is
/// already under way there, so `Other` tells the lifter nothing. Everywhere
/// people choose exercises (library, picker, filter, exercise page) shows the
/// label as stored, because there `Other` warns that the exercise needs
/// equipment outside the list (docs/CATALOG.md). Display only: the stored
/// label is never changed.
String visibleEquipment(String label) => label
    .split(',')
    .map((entry) => entry.trim())
    .where((entry) => entry.isNotEmpty && entry.toLowerCase() != 'other')
    .join(', ');

/// One pickable exercise: a catalogue exercise, a local built-in or a custom
/// exercise. [local] is the account's copy, null until first used.
class ExerciseChoice {
  const ExerciseChoice({
    required this.id,
    required this.name,
    required this.aliases,
    required this.muscleGroup,
    required this.equipment,
    required this.mode,
    required this.isCustom,
    this.primaryMuscles = const [],
    this.nonTraining = false,
    this.targetMuscles = const [],
    this.catalog,
    this.release,
    this.local,
  });

  final String id;
  final String name;
  final List<String> aliases;
  final String muscleGroup;
  final String equipment;
  final String mode;
  final bool isCustom;

  /// Primary muscle ids (for example `hamstrings`); empty for custom
  /// exercises. Used by search.
  final List<String> primaryMuscles;

  /// A warm-up, stretch or other non-training exercise (see
  /// `non_training.dart`); never a custom exercise.
  final bool nonTraining;

  /// Muscles a non-training exercise stretches or works, for search and
  /// display only.
  final List<String> targetMuscles;
  final CatalogExercise? catalog;

  /// Release of the snapshot [catalog] came from; null without a catalogue
  /// entry. Used when copying, so a refresh landing meanwhile cannot stamp a
  /// newer release on older data.
  final int? release;
  final ExerciseRecord? local;
}

List<ExerciseChoice> buildExerciseChoices({
  required List<ExerciseRecord> local,
  CatalogSnapshot? catalog,
}) {
  final localById = {
    for (final record in local)
      if (record.archivedAtMs == null) record.uuid: record,
  };
  final choices = <ExerciseChoice>[];
  final fromCatalog = <String>{};
  final modes = loggableModesFor(catalog?.release);
  for (final exercise
      in catalog?.activeExercises ?? const <CatalogExercise>[]) {
    fromCatalog.add(exercise.id);
    final record = localById[exercise.id];
    if (record == null && !modes.contains(exercise.mode)) continue;
    choices.add(
      ExerciseChoice(
        id: exercise.id,
        name: exercise.name,
        aliases: exercise.aliases,
        muscleGroup: exercise.muscleGroup,
        equipment: equipmentLabel(exercise.equipment),
        mode: exercise.mode,
        isCustom: false,
        primaryMuscles: exercise.primaryMuscles,
        nonTraining: exercise.nonTraining,
        targetMuscles: exercise.targetMuscles,
        catalog: exercise,
        release: catalog!.release,
        local: record,
      ),
    );
  }
  for (final record in localById.values) {
    if (fromCatalog.contains(record.uuid)) continue;
    choices.add(
      ExerciseChoice(
        id: record.uuid,
        name: record.name,
        aliases: const [],
        muscleGroup: record.muscleGroup,
        equipment: record.equipment,
        mode: record.inputMode,
        isCustom: !record.isBuiltIn,
        primaryMuscles: record.primaryMuscles,
        nonTraining: record.isNonTraining,
        local: record,
      ),
    );
  }
  choices.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return List.unmodifiable(choices);
}

final _nonWordChars = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Lower case with spaces, hyphens and other punctuation removed, so
/// "Pull-up", "pull up" and "pullup" compare equal.
String _compact(String text) =>
    text.toLowerCase().replaceAll(_nonWordChars, '');

/// True when every word of [query] appears in the name, an alias, the muscle
/// group, the equipment, a primary muscle, a non-training exercise's target
/// muscle or, for non-training exercises, "Mobility". Case, spaces and
/// punctuation inside words are ignored and the words may come in any order.
bool matchesExerciseQuery(ExerciseChoice choice, String query) {
  final words = query
      .split(_nonWordChars)
      .map(_compact)
      .where((word) => word.isNotEmpty);
  if (words.isEmpty) return true;
  final fields = [
    choice.name,
    ...choice.aliases,
    choice.muscleGroup,
    choice.equipment,
    ...choice.primaryMuscles.map(muscleDisplayName),
    ...choice.targetMuscles.map(muscleDisplayName),
    if (choice.nonTraining) nonTrainingCategoryLabel,
  ].map(_compact).toList();
  return words.every((word) => fields.any((field) => field.contains(word)));
}
