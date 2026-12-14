import 'package:flutter/material.dart';

import '../../core/design/exercise_image.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../workouts/domain/exercise_measure.dart';
import '../workouts/domain/workout_library_models.dart';
import 'row_targets_sheet.dart';

/// What the exercise sheet asks for when it closes.
sealed class ExerciseSheetResult {}

/// Done: the edited targets and the trimmed note.
final class ExerciseEdited extends ExerciseSheetResult {
  ExerciseEdited(this.targets, this.note);
  final RowTargets targets;
  final String note;
}

final class ExerciseSwapRequested extends ExerciseSheetResult {}

final class ExerciseRemoveRequested extends ExerciseSheetResult {}

/// Sets, reps (or seconds; neither for a distance row), rest, note, Swap and
/// Remove for one exercise row.
/// Dismissing keeps what was changed (as [ExerciseEdited]); null when nothing
/// changed.
Future<ExerciseSheetResult?> showExerciseSheet(
  BuildContext context, {
  required String exerciseName,
  required PlanExerciseRecord row,
  required ExerciseMeasure measure,
  required bool canSwap,
}) async {
  final holder = _EditHolder();
  final result = await showNsSheet<ExerciseSheetResult>(
    context,
    heightFactor: 0.85,
    builder: (_) => _ExerciseSheetBody(
      name: exerciseName,
      row: row,
      measure: measure,
      canSwap: canSwap,
      holder: holder,
    ),
  );
  if (result != null) return result;
  final initial = holder.initial;
  final latest = holder.latest;
  if (initial == null || latest == null) return null;
  final same = latest.targets == initial.targets && latest.note == initial.note;
  return same ? null : latest;
}

/// The sheet body's current and starting values, read after it closes.
class _EditHolder {
  ExerciseEdited? initial;
  ExerciseEdited? latest;
}

class _ExerciseSheetBody extends StatefulWidget {
  const _ExerciseSheetBody({
    required this.name,
    required this.row,
    required this.measure,
    required this.canSwap,
    required this.holder,
  });

  final _EditHolder holder;
  final String name;
  final PlanExerciseRecord row;
  final ExerciseMeasure measure;
  final bool canSwap;

  @override
  State<_ExerciseSheetBody> createState() => _ExerciseSheetBodyState();
}

class _ExerciseSheetBodyState extends State<_ExerciseSheetBody> {
  late int _sets = widget.row.targetSets;
  late int _min = widget.row.targetRepsMin ?? widget.row.targetRepsMax ?? 8;
  late int _max = widget.row.targetRepsMax ?? widget.row.targetRepsMin ?? 12;
  late int _seconds = widget.row.targetDurationSeconds ?? 30;
  late int _rest = widget.row.restSeconds ?? 90;
  late final TextEditingController _note = TextEditingController(
    text: widget.row.notes,
  );

  /// A row saved without rest keeps none until the person changes it.
  late bool _restSet = widget.row.restSeconds != null;

  bool get _reps => widget.measure == ExerciseMeasure.reps;

  ExerciseEdited _current() => ExerciseEdited((
    sets: _sets,
    repsMin: _reps ? _min : null,
    repsMax: _reps ? _max : null,
    durationSeconds: widget.measure == ExerciseMeasure.seconds
        ? _seconds
        : null,
    restSeconds: _restSet ? _rest : null,
  ), _note.text.trim());

  @override
  void initState() {
    super.initState();
    widget.holder.initial = widget.holder.latest = _current();
    _note.addListener(() => widget.holder.latest = _current());
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.holder.latest = _current();
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        20 +
            MediaQuery.paddingOf(context).bottom +
            MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Row(
          children: [
            NsExerciseImage(exerciseId: widget.row.exerciseUuid, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                widget.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        NsStepper(
          label: 'Sets',
          value: _sets,
          min: 1,
          max: 30,
          onChanged: (v) => setState(() => _sets = v),
        ),
        if (widget.measure == ExerciseMeasure.seconds)
          NsStepper(
            label: 'Seconds',
            value: _seconds,
            min: 5,
            max: 3600,
            step: 5,
            onChanged: (v) => setState(() => _seconds = v),
          )
        else if (_reps) ...[
          NsStepper(
            label: 'Fewest reps',
            value: _min,
            min: 1,
            max: 1000,
            onChanged: (v) => setState(() {
              _min = v;
              if (_max < v) _max = v;
            }),
          ),
          NsStepper(
            label: 'Most reps',
            value: _max,
            min: 1,
            max: 1000,
            onChanged: (v) => setState(() {
              _max = v;
              if (_min > v) _min = v;
            }),
          ),
        ],
        NsStepper(
          label: 'Rest',
          value: _rest,
          min: 0,
          max: 3600,
          step: 15,
          format: (v) => _restSet ? restClock(v) : 'Not set',
          onChanged: (v) => setState(() {
            _rest = v;
            _restSet = true;
          }),
        ),
        const SizedBox(height: 12),
        NsTextField(
          controller: _note,
          label: 'Note',
          maxLength: 1000,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (widget.canSwap) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop<ExerciseSheetResult>(
                    context,
                    ExerciseSwapRequested(),
                  ),
                  child: const Text('Swap'),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop<ExerciseSheetResult>(
                  context,
                  ExerciseRemoveRequested(),
                ),
                style: OutlinedButton.styleFrom(foregroundColor: colors.error),
                child: const Text('Remove'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () =>
              Navigator.pop<ExerciseSheetResult>(context, _current()),
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
