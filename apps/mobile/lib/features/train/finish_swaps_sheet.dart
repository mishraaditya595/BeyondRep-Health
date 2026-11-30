import 'package:flutter/material.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import 'program_swaps.dart';

/// Finish confirmation for a workout that swapped exercises. Null means keep
/// training, false finish for today only, true finish and update the program
/// workout.
Future<bool?> showFinishWithSwapsSheet(
  BuildContext context, {
  required String workoutName,
  required List<ProgramSwap> swaps,
}) => showNsSheet<bool>(
  context,
  heightFactor: 0.7,
  builder: (_) => FinishSwapsSheet(workoutName: workoutName, swaps: swaps),
);

class FinishSwapsSheet extends StatefulWidget {
  const FinishSwapsSheet({
    required this.workoutName,
    required this.swaps,
    super.key,
  });

  final String workoutName;
  final List<ProgramSwap> swaps;

  @override
  State<FinishSwapsSheet> createState() => _FinishSwapsSheetState();
}

class _FinishSwapsSheetState extends State<FinishSwapsSheet> {
  bool update = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = widget.swaps.length;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            children: [
              Text(
                'Finish workout?',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                count == 1
                    ? 'You swapped 1 exercise:'
                    : 'You swapped $count exercises:',
              ),
              const SizedBox(height: 8),
              for (final s in widget.swaps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    s.fromName.isEmpty
                        ? s.toName
                        : '${s.fromName} → ${s.toName}',
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  NsChip(
                    label: 'Just today',
                    selected: !update,
                    onSelected: (_) => setState(() => update = false),
                  ),
                  NsChip(
                    label: 'Update ${widget.workoutName}',
                    selected: update,
                    onSelected: (_) => setState(() => update = true),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                onPressed: () => Navigator.pop(context, update),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 46),
                ),
                child: const Text('Finish workout'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Keep training'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
