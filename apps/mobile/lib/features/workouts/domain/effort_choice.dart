/// The four quick effort answers offered after a working set. Each maps to
/// one RPE value; the exact number stays editable in the set options.
enum EffortChoice {
  easy('Easy', '4+ left', '4 or more reps left', 6),
  good('Good', '2-3 left', '2 to 3 reps left', 7.5),
  hard('Hard', '1 left', '1 rep left', 9),
  max('Max', '0 left', '0 reps left', 10);

  const EffortChoice(this.word, this.hint, this.spokenHint, this.rpe);

  final String word;
  final String hint;
  final String spokenHint;
  final double rpe;

  /// The choice whose RPE equals [rpe] exactly, else null.
  static EffortChoice? fromRpe(double? rpe) {
    if (rpe == null) return null;
    for (final choice in values) {
      if (choice.rpe == rpe) return choice;
    }
    return null;
  }
}

/// Small tag text for a set's [rpe]: "Hard · 1 left", or "RPE 8" for a typed
/// value that is not one of the four choices.
String effortTagText(double rpe) {
  final choice = EffortChoice.fromRpe(rpe);
  if (choice != null) return '${choice.word} · ${choice.hint}';
  final text = rpe == rpe.roundToDouble()
      ? rpe.toInt().toString()
      : rpe.toString();
  return 'RPE $text';
}
