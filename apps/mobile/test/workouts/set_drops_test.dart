import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSetRecord _set({
  List<SetDrop> drops = const [],
  WorkoutSetKind kind = WorkoutSetKind.working,
  int? reps = 6,
  int? seconds,
}) => WorkoutSetRecord(
  uuid: 's1',
  exerciseUuid: 'e1',
  position: 0,
  kind: kind,
  status: WorkoutSetStatus.completed,
  reps: reps,
  durationSeconds: seconds,
  loadGrams: 60000,
  completedAtUtc: DateTime.utc(2026, 12, 10),
  drops: drops,
);

void main() {
  test('a set has no drops by default and a valid drop set validates', () {
    expect(_set().drops, isEmpty);
    _set(drops: const [SetDrop(loadGrams: 50000, reps: 4)]).validate();
  });

  test('at most five drops', () {
    final five = List.filled(5, const SetDrop(loadGrams: 1000, reps: 1));
    _set(drops: five).validate();
    expect(
      () => _set(drops: [...five, five.first]).validate(),
      throwsArgumentError,
    );
  });

  test('a drop needs reps 1..10000 and a load 0..100000000 grams', () {
    for (final bad in const [
      SetDrop(loadGrams: 50000, reps: 0),
      SetDrop(loadGrams: 50000, reps: 10001),
      SetDrop(loadGrams: -1, reps: 4),
      SetDrop(loadGrams: 100000001, reps: 4),
    ]) {
      expect(() => _set(drops: [bad]).validate(), throwsArgumentError);
    }
  });

  test('warm-up and timed sets cannot have drops', () {
    const drop = [SetDrop(loadGrams: 50000, reps: 4)];
    expect(
      () => _set(drops: drop, kind: WorkoutSetKind.warmup).validate(),
      throwsArgumentError,
    );
    expect(
      () => _set(drops: drop, reps: null, seconds: 30).validate(),
      throwsArgumentError,
    );
  });

  test('drops round-trip through the compact storage text', () {
    const drops = [
      SetDrop(loadGrams: 50000, reps: 4),
      SetDrop(loadGrams: 42500, reps: 3),
    ];
    final text = encodeSetDrops(drops);
    expect(text, '50000x4,42500x3');
    expect(decodeSetDrops(text), drops);
    expect(encodeSetDrops(const []), isNull);
    expect(decodeSetDrops(null), isEmpty);
    expect(decodeSetDrops(''), isEmpty);
    // Unreadable text from a future version is dropped, never a crash.
    expect(decodeSetDrops('nonsense'), isEmpty);
  });

  test('volume of a set counts its drops', () {
    final s = _set(drops: const [SetDrop(loadGrams: 50000, reps: 4)]);
    expect(s.volumeGrams, 60000 * 6 + 50000 * 4);
    expect(_set().volumeGrams, 60000 * 6);
  });
}
