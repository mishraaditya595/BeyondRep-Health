import '../../workouts/domain/workout_library_models.dart';
import 'catalog_models.dart';

/// Equipment that never needs to be selected, as in `catalog_filter.dart`.
const _alwaysAvailable = 'bodyweight';

/// What a swap needs to know about the exercise being replaced.
class SwapSubject {
  const SwapSubject({
    required this.mode,
    this.category,
    this.primaryMuscles = const [],
    this.secondaryMuscles = const [],
    required this.muscleGroup,
  });

  final String mode;

  /// Null for a custom exercise.
  final String? category;
  final List<String> primaryMuscles;
  final List<String> secondaryMuscles;
  final String muscleGroup;
}

/// Null when the exercise cannot be swapped (no definition, or a custom
/// exercise with an empty muscle group).
SwapSubject? swapSubjectFor({
  required String? definitionUuid,
  required List<ExerciseRecord> local,
  CatalogSnapshot? catalog,
}) {
  if (definitionUuid == null) return null;
  SwapSubject? subject;
  for (final e in catalog?.exercises ?? const <CatalogExercise>[]) {
    if (e.id == definitionUuid) {
      subject = SwapSubject(
        mode: e.mode,
        category: e.category,
        primaryMuscles: e.primaryMuscles,
        secondaryMuscles: e.secondaryMuscles,
        muscleGroup: e.muscleGroup,
      );
      break;
    }
  }
  if (subject == null) {
    for (final r in local) {
      if (r.uuid == definitionUuid) {
        subject = SwapSubject(
          mode: r.inputMode,
          primaryMuscles: r.primaryMuscles,
          secondaryMuscles: r.secondaryMuscles,
          muscleGroup: r.muscleGroup,
        );
        break;
      }
    }
  }
  if (subject == null ||
      (subject.muscleGroup.isEmpty && subject.primaryMuscles.isEmpty)) {
    return null;
  }
  return subject;
}

/// Close alternatives to [current], best first. Tier 1 is the same category
/// and first primary muscle, tier 2 the same first primary muscle, tier 3 the
/// same muscle group; within a tier by muscle overlap, then name. An empty
/// [equipment] means everything.
List<CatalogExercise> swapCandidates(
  SwapSubject current,
  List<CatalogExercise> catalogue,
  Set<String> equipment,
  Set<String> excludeIds,
) {
  final firstPrimary = current.primaryMuscles.isEmpty
      ? null
      : current.primaryMuscles.first;
  final ranked = <(int, double, CatalogExercise)>[];
  for (final e in catalogue) {
    if (e.retired || e.mode != current.mode || excludeIds.contains(e.id)) {
      continue;
    }
    if (equipment.isNotEmpty &&
        !e.equipment.every(
          (id) => id == _alwaysAvailable || equipment.contains(id),
        )) {
      continue;
    }
    final samePrimary =
        firstPrimary != null &&
        e.primaryMuscles.isNotEmpty &&
        e.primaryMuscles.first == firstPrimary;
    final int tier;
    if (samePrimary &&
        current.category != null &&
        e.category == current.category) {
      tier = 1;
    } else if (samePrimary) {
      tier = 2;
    } else if (current.muscleGroup.isNotEmpty &&
        e.muscleGroup == current.muscleGroup) {
      tier = 3;
    } else {
      continue;
    }
    ranked.add((tier, _overlap(current, e), e));
  }
  ranked.sort((a, b) {
    final byTier = a.$1.compareTo(b.$1);
    if (byTier != 0) return byTier;
    final byOverlap = b.$2.compareTo(a.$2);
    if (byOverlap != 0) return byOverlap;
    return a.$3.name.compareTo(b.$3.name);
  });
  return [for (final r in ranked) r.$3];
}

double _overlap(SwapSubject current, CatalogExercise e) {
  int shared(List<String> a, List<String> b) =>
      a.toSet().intersection(b.toSet()).length;
  return shared(current.primaryMuscles, e.primaryMuscles) * 2 +
      shared(current.primaryMuscles, e.secondaryMuscles) +
      shared(current.secondaryMuscles, e.primaryMuscles) +
      shared(current.secondaryMuscles, e.secondaryMuscles) * 0.5;
}
