import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/layout.dart';
import '../../core/design/page_header.dart';
import '../../core/design/start_card.dart';
import '../health/application/health_overview.dart';
import '../programs/application/program_providers.dart';
import '../programs/data/objectbox_program_repository.dart';
import '../programs/domain/program_models.dart';
import '../programs/presentation/start_program_workout.dart';
import '../watch/widgets/live_watch_workout_card.dart';
import 'active_workout_state.dart';
import 'plan_fit_widgets.dart';
import 'quick_workout.dart';
import 'routine_cards.dart';
import 'start_activity.dart';
import 'train_library_state.dart';

/// Train: Quick workout and Start activity, the active program's header and
/// one card per routine workout, each with its own Start.
class TrainPage extends ConsumerWidget {
  const TrainPage({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, String route) async {
    await context.push<void>(route);
    invalidatePrograms(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(routineCardsProvider);
    final loadFailed = ref.watch(programsLoadFailedProvider);
    final List<Widget> body;
    if (data != null) {
      body = [
        _ProgramHeader(
          name: data.program.name,
          editRoute: '/train/programs/${data.program.uuid}/edit',
          onOpen: (route) => _open(context, ref, route),
        ),
        const SizedBox(height: 16),
        ?_betterFit(context, ref, data.program.uuid),
        if (data.cards.isEmpty)
          _EmptyRoutineCard(
            programName: data.program.name,
            onAdd: () => _open(
              context,
              ref,
              '/train/programs/${data.program.uuid}/edit',
            ),
          )
        else
          NsResponsiveGrid(
            children: [
              for (final card in data.cards)
                _workoutCard(context, ref, data.program, card),
            ],
          ),
      ];
    } else if (loadFailed) {
      body = [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Could not load your program.'),
                TextButton(
                  onPressed: () => invalidatePrograms(ref),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ];
    } else {
      body = [
        _NoProgramCard(
          onPick: () => _open(context, ref, '/train/programs'),
          onBuild: () => _open(context, ref, '/train/programs/new'),
        ),
      ];
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            28 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const _KeepEnergyFresh(),
            const PageHeader(title: 'Train'),
            const SizedBox(height: 16),
            _TopActions(
              onQuick: () => startQuickWorkout(context, ref),
              onActivity: () => startActivity(context, ref),
            ),
            const SizedBox(height: 16),
            const LiveWatchWorkoutCard(),
            const _ResumeCard(),
            ...body,
          ],
        ),
      ),
    );
  }

  Widget _workoutCard(
    BuildContext context,
    WidgetRef ref,
    TrainingProgramRecord program,
    RoutineCardData card,
  ) {
    void edit() => _open(context, ref, '/train/programs/${program.uuid}/edit');
    return NsStartCard(
      title: card.name,
      preview: card.preview,
      tag: card.isNext ? 'Next' : null,
      primary: card.isNext,
      startLabel: 'Start',
      onStart: () => startProgramWorkoutFlow(
        context,
        ref,
        programUuid: program.uuid,
        planUuid: card.planUuid,
        onFailed: (message) => showNsMessage(context, message),
      ),
      onTap: edit,
      tapHint: 'Edit',
      moreActions: const [
        NsAction(value: 'edit', label: 'Edit'),
        NsAction(value: 'remove', label: 'Remove from program'),
      ],
      onMore: (value) async {
        if (value == 'edit') {
          edit();
          return;
        }
        final yes = await showNsConfirm(
          context,
          title: 'Remove ${card.name}?',
          message:
              'It leaves ${program.name}. Past workouts stay in your history.',
          confirmLabel: 'Remove',
        );
        if (!yes || !context.mounted) return;
        try {
          ref
              .read(programRepositoryProvider)
              .removeWorkout(program.uuid, card.planUuid);
        } on Object {
          showNsMessage(context, 'Could not remove this workout.');
        }
        invalidatePrograms(ref);
      },
    );
  }

  /// The program workout that fits today better than Next, with its Start.
  /// Null without a suggestion or when it is the Next workout itself.
  Widget? _betterFit(BuildContext context, WidgetRef ref, String programUuid) {
    final routine = ref.watch(programRoutineProvider);
    final suggestion = ref.watch(planFitProvider)?.suggestion;
    if (routine == null || suggestion == null) return null;
    final planUuid = suggestion.plan.planUuid;
    if (planUuid == routine.nextPlanUuid) return null;
    final plan = routine.plans.where((p) => p.uuid == planUuid).firstOrNull;
    if (plan == null) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: BetterFitCard(
        name: plan.name,
        suggestion: suggestion,
        onStart: () => startProgramWorkoutFlow(
          context,
          ref,
          programUuid: programUuid,
          planUuid: planUuid,
          onFailed: (message) => showNsMessage(context, message),
        ),
      ),
    );
  }
}

/// The program name with its ⋯ menu, then New program and Explore.
class _ProgramHeader extends StatelessWidget {
  const _ProgramHeader({
    required this.name,
    required this.editRoute,
    required this.onOpen,
  });

  final String name;
  final String editRoute;
  final void Function(String route) onOpen;

  Future<void> _more(BuildContext context) async {
    final value = await showNsActionSheet<String>(
      context,
      title: name,
      actions: const [
        NsAction(value: 'edit', label: 'Edit program'),
        NsAction(value: 'switch', label: 'Switch program'),
      ],
    );
    if (value == null) return;
    onOpen(value == 'edit' ? editRoute : '/train/programs');
  }

  Future<void> _explore(BuildContext context) async {
    final route = await showNsActionSheet<String>(
      context,
      title: 'Explore',
      actions: const [
        NsAction(value: '/train/programs', label: 'Ready-made programs'),
        NsAction(value: '/train/workouts', label: 'Workouts'),
        NsAction(value: '/train/exercises', label: 'Exercise library'),
      ],
    );
    if (route != null) onOpen(route);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            NsMoreButton(
              tooltip: 'Program options',
              onPressed: () => _more(context),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => onOpen('/train/programs/new'),
                child: const Text('New program'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _explore(context),
                child: const Text('Explore'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _EmptyRoutineCard extends StatelessWidget {
  const _EmptyRoutineCard({required this.programName, required this.onAdd});

  final String programName;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add a workout to $programName',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: onAdd,
            style: nsStartButtonStyle,
            child: const Text('Add a workout'),
          ),
        ],
      ),
    ),
  );
}

class _NoProgramCard extends StatelessWidget {
  const _NoProgramCard({required this.onPick, required this.onBuild});

  final VoidCallback onPick;
  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Start with a program',
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'A program gives you a workout each time you train.',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                color: theme.mutedColor,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onPick,
              style: nsStartButtonStyle,
              child: const Text('Pick a program'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: onBuild,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
              ),
              child: const Text('Build your own'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A workout left open: Resume goes first. Recovery problems say so.
class _ResumeCard extends ConsumerWidget {
  const _ResumeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(activeWorkoutProvider);
    return current.when(
      loading: () => const SizedBox(
        height: 32,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                const Text(
                  'Workout recovery needs attention. '
                  'No local data has been deleted.',
                ),
                TextButton(
                  onPressed: () => ref.invalidate(activeWorkoutProvider),
                  child: const Text('Retry recovery'),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (view) => view == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.restore),
                  title: Text('Resume: ${view.session.name}'),
                  subtitle: Text(
                    '${view.session.status.name == 'paused' ? 'Paused' : 'Unfinished'}'
                    ' ${view.session.activity != null ? 'activity' : 'workout'}'
                    ' · pick up where you left off',
                  ),
                  trailing: const Icon(Icons.arrow_forward),
                  onTap: () => context.push('/train/workout'),
                ),
              ),
            ),
    );
  }
}

/// Keeps the energy overview loaded and current while Train is shown, so
/// the low-energy note before a start reads today's score. Draws nothing.
class _KeepEnergyFresh extends ConsumerStatefulWidget {
  const _KeepEnergyFresh();

  @override
  ConsumerState<_KeepEnergyFresh> createState() => _KeepEnergyFreshState();
}

class _KeepEnergyFreshState extends ConsumerState<_KeepEnergyFresh> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshIfStale);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshIfStale());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refreshIfStale() {
    if (!mounted) return;
    ref.read(healthOverviewProvider.notifier).refreshIfStale();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(healthOverviewProvider);
    return const SizedBox.shrink();
  }
}

/// Quick workout and Start activity, two equal neutral buttons side by side,
/// stacked at large text so neither label is squeezed.
class _TopActions extends StatelessWidget {
  const _TopActions({required this.onQuick, required this.onActivity});

  final VoidCallback onQuick;
  final VoidCallback onActivity;

  @override
  Widget build(BuildContext context) {
    final quick = OutlinedButton.icon(
      onPressed: onQuick,
      icon: const Icon(Icons.play_arrow),
      label: const Text('Quick workout'),
    );
    final activity = OutlinedButton.icon(
      onPressed: onActivity,
      icon: const Icon(Icons.directions_run),
      label: const Text('Start activity'),
    );
    final stacked = MediaQuery.textScalerOf(context).scale(1) >= 1.3;
    return KeyedSubtree(
      key: const Key('train-top-actions'),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [quick, const SizedBox(height: 8), activity],
            )
          : Row(
              children: [
                Expanded(child: quick),
                const SizedBox(width: 8),
                Expanded(child: activity),
              ],
            ),
    );
  }
}
