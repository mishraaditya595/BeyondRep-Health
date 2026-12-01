import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../../core/design/layout.dart';
import '../../core/design/page_header.dart';
import '../../core/ids/uuid_factory.dart';
import '../../core/ui/dispose_after_dialog.dart';
import '../catalog/application/catalog_providers.dart';
import '../catalog/domain/catalog_models.dart';
import '../catalog/application/exercise_choices_provider.dart';
import '../catalog/domain/exercise_choices.dart';
import '../catalog/domain/exercise_swap.dart';
import '../programs/domain/program_models.dart';
import '../workouts/data/objectbox_workout_library_repository.dart';
import '../workouts/domain/workout_library_models.dart';
import 'exercise_picker_sheet.dart';
import 'exercise_sheet.dart';
import 'program_builder_state.dart';
import 'program_edit_support.dart';
import 'row_targets_sheet.dart';
import 'swap_exercise_sheet.dart';
import 'train_library_state.dart';

/// Edits one workout of a program: its exercises, order and targets. A null
/// [planUuid] adds a new workout at the end of the routine. Nothing is written
/// until Save, which saves the whole program with one `saveRoutine` call.
class WorkoutEditPage extends ConsumerStatefulWidget {
  const WorkoutEditPage({required this.programUuid, this.planUuid, super.key});

  final String programUuid;

  /// The workout to edit, or null for a new one.
  final String? planUuid;

  @override
  ConsumerState<WorkoutEditPage> createState() => _WorkoutEditPageState();
}

class _WorkoutEditPageState extends ConsumerState<WorkoutEditPage> {
  final _ids = SecureUuidFactory();
  late ProgramBuilderDraft _draft;
  late TrainingProgramRecord _program;
  late String _planUuid;
  String? _defaultName;
  var _definitions = <String, ExerciseRecord>{};
  var _unavailable = false;
  var _saving = false;
  var _allowLeave = false;

  bool get _isNew => widget.planUuid == null;

  int get _index => _draft.workouts.indexWhere((w) => w.planUuid == _planUuid);

  BuilderWorkout get _workout => _draft.workouts[_index];

  @override
  void initState() {
    super.initState();
    try {
      final loaded = loadProgramDraft(ref, widget.programUuid, _ids);
      if (loaded == null) {
        _unavailable = true;
        return;
      }
      _program = loaded.program;
      _draft = loaded.draft;
      _definitions = loadExerciseDefinitions(ref);
      if (_isNew) {
        _defaultName = 'Workout ${_draft.workouts.length + 1}';
        _draft = _draft.addWorkout(_defaultName!);
        if (_draft.workouts.length == loaded.draft.workouts.length) {
          _unavailable = true;
          return;
        }
        _planUuid = _draft.workouts.last.planUuid;
      } else {
        _planUuid = widget.planUuid!;
        if (_index < 0) _unavailable = true;
      }
    } on Object {
      _unavailable = true;
    }
  }

  void _update(ProgramBuilderDraft next) => setState(() => _draft = next);

  String _exerciseName(PlanExerciseRecord row) =>
      _definitions[row.exerciseUuid]?.name ?? 'Exercise';

  bool _timed(PlanExerciseRecord row) =>
      _definitions[row.exerciseUuid]?.inputMode == 'duration' ||
      (_definitions[row.exerciseUuid] == null &&
          row.targetDurationSeconds != null);

  CatalogSnapshot? get _snapshot =>
      safeCatalogState(() => ref.read(catalogStateProvider)).snapshot;

  /// A new workout nobody touched: leaving it needs no question.
  bool get _untouchedNew =>
      _isNew && _workout.rows.isEmpty && _workout.name == _defaultName;

  bool get _canPop => _allowLeave || !_draft.isDirty || _untouchedNew;

  // --- leaving and saving -------------------------------------------------

  Future<void> _leave() async {
    if (_canPop) {
      _pop();
      return;
    }
    final discard = await showNsConfirm(
      context,
      title: 'Discard changes?',
      message: 'What you changed has not been saved.',
      cancelLabel: 'Keep editing',
      confirmLabel: 'Discard',
    );
    if (discard && mounted) {
      setState(() => _allowLeave = true);
      _pop();
    }
  }

  void _pop() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/train');
    }
  }

  Future<void> _onPopInvoked(bool didPop, Object? result) async {
    if (!didPop && mounted) await _leave();
  }

  /// Saves [draft]; true when it was saved and the page is leaving.
  bool _commit(ProgramBuilderDraft draft) {
    final error = saveProgramDraft(
      ref,
      programUuid: widget.programUuid,
      draft: draft,
      expectedUpdatedAtMs: _program.updatedAtMs,
    );
    if (error != null) {
      if (mounted) showNsMessage(context, error);
      return false;
    }
    if (!mounted) return true;
    _allowLeave = true;
    _pop();
    return true;
  }

  void _save() {
    if (_saving) return;
    if (_workout.rows.isEmpty) {
      showNsMessage(
        context,
        'Add an exercise to ${_workout.name.trim()}, or remove it',
      );
      return;
    }
    if (!_draft.isDirty) {
      _pop();
      return;
    }
    setState(() => _saving = true);
    if (!_commit(_draft) && mounted) setState(() => _saving = false);
  }

  // --- workout menu -------------------------------------------------------

  Future<void> _menu() async {
    final choice = await showNsActionSheet<String>(
      context,
      title: _workout.name,
      actions: [
        const NsAction(
          value: 'rename',
          label: 'Rename',
          icon: Icons.edit_outlined,
        ),
        NsAction(
          value: 'duplicate',
          label: 'Duplicate',
          icon: Icons.copy_outlined,
          enabled: _draft.workouts.length < maxProgramWorkouts,
        ),
        const NsAction(
          value: 'remove',
          label: 'Remove workout',
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'rename':
        await _rename();
      case 'duplicate':
        if (_workout.rows.isEmpty) {
          showNsMessage(context, 'Add an exercise first');
          return;
        }
        _commit(_draft.duplicateWorkout(_index));
      case 'remove':
        final yes = await showNsConfirm(
          context,
          title: 'Remove ${_workout.name.trim()}?',
          message:
              'It leaves ${_program.name}. Past workouts stay in your history.',
          confirmLabel: 'Remove',
        );
        if (!yes || !mounted) return;
        if (_isNew) {
          setState(() => _allowLeave = true);
          _pop();
        } else {
          _commit(_draft.removeWorkout(_index));
        }
    }
  }

  Future<void> _rename() async {
    final controller = TextEditingController(text: _workout.name);
    try {
      final text = await showNsDialog<String>(
        context: context,
        builder: (dialogContext) => NsDialog(
          title: 'Rename workout',
          content: NsTextField(
            controller: controller,
            label: 'Name',
            maxLength: 100,
            textCapitalization: TextCapitalization.sentences,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: const Text('Rename'),
            ),
          ],
        ),
      );
      if (text == null || text.trim().isEmpty || !mounted) return;
      _update(_draft.renameWorkout(_index, text.trim()));
    } finally {
      disposeAfterDialog([controller]);
    }
  }

  // --- exercises ----------------------------------------------------------

  Future<void> _addExercises() async {
    final picked = await showExercisesPicker(
      context,
      ref,
      title: 'Add exercises',
    );
    if (picked.isEmpty || !mounted) return;
    setState(() => _definitions = loadExerciseDefinitions(ref));
    _update(_draft.addExercises(_index, picked));
  }

  Future<void> _openRow(PlanExerciseRecord row) async {
    final i = _index;
    final subject = swapSubjectFor(
      definitionUuid: row.exerciseUuid,
      local: _definitions.values.toList(),
      catalog: _snapshot,
    );
    final result = await showExerciseSheet(
      context,
      exerciseName: _exerciseName(row),
      row: row,
      timed: _timed(row),
      canSwap: subject != null,
    );
    if (result == null || !mounted) return;
    switch (result) {
      case ExerciseEdited(:final targets, :final note):
        var draft = _draft.setTargets(
          i,
          row.uuid,
          sets: targets.sets,
          repsMin: targets.repsMin,
          repsMax: targets.repsMax,
          durationSeconds: targets.durationSeconds,
          restSeconds: targets.restSeconds,
        );
        if (note != row.notes) draft = draft.setNote(i, row.uuid, note);
        _update(draft);
      case ExerciseSwapRequested():
        if (subject != null) await _swap(row, subject);
      case ExerciseRemoveRequested():
        _update(_draft.removeExercise(i, row.uuid));
    }
  }

  Future<void> _swap(PlanExerciseRecord row, SwapSubject subject) async {
    final snapshot = _snapshot;
    if (snapshot == null) {
      showNsMessage(
        context,
        'Exercise library is unavailable. Retry when it is ready.',
      );
      return;
    }
    final choice = await showSwapExerciseSheet(
      context,
      ref,
      exerciseName: _exerciseName(row),
      subject: subject,
      excludeIds: {for (final r in _workout.rows) r.exerciseUuid},
    );
    if (choice == null || !mounted) return;
    try {
      final definition = ref
          .read(workoutLibraryRepositoryProvider)
          .materializeCatalogExercise(
            id: choice.id,
            name: choice.name,
            muscleGroup: choice.muscleGroup,
            equipment: equipmentLabel(choice.equipment),
            category: categoryLabel(choice.category),
            mode: choice.mode,
            release: snapshot.release,
            primaryMuscles: choice.primaryMuscles,
            secondaryMuscles: choice.secondaryMuscles,
          );
      ref.invalidate(trainLibraryProvider);
      setState(() => _definitions = loadExerciseDefinitions(ref));
      _update(_draft.swapExercise(_index, row.uuid, definition));
    } on Object {
      if (mounted) {
        showNsMessage(context, 'Could not swap this exercise. Try again.');
      }
    }
  }

  // --- build --------------------------------------------------------------

  Widget _exerciseRow(int position, PlanExerciseRecord row) {
    final i = _index;
    final last = _workout.rows.length - 1;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      key: ValueKey(row.uuid),
      customSemanticsActions: {
        if (position > 0)
          const CustomSemanticsAction(label: 'Move up'): () =>
              _update(_draft.moveExercise(i, position, position - 1)),
        if (position < last)
          const CustomSemanticsAction(label: 'Move down'): () =>
              _update(_draft.moveExercise(i, position, position + 1)),
      },
      child: ReorderableDelayedDragStartListener(
        index: position,
        child: ListTile(
          minTileHeight: 56,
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
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
          title: Text(_exerciseName(row)),
          subtitle: Text(rowTargetsLabel(row)),
          onTap: () => _openRow(row),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_unavailable) {
      return Scaffold(
        appBar: AppBar(leading: NsBackButton(onPressed: _pop)),
        body: const Padding(
          padding: EdgeInsets.all(24),
          child: Text("This workout isn't available."),
        ),
      );
    }
    final workout = _workout;
    final muted = Theme.of(context).extension<BeyondRepColors>()!.muted;
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: _onPopInvoked,
      child: Scaffold(
        appBar: AppBar(
          leading: NsBackButton(onPressed: _leave),
          title: Text(
            workout.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            NsMoreButton(tooltip: 'Workout options', onPressed: _menu),
            Padding(
              padding: const EdgeInsets.only(right: 12, left: 4),
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                navClearedBottomPadding(context),
              ),
              children: [
                if (workout.rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Add the exercises for this workout.',
                      style: TextStyle(color: muted),
                    ),
                  )
                else
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: ReorderableListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      itemCount: workout.rows.length,
                      onReorderItem: (from, to) =>
                          _update(_draft.moveExercise(_index, from, to)),
                      itemBuilder: (context, p) => KeyedSubtree(
                        key: ValueKey(workout.rows[p].uuid),
                        child: _exerciseRow(p, workout.rows[p]),
                      ),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _addExercises,
                    icon: const Icon(Icons.add),
                    label: const Text('Add exercises'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
