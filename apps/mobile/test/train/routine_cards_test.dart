import 'dart:io';

import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/train/routine_cards.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late Store store;
  late ProviderContainer container;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-routine-cards-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    container = ProviderContainer(
      overrides: [objectBoxStoreProvider.overrideWithValue(store)],
    );
  });

  tearDown(() {
    container.dispose();
    store.close();
    directory.deleteSync(recursive: true);
  });

  void exercise(String uuid, String name, {int? archivedAtMs}) {
    store.box<ExerciseDefinitionEntity>().put(
      ExerciseDefinitionEntity(
        uuid: uuid,
        name: name,
        createdAtMs: 0,
        updatedAtMs: 0,
        archivedAtMs: archivedAtMs,
      ),
    );
  }

  /// [workouts] maps a plan uuid to its exercise uuids, in routine order.
  void seed(Map<String, List<String>> workouts, {bool active = true}) {
    store.box<TrainingProgramEntity>().put(
      TrainingProgramEntity(
        uuid: 'prog',
        name: 'Synthetic program',
        sourceId: 'custom',
        sourceRelease: 0,
        firstDayWeekday: 1,
        routineVersion: 1,
        isActive: active,
        createdAtMs: 0,
        updatedAtMs: 0,
      ),
    );
    var i = 0;
    for (final entry in workouts.entries) {
      store.box<WorkoutPlanEntity>().put(
        WorkoutPlanEntity(
          uuid: entry.key,
          name: 'Workout ${entry.key}',
          createdAtMs: 0,
          updatedAtMs: 0,
          programUuid: 'prog',
        ),
      );
      store.box<ProgramDayEntity>().put(
        ProgramDayEntity(
          uuid: 'd$i',
          programUuid: 'prog',
          dayIndex: i,
          planUuid: entry.key,
        ),
      );
      for (var p = 0; p < entry.value.length; p++) {
        store.box<PlanExerciseEntity>().put(
          PlanExerciseEntity(
            uuid: '${entry.key}-$p',
            planUuid: entry.key,
            exerciseUuid: entry.value[p],
            position: p,
          ),
        );
      }
      i++;
    }
  }

  test('cards follow routine order with exercise names', () {
    exercise('e1', 'Squat');
    exercise('e2', 'Bench press');
    exercise('e3', 'Row');
    seed({
      'a': ['e1', 'e2'],
      'b': ['e3'],
    });
    final data = container.read(routineCardsProvider)!;
    expect(data.program.name, 'Synthetic program');
    expect(data.cards.map((c) => c.name), ['Workout a', 'Workout b']);
    expect(data.cards[0].preview, 'Squat, Bench press');
    expect(data.cards[0].exerciseCount, 2);
    expect(data.cards[1].preview, 'Row');
  });

  test('exactly one card isNext', () {
    exercise('e1', 'Squat');
    seed({
      'a': ['e1'],
      'b': ['e1'],
      'c': ['e1'],
    });
    final data = container.read(routineCardsProvider)!;
    expect(data.cards.where((c) => c.isNext).map((c) => c.planUuid), ['a']);
  });

  test('empty routine gives no cards', () {
    seed({});
    final data = container.read(routineCardsProvider)!;
    expect(data.cards, isEmpty);
  });

  test('no active program gives null', () {
    seed({
      'a': ['e1'],
    }, active: false);
    expect(container.read(routineCardsProvider), isNull);
  });

  test('an archived exercise still shows its name', () {
    exercise('e1', 'Old lift', archivedAtMs: 5);
    exercise('e2', 'Squat');
    seed({
      'a': ['e1', 'e2', 'missing'],
    });
    final card = container.read(routineCardsProvider)!.cards.single;
    expect(card.preview, 'Old lift, Squat');
  });

  test('routineCountLabel is singular for one', () {
    expect(routineCountLabel(1), '1 exercise');
    expect(routineCountLabel(0), '0 exercises');
    expect(routineCountLabel(6), '6 exercises');
  });
}
