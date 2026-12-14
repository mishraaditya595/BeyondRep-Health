import 'exercise_choices.dart';

/// Muscle group and equipment narrowing for exercise lists. A null field
/// means "All".
class ExerciseFilter {
  const ExerciseFilter({
    this.group,
    this.mobility = false,
    this.equipment,
    this.favouritesOnly = false,
    this.favourites = const {},
  });

  /// A muscle group shows training exercises only.
  final String? group;

  /// When true only warm-up and other non-training exercises match.
  final bool mobility;

  /// One equipment label, for example `Dumbbell`.
  final String? equipment;

  /// When true only choices whose id is in [favourites] match. Ids that match
  /// no choice (retired or deleted exercises) are ignored.
  final bool favouritesOnly;
  final Set<String> favourites;

  bool matches(ExerciseChoice c) {
    if (favouritesOnly && !favourites.contains(c.id)) return false;
    if (mobility && !c.nonTraining) return false;
    final group = this.group;
    if (group != null &&
        (c.nonTraining || c.muscleGroup.toLowerCase() != group.toLowerCase())) {
      return false;
    }
    final equipment = this.equipment;
    if (equipment == null) return true;
    final wanted = equipment.toLowerCase();
    return _labels(c.equipment).any((label) => label.toLowerCase() == wanted);
  }
}

List<String> _labels(String equipment) => equipment
    .split(',')
    .map((label) => label.trim())
    .where((label) => label.isNotEmpty)
    .toList();

/// The sorted, distinct equipment labels present in [all]. Labels that differ
/// only in case count as one; the first spelling seen is kept.
List<String> equipmentOptions(List<ExerciseChoice> all) {
  final byKey = <String, String>{};
  for (final c in all) {
    for (final label in _labels(c.equipment)) {
      byKey.putIfAbsent(label.toLowerCase(), () => label);
    }
  }
  return byKey.values.toList()..sort();
}

/// [choices] with the starred ones first. Stable: the existing order is kept
/// within the starred and the other part.
List<ExerciseChoice> favouritesFirst(
  List<ExerciseChoice> choices,
  Set<String> favourites,
) => [
  ...choices.where((c) => favourites.contains(c.id)),
  ...choices.where((c) => !favourites.contains(c.id)),
];
