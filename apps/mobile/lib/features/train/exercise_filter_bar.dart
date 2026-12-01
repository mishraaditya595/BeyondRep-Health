import 'package:flutter/material.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';

const exerciseGroups = ['Chest', 'Back', 'Legs', 'Shoulders', 'Arms', 'Core'];

/// One row: an equipment menu chip, then muscle group chips,, shared by the exercise
/// library page and the picker sheet. A null value means "All".
class ExerciseFilterBar extends StatelessWidget {
  const ExerciseFilterBar({
    required this.group,
    required this.equipment,
    required this.equipmentChoices,
    required this.onGroup,
    required this.onEquipment,
    super.key,
  });

  final String? group;
  final String? equipment;
  final List<String> equipmentChoices;
  final ValueChanged<String?> onGroup;
  final ValueChanged<String?> onEquipment;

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
          for (final name in exerciseGroups) ...[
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
