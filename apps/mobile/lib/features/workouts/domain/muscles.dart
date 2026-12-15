/// The 17 muscle names shared by the catalogue, the cloud workout payload and
/// the body map (the `Muscle` enum names). Exact, case-sensitive strings.
const muscleVocabulary = <String>{
  'chest',
  'shoulders',
  'biceps',
  'forearms',
  'abs',
  'obliques',
  'quads',
  'calves',
  'traps',
  'lats',
  'lowerBack',
  'triceps',
  'glutes',
  'hamstrings',
  'adductors',
  'neck',
  'hipFlexors',
};

/// [muscleVocabulary] in the order people pick from, grouped by body area:
/// chest and shoulders, back, arms, core, legs. New muscles slot in here.
const muscleDisplayOrder = <String>[
  'chest',
  'shoulders',
  'traps',
  'neck',
  'lats',
  'lowerBack',
  'biceps',
  'triceps',
  'forearms',
  'abs',
  'obliques',
  'glutes',
  'hipFlexors',
  'quads',
  'adductors',
  'hamstrings',
  'calves',
];

const _displayNames = {
  'chest': 'Chest',
  'shoulders': 'Shoulders',
  'biceps': 'Biceps',
  'forearms': 'Forearms',
  'abs': 'Abs',
  'obliques': 'Obliques',
  'quads': 'Quads',
  'calves': 'Calves',
  'traps': 'Traps',
  'lats': 'Lats',
  'lowerBack': 'Lower back',
  'triceps': 'Triceps',
  'glutes': 'Glutes',
  'hamstrings': 'Hamstrings',
  'adductors': 'Adductors',
  'neck': 'Neck',
  'hipFlexors': 'Hip flexors',
};

/// Catalog muscle groups (see built_in_exercises.dart) and the muscles they
/// cover. Legs includes the adductors so a coarse set still shades the whole
/// thigh.
const _groupMuscles = {
  'chest': ['chest'],
  'shoulders': ['shoulders'],
  'back': ['lats', 'traps', 'lowerBack'],
  'legs': ['quads', 'hamstrings', 'glutes', 'calves', 'adductors'],
  'arms': ['biceps', 'triceps', 'forearms'],
  'core': ['abs', 'obliques'],
};

/// The muscle names a logged group covers: the catalog table, then a custom
/// group named after a muscle, such as "Glutes". Empty when it names none.
List<String> muscleNamesOfGroup(String group) {
  final key = group.trim().toLowerCase();
  return _groupMuscles[key] ??
      [
        for (final name in muscleVocabulary)
          if (name.toLowerCase() == key) name,
      ];
}

/// Reader-facing name of a muscle; an unknown name is returned unchanged.
String muscleDisplayName(String name) => _displayNames[name] ?? name;

/// The lists in their given order when they satisfy the cloud contract, else
/// null: every name in [muscleVocabulary], no duplicates within a list, no
/// muscle in both lists, at most 17 per list, and a non-empty primary list
/// whenever the secondary list is non-empty.
({List<String> primary, List<String> secondary})? validMuscles(
  List<String> primary,
  List<String> secondary,
) {
  bool listOk(List<String> list) =>
      list.length <= muscleVocabulary.length &&
      list.every(muscleVocabulary.contains) &&
      list.toSet().length == list.length;
  if (!listOk(primary) || !listOk(secondary)) return null;
  if (secondary.isNotEmpty && primary.isEmpty) return null;
  if (primary.any(secondary.contains)) return null;
  return (primary: primary, secondary: secondary);
}
