import 'package:beyondrep/features/catalog/domain/exercise_choices.dart';
import 'package:beyondrep/features/catalog/domain/exercise_filter.dart';
import 'package:flutter_test/flutter_test.dart';

ExerciseChoice choice(
  String name, {
  String group = 'Legs',
  String equipment = 'Barbell',
  List<String> primary = const ['quads'],
  bool custom = false,
  bool nonTraining = false,
}) => ExerciseChoice(
  id: name,
  name: name,
  aliases: const [],
  muscleGroup: group,
  equipment: equipment,
  mode: nonTraining ? 'duration' : 'reps_load',
  isCustom: custom,
  primaryMuscles: primary,
  nonTraining: nonTraining,
);

void main() {
  final all = [
    choice('Dumbbell lunge', equipment: 'Dumbbell'),
    choice('Back squat'),
    choice('Dumbbell row', group: 'Back', equipment: 'Dumbbell, Bench'),
    choice('Romanian deadlift', primary: const ['hamstrings', 'glutes']),
    choice('Sled push', group: 'legs', equipment: 'Sled', custom: true),
  ];

  group('warm-up and mobility', () {
    final stretch = choice(
      'Hamstring stretch',
      equipment: 'Bodyweight',
      primary: const [],
      nonTraining: true,
    );
    final rows = [...all, stretch];

    test('the mobility filter keeps only non-training rows', () {
      final names = rows
          .where(const ExerciseFilter(mobility: true).matches)
          .map((c) => c.name);
      expect(names, ['Hamstring stretch']);
    });

    test('a muscle group shows training exercises only', () {
      expect(const ExerciseFilter(group: 'Legs').matches(stretch), isFalse);
      expect(const ExerciseFilter().matches(stretch), isTrue);
    });
  });

  test('no filter matches everything', () {
    expect(all.every(const ExerciseFilter().matches), isTrue);
  });

  test('group compares ignoring case and includes custom exercises', () {
    final names = all
        .where(const ExerciseFilter(group: 'Legs').matches)
        .map((c) => c.name);
    expect(names, [
      'Dumbbell lunge',
      'Back squat',
      'Romanian deadlift',
      'Sled push',
    ]);
  });

  test('equipment matches one label of a comma separated list', () {
    final names = all
        .where(const ExerciseFilter(equipment: 'Bench').matches)
        .map((c) => c.name);
    expect(names, ['Dumbbell row']);
    expect(const ExerciseFilter(equipment: 'Bench').matches(all[1]), isFalse);
  });

  test('group, equipment and query combine', () {
    const filter = ExerciseFilter(group: 'Legs', equipment: 'Dumbbell');
    final names = all
        .where((c) => filter.matches(c) && matchesExerciseQuery(c, 'lunge'))
        .map((c) => c.name);
    expect(names, ['Dumbbell lunge']);
  });

  test('query finds an exercise by its primary muscle name', () {
    final hits = all
        .where((c) => matchesExerciseQuery(c, 'hamstrings'))
        .map((c) => c.name);
    expect(hits, ['Romanian deadlift']);
    expect(matchesExerciseQuery(all[0], 'hamstrings'), isFalse);
  });

  test('equipmentOptions are distinct and sorted', () {
    expect(equipmentOptions(all), ['Barbell', 'Bench', 'Dumbbell', 'Sled']);
    expect(equipmentOptions(const []), isEmpty);
  });

  test('equipment compares and dedupes ignoring case', () {
    final mixed = [
      choice('Dumbbell lunge', equipment: 'Dumbbell'),
      choice('My curl', equipment: 'dumbbell', custom: true),
    ];
    expect(equipmentOptions(mixed), ['Dumbbell']);
    expect(
      mixed.where(const ExerciseFilter(equipment: 'Dumbbell').matches),
      hasLength(2),
    );
  });

  group('favourites', () {
    names(ExerciseFilter f) => all.where(f.matches).map((c) => c.name).toList();

    test('favouritesOnly keeps starred choices only', () {
      final filter = ExerciseFilter(
        favouritesOnly: true,
        favourites: {all[1].id, all[2].id},
      );
      expect(names(filter), ['Back squat', 'Dumbbell row']);
    });

    test('favouritesOnly combines with group and equipment', () {
      final favourites = {all[0].id, all[1].id, all[2].id};
      expect(
        names(
          ExerciseFilter(
            favouritesOnly: true,
            favourites: favourites,
            group: 'Legs',
          ),
        ),
        ['Dumbbell lunge', 'Back squat'],
      );
      expect(
        names(
          ExerciseFilter(
            favouritesOnly: true,
            favourites: favourites,
            group: 'Legs',
            equipment: 'Dumbbell',
          ),
        ),
        ['Dumbbell lunge'],
      );
    });

    test('favouritesOnly false ignores favourites', () {
      final filter = ExerciseFilter(favourites: {all[0].id});
      expect(names(filter), all.map((c) => c.name));
    });

    test('unknown favourite ids are ignored', () {
      final filter = ExerciseFilter(
        favouritesOnly: true,
        favourites: {all[3].id, 'retired-id', 'deleted-custom'},
      );
      expect(names(filter), ['Romanian deadlift']);
      expect(
        names(const ExerciseFilter(favouritesOnly: true, favourites: {'gone'})),
        isEmpty,
      );
    });

    test('favouritesFirst is a stable partition', () {
      final abcd = [for (final n in 'abcd'.split('')) choice(n)];
      expect(favouritesFirst(abcd, {'c', 'a'}).map((c) => c.id), [
        'a',
        'c',
        'b',
        'd',
      ]);
      expect(favouritesFirst(abcd, const {}).map((c) => c.id), [
        'a',
        'b',
        'c',
        'd',
      ]);
    });
  });
}
