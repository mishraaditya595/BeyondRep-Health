import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/objectbox_store_provider.dart';
import '../../../objectbox.g.dart';
import 'training_preference_entities.dart';

/// The user's training preferences on this phone, local only.
abstract interface class TrainingPreferences {
  /// Catalogue equipment ids the user has; empty means no filter.
  Set<String> equipment();

  /// Replaces the saved equipment. `bodyweight` is never stored.
  void setEquipment(Set<String> ids);

  /// Exercise ids the user starred. Ids that no longer exist are the
  /// caller's to ignore.
  Set<String> favouriteExercises();

  /// Stars or unstars one exercise, leaving equipment untouched.
  void setFavourite(String exerciseId, bool favourite);
}

final trainingPreferencesProvider = Provider<TrainingPreferences>(
  (ref) => ObjectBoxTrainingPreferences(ref.watch(objectBoxStoreProvider)),
);

class ObjectBoxTrainingPreferences implements TrainingPreferences {
  ObjectBoxTrainingPreferences(Store store)
    : _box = store.box<TrainingPreferenceEntity>();

  final Box<TrainingPreferenceEntity> _box;

  @override
  Set<String> equipment() {
    final rows = _box.getAll();
    return rows.isEmpty ? <String>{} : rows.first.equipment.toSet();
  }

  @override
  void setEquipment(Set<String> ids) {
    final stored = (ids.where((id) => id != 'bodyweight').toSet().toList()
      ..sort());
    final row = _row();
    row.equipment = stored;
    _box.put(row);
  }

  @override
  Set<String> favouriteExercises() {
    final rows = _box.getAll();
    return rows.isEmpty ? <String>{} : rows.first.favouriteExerciseIds.toSet();
  }

  @override
  void setFavourite(String exerciseId, bool favourite) {
    final row = _row();
    final ids = row.favouriteExerciseIds.toSet();
    if (favourite ? !ids.add(exerciseId) : !ids.remove(exerciseId)) return;
    row.favouriteExerciseIds = ids.toList()..sort();
    _box.put(row);
  }

  TrainingPreferenceEntity _row() {
    final rows = _box.getAll();
    return rows.isEmpty ? TrainingPreferenceEntity() : rows.first;
  }
}

/// The starred exercise ids, kept in step with [TrainingPreferences].
final favouriteExercisesProvider =
    NotifierProvider<FavouriteExercises, Set<String>>(FavouriteExercises.new);

class FavouriteExercises extends Notifier<Set<String>> {
  @override
  Set<String> build() =>
      ref.watch(trainingPreferencesProvider).favouriteExercises();

  void toggle(String exerciseId) {
    final prefs = ref.read(trainingPreferencesProvider);
    prefs.setFavourite(exerciseId, !state.contains(exerciseId));
    state = prefs.favouriteExercises();
  }
}
