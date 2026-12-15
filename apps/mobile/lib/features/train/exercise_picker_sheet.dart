import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/exercise_image.dart';
import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../../core/design/page_header.dart';
import '../../core/ids/uuid_factory.dart';
import '../catalog/application/catalog_providers.dart';
import '../catalog/application/exercise_choices_provider.dart';
import '../catalog/data/catalog_repository.dart';
import '../catalog/domain/exercise_choices.dart';
import '../catalog/domain/exercise_filter.dart';
import '../workouts/data/objectbox_workout_library_repository.dart';
import '../workouts/domain/workout_library_models.dart';
import 'custom_exercise_sheet.dart';
import 'data/training_preferences.dart';
import 'exercise_filter_bar.dart';
import 'favourite_star.dart';
import 'train_library_state.dart';

const catalogUnavailableCopy =
    "The exercise library hasn't downloaded yet. "
    'Your own exercises and the basics still work.';

Future<void> retryCatalogDownload(WidgetRef ref) async {
  try {
    await ref.read(catalogRepositoryProvider).refresh(force: true);
  } on Object {
    // The status banner keeps showing; nothing else depends on this call.
  }
}

/// The account's own definition of [choice]: a catalogue exercise is copied
/// into this account's library (idempotent), using the release the user saw,
/// so an older local copy is refreshed and an up-to-date one is not written.
/// Local-only exercises (custom, or built-ins the catalogue no longer lists)
/// are used as they are. Null, with a message, when the copy fails.
ExerciseRecord? _materialize(
  BuildContext context,
  WidgetRef ref,
  ExerciseChoice choice,
) {
  final catalog = choice.catalog;
  final release = choice.release;
  if (catalog == null || release == null) return choice.local;
  try {
    final record = ref
        .read(workoutLibraryRepositoryProvider)
        .materializeCatalogExercise(
          id: catalog.id,
          name: catalog.name,
          muscleGroup: catalog.muscleGroup,
          equipment: choice.equipment,
          category: categoryLabel(catalog.category),
          mode: catalog.mode,
          release: release,
          primaryMuscles: catalog.primaryMuscles,
          secondaryMuscles: catalog.secondaryMuscles,
        );
    ref.invalidate(trainLibraryProvider);
    return record;
  } on Object {
    if (context.mounted) {
      showNsMessage(context, "Couldn't add that exercise.");
    }
    return null;
  }
}

/// One picker over catalogue and local exercises. A catalogue exercise is
/// copied into this account's library when it is picked (idempotent); the
/// returned record is always the account's own local definition.
Future<ExerciseRecord?> showExercisePicker(
  BuildContext context,
  WidgetRef ref, {
  required String title,
}) async {
  final choice = await pushNsFullPage<ExerciseChoice>(
    context,
    builder: (_) => _ExercisePickerBody(title: title),
  );
  if (choice == null || !context.mounted) return null;
  return _materialize(context, ref, choice);
}

/// The same picker with ticks: tap exercises to select them, then "Add n".
/// Returns the account's own definitions in tick order, or an empty list on
/// back. An exercise that cannot be copied is left out.
Future<List<ExerciseRecord>> showExercisesPicker(
  BuildContext context,
  WidgetRef ref, {
  required String title,
}) async {
  final choices = await pushNsFullPage<List<ExerciseChoice>>(
    context,
    builder: (_) => _ExercisePickerBody(title: title, multiple: true),
  );
  if (choices == null || !context.mounted) return const [];
  return [for (final choice in choices) ?_materialize(context, ref, choice)];
}

class _ExercisePickerBody extends ConsumerStatefulWidget {
  const _ExercisePickerBody({required this.title, this.multiple = false});

  final String title;

  /// Ticks and an "Add n" button instead of one tap.
  final bool multiple;

  @override
  ConsumerState<_ExercisePickerBody> createState() =>
      _ExercisePickerBodyState();
}

class _ExercisePickerBodyState extends ConsumerState<_ExercisePickerBody> {
  String query = '';
  String? group;
  String? equipment;
  bool favouritesOnly = false;

  /// Ticked choices in the order they were ticked ([_ExercisePickerBody.multiple]).
  final selected = <ExerciseChoice>[];

  void _toggle(ExerciseChoice choice) => setState(() {
    final index = selected.indexWhere((c) => c.id == choice.id);
    if (index >= 0) {
      selected.removeAt(index);
    } else {
      selected.add(choice);
    }
  });

  /// Opens the custom exercise form, saves the result to the library and
  /// uses it at once: ticked when picking several, returned when picking one.
  Future<void> _create(String name) async {
    ExerciseRecord? created;
    await showNsInputSheet<void>(
      context,
      builder: (_) => CustomExerciseSheet(
        initialName: name,
        modes: loggableModesFor(
          safeCatalogState(() => ref.read(catalogStateProvider))
              .snapshot
              ?.release,
        ),
        onSave: (name, primaryMuscles, secondaryMuscles, equipment, mode) {
          created = ref
              .read(workoutLibraryRepositoryProvider)
              .saveCustomExercise(
                uuid: SecureUuidFactory().newId(),
                name: name,
                primaryMuscles: primaryMuscles,
                secondaryMuscles: secondaryMuscles,
                equipment: equipment,
                mode: mode,
              );
          ref.invalidate(trainLibraryProvider);
        },
      ),
    );
    final record = created;
    if (record == null || !mounted) return;
    final choice = ExerciseChoice(
      id: record.uuid,
      name: record.name,
      aliases: const [],
      muscleGroup: record.muscleGroup,
      equipment: record.equipment,
      mode: record.inputMode,
      isCustom: true,
      primaryMuscles: record.primaryMuscles,
      local: record,
    );
    if (widget.multiple) {
      setState(() => selected.add(choice));
    } else {
      Navigator.pop(context, choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = ref.watch(exerciseChoicesProvider);
    final favourites = ref.watch(favouriteExercisesProvider);
    final equipmentChoices = equipmentOptions(
      choices.asData?.value ?? const [],
    );
    final status = safeCatalogState(() => ref.watch(catalogStateProvider))
        .status;
    final muted = Theme.of(context).mutedColor;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: const NsBackButton(),
        leadingWidth: 64,
        title: Text(widget.title),
        actions: [
          if (widget.multiple)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: FilledButton(
                onPressed: selected.isEmpty
                    ? null
                    : () => Navigator.pop(context, List.of(selected)),
                child: Text(
                  selected.isEmpty ? 'Add' : 'Add ${selected.length}',
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: NsTextField(
                    onChanged: (text) => setState(() => query = text),
                    prefixIcon: Icons.search,
                    hint: 'Search exercises',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: ExerciseFilterBar(
                    group: group,
                    equipment: equipment,
                    equipmentChoices: equipmentChoices,
                    onGroup: (value) => setState(() => group = value),
                    onEquipment: (value) => setState(() => equipment = value),
                    favouritesOnly: favouritesOnly,
                    onFavourites: (value) =>
                        setState(() => favouritesOnly = value),
                  ),
                ),
                Expanded(
                  child: choices.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => Padding(
                      padding: const EdgeInsets.all(16),
                      child: InsightCard(
                        icon: Icons.warning_amber_outlined,
                        text: const TextSpan(
                          text: "Couldn't load the exercise library.",
                        ),
                        actionLabel: 'Try again',
                        onAction: () => ref.invalidate(trainLibraryProvider),
                      ),
                    ),
                    data: (all) {
                      final filter = exerciseFilterFor(
                        group: group,
                        equipment: equipmentChoices.contains(equipment)
                            ? equipment
                            : null,
                        favouritesOnly: favouritesOnly,
                        favourites: favourites,
                      );
                      final matching = all
                          .where(
                            (choice) =>
                                filter.matches(choice) &&
                                matchesExerciseQuery(choice, query),
                          )
                          .toList();
                      final visible = query.trim().isEmpty
                          ? favouritesFirst(matching, favourites)
                          : matching;
                      // The status note scrolls with the list so large text
                      // never squeezes the list out of a short screen.
                      final notes = <Widget>[
                        NsListRow(
                          icon: Icons.add,
                          title: 'Create custom exercise',
                          subtitle: '',
                          onTap: () => _create(query.trim()),
                        ),
                        if (status == CatalogStatus.unavailable) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              catalogUnavailableCopy,
                              style: TextStyle(color: muted),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: TextButton(
                                onPressed: () => retryCatalogDownload(ref),
                                child: const Text('Try again'),
                              ),
                            ),
                          ),
                        ],
                        if (visible.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              children: [
                                Text(
                                  favouritesOnly &&
                                          !all.any(
                                            (c) => favourites.contains(c.id),
                                          )
                                      ? noFavouritesCopy
                                      : 'No matching exercises.',
                                ),
                                if (query.trim().isNotEmpty)
                                  TextButton(
                                    onPressed: () => _create(query.trim()),
                                    child: Text('Create "${query.trim()}"'),
                                  ),
                              ],
                            ),
                          ),
                      ];
                      return ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.only(bottom: 16),
                        itemCount: notes.length + visible.length,
                        itemBuilder: (context, index) {
                          if (index < notes.length) return notes[index];
                          final choice = visible[index - notes.length];
                          final ticked = selected.any((c) => c.id == choice.id);
                          return NsListRow(
                            icon: choice.isCustom
                                ? Icons.edit_note
                                : Icons.fitness_center,
                            thumbnail: NsExerciseImage(
                              exerciseId: choice.id,
                              size: 40,
                            ),
                            title: choice.name,
                            subtitle: exerciseChoiceSubtitle(choice),
                            action: FavouriteStar(exerciseId: choice.id),
                            trailing: widget.multiple
                                ? Icon(
                                    ticked
                                        ? Icons.check_circle
                                        : Icons.radio_button_unchecked,
                                    color: ticked ? scheme.primary : null,
                                  )
                                : const Icon(Icons.add_circle_outline),
                            selected: widget.multiple ? ticked : null,
                            onTap: widget.multiple
                                ? () => _toggle(choice)
                                : () => Navigator.pop(context, choice),
                          );
                        },
                      );
                    },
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
