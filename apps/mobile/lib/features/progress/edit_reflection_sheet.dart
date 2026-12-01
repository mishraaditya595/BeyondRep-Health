import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../train/finish_reflection_fields.dart';
import '../workouts/data/objectbox_workout_repository.dart';
import '../workouts/domain/workout_models.dart';
import '../workouts/domain/workout_repository.dart';

/// Edit sheet for how a finished workout felt. Pops with true once the change
/// is committed (never before), or with null when closed. A strength workout
/// edits "How did it feel?" and the note, an activity its effort and the note.
Future<bool?> showEditReflectionSheet(
  BuildContext context, {
  required WorkoutSessionRecord session,
}) => showNsInputSheet<bool>(
  context,
  builder: (_) => EditReflectionSheet(session: session),
);

class EditReflectionSheet extends ConsumerStatefulWidget {
  const EditReflectionSheet({required this.session, super.key});

  final WorkoutSessionRecord session;

  @override
  ConsumerState<EditReflectionSheet> createState() =>
      _EditReflectionSheetState();
}

class _EditReflectionSheetState extends ConsumerState<EditReflectionSheet> {
  late WorkoutSessionRecord _session = widget.session;
  late int? _rating = _ratingOf(_session);
  late String _note = _session.note ?? '';
  String? _error;
  bool _saving = false;

  bool get _isActivity => _session.activity != null;

  static int? _ratingOf(WorkoutSessionRecord s) =>
      s.activity != null ? s.activity!.effort : s.feel;

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final repository = ref.read(workoutRepositoryProvider);
    try {
      repository.updateWorkoutReflection(
        sessionUuid: _session.uuid,
        expectedRevision: _session.revision,
        feel: _isActivity ? null : _rating,
        effort: _isActivity ? _rating : null,
        note: _note,
      );
    } on WorkoutRevisionConflict {
      // Reload what is stored now so the user can check it and save again.
      final latest = repository.getSession(_session.uuid);
      if (!mounted) return;
      if (latest == null || latest.status != WorkoutStatus.completed) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        _session = latest;
        _rating = _ratingOf(latest);
        _note = latest.note ?? '';
        _saving = false;
        _error = 'This workout changed. Check and save again.';
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save. Your workout was not changed.';
      });
      return;
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).extension<BeyondRepColors>()!.muted;
    // A new key per revision rebuilds the note field after a reload.
    final fields = _isActivity
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('How hard was it?', style: TextStyle(color: muted)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var n = 1; n <= 10; n++)
                    NsChip(
                      label: '$n',
                      selected: _rating == n,
                      onSelected: (on) =>
                          setState(() => _rating = on ? n : null),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              FinishReflectionFields(
                key: ValueKey(_session.revision),
                showFeel: false,
                note: _note,
                onFeel: (_) {},
                onNote: (v) => _note = v,
              ),
            ],
          )
        : FinishReflectionFields(
            key: ValueKey(_session.revision),
            feel: _rating,
            note: _note,
            onFeel: (v) => setState(() => _rating = v),
            onNote: (v) => _note = v,
          );
    return NsInputSheet(
      title: 'How it felt',
      confirmLabel: 'Save',
      error: _error,
      onConfirm: _saving ? null : _save,
      children: [fields],
    );
  }
}
