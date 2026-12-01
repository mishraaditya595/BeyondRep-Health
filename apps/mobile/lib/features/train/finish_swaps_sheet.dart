import 'package:flutter/material.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import 'finish_reflection_fields.dart';
import 'program_swaps.dart';

/// What [showFinishWithSwapsSheet] returns: whether to update the program
/// workout, and the optional rating.
typedef FinishSwapsResult = ({bool keepInProgram, int? feel, String? note});

/// Finish confirmation for a workout that swapped exercises. Null means keep
/// training; otherwise finish for today only or finish and update the program
/// workout ([FinishSwapsResult.keepInProgram]), with the optional rating.
Future<FinishSwapsResult?> showFinishWithSwapsSheet(
  BuildContext context, {
  required String workoutName,
  required List<ProgramSwap> swaps,
}) => showNsSheet<FinishSwapsResult>(
  context,
  heightFactor: 0.85,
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
  int? _feel;
  String _note = '';

  @override
  Widget build(BuildContext context) {
    final count = widget.swaps.length;
    return FinishSheetFrame(
      onFinish: () => Navigator.pop(context, (
        keepInProgram: update,
        feel: _feel,
        note: _note,
      )),
      children: [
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
              s.fromName.isEmpty ? s.toName : '${s.fromName} → ${s.toName}',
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
        const SizedBox(height: 16),
        FinishReflectionFields(
          feel: _feel,
          note: _note,
          onFeel: (v) => setState(() => _feel = v),
          onNote: (v) => _note = v,
        ),
      ],
    );
  }
}
