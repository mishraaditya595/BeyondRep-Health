import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/train/data/training_preference_entities.dart';
import 'package:beyondrep/features/train/data/training_preferences.dart';
import 'package:beyondrep/objectbox.g.dart';

import 'fixtures/objectbox_pre_favourites.g.dart' as pre_favourites;

void main() {
  test('pre-favourites database upgrades with no favourites', () {
    final dir = Directory.systemTemp.createTempSync('beyondrep-favourites-');
    try {
      final old = Store(
        pre_favourites.getObjectBoxModel(),
        directory: dir.path,
      );
      old.box<TrainingPreferenceEntity>().put(
        TrainingPreferenceEntity(equipment: ['barbell', 'dumbbell']),
      );
      old.close();

      final upgraded = Store(getObjectBoxModel(), directory: dir.path);
      try {
        final prefs = ObjectBoxTrainingPreferences(upgraded);
        expect(prefs.favouriteExercises(), isEmpty);
        expect(prefs.equipment(), {'barbell', 'dumbbell'});
        prefs.setFavourite('builtin.v1.squat', true);
        expect(prefs.favouriteExercises(), {'builtin.v1.squat'});
        expect(prefs.equipment(), {'barbell', 'dumbbell'});
      } finally {
        upgraded.close();
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
