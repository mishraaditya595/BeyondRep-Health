import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/exercise_image.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../../core/design/page_header.dart';
import '../../core/design/section.dart';
import '../catalog/application/catalog_providers.dart';
import '../catalog/application/exercise_choices_provider.dart';
import '../catalog/domain/catalog_filter.dart';
import '../catalog/domain/catalog_models.dart';
import '../catalog/domain/exercise_choices.dart';
import '../catalog/domain/exercise_swap.dart';
import '../workouts/domain/muscles.dart';
import 'data/training_preferences.dart';
import 'exercise_picker_sheet.dart';

const _pageSize = 5;

/// Shows the swap sheet; returns the chosen catalogue exercise or null.
Future<CatalogExercise?> showSwapExerciseSheet(
  BuildContext context,
  WidgetRef ref, {
  required String exerciseName,
  required SwapSubject subject,
  required Set<String> excludeIds,
}) {
  final catalogue =
      safeCatalogState(() => ref.read(catalogStateProvider))
          .snapshot
          ?.exercises ??
      const <CatalogExercise>[];
  final preferences = ref.read(trainingPreferencesProvider);
  return showNsSheet<CatalogExercise>(
    context,
    heightFactor: 0.9,
    builder: (_) => _SwapSheet(
      ref: ref,
      exerciseName: exerciseName,
      subject: subject,
      excludeIds: excludeIds,
      catalogue: catalogue,
      preferences: preferences,
    ),
  );
}

/// Entry icon for a swap; nothing when the exercise cannot be swapped.
class SwapExerciseButton extends StatelessWidget {
  const SwapExerciseButton({
    required this.exerciseName,
    required this.subject,
    required this.onPressed,
    super.key,
  });

  final String exerciseName;
  final SwapSubject? subject;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => subject == null
      ? const SizedBox.shrink()
      : IconButton(
          tooltip: 'Swap $exerciseName',
          onPressed: onPressed,
          icon: const Icon(Icons.swap_horiz),
        );
}

class _SwapSheet extends StatefulWidget {
  const _SwapSheet({
    required this.ref,
    required this.exerciseName,
    required this.subject,
    required this.excludeIds,
    required this.catalogue,
    required this.preferences,
  });

  final WidgetRef ref;
  final String exerciseName;
  final SwapSubject subject;
  final Set<String> excludeIds;
  final List<CatalogExercise> catalogue;
  final TrainingPreferences preferences;

  @override
  State<_SwapSheet> createState() => _SwapSheetState();
}

class _SwapSheetState extends State<_SwapSheet> {
  late Set<String> equipment = widget.preferences.equipment();
  int shown = _pageSize;

  void _toggle(String id) {
    setState(() {
      equipment = equipment.contains(id)
          ? (equipment.toSet()..remove(id))
          : {...equipment, id};
      shown = _pageSize;
    });
    try {
      widget.preferences.setEquipment(equipment);
    } on Object {
      // The choice still filters this sheet; it is just not remembered.
    }
  }

  Future<void> _pickAny() async {
    final record = await showExercisePicker(
      context,
      widget.ref,
      title: 'Pick any exercise',
    );
    if (record == null || !mounted) return;
    if (widget.excludeIds.contains(record.uuid)) {
      showNsMessage(
        context,
        'Pick an exercise that is not already in this workout.',
      );
      return;
    }
    CatalogExercise? match;
    for (final e in widget.catalogue) {
      if (e.id == record.uuid) {
        match = e;
        break;
      }
    }
    if (match == null || match.mode != widget.subject.mode) {
      showNsMessage(context, 'Pick an exercise logged the same way.');
      return;
    }
    // A warm-up or stretch never takes a training exercise's place, or the
    // other way round.
    if (match.nonTraining != widget.subject.nonTraining) {
      showNsMessage(
        context,
        'Warm-ups and stretches swap only with each other.',
      );
      return;
    }
    Navigator.pop(context, match);
  }

  String _subtitle(CatalogExercise e) => [
    equipmentLabel(e.equipment),
    e.primaryMuscles.map(muscleDisplayName).join(', '),
  ].where((s) => s.isNotEmpty).join(' · ');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final options = equipmentFilterOptions([
      for (final e in widget.catalogue) e.equipment,
    ]);
    final candidates = swapCandidates(
      widget.subject,
      widget.catalogue,
      equipment,
      widget.excludeIds,
    );
    final visible = candidates.take(shown).toList();
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text('Swap ${widget.exerciseName}', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (options.isNotEmpty) ...[
          const SectionHeading('Equipment I have'),
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Bodyweight always counts.'),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final id in options)
                NsChip(
                  label: equipmentLabel([id]),
                  selected: equipment.contains(id),
                  onSelected: (_) => _toggle(id),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (candidates.isEmpty) ...[
          const Text('No close match with this equipment.'),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _pickAny,
            style: TextButton.styleFrom(
              minimumSize: const Size(double.infinity, 46),
            ),
            child: const Text('Pick any exercise'),
          ),
        ] else ...[
          for (final e in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: NsListCard(
                icon: Icons.fitness_center,
                thumbnail: NsExerciseImage(exerciseId: e.id, size: 44),
                title: e.name,
                subtitle: _subtitle(e),
                onTap: () => Navigator.pop(context, e),
              ),
            ),
          if (candidates.length > shown)
            TextButton(
              onPressed: () => setState(() => shown += _pageSize),
              style: TextButton.styleFrom(
                minimumSize: const Size(double.infinity, 46),
              ),
              child: const Text('Show more'),
            ),
        ],
      ],
    );
  }
}
