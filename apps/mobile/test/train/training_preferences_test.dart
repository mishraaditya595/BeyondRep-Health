import 'dart:io';

import 'package:beyondrep/features/train/data/training_preference_entities.dart';
import 'package:beyondrep/features/train/data/training_preferences.dart';
import 'package:beyondrep/objectbox.g.dart';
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
}
