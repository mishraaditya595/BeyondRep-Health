import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/exercise_image.dart';
import '../catalog/domain/exercise_choices.dart';

/// An exercise's picture, name and equipment as one header on the workout
/// logger and finished-workout cards: the name (`titleMedium`) and the
/// equipment (one muted `bodySmall` line, without the catch-all `Other`, see
/// [visibleEquipment]) sit centred beside the picture, then the optional
/// [trailing] widget. Both lines wrap in full at large text. With a
/// [definitionUuid] the picture and text are one control that opens the
/// exercise's page; without one they are plain.
class ExerciseHeader extends StatelessWidget {
  const ExerciseHeader({
    required this.name,
    required this.definitionUuid,
    required this.equipment,
    this.thumbnailSize = 52,
    this.trailing,
    super.key,
  });

  final String name;
  final String? definitionUuid;

  /// The stored equipment label; shown through [visibleEquipment].
  final String equipment;
  final double thumbnailSize;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final id = definitionUuid;
    final shown = visibleEquipment(equipment);
    Widget group = Row(
      children: [
        NsExerciseImage(exerciseId: id, size: thumbnailSize),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: theme.textTheme.titleMedium),
              if (shown.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  shown,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.mutedColor,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    if (id != null && id.isNotEmpty) {
      void open() =>
          context.push('/train/exercises/${Uri.encodeComponent(id)}');
      group = Semantics(
        container: true,
        button: true,
        label: 'Open $name',
        value: shown.isEmpty ? null : shown,
        excludeSemantics: true,
        onTap: open,
        child: InkWell(
          onTap: open,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: group,
          ),
        ),
      );
    }
    return Row(
      children: [
        Expanded(child: group),
        ?trailing,
      ],
    );
  }
}
