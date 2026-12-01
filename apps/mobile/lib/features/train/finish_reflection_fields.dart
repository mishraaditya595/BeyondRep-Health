import 'package:flutter/material.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../workouts/domain/workout_reflection.dart';

/// What the strength Finish sheets return for the rating: both optional.
typedef FinishReflection = ({int? feel, String? note});

/// The optional "How did it feel?" 1 to 10 row (same control as the activity
/// effort picker; tapping the chosen number again clears it) and the optional
/// note. [showFeel] is false for an activity, which rates itself with its
/// effort. Never required: the caller finishes whatever these hold.
class FinishReflectionFields extends StatelessWidget {
  const FinishReflectionFields({
    required this.onFeel,
    required this.onNote,
    this.feel,
    this.note = '',
    this.showFeel = true,
    super.key,
  });

  final int? feel;
  final String note;
  final bool showFeel;
  final ValueChanged<int?> onFeel;
  final ValueChanged<String> onNote;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).extension<BeyondRepColors>()!.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showFeel) ...[
          Text('How did it feel?', style: TextStyle(color: muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var n = 1; n <= 10; n++)
                NsChip(
                  label: '$n',
                  selected: feel == n,
                  onSelected: (on) => onFeel(on ? n : null),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        NsTextField(
          label: 'Note',
          initialValue: note,
          maxLength: workoutNoteMaxLength,
          minLines: 2,
          maxLines: 5,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          onChanged: onNote,
        ),
      ],
    );
  }
}

/// Frame of a Finish sheet: a scrolling body, then Finish and Keep training
/// that stay above the keyboard and the safe area.
class FinishSheetFrame extends StatelessWidget {
  const FinishSheetFrame({
    required this.children,
    required this.onFinish,
    super.key,
  });

  final List<Widget> children;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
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
              ...children,
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            16 + (inset > 0 ? inset : MediaQuery.paddingOf(context).bottom),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                onPressed: onFinish,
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

/// Finish confirmation for a workout with no swapped exercises. Null means
/// keep training; otherwise finish with the optional rating.
Future<FinishReflection?> showFinishWorkoutSheet(BuildContext context) =>
    showNsSheet<FinishReflection>(
      context,
      heightFactor: 0.85,
      builder: (_) => const FinishWorkoutSheet(),
    );

class FinishWorkoutSheet extends StatefulWidget {
  const FinishWorkoutSheet({super.key});

  @override
  State<FinishWorkoutSheet> createState() => _FinishWorkoutSheetState();
}

class _FinishWorkoutSheetState extends State<FinishWorkoutSheet> {
  int? _feel;
  String _note = '';

  @override
  Widget build(BuildContext context) => FinishSheetFrame(
    onFinish: () => Navigator.pop(context, (feel: _feel, note: _note)),
    children: [
      const Text('Only recorded sets count toward workout history.'),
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
