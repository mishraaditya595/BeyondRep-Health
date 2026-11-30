import 'package:flutter/material.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../workouts/domain/workout_library_models.dart';

/// What the targets sheet returns for one exercise row.
typedef RowTargets = ({
  int sets,
  int? repsMin,
  int? repsMax,
  int? durationSeconds,
  int? restSeconds,
});

/// "1:30" for 90 seconds.
String restClock(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// "3 × 8–12 · rest 1:30" (or "3 × 30 s" for a timed exercise).
String rowTargetsLabel(PlanExerciseRecord row) {
  final seconds = row.targetDurationSeconds;
  final min = row.targetRepsMin;
  final max = row.targetRepsMax;
  final String what;
  if (seconds != null) {
    what = '${row.targetSets} × $seconds s';
  } else if (min != null && max != null) {
    what = '${row.targetSets} × ${min == max ? '$min' : '$min–$max'}';
  } else if (min != null || max != null) {
    what = '${row.targetSets} × ${min ?? max}';
  } else {
    what = '${row.targetSets} sets';
  }
  final rest = row.restSeconds;
  return rest == null ? what : '$what · rest ${restClock(rest)}';
}

/// Sets, reps (or seconds) and rest as steppers. Returns null on dismiss.
Future<RowTargets?> showRowTargetsSheet(
  BuildContext context, {
  required String exerciseName,
  required PlanExerciseRecord row,
  required bool timed,
}) => showNsSheet<RowTargets>(
  context,
  heightFactor: 0.75,
  builder: (_) => _RowTargetsBody(name: exerciseName, row: row, timed: timed),
);

class _RowTargetsBody extends StatefulWidget {
  const _RowTargetsBody({
    required this.name,
    required this.row,
    required this.timed,
  });

  final String name;
  final PlanExerciseRecord row;
  final bool timed;

  @override
  State<_RowTargetsBody> createState() => _RowTargetsBodyState();
}

class _RowTargetsBodyState extends State<_RowTargetsBody> {
  late int _sets = widget.row.targetSets;
  late int _min = widget.row.targetRepsMin ?? widget.row.targetRepsMax ?? 8;
  late int _max = widget.row.targetRepsMax ?? widget.row.targetRepsMin ?? 12;
  late int _seconds = widget.row.targetDurationSeconds ?? 30;
  late int _rest = widget.row.restSeconds ?? 90;

  /// A row saved without rest keeps none until the person changes it.
  late bool _restSet = widget.row.restSeconds != null;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          widget.name,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        NsStepper(
          label: 'Sets',
          value: _sets,
          min: 1,
          max: 30,
          onChanged: (v) => setState(() => _sets = v),
        ),
        if (widget.timed)
          NsStepper(
            label: 'Seconds',
            value: _seconds,
            min: 5,
            max: 3600,
            step: 5,
            onChanged: (v) => setState(() => _seconds = v),
          )
        else ...[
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
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.pop<RowTargets>(context, (
            sets: _sets,
            repsMin: widget.timed ? null : _min,
            repsMax: widget.timed ? null : _max,
            durationSeconds: widget.timed ? _seconds : null,
            restSeconds: _restSet ? _rest : null,
          )),
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
