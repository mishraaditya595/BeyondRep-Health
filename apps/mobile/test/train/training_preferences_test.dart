import 'dart:io';

import 'package:beyondrep/features/train/data/training_preference_entities.dart';
import 'package:beyondrep/features/train/data/training_preferences.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<Directory> dirs;
  late List<Store> stores;

  setUp(() {
    dirs = [];
    stores = [];
  });

  tearDown(() {
    for (final store in stores) {
      if (!store.isClosed()) store.close();
    }
    for (final dir in dirs) {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });

  Directory tempDir() {
    final dir = Directory.systemTemp.createTempSync('training_prefs_');
    dirs.add(dir);
    return dir;
  }

  Store open(Directory dir) {
    final store = Store(getObjectBoxModel(), directory: dir.path);
    stores.add(store);
    return store;
  }

  test('empty by default', () {
    final prefs = ObjectBoxTrainingPreferences(open(tempDir()));
    expect(prefs.equipment(), isEmpty);
  });

  test('set then read', () {
    final prefs = ObjectBoxTrainingPreferences(open(tempDir()));
    prefs.setEquipment({'dumbbell', 'barbell'});
    expect(prefs.equipment(), {'dumbbell', 'barbell'});
    prefs.setEquipment({'kettlebell'});
    expect(prefs.equipment(), {'kettlebell'});
    prefs.setEquipment({});
    expect(prefs.equipment(), isEmpty);
  });

  test('survives store reopen', () {
    final dir = tempDir();
    final first = open(dir);
    ObjectBoxTrainingPreferences(first).setEquipment({'dumbbell', 'barbell'});
    first.close();
    final prefs = ObjectBoxTrainingPreferences(open(dir));
    expect(prefs.equipment(), {'dumbbell', 'barbell'});
  });

  test('bodyweight is dropped', () {
    final store = open(tempDir());
    final prefs = ObjectBoxTrainingPreferences(store);
    prefs.setEquipment({'bodyweight', 'dumbbell'});
    expect(prefs.equipment(), {'dumbbell'});
    final row = store.box<TrainingPreferenceEntity>().getAll().single;
    expect(row.equipment, ['dumbbell']);
  });

  test('ids are stored sorted and de-duplicated in a single row', () {
    final store = open(tempDir());
    final prefs = ObjectBoxTrainingPreferences(store);
    prefs.setEquipment({'dumbbell', 'barbell', 'cable'});
    prefs.setEquipment({'dumbbell', 'barbell', 'cable'});
    final rows = store.box<TrainingPreferenceEntity>().getAll();
    expect(rows, hasLength(1));
    expect(rows.single.equipment, ['barbell', 'cable', 'dumbbell']);
  });

  test('two account stores do not share equipment', () {
    final a = ObjectBoxTrainingPreferences(open(tempDir()));
    final b = ObjectBoxTrainingPreferences(open(tempDir()));
    a.setEquipment({'dumbbell'});
    expect(a.equipment(), {'dumbbell'});
    expect(b.equipment(), isEmpty);
    b.setEquipment({'barbell'});
    expect(a.equipment(), {'dumbbell'});
    expect(b.equipment(), {'barbell'});
  });

  test('setFavourite adds and removes', () {
    final store = open(tempDir());
    final prefs = ObjectBoxTrainingPreferences(store);
    expect(prefs.favouriteExercises(), isEmpty);
    prefs.setFavourite('b', true);
    prefs.setFavourite('a', true);
    prefs.setFavourite('a', true);
    expect(prefs.favouriteExercises(), {'a', 'b'});
    expect(
      store
          .box<TrainingPreferenceEntity>()
          .getAll()
          .single
          .favouriteExerciseIds,
      ['a', 'b'],
    );
    prefs.setFavourite('a', false);
    expect(prefs.favouriteExercises(), {'b'});
    prefs.setFavourite('missing', false);
    expect(prefs.favouriteExercises(), {'b'});
  });

  test('favourites survive a store reopen', () {
    final dir = tempDir();
    final first = open(dir);
    ObjectBoxTrainingPreferences(first).setFavourite('a', true);
    first.close();
    final prefs = ObjectBoxTrainingPreferences(open(dir));
    expect(prefs.favouriteExercises(), {'a'});
  });

  test('equipment and favourites keep each other', () {
    final prefs = ObjectBoxTrainingPreferences(open(tempDir()));
    prefs.setEquipment({'dumbbell'});
    prefs.setFavourite('a', true);
    prefs.setEquipment({'barbell'});
    expect(prefs.favouriteExercises(), {'a'});
    expect(prefs.equipment(), {'barbell'});

    final other = ObjectBoxTrainingPreferences(open(tempDir()));
    other.setFavourite('b', true);
    other.setEquipment({'cable'});
    expect(other.equipment(), {'cable'});
    expect(other.favouriteExercises(), {'b'});
    other.setFavourite('c', true);
    expect(other.equipment(), {'cable'});
  });

  test('accounts are separate for favourites', () {
    final a = ObjectBoxTrainingPreferences(open(tempDir()));
    final b = ObjectBoxTrainingPreferences(open(tempDir()));
    a.setFavourite('x', true);
    expect(a.favouriteExercises(), {'x'});
    expect(b.favouriteExercises(), isEmpty);
  });

  test('favouriteExercisesProvider toggles through preferences', () {
    final prefs = ObjectBoxTrainingPreferences(open(tempDir()));
    final container = ProviderContainer(
      overrides: [trainingPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    expect(container.read(favouriteExercisesProvider), isEmpty);
    container.read(favouriteExercisesProvider.notifier).toggle('a');
    expect(container.read(favouriteExercisesProvider), {'a'});
    expect(prefs.favouriteExercises(), {'a'});
    container.read(favouriteExercisesProvider.notifier).toggle('a');
    expect(container.read(favouriteExercisesProvider), isEmpty);
  });
}
