import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/exercise_image.dart';
import '../../core/design/layout.dart';
import '../../core/design/page_header.dart';
import '../../core/design/section.dart';
import '../../core/design/tabs.dart';
import '../catalog/application/exercise_choices_provider.dart';
import '../catalog/application/exercise_image_providers.dart';
import '../catalog/domain/exercise_choices.dart';
import '../progress/muscle_map.dart';
import '../progress/muscle_recovery.dart';
import '../workouts/domain/muscles.dart';
import 'exercise_history_tab.dart';
import 'exercise_summary_section.dart';
import 'favourite_star.dart';
import 'train_library_state.dart';

/// One exercise: its muscles on the body map, equipment, category, input mode
/// and its history in two tabs. Custom exercises have no muscle mapping yet.
class ExerciseDetailPage extends ConsumerWidget {
  const ExerciseDetailPage({
    required this.exerciseId,
    this.embedded = false,
    super.key,
  });

  final String exerciseId;

  /// Shown inside the exercise list's detail pane: no back button.
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(exerciseChoicesProvider);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: embedded ? null : const NsBackButton(),
        title: const Text('Exercise'),
        // Only for an exercise that exists: not while loading, on a load
        // error or for an unknown id.
        actions: [
          if (async.asData?.value.any((c) => c.id == exerciseId) ?? false)
            FavouriteStar(exerciseId: exerciseId),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Padding(
              padding: const EdgeInsets.all(16),
              child: Align(
                alignment: Alignment.topCenter,
                child: InsightCard(
                  icon: Icons.warning_amber_outlined,
                  text: const TextSpan(text: "Couldn't load this exercise."),
                  actionLabel: 'Try again',
                  onAction: () => ref.invalidate(trainLibraryProvider),
                ),
              ),
            ),
            data: (choices) {
              ExerciseChoice? choice;
              for (final c in choices) {
                if (c.id == exerciseId) choice = c;
              }
              if (choice == null) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text("This exercise isn't available."),
                );
              }
              return _Detail(choice: choice);
            },
          ),
        ),
      ),
    );
  }
}

String _modeLabel(String mode) => switch (mode) {
  'reps_load' => 'Reps and weight',
  'duration' => 'Time',
  'duration_load' => 'Weight and time',
  'distance_load' => 'Distance',
  _ => mode,
};

class _Detail extends StatefulWidget {
  const _Detail({required this.choice});

  final ExerciseChoice choice;

  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final choice = widget.choice;
    final muted = Theme.of(context).mutedColor;
    // A plain scroll view, not a ListView: a list item merges its whole
    // subtree into one screen-reader node, which hid the body map label.
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, navClearedBottomPadding(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Hero(exerciseId: choice.id, name: choice.name),
          SectionHeading(choice.name),
          if (choice.aliases.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                choice.aliases.join(' · '),
                style: TextStyle(color: muted),
              ),
            ),
          NsTabs(
            labels: const ['Summary', 'History'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 16),
          if (_tab == 0)
            _SummaryTab(choice: choice)
          else
            ExerciseHistoryView(
              exerciseId: choice.id,
              nonTraining: choice.nonTraining,
            ),
        ],
      ),
    );
  }
}

/// The large drawing above the name. Absent (not a placeholder) when the
/// exercise has none, is still loading or the phone is offline.
class _Hero extends ConsumerWidget {
  const _Hero({required this.exerciseId, required this.name});

  final String exerciseId;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final frames = ref.watch(exerciseImageFramesProvider(exerciseId));
    if (frames.asData?.value.isEmpty ?? true) return const SizedBox.shrink();
    final muted = Theme.of(context).mutedColor;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NsExerciseImage(
            exerciseId: exerciseId,
            semanticLabel: 'Drawing of $name, start and finish position',
            hero: true,
          ),
          const SizedBox(height: 6),
          Text(
            'Exercise drawings: Free Exercise DB, public domain',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

class _SummaryTab extends StatelessWidget {
  const _SummaryTab({required this.choice});

  final ExerciseChoice choice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.mutedColor;
    final catalog = choice.catalog;
    final primary =
        catalog?.primaryMuscles ?? choice.local?.primaryMuscles ?? [];
    final secondary =
        catalog?.secondaryMuscles ?? choice.local?.secondaryMuscles ?? [];
    final mapped = primary.isNotEmpty;
    final category = catalog != null
        ? categoryLabel(catalog.category)
        : choice.local?.movementCategory ?? '';
    final recovery = MuscleRecovery({
      for (final name in secondary)
        ?muscleFromName(name): secondaryMuscleWeight,
      for (final name in primary) ?muscleFromName(name): 1.0,
    });

    final bodyMapLabel =
        'Body map: ${primary.map(muscleDisplayName).join(', ')}'
        '${secondary.isEmpty ? '' : '; secondary ${secondary.map(muscleDisplayName).join(', ')}'}';

    Widget facts(String label, String value) => value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 96,
                  child: Text(label, style: TextStyle(color: muted)),
                ),
                Expanded(child: Text(value)),
              ],
            ),
          );

    Widget muscleList(String title, List<String> names) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final n in names) NsTag(muscleDisplayName(n))],
          ),
        ],
      ),
    );

    Widget figure(BodySide side, String label) => Flexible(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 170),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MuscleMap(side: side, recovery: recovery),
            const SizedBox(height: 8),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );

    if (choice.nonTraining) {
      // A warm-up or stretch: the muscles it targets (a neutral word that also
      // fits foam-roll and balance moves), and no records or chart.
      final targets = choice.targetMuscles.map(muscleDisplayName).join(', ');
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (targets.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('Targets: $targets'),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                "Doesn't count toward recovery, training load or volume.",
                style: TextStyle(color: muted),
              ),
            ),
            facts('Equipment', choice.equipment),
            facts('Category', category),
            facts('Mode', _modeLabel(choice.mode)),
          ],
        ),
      );
    }

    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (mapped) ...[
          muscleList('Primary', primary),
          if (secondary.isNotEmpty) muscleList('Secondary', secondary),
          Semantics(
            label: bodyMapLabel,
            excludeSemantics: true,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                figure(BodySide.front, 'Front'),
                const SizedBox(width: 16),
                figure(BodySide.back, 'Back'),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ] else
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              choice.isCustom
                  ? 'Custom exercise. Edit it to choose its muscles.'
                  : "Muscles aren't mapped yet.",
              style: TextStyle(color: muted),
            ),
          ),
        facts('Group', mapped ? '' : choice.muscleGroup),
        facts('Equipment', choice.equipment),
        facts('Category', category),
        facts('Mode', choice.isCustom ? '' : _modeLabel(choice.mode)),
      ],
    );
    return ExercisePerformanceView(
      exerciseId: choice.id,
      leading: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: about,
      ),
    );
  }
}
