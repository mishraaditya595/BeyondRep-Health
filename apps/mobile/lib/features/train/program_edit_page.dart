import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/clock.dart';
import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../../core/design/layout.dart';
import '../../core/design/page_header.dart';
import '../../core/ids/uuid_factory.dart';
import '../../core/ui/dispose_after_dialog.dart';
import '../catalog/application/catalog_providers.dart';
import '../catalog/application/exercise_choices_provider.dart';
import '../catalog/domain/catalog_models.dart';
import '../catalog/domain/catalog_templates.dart';
import '../programs/application/program_providers.dart';
import '../programs/data/objectbox_program_repository.dart';
import '../programs/domain/program_models.dart';
import '../workouts/data/objectbox_workout_library_repository.dart';
import '../workouts/domain/workout_library_models.dart';
import 'program_builder_state.dart';
import 'program_edit_support.dart';
import 'routine_cards.dart';
import 'train_library_state.dart';
import 'workout_source_sheet.dart';

/// A program: its name and its workouts in order. A null [programUuid] shows
/// the small New program form; Create stores an empty program and opens it.
/// Every change here is saved straight away; a workout opens on its own page.
class ProgramEditPage extends ConsumerStatefulWidget {
  const ProgramEditPage({this.programUuid, super.key});

  final String? programUuid;

  @override
  ConsumerState<ProgramEditPage> createState() => _ProgramEditPageState();
}

class _ProgramEditPageState extends ConsumerState<ProgramEditPage> {
  final _ids = SecureUuidFactory();
  final _name = TextEditingController();
  late ProgramBuilderDraft _draft = ProgramBuilderDraft.blank(ids: _ids);
  TrainingProgramRecord? _program;
  var _definitions = <String, ExerciseRecord>{};
  var _unavailable = false;
  var _creating = false;

  bool get _isNew => widget.programUuid == null;

  @override
  void initState() {
    super.initState();
    if (!_isNew) _reload();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Reads the program again from the store.
  void _reload() {
    try {
      final loaded = loadProgramDraft(ref, widget.programUuid!, _ids);
      _definitions = loadExerciseDefinitions(ref);
      if (loaded == null) {
        _unavailable = true;
      } else {
        _program = loaded.program;
        _draft = loaded.draft;
      }
    } on Object {
      _unavailable = true;
    }
    if (mounted) setState(() {});
  }

  void _pop() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/train');
    }
  }

  /// Saves [next] straight away, then shows what the store holds.
  void _commit(ProgramBuilderDraft next) {
    final program = _program;
    if (program == null) return;
    final error = saveProgramDraft(
      ref,
      programUuid: widget.programUuid!,
      draft: next,
      expectedUpdatedAtMs: program.updatedAtMs,
    );
    if (error != null) {
      showNsMessage(
        context,
        error == programChangedText ? programReloadedText : error,
      );
    }
    _reload();
  }

  CatalogSnapshot? get _snapshot =>
      safeCatalogState(() => ref.read(catalogStateProvider)).snapshot;

  // --- new program --------------------------------------------------------

  void _create() {
    if (_creating) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      showNsMessage(context, 'Give the program a name');
      return;
    }
    setState(() => _creating = true);
    final uuid = _ids.newId();
    try {
      ref
          .read(programRepositoryProvider)
          .saveRoutine(
            programUuid: uuid,
            isNew: true,
            name: name,
            description: '',
            workouts: const [],
            localToday: ref.read(localNowProvider),
          );
      invalidatePrograms(ref);
      if (!mounted) return;
      context.pushReplacement('/train/programs/$uuid/edit');
    } on Object {
      if (mounted) {
        showNsMessage(
          context,
          'Could not save this program. Nothing was saved.',
        );
        setState(() => _creating = false);
      }
    }
  }

  // --- program menu -------------------------------------------------------

  Future<void> _programMenu() async {
    final program = _program!;
    final choice = await showNsActionSheet<String>(
      context,
      actions: [
        const NsAction(
          value: 'rename',
          label: 'Rename',
          icon: Icons.edit_outlined,
        ),
        NsAction(
          value: 'description',
          label: _draft.description.trim().isEmpty
              ? 'Add description'
              : 'Edit description',
          icon: Icons.notes_outlined,
        ),
        if (!program.isActive)
          const NsAction(
            value: 'active',
            label: 'Make active',
            icon: Icons.check_circle_outline,
          ),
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
      case 'rename':
        final text = await _askText(
          title: 'Rename program',
          label: 'Name',
          initial: _draft.name,
          maxLength: 100,
          capitalization: TextCapitalization.words,
          confirm: 'Rename',
        );
        if (text == null || text.trim().isEmpty || !mounted) return;
        _commit(_draft.rename(text.trim()));
      case 'description':
        final text = await _askText(
          title: 'Description',
          label: 'Description',
          initial: _draft.description,
          maxLength: 1000,
          multiline: true,
        );
        if (text == null || !mounted) return;
        _commit(_draft.withDescription(text.trim()));
      case 'active':
        try {
          ref
              .read(programRepositoryProvider)
              .setActive(widget.programUuid!, true, ref.read(localNowProvider));
          invalidatePrograms(ref);
          _reload();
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
                widget.programUuid!,
                DateTime.now().toUtc().millisecondsSinceEpoch,
              );
          invalidatePrograms(ref);
          if (mounted) _pop();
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
    TextCapitalization capitalization = TextCapitalization.sentences,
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
            textCapitalization: capitalization,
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

  Future<void> _openWorkout(String path) async {
    await context.push(path);
    if (mounted) _reload();
  }

  Future<void> _addWorkout() async {
    final choice = await showNsActionSheet<String>(
      context,
      actions: const [
        NsAction(value: 'empty', label: 'Empty workout', icon: Icons.add),
        NsAction(
          value: 'ready',
          label: 'Use a ready-made workout',
          icon: Icons.library_books_outlined,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    if (choice == 'empty') {
      await _openWorkout('/train/programs/${widget.programUuid}/workouts/new');
    } else {
      await _addReadyMade();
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
          _definitions = loadExerciseDefinitions(ref);
          _commit(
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
          _commit(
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

  // --- build --------------------------------------------------------------

  Widget _workoutRow(int i, String? nextPlanUuid) {
    final workout = _draft.workouts[i];
    final last = _draft.workouts.length - 1;
    final isNext = workout.planUuid == nextPlanUuid;
    return Semantics(
      customSemanticsActions: {
        if (i > 0)
          const CustomSemanticsAction(label: 'Move up'): () =>
              _commit(_draft.moveWorkout(i, i - 1)),
        if (i < last)
          const CustomSemanticsAction(label: 'Move down'): () =>
              _commit(_draft.moveWorkout(i, i + 1)),
      },
      child: ListTile(
        minTileHeight: 64,
        title: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [Text(workout.name), if (isNext) const NsTag('Next')],
        ),
        subtitle: Text(routineCountLabel(workout.rows.length)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openWorkout(
          '/train/programs/${widget.programUuid}/workouts/${workout.planUuid}',
        ),
      ),
    );
  }

  Widget _newProgram() {
    return Scaffold(
      appBar: AppBar(
        leading: NsBackButton(onPressed: _pop),
        title: const Text('New program'),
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
              NsTextField(
                controller: _name,
                maxLength: 100,
                textCapitalization: TextCapitalization.words,
                label: 'Name',
                hint: 'e.g. Push Pull Legs',
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _creating ? null : _create,
                  child: const Text('Create'),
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
    if (_isNew) return _newProgram();
    final programUuid = widget.programUuid!;
    if (_unavailable) {
      final deleted = ref.watch(programDeletedElsewhereProvider(programUuid));
      return Scaffold(
        appBar: AppBar(
          leading: NsBackButton(onPressed: _pop),
          title: const Text('Program'),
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
    final routine = ref.watch(programRoutineProvider);
    final nextPlanUuid = routine?.program.uuid == programUuid
        ? routine?.nextPlanUuid
        : null;
    final full = _draft.workouts.length >= maxProgramWorkouts;
    final muted = Theme.of(context).extension<BeyondRepColors>()!.muted;
    return Scaffold(
      appBar: AppBar(
        leading: NsBackButton(onPressed: _pop),
        title: Text(_draft.name),
        actions: [
          NsMoreButton(tooltip: 'Program options', onPressed: _programMenu),
          const SizedBox(width: 4),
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
              if (_draft.workouts.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Add the workouts you want to do, in order.',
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
                    itemCount: _draft.workouts.length,
                    onReorderItem: (from, to) =>
                        _commit(_draft.moveWorkout(from, to)),
                    itemBuilder: (context, i) =>
                        ReorderableDelayedDragStartListener(
                          key: ValueKey(_draft.workouts[i].planUuid),
                          index: i,
                          child: _workoutRow(i, nextPlanUuid),
                        ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: full ? null : _addWorkout,
                  icon: const Icon(Icons.add),
                  label: Text(full ? programLimitText : 'Add workout'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
