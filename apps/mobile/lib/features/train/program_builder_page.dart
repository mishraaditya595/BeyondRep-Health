import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/clock.dart';
import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../../core/design/page_header.dart';
import '../../core/ids/uuid_factory.dart';
import '../../core/ui/dispose_after_dialog.dart';
import '../catalog/application/catalog_providers.dart';
import '../catalog/application/exercise_choices_provider.dart';
import '../catalog/domain/catalog_models.dart';
import '../catalog/domain/catalog_templates.dart';
import '../catalog/domain/exercise_choices.dart';
import '../catalog/domain/exercise_swap.dart';
import '../programs/application/program_providers.dart';
import '../programs/data/objectbox_program_repository.dart';
import '../programs/domain/program_models.dart';
import '../programs/domain/program_payload.dart';
import '../workouts/data/objectbox_workout_library_repository.dart';
import '../workouts/domain/workout_library_models.dart';
import 'exercise_picker_sheet.dart';
import 'program_builder_state.dart';
import 'exercise_sheet.dart';
import 'row_targets_sheet.dart';
import 'swap_exercise_sheet.dart';
import 'train_library_state.dart';
import 'workout_source_sheet.dart';

const _limitText = 'Up to $maxProgramWorkouts workouts';
const _changedText =
    'This program changed on another phone. Reopen it to edit.';

/// Builds or edits a program on one screen: a name and an ordered list of
/// workouts with their exercises. Nothing is written until Save, which is one
/// atomic `saveRoutine` call.
class ProgramBuilderPage extends ConsumerStatefulWidget {
  const ProgramBuilderPage({this.programUuid, super.key});

  /// The program to edit, or null for a new one.
  final String? programUuid;

  @override
  ConsumerState<ProgramBuilderPage> createState() => _ProgramBuilderPageState();
}

class _ProgramBuilderPageState extends ConsumerState<ProgramBuilderPage> {
  final _ids = SecureUuidFactory();
  final _name = TextEditingController();
  late final String _programUuid = widget.programUuid ?? _ids.newId();
  late ProgramBuilderDraft _draft = ProgramBuilderDraft.blank(ids: _ids);
  TrainingProgramRecord? _program;
  var _definitions = <String, ExerciseRecord>{};
  var _unavailable = false;
  var _saving = false;
  var _allowLeave = false;

  bool get _isNew => widget.programUuid == null;

  @override
  void initState() {
    super.initState();
    try {
      _loadDefinitions();
      if (!_isNew) {
        final program = ref
            .read(programRepositoryProvider)
            .getProgram(_programUuid);
        if (program == null || program.archivedAtMs != null) {
          _unavailable = true;
          return;
        }
        _program = program;
        final plans = ref
            .read(programRepositoryProvider)
            .programPlans(_programUuid);
        _name.text = program.name;
        _draft = ProgramBuilderDraft.loaded(
          ids: _ids,
          name: program.name,
          description: program.description,
          workouts: [
            for (final p in plans)
              BuilderWorkout(
                planUuid: p.uuid,
                name: p.name,
                description: p.description,
                rows: p.exercises,
              ),
          ],
        );
      }
    } on Object {
      _unavailable = true;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _loadDefinitions() {
    _definitions = {
      for (final e
          in ref
              .read(workoutLibraryRepositoryProvider)
              .listExercises(includeArchived: true))
        e.uuid: e,
    };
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

  // --- leaving and saving -------------------------------------------------

  Future<void> _leave() async {
    if (!_draft.isDirty || _allowLeave) {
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

  void _save() {
    if (_saving) return;
    if (_draft.name.trim().isEmpty) {
      showNsMessage(context, 'Give the program a name');
      return;
    }
    for (final w in _draft.workouts) {
      if (w.rows.isEmpty) {
        showNsMessage(
          context,
          'Add an exercise to ${w.name.trim()}, or remove it',
        );
        return;
      }
    }
    setState(() => _saving = true);
    try {
      ref
          .read(programRepositoryProvider)
          .saveRoutine(
            programUuid: _programUuid,
            isNew: _isNew,
            name: _draft.name,
            description: _draft.description,
            workouts: _draft.toRoutine(),
            expectedUpdatedAtMs: _program?.updatedAtMs,
            localToday: ref.read(localNowProvider),
          );
      invalidatePrograms(ref);
      if (!mounted) return;
      _allowLeave = true;
      _pop();
      return;
    } on ProgramChanged {
      showNsMessage(context, _changedText);
    } on ProgramWorkoutLimit {
      showNsMessage(context, _limitText);
    } on ProgramTooLargeToBackUp {
      showNsMessage(context, programTooBigMessage);
    } on Object {
      if (mounted) {
        showNsMessage(
          context,
          'Could not save this program. Nothing was saved.',
        );
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  // --- program menu -------------------------------------------------------

  Future<void> _programMenu() async {
    final program = _program;
    final choice = await showNsActionSheet<String>(
      context,
      actions: [
        NsAction(
          value: 'description',
          label: _draft.description.trim().isEmpty
              ? 'Add description'
              : 'Edit description',
          icon: Icons.notes_outlined,
        ),
        if (program != null && !program.isActive)
          const NsAction(
            value: 'active',
            label: 'Make active',
            icon: Icons.check_circle_outline,
          ),
        if (program != null)
          const NsAction(
            value: 'delete',
            label: 'Delete program',
            icon: Icons.delete_outline,
            destructive: true,
          ),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'description':
        final text = await _askText(
          title: 'Description',
          label: 'Description',
          initial: _draft.description,
          maxLength: 1000,
          multiline: true,
        );
        if (text != null) _update(_draft.withDescription(text.trim()));
      case 'active':
        try {
          ref
              .read(programRepositoryProvider)
              .setActive(_programUuid, true, ref.read(localNowProvider));
          invalidatePrograms(ref);
          setState(
            () => _program = ref
                .read(programRepositoryProvider)
                .getProgram(_programUuid),
          );
          if (mounted) showNsMessage(context, 'Made active');
        } on Object {
          if (mounted) {
            showNsMessage(context, 'Could not make this active. Try again.');
          }
        }
      case 'delete':
        final yes = await showNsConfirm(
          context,
          title: 'Delete this program?',
          message: 'Its workouts are removed too. Workouts you finished stay in your history.',
          confirmLabel: 'Delete',
        );
        if (!yes || !mounted) return;
        try {
          ref
              .read(programRepositoryProvider)
              .archiveProgram(
                _programUuid,
                DateTime.now().toUtc().millisecondsSinceEpoch,
              );
          invalidatePrograms(ref);
          if (!mounted) return;
          _allowLeave = true;
          _pop();
        } on Object {
          if (mounted) {
            showNsMessage(context, 'Could not delete this program. Try again.');
          }
        }
    }
  }

  Future<String?> _askText({
    required String title,
    required String label,
    required String initial,
    required int maxLength,
    bool multiline = false,
    String confirm = 'Save',
  }) async {
    final controller = TextEditingController(text: initial);
    try {
      return await showNsDialog<String>(
        context: context,
        builder: (dialogContext) => NsDialog(
          title: title,
          content: NsTextField(
            controller: controller,
            label: label,
            maxLength: maxLength,
            minLines: multiline ? 3 : 1,
            maxLines: multiline ? 3 : 1,
            textCapitalization: TextCapitalization.sentences,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: Text(confirm),
            ),
          ],
        ),
      );
    } finally {
      disposeAfterDialog([controller]);
    }
  }

  // --- workouts -----------------------------------------------------------

  void _addWorkout() =>
      _update(_draft.addWorkout('Workout ${_draft.workouts.length + 1}'));

  Future<void> _renameWorkout(int i) async {
    final text = await _askText(
      title: 'Rename workout',
      label: 'Name',
      initial: _draft.workouts[i].name,
      maxLength: 100,
      confirm: 'Rename',
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    _update(_draft.renameWorkout(i, text.trim()));
  }

  Future<void> _workoutMenu(int i) async {
    final choice = await showNsActionSheet<String>(
      context,
      title: _draft.workouts[i].name,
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
          label: 'Remove',
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'rename':
        await _renameWorkout(i);
      case 'duplicate':
        _update(_draft.duplicateWorkout(i));
      case 'remove':
        _update(_draft.removeWorkout(i));
    }
  }

  Future<void> _addReadyMade() async {
    final choice = await showReadyMadeSheet(context, ref);
    if (choice == null || !mounted) return;
    try {
      switch (choice) {
        case TemplateChoice(:final template):
          final snapshot = _snapshot;
          if (snapshot == null) {
            showNsMessage(
              context,
              'Ready-made workouts are not available now.',
            );
            return;
          }
          final library = ref.read(workoutLibraryRepositoryProvider);
          final rows = <PlanExerciseRecord>[];
          for (final row in templateRowInputs(template, snapshot)) {
            final e = row.exercise;
            library.materializeCatalogExercise(
              id: e.id,
              name: e.name,
              muscleGroup: e.muscleGroup,
              equipment: e.equipment,
              category: e.category,
              mode: e.mode,
              release: snapshot.release,
              primaryMuscles: e.primaryMuscles,
              secondaryMuscles: e.secondaryMuscles,
            );
            rows.add(
              PlanExerciseRecord(
                uuid: _ids.newId(),
                exerciseUuid: e.id,
                position: rows.length,
                targetSets: row.sets,
                targetRepsMin: row.repsMin,
                targetRepsMax: row.repsMax,
                targetDurationSeconds: row.durationSeconds,
                restSeconds: row.restSeconds,
                notes: row.note,
              ),
            );
          }
          ref.invalidate(trainLibraryProvider);
          _loadDefinitions();
          _update(
            _draft.addWorkoutWithRows(
              template.name,
              template.description,
              rows,
            ),
          );
        case SavedPlanChoice(:final planUuid):
          final plan = ref
              .read(workoutLibraryRepositoryProvider)
              .getPlan(planUuid);
          if (plan == null) {
            showNsMessage(context, 'That workout is no longer available.');
            return;
          }
          _update(
            _draft.addWorkoutWithRows(plan.name, plan.description, [
              for (final row in plan.exercises) _timedFixed(row),
            ]),
          );
      }
    } on Object {
      if (mounted) {
        showNsMessage(context, 'Could not add this workout. Try again.');
      }
    }
  }

  /// Rows saved before timed sets carry rep targets on a timed exercise: use
  /// the 30 s default so the workout can be saved.
  PlanExerciseRecord _timedFixed(PlanExerciseRecord row) {
    final timed = _definitions[row.exerciseUuid]?.inputMode == 'duration';
    if (!timed || row.targetDurationSeconds != null) return row;
    return PlanExerciseRecord(
      uuid: row.uuid,
      exerciseUuid: row.exerciseUuid,
      position: row.position,
      targetSets: row.targetSets,
      targetDurationSeconds: 30,
      restSeconds: row.restSeconds,
      notes: row.notes,
    );
  }

  // --- exercises ----------------------------------------------------------

  Future<void> _addExercises(int i) async {
    final picked = await showExercisesPicker(
      context,
      ref,
      title: 'Add exercises',
    );
    if (picked.isEmpty || !mounted) return;
    _loadDefinitions();
    _update(_draft.addExercises(i, picked));
  }

  Future<void> _exerciseMenu(int i, PlanExerciseRecord row) async {
    final rows = _draft.workouts[i].rows;
    final at = rows.indexWhere((r) => r.uuid == row.uuid);
    final subject = swapSubjectFor(
      definitionUuid: row.exerciseUuid,
      local: _definitions.values.toList(),
      catalog: _snapshot,
    );
    final choice = await showNsActionSheet<String>(
      context,
      title: _exerciseName(row),
      actions: [
        const NsAction(
          value: 'targets',
          label: 'Sets and reps',
          icon: Icons.tune,
        ),
        const NsAction(
          value: 'note',
          label: 'Note',
          icon: Icons.notes_outlined,
        ),
        NsAction(
          value: 'swap',
          label: 'Swap',
          icon: Icons.swap_horiz,
          enabled: subject != null,
        ),
        NsAction(
          value: 'up',
          label: 'Move up',
          icon: Icons.arrow_upward,
          enabled: at > 0,
        ),
        NsAction(
          value: 'down',
          label: 'Move down',
          icon: Icons.arrow_downward,
          enabled: at < rows.length - 1,
        ),
        const NsAction(
          value: 'remove',
          label: 'Remove',
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'targets':
        await _editTargets(i, row);
      case 'note':
        final text = await _askText(
          title: 'Note',
          label: 'Note',
          initial: row.notes,
          maxLength: 1000,
          multiline: true,
        );
        if (text != null) _update(_draft.setNote(i, row.uuid, text.trim()));
      case 'swap':
        await _swap(i, row, subject!);
      case 'up':
        _update(_draft.moveExercise(i, at, at - 1));
      case 'down':
        _update(_draft.moveExercise(i, at, at + 1));
      case 'remove':
        _update(_draft.removeExercise(i, row.uuid));
    }
  }

  Future<void> _editTargets(int i, PlanExerciseRecord row) async {
    final result = await showExerciseSheet(
      context,
      exerciseName: _exerciseName(row),
      row: row,
      timed: _timed(row),
      canSwap: false,
    );
    if (result is! ExerciseEdited || !mounted) return;
    final targets = result.targets;
    var draft = _draft.setTargets(
      i,
      row.uuid,
      sets: targets.sets,
      repsMin: targets.repsMin,
      repsMax: targets.repsMax,
      durationSeconds: targets.durationSeconds,
      restSeconds: targets.restSeconds,
    );
    if (result.note != row.notes) {
      draft = draft.setNote(i, row.uuid, result.note);
    }
    _update(draft);
  }

  Future<void> _swap(int i, PlanExerciseRecord row, SwapSubject subject) async {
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
      excludeIds: {for (final r in _draft.workouts[i].rows) r.exerciseUuid},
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
      _loadDefinitions();
      _update(_draft.swapExercise(i, row.uuid, definition));
    } on Object {
      if (mounted) {
        showNsMessage(context, 'Could not swap this exercise. Try again.');
      }
    }
  }

  // --- build --------------------------------------------------------------

  Widget _exerciseRow(int i, PlanExerciseRecord row) {
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 4),
      minTileHeight: 56,
      title: Text(_exerciseName(row)),
      subtitle: Text(rowTargetsLabel(row)),
      onTap: () => _editTargets(i, row),
      trailing: NsMoreButton(
        tooltip: 'Exercise options for ${_exerciseName(row)}',
        onPressed: () => _exerciseMenu(i, row),
      ),
    );
  }

  Widget _workoutCard(int i) {
    final workout = _draft.workouts[i];
    final theme = Theme.of(context);
    final last = _draft.workouts.length - 1;
    return Semantics(
      customSemanticsActions: {
        if (i > 0)
          const CustomSemanticsAction(label: 'Move up'): () =>
              _update(_draft.moveWorkout(i, i - 1)),
        if (i < last)
          const CustomSemanticsAction(label: 'Move down'): () =>
              _update(_draft.moveWorkout(i, i + 1)),
      },
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: Semantics(
                      container: true,
                      label: 'Reorder ${workout.name}',
                      child: const SizedBox(
                        width: 40,
                        height: 48,
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${i + 1}  ${workout.name}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Rename ${workout.name}',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => _renameWorkout(i),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  NsMoreButton(
                    tooltip: 'Workout options for ${workout.name}',
                    onPressed: () => _workoutMenu(i),
                  ),
                ],
              ),
              for (final row in workout.rows) _exerciseRow(i, row),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _addExercises(i),
                  icon: const Icon(Icons.add),
                  label: const Text('Add exercises'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_unavailable) {
      final deleted = ref.watch(programDeletedElsewhereProvider(_programUuid));
      return Scaffold(
        appBar: AppBar(
          leading: NsBackButton(onPressed: _pop),
          title: const Text('Edit program'),
        ),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: deleted
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('This program was deleted on another device.'),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => context.go('/train/programs'),
                      child: const Text('Back to programs'),
                    ),
                  ],
                )
              : const Text("This program isn't available."),
        ),
      );
    }
    final full = _draft.workouts.length >= maxProgramWorkouts;
    final muted = Theme.of(context).extension<BeyondRepColors>()!.muted;
    return PopScope(
      canPop: !_draft.isDirty || _allowLeave,
      onPopInvokedWithResult: _onPopInvoked,
      child: Scaffold(
        appBar: AppBar(
          leading: NsBackButton(onPressed: _leave),
          title: Text(_isNew ? 'New program' : 'Edit program'),
          actions: [
            NsMoreButton(tooltip: 'Program options', onPressed: _programMenu),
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
                28 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                NsTextField(
                  controller: _name,
                  onChanged: (v) => _update(_draft.rename(v)),
                  maxLength: 100,
                  textCapitalization: TextCapitalization.words,
                  label: 'Name',
                  hint: 'e.g. Push Pull Legs',
                ),
                const SizedBox(height: 12),
                if (_draft.workouts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Add the workouts you want to do, in order.',
                      style: TextStyle(color: muted),
                    ),
                  ),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: _draft.workouts.length,
                  onReorderItem: (from, to) =>
                      _update(_draft.moveWorkout(from, to)),
                  itemBuilder: (context, i) =>
                      ReorderableDelayedDragStartListener(
                        key: ValueKey(_draft.workouts[i].planUuid),
                        index: i,
                        child: _workoutCard(i),
                      ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: full ? null : _addWorkout,
                      icon: const Icon(Icons.add),
                      label: Text(full ? _limitText : 'Add workout'),
                    ),
                    TextButton.icon(
                      onPressed: full ? null : _addReadyMade,
                      icon: const Icon(Icons.library_books_outlined),
                      label: const Text('Use a ready-made workout'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
