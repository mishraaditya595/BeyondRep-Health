import 'package:beyondrep/features/catalog/domain/exercise_choices.dart';
import 'package:beyondrep/features/workouts/domain/non_training.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

ExerciseRecord record({String category = 'Mobility', bool builtIn = true}) =>
    ExerciseRecord(
      uuid: 'builtin.v1.hamstring-stretch',
      name: 'Standing hamstring stretch',
      muscleGroup: 'Legs',
      equipment: 'Bodyweight',
      movementCategory: category,
      inputMode: 'duration',
      isBuiltIn: builtIn,
      updatedAtMs: 1,
    );

WorkoutExerciseRecord exercise(
  String uuid, {
  String muscle = '',
  List<String> primary = const [],
}) => WorkoutExerciseRecord(
  uuid: uuid,
  sessionUuid: 's',
  nameSnapshot: 'Exercise $uuid',
  position: 0,
  muscleSnapshot: muscle,
  primaryMusclesSnapshot: primary,
);

WorkoutSetRecord timed(
  String uuid,
  String exerciseUuid, {
  WorkoutSetKind kind = WorkoutSetKind.warmup,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  int seconds = 300,
}) => WorkoutSetRecord(
  uuid: uuid,
  exerciseUuid: exerciseUuid,
  position: 0,
  kind: kind,
  status: status,
  durationSeconds: status == WorkoutSetStatus.completed ? seconds : null,
  completedAtUtc: status == WorkoutSetStatus.completed
      ? DateTime.utc(2026, 3, 1, 10, 30)
      : null,
);

WorkoutSetRecord lifted(String uuid, String exerciseUuid) => WorkoutSetRecord(
  uuid: uuid,
  exerciseUuid: exerciseUuid,
  position: 0,
  kind: WorkoutSetKind.working,
  status: WorkoutSetStatus.completed,
  reps: 5,
  loadGrams: 60000,
  completedAtUtc: DateTime.utc(2026, 3, 1, 10, 30),
);

WorkoutSessionRecord session(
  List<WorkoutExerciseRecord> exercises,
  List<WorkoutSetRecord> sets, {
  ActivitySummary? activity,
}) => WorkoutSessionRecord(
  uuid: 's',
  name: 'S',
  status: WorkoutStatus.completed,
  startedAtUtc: DateTime.utc(2026, 3, 1, 10),
  completedAtUtc: DateTime.utc(2026, 3, 1, 11),
  originalOffsetMinutes: 0,
  revision: 1,
  exercises: exercises,
  sets: sets,
  activity: activity,
);

void main() {
  group('looksNonTraining', () {
    test('blank group, no muscles and only warm-up sets', () {
      expect(looksNonTraining(exercise('w'), [timed('a', 'w')]), isTrue);
    });

    test('a normal exercise with only warm-up sets does not', () {
      expect(
        looksNonTraining(exercise('b', muscle: 'Chest'), [timed('a', 'b')]),
        isFalse,
      );
      expect(
        looksNonTraining(exercise('b', primary: const ['chest']), [
          timed('a', 'b'),
        ]),
        isFalse,
      );
    });

    test('a working set or no sets at all does not', () {
      expect(
        looksNonTraining(exercise('w'), [
          timed('a', 'w', kind: WorkoutSetKind.working),
        ]),
        isFalse,
      );
      expect(looksNonTraining(exercise('w'), const []), isFalse);
    });
  });

  group('isNonTrainingExercise', () {
    WorkoutExerciseRecord defined(String definition) => WorkoutExerciseRecord(
      uuid: 'w',
      sessionUuid: 's',
      definitionUuid: definition,
      nameSnapshot: 'Exercise w',
      position: 0,
    );
    final custom = ExerciseRecord(
      uuid: 'custom-1',
      name: 'My warm-up circuit',
      muscleGroup: 'Legs',
      equipment: 'Bodyweight',
      movementCategory: 'Custom',
      inputMode: 'duration',
      isBuiltIn: false,
      updatedAtMs: 1,
    );

    test('a training definition wins over a stretch-like shape', () {
      expect(
        isNonTrainingExercise(defined('custom-1'), [
          timed('a', 'w'),
        ], nonTrainingByDefinition: nonTrainingByDefinitionOf([custom])),
        isFalse,
      );
    });

    test('a non-training definition wins over a training shape', () {
      expect(
        isNonTrainingExercise(defined('builtin.v1.hamstring-stretch'), [
          timed('a', 'w', kind: WorkoutSetKind.working),
        ], nonTrainingByDefinition: nonTrainingByDefinitionOf([record()])),
        isTrue,
      );
    });

    test('without a definition the shape decides', () {
      expect(
        isNonTrainingExercise(defined('gone'), [
          timed('a', 'w'),
        ], nonTrainingByDefinition: nonTrainingByDefinitionOf([custom])),
        isTrue,
      );
      expect(isNonTrainingExercise(exercise('w'), [timed('a', 'w')]), isTrue);
    });

    test('a session of a training custom exercise with only warm-up sets '
        'is not stretch-only', () {
      final s = session([defined('custom-1')], [timed('a', 'w')]);
      expect(isNonTrainingOnly(s), isTrue);
      expect(
        isNonTrainingOnly(
          s,
          nonTrainingByDefinition: nonTrainingByDefinitionOf([custom]),
        ),
        isFalse,
      );
    });
  });

  group('isNonTrainingOnly', () {
    test('a session of only non-training exercises', () {
      expect(
        isNonTrainingOnly(session([exercise('w')], [timed('a', 'w')])),
        isTrue,
      );
    });

    test('a mixed session is not', () {
      expect(
        isNonTrainingOnly(
          session(
            [exercise('w'), exercise('b', muscle: 'Chest')],
            [timed('a', 'w'), lifted('c', 'b')],
          ),
        ),
        isFalse,
      );
    });

    test('exercises with nothing completed are left out', () {
      expect(
        isNonTrainingOnly(
          session(
            [exercise('w'), exercise('b', muscle: 'Chest')],
            [
              timed('a', 'w'),
              timed(
                'p',
                'b',
                kind: WorkoutSetKind.working,
                status: WorkoutSetStatus.planned,
              ),
            ],
          ),
        ),
        isTrue,
      );
    });

    test('an empty session or an activity is not', () {
      expect(isNonTrainingOnly(session(const [], const [])), isFalse);
      expect(
        isNonTrainingOnly(
          session(
            const [],
            const [],
            activity: const ActivitySummary(
              kind: ActivityKind.walk,
              indoor: true,
            ),
          ),
        ),
        isFalse,
      );
    });
  });

  group('trainingMinutesOf', () {
    test('wall time less completed warm-up seconds', () {
      final s = session(
        [exercise('w'), exercise('b', muscle: 'Chest')],
        [
          timed('a', 'w', seconds: 600),
          timed('x', 'w', status: WorkoutSetStatus.planned),
          lifted('c', 'b'),
        ],
      );
      expect(trainingMinutesOf(s), 50);
    });

    test('a timed warm-up set of a training exercise is left out too', () {
      // Spec default 8: every completed timed warm-up set is subtracted,
      // also one of a training duration exercise such as a plank.
      final s = session(
        [
          exercise('p', muscle: 'Core', primary: const ['abs']),
        ],
        [
          timed('w', 'p', seconds: 120),
          timed('x', 'p', kind: WorkoutSetKind.working, seconds: 60),
        ],
      );
      expect(isNonTrainingOnly(s), isFalse);
      expect(trainingMinutesOf(s), 58);
    });

    test('never below zero', () {
      final s = session([exercise('w')], [timed('a', 'w', seconds: 4000)]);
      expect(trainingMinutesOf(s), 0);
    });
  });

  test('the non-training label is the mobility category label', () {
    expect(nonTrainingCategoryLabel, 'Mobility');
    expect(nonTrainingCategoryLabel, categoryLabel('mobility'));
  });

  test('a built-in Mobility definition is non-training', () {
    expect(record().isNonTraining, isTrue);
  });

  test('a custom exercise is never non-training', () {
    expect(record(builtIn: false).isNonTraining, isFalse);
  });

  test('a built-in training definition is not non-training', () {
    expect(record(category: 'Core').isNonTraining, isFalse);
  });
}
