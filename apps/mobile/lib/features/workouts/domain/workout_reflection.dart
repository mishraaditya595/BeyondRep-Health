/// Longest workout note, in Unicode code points (the unit the cloud checks).
const int workoutNoteMaxLength = 500;

/// Trims [raw]; null when nothing is left. Throws [ArgumentError] over
/// [workoutNoteMaxLength] code points. The error never carries the note.
String? normalizeWorkoutNote(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  if (trimmed.runes.length > workoutNoteMaxLength) {
    throw ArgumentError('Note longer than $workoutNoteMaxLength');
  }
  return trimmed;
}

/// Returns [v] when it is null or 1..10, otherwise throws [ArgumentError].
int? checkFeel(int? v) {
  if (v != null && (v < 1 || v > 10)) {
    throw ArgumentError.value(v, 'feel', 'Must be 1 to 10');
  }
  return v;
}
