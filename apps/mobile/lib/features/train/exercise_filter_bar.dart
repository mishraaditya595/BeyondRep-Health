import 'package:flutter/material.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../catalog/domain/exercise_choices.dart';
import '../catalog/domain/exercise_filter.dart';
import '../workouts/domain/non_training.dart';

const exerciseGroups = ['Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core'];

/// The chip, and the bar's group value, for warm-ups, stretches and other
/// non-training exercises. Exclusive with the muscle group chips.
const mobilityChip = 'Warm-up & mobility';

/// The [ExerciseFilter] for the bar's [group] value.
ExerciseFilter exerciseFilterFor({
  required String? group,
  String? equipment,
  bool favouritesOnly = false,
  Set<String> favourites = const {},
}) => ExerciseFilter(
  group: group == mobilityChip ? null : group,
  mobility: group == mobilityChip,
  equipment: equipment,
  favouritesOnly: favouritesOnly,
  favourites: favourites,
);

/// A list row's subtitle: a non-training exercise reads "Mobility" in place
/// of its muscle group.
String exerciseChoiceSubtitle(ExerciseChoice choice) => [
  choice.nonTraining ? nonTrainingCategoryLabel : choice.muscleGroup,
  choice.equipment,
].where((s) => s.isNotEmpty).join(' · ');

/// One row: a Favourites chip, an equipment menu chip, muscle group chips,
/// then [mobilityChip], shared by the exercise library page and the picker
/// page. A null value means "All".
class ExerciseFilterBar extends StatelessWidget {
  const ExerciseFilterBar({
    required this.group,
    required this.equipment,
    required this.equipmentChoices,
    required this.onGroup,
    required this.onEquipment,
    required this.favouritesOnly,
    required this.onFavourites,
    super.key,
  });

  final String? group;
  final String? equipment;
  final List<String> equipmentChoices;
  final ValueChanged<String?> onGroup;
  final ValueChanged<String?> onEquipment;
  final bool favouritesOnly;
  final ValueChanged<bool> onFavourites;

  Future<void> _pickEquipment(BuildContext context) async {
    final value = await showNsActionSheet<String>(
      context,
      title: 'Equipment',
      actions: [
        const NsAction(value: '', label: 'All equipment'),
        for (final label in equipmentChoices)
          NsAction(value: label, label: label),
      ],
    );
    if (value != null) onEquipment(value.isEmpty ? null : value);
  }

  @override
  Widget build(BuildContext context) {
    final offered = equipmentChoices.contains(equipment);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          NsChip(
            label: 'Favourites',
            selected: favouritesOnly,
            onSelected: onFavourites,
          ),
          const SizedBox(width: 8),
          NsMenuChip(
            label: offered ? equipment! : 'Equipment',
            active: offered,
            onPressed: () => _pickEquipment(context),
          ),
          const SizedBox(width: 8),
          NsChip(
            label: 'All',
            selected: group == null,
            onSelected: (_) => onGroup(null),
          ),
          for (final name in [...exerciseGroups, mobilityChip]) ...[
            const SizedBox(width: 8),
            NsChip(
              label: name,
              selected: group == name,
              onSelected: (on) => onGroup(on ? name : null),
            ),
          ],
        ],
      ),
    );
  }
}
