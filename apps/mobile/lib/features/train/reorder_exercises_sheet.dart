import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/exercise_image.dart';
import '../../core/design/page_header.dart';
import '../workouts/domain/workout_models.dart';

/// Shows [exercises] as a short numbered list to drag into a new order.
/// Done returns their UUIDs in the new order; closing any other way returns
/// null.
Future<List<String>?> showReorderExercisesSheet(
  BuildContext context,
  List<WorkoutExerciseRecord> exercises,
) => showNsSheet<List<String>>(
  context,
  enableDrag: false,
  builder: (_) => _ReorderSheet(exercises: exercises),
);

class _ReorderSheet extends StatefulWidget {
  const _ReorderSheet({required this.exercises});

  final List<WorkoutExerciseRecord> exercises;

  @override
  State<_ReorderSheet> createState() => _ReorderSheetState();
}

class _ReorderSheetState extends State<_ReorderSheet> {
  late final List<WorkoutExerciseRecord> _order = [...widget.exercises];

  void _move(int from, int to) =>
      setState(() => _order.insert(to, _order.removeAt(from)));

  Widget _row(int position, WorkoutExerciseRecord exercise) {
    final scheme = Theme.of(context).colorScheme;
    final last = _order.length - 1;
    return ReorderableDelayedDragStartListener(
      index: position,
      child: NsListRow(
        leading: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: MediaQuery.textScalerOf(context).scale(28),
            minHeight: MediaQuery.textScalerOf(context).scale(28),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  '${position + 1}',
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurface),
                ),
              ),
            ),
          ),
        ),
        thumbnail: NsExerciseImage(
          exerciseId: exercise.definitionUuid,
          size: 40,
        ),
        title: exercise.nameSnapshot,
        subtitle: exercise.equipmentSnapshot,
        trailing: ReorderableDragStartListener(
          index: position,
          child: Tooltip(
            message: 'Drag to move ${exercise.nameSnapshot}',
            child: const SizedBox(
              width: 48,
              height: 48,
              child: Icon(Icons.drag_handle),
            ),
          ),
        ),
        customSemanticsActions: {
          if (position > 0)
            const CustomSemanticsAction(label: 'Move up'): () =>
                _move(position, position - 1),
          if (position < last)
            const CustomSemanticsAction(label: 'Move down'): () =>
                _move(position, position + 1),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text(
              'Reorder exercises',
              style: theme.textTheme.titleMedium,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Hold and drag to move an exercise.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.mutedColor,
              ),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: _order.length,
              onReorderItem: _move,
              itemBuilder: (context, p) => KeyedSubtree(
                key: ValueKey(_order[p].uuid),
                child: _row(p, _order[p]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: FilledButton(
              onPressed: () => Navigator.pop<List<String>>(context, [
                for (final e in _order) e.uuid,
              ]),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
    );
  }
}
