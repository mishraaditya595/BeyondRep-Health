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
    final rows = _box.getAll();
    _box.put(
      TrainingPreferenceEntity(
        id: rows.isEmpty ? 0 : rows.first.id,
        equipment: stored,
      ),
    );
  }
}
