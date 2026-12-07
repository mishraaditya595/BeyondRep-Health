import 'package:beyondrep/features/workouts/domain/effort_choice.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fromRpe matches the four values exactly', () {
    expect(EffortChoice.fromRpe(6), EffortChoice.easy);
    expect(EffortChoice.fromRpe(7.5), EffortChoice.good);
    expect(EffortChoice.fromRpe(9), EffortChoice.hard);
    expect(EffortChoice.fromRpe(10), EffortChoice.max);
    expect(EffortChoice.fromRpe(8), isNull);
    expect(EffortChoice.fromRpe(null), isNull);
  });

  test('words, hints and spoken hints', () {
    expect(EffortChoice.values.map((c) => c.word), [
      'Easy',
      'Good',
      'Hard',
      'Max',
    ]);
    expect(EffortChoice.values.map((c) => c.hint), [
      '4+ left',
      '2-3 left',
      '1 left',
      '0 left',
    ]);
    expect(EffortChoice.values.map((c) => c.spokenHint), [
      '4 or more reps left',
      '2 to 3 reps left',
      '1 rep left',
      '0 reps left',
    ]);
    expect(EffortChoice.values.map((c) => c.rpe), [6.0, 7.5, 9.0, 10.0]);
  });

  test('effortTagText', () {
    expect(effortTagText(9), 'Hard · 1 left');
    expect(effortTagText(7.5), 'Good · 2-3 left');
    expect(effortTagText(8), 'RPE 8');
    expect(effortTagText(8.5), 'RPE 8.5');
  });
}
