import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/catalog/domain/exercise_choices.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:flutter_test/flutter_test.dart';

CatalogExercise cat(
  String id,
  String name, {
  List<String> aliases = const [],
  String group = 'Legs',
  List<String> equipment = const ['barbell'],
  String mode = 'reps_load',
  bool retired = false,
  String category = 'squat',
  List<String> primary = const ['quads'],
  List<String> targets = const [],
}) => CatalogExercise(
  id: id,
  name: name,
  aliases: aliases,
  muscleGroup: group,
  primaryMuscles: primary,
  secondaryMuscles: const [],
  equipment: equipment,
  category: category,
  mode: mode,
  cues: const [],
  retired: retired,
  targetMuscles: targets,
);

CatalogExercise stretch() => cat(
  'builtin.v1.hamstring-stretch',
  'Standing hamstring stretch',
  equipment: const ['bodyweight'],
  mode: 'duration',
  category: 'mobility',
  primary: const [],
  targets: const ['hamstrings'],
);

CatalogSnapshot snapshotOf(
  List<CatalogExercise> exercises, {
  int release = 4,
}) => CatalogSnapshot(
  release: release,
  schemaVersion: 1,
  minAppCatalogSchema: 1,
  publishedAt: '2026-11-26T00:00:00Z',
  sha256: 'a' * 64,
  exercises: exercises,
  templates: const [],
  programs: const [],
);

ExerciseRecord local(
  String id,
  String name, {
  bool builtIn = true,
  int? archivedAtMs,
  String group = 'Legs',
  String equipment = 'Barbell',
  String mode = 'reps_load',
  String category = 'Squat',
}) => ExerciseRecord(
  uuid: id,
  name: name,
  muscleGroup: group,
  equipment: equipment,
  movementCategory: category,
  inputMode: mode,
  isBuiltIn: builtIn,
  updatedAtMs: 1,
  archivedAtMs: archivedAtMs,
);

void main() {
  group('non-training choices', () {
    test('a catalogue mobility exercise is a non-training choice', () {
      final choices = buildExerciseChoices(
        local: const [],
        catalog: snapshotOf([stretch(), cat('builtin.v1.squat', 'Squat')]),
      );
      final byId = {for (final c in choices) c.id: c};
      expect(byId['builtin.v1.hamstring-stretch']!.nonTraining, isTrue);
      expect(byId['builtin.v1.hamstring-stretch']!.targetMuscles, [
        'hamstrings',
      ]);
      expect(byId['builtin.v1.squat']!.nonTraining, isFalse);
      expect(byId['builtin.v1.squat']!.targetMuscles, isEmpty);
    });

    test('a local Mobility built-in without the catalogue is non-training, '
        'a custom exercise never is', () {
      final choices = buildExerciseChoices(
        local: [
          local(
            'builtin.v1.warm-up',
            'Warm-up',
            mode: 'duration',
            category: 'Mobility',
          ),
          local(
            'custom-1',
            'My stretch',
            builtIn: false,
            mode: 'duration',
            category: 'Mobility',
          ),
        ],
      );
      final byId = {for (final c in choices) c.id: c};
      expect(byId['builtin.v1.warm-up']!.nonTraining, isTrue);
      expect(byId['custom-1']!.nonTraining, isFalse);
    });

    test('search finds a stretch by its target muscle and by "mobility"', () {
      final choices = buildExerciseChoices(
        local: const [],
        catalog: snapshotOf([stretch(), cat('builtin.v1.squat', 'Squat')]),
      );
      final byId = {for (final c in choices) c.id: c};
      final hamstring = byId['builtin.v1.hamstring-stretch']!;
      final squat = byId['builtin.v1.squat']!;
      expect(matchesExerciseQuery(hamstring, 'hamstrings'), isTrue);
      expect(matchesExerciseQuery(hamstring, 'mobility'), isTrue);
      expect(matchesExerciseQuery(squat, 'mobility'), isFalse);
    });
  });

  test('merges catalogue and local by id', () {
    final choices = buildExerciseChoices(
      local: [local('builtin.v1.squat', 'Barbell back squat')],
      catalog: snapshotOf([
        cat('builtin.v1.squat', 'Back squat', aliases: ['Squat']),
      ]),
    );
    expect(choices, hasLength(1));
    final choice = choices.single;
    expect(choice.id, 'builtin.v1.squat');
    expect(choice.name, 'Back squat', reason: 'catalogue name wins');
    expect(choice.aliases, ['Squat']);
    expect(choice.local?.uuid, 'builtin.v1.squat');
    expect(choice.catalog, isNotNull);
    expect(choice.isCustom, isFalse);
  });

  test('catalogue-only exercise has no local record', () {
    final choices = buildExerciseChoices(
      local: const [],
      catalog: snapshotOf([cat('builtin.v1.row', 'Barbell row')]),
    );
    expect(choices.single.local, isNull);
    expect(choices.single.catalog?.id, 'builtin.v1.row');
    expect(choices.single.mode, 'reps_load');
    expect(choices.single.muscleGroup, 'Legs');
  });

  test('local built-ins appear without a catalogue', () {
    final choices = buildExerciseChoices(
      local: [local('builtin.v1.squat', 'Barbell back squat')],
    );
    expect(choices.single.name, 'Barbell back squat');
    expect(choices.single.equipment, 'Barbell');
    expect(choices.single.catalog, isNull);
    expect(choices.single.isCustom, isFalse);
  });

  test('custom exercises are marked', () {
    final choices = buildExerciseChoices(
      local: [local('custom-1', 'Sled push', builtIn: false)],
      catalog: snapshotOf([cat('builtin.v1.row', 'Barbell row')]),
    );
    expect(choices.firstWhere((c) => c.id == 'custom-1').isCustom, isTrue);
    expect(
      choices.firstWhere((c) => c.id == 'builtin.v1.row').isCustom,
      isFalse,
    );
  });

  test('archived local hidden', () {
    final choices = buildExerciseChoices(
      local: [local('custom-1', 'Old', builtIn: false, archivedAtMs: 5)],
    );
    expect(choices, isEmpty);
  });

  test('retired catalogue exercise still shown when local exists', () {
    final choices = buildExerciseChoices(
      local: [local('builtin.v1.old', 'Old lift')],
      catalog: snapshotOf([cat('builtin.v1.old', 'Old lift', retired: true)]),
    );
    expect(choices.single.id, 'builtin.v1.old');
    expect(choices.single.local, isNotNull);
    expect(choices.single.catalog, isNull);
  });

  test('retired catalogue exercise is hidden when not local', () {
    final choices = buildExerciseChoices(
      local: const [],
      catalog: snapshotOf([cat('builtin.v1.old', 'Old lift', retired: true)]),
    );
    expect(choices, isEmpty);
  });

  test('sorted by name case-insensitively', () {
    final choices = buildExerciseChoices(
      local: [local('custom-1', 'bicep curl variation', builtIn: false)],
      catalog: snapshotOf([
        cat('builtin.v1.b', 'Zottman curl'),
        cat('builtin.v1.a', 'Arnold press'),
      ]),
    );
    expect(choices.map((c) => c.name), [
      'Arnold press',
      'bicep curl variation',
      'Zottman curl',
    ]);
  });

  test('alias search finds RDL', () {
    final choices = buildExerciseChoices(
      local: const [],
      catalog: snapshotOf([
        cat('builtin.v1.rdl', 'Romanian deadlift', aliases: ['RDL']),
        cat('builtin.v1.row', 'Barbell row'),
      ]),
    );
    final hits = choices.where((c) => matchesExerciseQuery(c, 'rdl'));
    expect(hits.map((c) => c.id), ['builtin.v1.rdl']);
    final rdl = choices.firstWhere((c) => c.id == 'builtin.v1.rdl');
    expect(matchesExerciseQuery(rdl, ''), isTrue);
    expect(matchesExerciseQuery(rdl, '  RDL '), isTrue);
  });

  test('query matches muscle group and equipment', () {
    final choice = buildExerciseChoices(
      local: const [],
      catalog: snapshotOf([
        cat(
          'builtin.v1.pu',
          'Pull-up',
          group: 'Back',
          equipment: const ['pull_up_bar'],
        ),
      ]),
    ).single;
    expect(matchesExerciseQuery(choice, 'back'), isTrue);
    expect(matchesExerciseQuery(choice, 'pull-up bar'), isTrue);
    expect(matchesExerciseQuery(choice, 'kettlebell'), isFalse);
  });

  test('query ignores spaces, hyphens and case between words', () {
    const bw = ['bodyweight'];
    final choices = buildExerciseChoices(
      local: [local('custom-1', 'T-bar row', builtIn: false)],
      catalog: snapshotOf([
        cat('builtin.v1.pull-up', 'Pull-up', group: 'Back', equipment: bw),
        cat('builtin.v1.chin-up', 'Chin-up', group: 'Back', equipment: bw),
        cat(
          'builtin.v1.inverted-row',
          'Inverted row',
          aliases: const ['Australian pull-up'],
          group: 'Back',
          equipment: bw,
        ),
        cat('builtin.v1.squat', 'Back squat'),
      ]),
    );
    List<String> hits(String query) => choices
        .where((c) => matchesExerciseQuery(c, query))
        .map((c) => c.id)
        .toList();

    const pullUps = ['builtin.v1.inverted-row', 'builtin.v1.pull-up'];
    expect(hits('pull up'), pullUps);
    expect(hits('Pull Up'), pullUps);
    expect(hits('pullup'), pullUps);
    expect(hits('pull-up'), pullUps);
    expect(hits('  pull   up '), pullUps);
    expect(hits('chinup'), ['builtin.v1.chin-up']);
    expect(hits('australian pullup'), ['builtin.v1.inverted-row']);
    expect(hits('tbar'), ['custom-1']);
    expect(hits('t bar row'), ['custom-1']);
  });

  test('query words may come in any order', () {
    final choice = buildExerciseChoices(
      local: const [],
      catalog: snapshotOf([cat('builtin.v1.row', 'Seated cable row')]),
    ).single;
    expect(matchesExerciseQuery(choice, 'cable row'), isTrue);
    expect(matchesExerciseQuery(choice, 'row cable'), isTrue);
    expect(matchesExerciseQuery(choice, 'row dumbbell'), isFalse);
  });

  test('query punctuation alone matches everything', () {
    final choice = buildExerciseChoices(
      local: const [],
      catalog: snapshotOf([cat('builtin.v1.row', 'Barbell row')]),
    ).single;
    expect(matchesExerciseQuery(choice, ' - '), isTrue);
  });

  test('choices carry the primary muscles of the catalogue entry', () {
    final choices = buildExerciseChoices(
      local: [local('custom-1', 'Sled push', builtIn: false)],
      catalog: snapshotOf([cat('builtin.v1.row', 'Barbell row')]),
    );
    expect(choices.firstWhere((c) => c.id == 'builtin.v1.row').primaryMuscles, [
      'quads',
    ]);
    expect(
      choices.firstWhere((c) => c.id == 'custom-1').primaryMuscles,
      isEmpty,
    );
  });

  test('equipment labels', () {
    expect(equipmentLabel(['barbell', 'bench']), 'Barbell, Bench');
    expect(equipmentLabel(['pull_up_bar']), 'Pull-up bar');
    expect(equipmentLabel(['ez_bar', 'trap_bar']), 'EZ bar, Trap bar');
    expect(equipmentLabel(['bodyweight']), 'Bodyweight');
    expect(equipmentLabel(['other']), 'Other');
    expect(equipmentLabel(const []), '');
    for (final entry in {
      'dumbbell': 'Dumbbell',
      'kettlebell': 'Kettlebell',
      'machine': 'Machine',
      'cable': 'Cable',
      'band': 'Band',
      'plate': 'Plate',
      'box': 'Box',
      'rings': 'Rings',
      'foam_roller': 'Foam roller',
    }.entries) {
      expect(equipmentLabel([entry.key]), entry.value);
    }
  });

  group('visibleEquipment', () {
    test('drops Other in any position and keeps the order', () {
      expect(visibleEquipment('Bodyweight, Other'), 'Bodyweight');
      expect(visibleEquipment('Other, Barbell, Bench'), 'Barbell, Bench');
      expect(visibleEquipment('Barbell, Other, Bench'), 'Barbell, Bench');
    });

    test('drops Other whatever its case', () {
      expect(visibleEquipment('Bodyweight, other'), 'Bodyweight');
      expect(visibleEquipment('OTHER, Barbell'), 'Barbell');
      expect(visibleEquipment('oThEr'), '');
    });

    test('is empty for Other alone or nothing', () {
      expect(visibleEquipment('Other'), '');
      expect(visibleEquipment(''), '');
    });

    test('leaves other labels unchanged', () {
      expect(visibleEquipment('Barbell, Bench'), 'Barbell, Bench');
      expect(visibleEquipment('Pull-up bar'), 'Pull-up bar');
      expect(visibleEquipment(' Barbell ,  Bench '), 'Barbell, Bench');
    });
  });

  test('catalogue choices carry the snapshot release', () {
    final choices = buildExerciseChoices(
      local: [local('custom-1', 'Sled push', builtIn: false)],
      catalog: snapshotOf([cat('builtin.v1.row', 'Barbell row')]),
    );
    expect(choices.firstWhere((c) => c.id == 'builtin.v1.row').release, 4);
    expect(choices.firstWhere((c) => c.id == 'custom-1').release, isNull);
  });

  test('the weight-and-time and distance modes need release 8', () {
    const before = {'reps_load', 'duration'};
    const all = {'reps_load', 'duration', 'duration_load', 'distance_load'};
    expect(loggableModesFor(null), before);
    expect(loggableModesFor(7), before);
    expect(loggableModesFor(8), all);
    expect(loggableModesFor(9), all);
  });

  final mixed = [
    cat('builtin.v1.a', 'A load'),
    cat('builtin.v1.b', 'B timed', mode: 'duration'),
    cat('builtin.v1.c', 'C reps only', mode: 'reps'),
    cat('builtin.v1.d', 'D timed load', mode: 'duration_load'),
    cat('builtin.v1.e', 'E carry', mode: 'distance_load'),
    cat('builtin.v1.f', 'F future', mode: 'future_mode'),
  ];

  test('only loggable modes are offered from the catalogue', () {
    final choices = buildExerciseChoices(
      local: const [],
      catalog: snapshotOf(mixed, release: 8),
    );
    expect(choices.map((c) => c.id), [
      'builtin.v1.a',
      'builtin.v1.b',
      'builtin.v1.d',
      'builtin.v1.e',
    ]);
  });

  test('before release 8 weight-and-time and distance exercises are hidden, '
      'but ones the account already has still show', () {
    final hidden = buildExerciseChoices(
      local: const [],
      catalog: snapshotOf(mixed, release: 7),
    );
    expect(hidden.map((c) => c.id), ['builtin.v1.a', 'builtin.v1.b']);
    final kept = buildExerciseChoices(
      local: [
        local('builtin.v1.d', 'D timed load', mode: 'duration_load'),
        local(
          'custom-1',
          'Garage carry',
          builtIn: false,
          mode: 'distance_load',
        ),
      ],
      catalog: snapshotOf(mixed, release: 7),
    );
    expect(kept.map((c) => c.id), [
      'builtin.v1.a',
      'builtin.v1.b',
      'builtin.v1.d',
      'custom-1',
    ]);
  });

  test(
    'a non-loggable catalogue exercise stays when a local record exists',
    () {
      final choices = buildExerciseChoices(
        local: [local('builtin.v1.c', 'C reps only', mode: 'reps')],
        catalog: snapshotOf([cat('builtin.v1.c', 'C reps only', mode: 'reps')]),
      );
      expect(choices.single.id, 'builtin.v1.c');
    },
  );

  test('category labels', () {
    const expected = {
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
    for (final entry in expected.entries) {
      expect(categoryLabel(entry.key), entry.value);
    }
    expect(categoryLabel('something_new'), 'something_new');
  });
}
