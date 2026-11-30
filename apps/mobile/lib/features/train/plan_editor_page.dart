import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../../core/design/beyondrep_theme.dart';
import '../../core/design/page_header.dart';
import '../../core/ids/uuid_factory.dart';
import '../../core/ui/dispose_after_dialog.dart';
import '../catalog/application/catalog_providers.dart';
import '../catalog/application/exercise_choices_provider.dart';
import '../catalog/domain/exercise_choices.dart';
import '../catalog/domain/catalog_models.dart';
import '../catalog/domain/exercise_swap.dart';
import '../programs/application/program_providers.dart';
import '../programs/data/objectbox_program_repository.dart';
import '../programs/domain/program_models.dart';
import '../programs/domain/program_payload.dart';
import '../workouts/data/objectbox_workout_library_repository.dart';
import '../workouts/domain/durations.dart';
import '../workouts/domain/workout_library_models.dart';
import 'exercise_picker_sheet.dart';
import 'swap_exercise_sheet.dart';
import 'train_library_state.dart';

/// Refuses draft rows the repository would refuse later: an unknown
/// exercise, rep targets on a timed exercise, seconds on a rep exercise
/// ([ArgumentError]) and an archived exercise that was not already in
/// [previousRows] ([ArchivedExercisePlanConflict]).
void checkDraftRows(
  List<PlanExerciseRecord> rows,
  List<ExerciseRecord> definitions, {
  required List<PlanExerciseRecord> previousRows,
}) {
  final byId = {for (final d in definitions) d.uuid: d};
  final previous = {for (final r in previousRows) r.exerciseUuid};
  for (final row in rows) {
    row.validate();
    final definition = byId[row.exerciseUuid];
    if (definition == null) {
      throw ArgumentError('Workout refers to an unknown exercise');
    }
    final timed = definition.inputMode == 'duration';
    if (timed && (row.targetRepsMin != null || row.targetRepsMax != null)) {
      throw ArgumentError('Timed exercise targets seconds, not reps');
    }
    if (!timed && row.targetDurationSeconds != null) {
      throw ArgumentError('Rep exercise targets reps, not seconds');
    }
    if (definition.archivedAtMs != null &&
        !previous.contains(row.exerciseUuid)) {
      throw const ArchivedExercisePlanConflict();
    }
  }
}

class PlanEditorPage extends ConsumerStatefulWidget {
  const PlanEditorPage({
    this.planUuid,
    this.programUuid,
    this.programDay,
    this.returnDraft = false,
    this.initialDraft,
    super.key,
  }) : assert(
         planUuid != null || programUuid != null || returnDraft,
         'A new workout belongs to a program or is a returned draft.',
       ),
       assert(
         programUuid == null ||
             (programDay != null && programDay >= 0 && programDay <= 6),
         'A new program workout needs its day.',
       );

  /// Edit an existing workout.
  final String? planUuid;

  /// A new workout added to this program; pops with the new plan UUID.
  final String? programUuid;

  /// The day (0-6) a new program workout is set on.
  final int? programDay;

  /// Nothing is saved; pops with a [DraftWorkoutSource].
  final bool returnDraft;

  /// Prefill for [returnDraft].
  final DraftWorkoutSource? initialDraft;

  @override
  ConsumerState<PlanEditorPage> createState() => _PlanEditorPageState();
}

class _PlanEditorPageState extends ConsumerState<PlanEditorPage> {
  final name = TextEditingController();
  final description = TextEditingController();
  final uuidFactory = SecureUuidFactory();
  final items = <PlanExerciseRecord>[];
  late final String planUuid;
  int? expectedUpdatedAtMs;
  String? pageError;
  bool saving = false;
  bool _unavailable = false;
  bool _dirty = false;
  bool _allowLeave = false;
  bool _editConflict = false;

  // onChanged is a text change, unlike a TextEditingController listener
  // which also fires on caret movement, focus and selection changes.
  void _markDirty(String _) {
    if (!_dirty && mounted) setState(() => _dirty = true);
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    return showNsConfirm(
      context,
      title: 'Discard unsaved changes?',
      message: 'Changes to this workout have not been saved.',
      cancelLabel: 'Keep editing',
      confirmLabel: 'Discard changes',
    );
  }

  Future<void> _requestExit() async {
    if (await _confirmDiscard() && mounted) {
      setState(() => _allowLeave = true);
      context.pop();
    }
  }

  Future<void> _onPopInvoked(bool didPop, Object? result) async {
    if (!didPop && !_allowLeave && mounted) {
      await _requestExit(); // System back; AppBar back calls _requestExit itself.
    }
  }

  Future<void> _reloadLatest() async {
    if (!await _confirmDiscard() || !mounted) return;
    try {
      final latest = ref
          .read(workoutLibraryRepositoryProvider)
          .getPlan(planUuid);
      if (!mounted) return;
      if (latest == null) {
        setState(() {
          _unavailable = true;
          _editConflict = false;
          pageError = 'This workout was archived or is unavailable.';
        });
        return;
      }
      name.text = latest.name;
      description.text = latest.description;
      setState(() {
        items
          ..clear()
          ..addAll(latest.exercises);
        expectedUpdatedAtMs = latest.updatedAtMs;
        _unavailable = false;
        _dirty = false;
        _editConflict = false;
        pageError = null;
      });
    } catch (_) {
      if (mounted) setState(() => pageError = 'Could not reload the workout.');
    }
  }

  @override
  void initState() {
    super.initState();
    planUuid = widget.planUuid ?? uuidFactory.newId();
    try {
      final repository = ref.read(workoutLibraryRepositoryProvider);
      if (widget.planUuid != null) {
        final existing = repository.getPlan(planUuid);
        if (existing == null) {
          _unavailable = true;
          pageError = 'This workout was archived or is unavailable.';
        } else {
          expectedUpdatedAtMs = existing.updatedAtMs;
          name.text = existing.name;
          description.text = existing.description;
          // Plank rows saved before timed sets carry rep targets, which a
          // timed exercise may not have. Convert them to the 30 s default
          // so the workout can be saved.
          final timedIds = {
            for (final e in repository.listExercises(includeArchived: true))
              if (e.inputMode == 'duration') e.uuid,
          };
          items.addAll(
            existing.exercises.map(
              (row) =>
                  timedIds.contains(row.exerciseUuid) &&
                      row.targetDurationSeconds == null
                  ? PlanExerciseRecord(
                      uuid: row.uuid,
                      exerciseUuid: row.exerciseUuid,
                      position: row.position,
                      targetSets: row.targetSets,
                      targetDurationSeconds: 30,
                      restSeconds: row.restSeconds,
                      notes: row.notes,
                    )
                  : row,
            ),
          );
        }
      } else if (widget.initialDraft case final draft?) {
        name.text = draft.name;
        description.text = draft.description;
        items.addAll(draft.rows);
      }
    } catch (_) {
      _unavailable = true;
      pageError = 'Could not load this workout from local storage.';
    }
  }

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> _addExercise() async {
    if (_unavailable) return;
    final selected = await showExercisePicker(
      context,
      ref,
      title: 'Add exercise',
    );
    if (selected == null || !mounted) return;
    setState(() {
      items.add(
        PlanExerciseRecord(
          uuid: uuidFactory.newId(),
          exerciseUuid: selected.uuid,
          position: items.length,
          targetSets: 3,
          targetRepsMin: selected.inputMode == 'duration' ? null : 8,
          targetRepsMax: selected.inputMode == 'duration' ? null : 12,
          targetDurationSeconds: selected.inputMode == 'duration' ? 30 : null,
          restSeconds: 90,
        ),
      );
      pageError = null;
      _dirty = true;
    });
  }

  SwapSubject? _swapSubject(
    int index,
    List<ExerciseRecord> local,
    CatalogSnapshot? catalog,
  ) => swapSubjectFor(
    definitionUuid: items[index].exerciseUuid,
    local: local,
    catalog: catalog,
  );

  Future<void> _swap(int index, String name, SwapSubject subject) async {
    final snapshot = safeCatalogState(() => ref.read(catalogStateProvider))
        .snapshot;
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
      exerciseName: name,
      subject: subject,
      excludeIds: {for (final item in items) item.exerciseUuid},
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
      setState(() {
        final old = items[index];
        items[index] = PlanExerciseRecord(
          uuid: old.uuid,
          exerciseUuid: definition.uuid,
          position: old.position,
          targetSets: old.targetSets,
          targetRepsMin: old.targetRepsMin,
          targetRepsMax: old.targetRepsMax,
          targetDurationSeconds: old.targetDurationSeconds,
          restSeconds: old.restSeconds,
          notes: old.notes,
        );
        pageError = null;
        _dirty = true;
      });
    } on Object {
      if (mounted) {
        showNsMessage(context, 'Could not swap this exercise. Try again.');
      }
    }
  }

  Future<void> _editTargets(int index) async {
    final old = items[index];
    final definition = ref
        .read(trainLibraryProvider)
        .asData
        ?.value
        .exercises
        .where((e) => e.uuid == old.exerciseUuid)
        .firstOrNull;
    final timed = definition != null
        ? definition.inputMode == 'duration'
        : old.targetDurationSeconds != null;
    final seconds = TextEditingController(
      text: old.targetDurationSeconds?.toString() ?? '',
    );
    final sets = TextEditingController(text: old.targetSets.toString());
    final min = TextEditingController(
      text: old.targetRepsMin?.toString() ?? '',
    );
    final max = TextEditingController(
      text: old.targetRepsMax?.toString() ?? '',
    );
    final rest = TextEditingController(text: old.restSeconds?.toString() ?? '');
    final note = TextEditingController(text: old.notes);
    String? error;
    int? optional(String value) =>
        value.trim().isEmpty ? null : int.tryParse(value.trim()) ?? -1;
    try {
      await showNsDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, updateDialog) => NsDialog(
            title: 'Exercise targets',
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NsTextField(
                      controller: sets,
                      keyboardType: TextInputType.number,
                      label: 'Sets (1–30)',
                    ),
                    const SizedBox(height: 10),
                    if (timed)
                      NsTextField(
                        controller: seconds,
                        keyboardType: TextInputType.number,
                        label: 'Seconds per set (1–3600)',
                      )
                    else ...[
                      NsTextField(
                        controller: min,
                        keyboardType: TextInputType.number,
                        label: 'Minimum reps (optional)',
                      ),
                      const SizedBox(height: 10),
                      NsTextField(
                        controller: max,
                        keyboardType: TextInputType.number,
                        label: 'Maximum reps (optional)',
                      ),
                    ],
                    const SizedBox(height: 10),
                    NsTextField(
                      controller: rest,
                      keyboardType: TextInputType.number,
                      label: 'Rest seconds (optional)',
                    ),
                    const SizedBox(height: 10),
                    NsTextField(
                      controller: note,
                      maxLength: 1000,
                      minLines: 3,
                      maxLines: 3,
                      label: 'Coaching notes (local only)',
                    ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final candidate = PlanExerciseRecord(
                    uuid: old.uuid,
                    exerciseUuid: old.exerciseUuid,
                    position: old.position,
                    targetSets: int.tryParse(sets.text.trim()) ?? -1,
                    targetRepsMin: timed ? null : optional(min.text),
                    targetRepsMax: timed ? null : optional(max.text),
                    targetDurationSeconds: timed
                        ? int.tryParse(seconds.text.trim()) ?? -1
                        : null,
                    restSeconds: optional(rest.text),
                    notes: note.text,
                  );
                  try {
                    candidate.validate();
                    setState(() {
                      items[index] = candidate;
                      _dirty = true;
                    });
                    Navigator.pop(dialogContext);
                  } catch (_) {
                    updateDialog(
                      () => error = timed
                          ? 'Check your sets, seconds and rest time.'
                          : 'Check your sets, rep range and rest time.',
                    );
                  }
                },
                child: const Text('Apply'),
              ),
            ],
          ),
        ),
      );
    } finally {
      disposeAfterDialog([sets, seconds, min, max, rest, note]);
    }
  }

  void _move(int from, int to) {
    if (to < 0 || to >= items.length) return;
    setState(() {
      final moved = items.removeAt(from);
      items.insert(to, moved);
      for (var i = 0; i < items.length; i++) {
        items[i] = items[i].withPosition(i);
      }
      _dirty = true;
    });
  }

  void _remove(int index) {
    setState(() {
      items.removeAt(index);
      for (var i = 0; i < items.length; i++) {
        items[i] = items[i].withPosition(i);
      }
      _dirty = true;
    });
  }

  void _save() {
    if (saving || _unavailable || _editConflict) return;
    setState(() {
      saving = true;
      pageError = null;
    });
    try {
      if (widget.returnDraft) {
        final label = name.text.trim();
        if (label.isEmpty || label.length > 100 || items.length > 100) {
          throw ArgumentError('Invalid workout name or size');
        }
        checkDraftRows(
          items,
          ref
              .read(workoutLibraryRepositoryProvider)
              .listExercises(includeArchived: true),
          previousRows: widget.initialDraft?.rows ?? const [],
        );
        final draft = DraftWorkoutSource(
          name: label,
          description: description.text.trim(),
          rows: List.unmodifiable(items),
        );
        _allowLeave = true;
        context.pop(draft);
        return;
      }
      final programUuid = widget.programUuid;
      if (programUuid != null) {
        final created = ref
            .read(programRepositoryProvider)
            .addWorkout(
              programUuid,
              DraftWorkoutSource(
                name: name.text,
                description: description.text,
                rows: List.unmodifiable(items),
              ),
              dayIndex: widget.programDay!,
              requestUuid: planUuid,
            );
        invalidatePrograms(ref);
        if (mounted) {
          _allowLeave = true;
          context.pop(created);
        }
        return;
      }
      ref
          .read(workoutLibraryRepositoryProvider)
          .savePlan(
            uuid: planUuid,
            name: name.text,
            description: description.text,
            exercises: List.unmodifiable(items),
            expectedUpdatedAtMs: expectedUpdatedAtMs,
          );
      ref.invalidate(trainLibraryProvider);
      if (mounted) {
        _allowLeave = true;
        context.pop();
      }
    } on ProgramWorkoutLimit {
      setState(() => pageError = 'A program can hold up to 30 workouts.');
    } on ProgramTooLargeToBackUp {
      setState(() => pageError = programTooBigMessage);
    } on PlanEditConflict {
      setState(() {
        _editConflict = true;
        pageError =
            'This workout changed while you were editing. '
            'Reload the latest version before saving.';
      });
    } on ArgumentError {
      setState(
        () => pageError = 'Enter a workout name and valid exercise targets.',
      );
    } on ArchivedExercisePlanConflict {
      setState(
        () => pageError =
            'An exercise in this workout was archived. '
            'Remove newly added archived exercises, then try saving again.',
      );
    } catch (_) {
      setState(
        () => pageError =
            'Could not save this workout. Nothing was partially saved.',
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final libraryState = ref.watch(trainLibraryProvider);
    final definitions = libraryState.asData?.value.exercises;
    final byId = {
      for (final d in definitions ?? const <ExerciseRecord>[]) d.uuid: d,
    };
    final missingExerciseLabel = definitions == null
        ? (libraryState.isLoading
              ? 'Loading exercise…'
              : 'Exercise details unavailable')
        : 'Exercise unavailable';
    final catalogSnapshot = safeCatalogState(
      () => ref.watch(catalogStateProvider),
    ).snapshot;
    final muted = Theme.of(context).extension<BeyondRepColors>()!.muted;
    return PopScope(
      canPop: !_dirty || _allowLeave,
      onPopInvokedWithResult: _onPopInvoked,
      child: Scaffold(
        appBar: AppBar(
          leading: NsBackButton(onPressed: _requestExit),
          title: Text(
            widget.planUuid == null && widget.initialDraft == null
                ? 'New workout'
                : 'Edit workout',
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                40 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                Text(
                  'Build the workout',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                Text(
                  'Saved on this device. You can edit it anytime.',
                  style: TextStyle(color: muted),
                ),
                const SizedBox(height: 20),
                NsTextField(
                  controller: name,
                  onChanged: _markDirty,
                  maxLength: 100,
                  textCapitalization: TextCapitalization.words,
                  label: 'Workout name *',
                  hint: 'e.g. Upper Body A',
                ),
                const SizedBox(height: 12),
                NsTextField(
                  controller: description,
                  onChanged: _markDirty,
                  maxLength: 1000,
                  minLines: 2,
                  maxLines: 2,
                  label: 'Description (optional)',
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Exercises',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _unavailable ? null : _addExercise,
                      icon: const Icon(Icons.add),
                      label: const Text('Add'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (items.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(22),
                      child: Text(
                        'No exercises yet. Add a movement from your local catalog.',
                      ),
                    ),
                  ),
                for (var i = 0; i < items.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              byId[items[i].exerciseUuid]?.name ??
                                  missingExerciseLabel,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${items[i].targetSets} sets'
                              '${formatPlanRepTarget(items[i])}'
                              '${items[i].restSeconds == null ? '' : ' · ${items[i].restSeconds}s rest'}',
                              style: TextStyle(color: muted),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                IconButton(
                                  tooltip:
                                      'Move ${byId[items[i].exerciseUuid]?.name ?? 'exercise'} up',
                                  onPressed: i == 0
                                      ? null
                                      : () => _move(i, i - 1),
                                  icon: const Icon(Icons.arrow_upward),
                                ),
                                IconButton(
                                  tooltip:
                                      'Move ${byId[items[i].exerciseUuid]?.name ?? 'exercise'} down',
                                  onPressed: i == items.length - 1
                                      ? null
                                      : () => _move(i, i + 1),
                                  icon: const Icon(Icons.arrow_downward),
                                ),
                                TextButton.icon(
                                  onPressed: () => _editTargets(i),
                                  icon: const Icon(Icons.tune),
                                  label: const Text('Targets'),
                                ),
                                Builder(
                                  builder: (_) {
                                    final name =
                                        byId[items[i].exerciseUuid]?.name ??
                                        'exercise';
                                    final subject = _swapSubject(
                                      i,
                                      byId.values.toList(),
                                      catalogSnapshot,
                                    );
                                    return SwapExerciseButton(
                                      exerciseName: name,
                                      subject: subject,
                                      onPressed:
                                          _unavailable ||
                                              saving ||
                                              subject == null
                                          ? null
                                          : () => _swap(i, name, subject),
                                    );
                                  },
                                ),
                                TextButton.icon(
                                  onPressed: () => _remove(i),
                                  icon: const Icon(Icons.close),
                                  label: const Text('Remove'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                if (pageError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      pageError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (_editConflict && !_unavailable)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: OutlinedButton.icon(
                      onPressed: _reloadLatest,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reload latest workout'),
                    ),
                  ),
                FilledButton.icon(
                  onPressed: saving || _unavailable || _editConflict
                      ? null
                      : _save,
                  icon: saving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text('Save workout'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Human-readable prescription: an upper-only bound must remain visible.
String formatPlanRepTarget(PlanExerciseRecord item) {
  final seconds = item.targetDurationSeconds;
  if (seconds != null) return ' · ${formatDurationSeconds(seconds)}';
  if (item.targetRepsMin == null && item.targetRepsMax == null) return '';
  if (item.targetRepsMin == null) return ' · up to ${item.targetRepsMax} reps';
  if (item.targetRepsMax == null) return ' · ${item.targetRepsMin} reps';
  return ' · ${item.targetRepsMin}–${item.targetRepsMax} reps';
}
