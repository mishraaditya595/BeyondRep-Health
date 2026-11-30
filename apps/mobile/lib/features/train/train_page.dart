import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/clock.dart';
import '../../core/date_labels.dart';
import '../../core/design/layout.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/beyondrep_theme.dart';
import '../../core/design/page_header.dart';
import '../../core/design/section.dart';
import '../health/application/health_overview.dart';
import '../programs/application/program_providers.dart';
import '../programs/presentation/start_program_workout.dart';
import '../progress/domain/progress_overview.dart';
import '../watch/widgets/live_watch_workout_card.dart';
import 'active_workout_state.dart';
import 'plan_fit_widgets.dart';
import 'train_library_state.dart';
import 'quick_workout.dart';
import 'start_activity.dart';

class TrainPage extends ConsumerWidget {
  const TrainPage({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, String route) async {
    await context.push<void>(route);
    invalidatePrograms(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(localNowProvider);
    final colors = Theme.of(context).extension<BeyondRepColors>()!;
    final card = ref.watch(activeProgramCardProvider);
    final programNext = card != null && card.nextWorkout != null;
    final startSection = <Widget>[
      const SectionHeading('Start training'),
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: programNext
              ? _programStart(context, ref, card, colors)
              : _noWorkoutStart(context, ref, colors, card: card),
        ),
      ),
      const SizedBox(height: 10),
      Consumer(
        builder: (context, ref, _) {
          final current = ref.watch(activeWorkoutProvider);
          return current.when(
            loading: () => const SizedBox(
              height: 32,
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => Card(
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
            data: (view) => view == null
                ? const SizedBox.shrink()
                : Card(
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
          );
        },
      ),
    ];
    final programSection = <Widget>[
      if (card != null) ...[
        const SectionHeading('Your program'),
        NsListCard(
          icon: Icons.event_repeat_outlined,
          title: card.program.name,
          subtitle: card.nextWorkout == null
              ? 'No workouts yet'
              : 'Next: ${card.nextWorkout}',
          onTap: () =>
              _open(context, ref, '/train/programs/${card.program.uuid}/edit'),
        ),
        ?_betterFit(context, ref, card),
      ],
    ];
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
            const SizedBox(height: 24),
            const LiveWatchWorkoutCard(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  longDayLabel(now),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.muted),
                ),
                const SizedBox(height: 4),
                Text(
                  'Your training week',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _WeekStrip(today: DateTime.utc(now.year, now.month, now.day)),
            const SizedBox(height: 27),
            if (card != null && isWideWindow(context)) ...[
              NsSplitColumns(
                mainFlex: 1,
                sideFlex: 1,
                main: startSection,
                side: programSection,
              ),
              const SizedBox(height: 17),
            ] else ...[
              ...startSection,
              const SizedBox(height: 17),
              if (card != null) ...[
                ...programSection,
                const SizedBox(height: 17),
              ],
            ],
            const SectionHeading('More ways to move'),
            NsListCard(
              icon: Icons.event_repeat_outlined,
              title: 'Programs',
              subtitle: 'Ready-made and your own',
              onTap: () => _open(context, ref, '/train/programs'),
            ),
            const SizedBox(height: 10),
            NsListCard(
              icon: Icons.view_list_outlined,
              title: 'Workouts',
              subtitle: 'Ready-made sessions to start',
              onTap: () => _open(context, ref, '/train/workouts'),
            ),
            const SizedBox(height: 10),
            NsListCard(
              icon: Icons.menu_book_outlined,
              title: 'Exercise library',
              subtitle: 'Browse movements and add your own',
              onTap: () => _open(context, ref, '/train/exercises'),
            ),
          ],
        ),
      ),
    );
  }

  /// Without a workout today: pick a program, or say why there is none.
  Widget _noWorkoutStart(
    BuildContext context,
    WidgetRef ref,
    BeyondRepColors colors, {
    required ActiveProgramCard? card,
  }) {
    final titleStyle = Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.8);
    if (card != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Add a workout to ${card.program.name}', style: titleStyle),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => _open(
              context,
              ref,
              '/train/programs/${card.program.uuid}/edit',
            ),
            style: _startButtonStyle,
            child: const Text('Add a workout'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('No program yet', style: titleStyle),
        const SizedBox(height: 6),
        Text(
          'Follow a program to get a workout each time you train.',
          style: TextStyle(color: colors.muted),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => _open(context, ref, '/train/programs'),
          style: _startButtonStyle,
          child: const Text('Pick a program'),
        ),
      ],
    );
  }

  /// The program workout that fits today better than Next, with its Start.
  /// Null without a suggestion or when it is the Next workout itself.
  Widget? _betterFit(
    BuildContext context,
    WidgetRef ref,
    ActiveProgramCard card,
  ) {
    final routine = ref.watch(programRoutineProvider);
    final suggestion = ref.watch(planFitProvider)?.suggestion;
    if (routine == null || suggestion == null) return null;
    final planUuid = suggestion.plan.planUuid;
    if (planUuid == routine.nextPlanUuid) return null;
    final plan = routine.plans.where((p) => p.uuid == planUuid).firstOrNull;
    if (plan == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: BetterFitCard(
        name: plan.name,
        suggestion: suggestion,
        onStart: () => startProgramWorkoutFlow(
          context,
          ref,
          programUuid: card.program.uuid,
          planUuid: planUuid,
          onFailed: (message) => showNsMessage(context, message),
        ),
      ),
    );
  }

  /// The Next workout of the active program with its one Start.
  Widget _programStart(
    BuildContext context,
    WidgetRef ref,
    ActiveProgramCard card,
    BeyondRepColors colors,
  ) {
    final workout = card.nextWorkout!;
    final planUuid = ref.watch(programRoutineProvider)?.nextPlanUuid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: 'Next, $workout',
          excludeSemantics: true,
          child: Text(
            'Next: $workout',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.8),
          ),
        ),
        const SizedBox(height: 6),
        Text(card.program.name, style: TextStyle(color: colors.muted)),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: planUuid == null
              ? null
              : () => startProgramWorkoutFlow(
                  context,
                  ref,
                  programUuid: card.program.uuid,
                  planUuid: planUuid,
                  onFailed: (message) => showNsMessage(context, message),
                ),
          style: _startButtonStyle,
          icon: const Icon(Icons.play_arrow),
          label: const Text('Start'),
        ),
        if ((ref.watch(programRoutineProvider)?.plans.length ?? 0) > 1)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _chooseWorkout(context, ref, card),
              child: const Text('Choose another workout'),
            ),
          ),
      ],
    );
  }

  /// Lists the routine in order (Next marked) and starts the one picked.
  Future<void> _chooseWorkout(
    BuildContext context,
    WidgetRef ref,
    ActiveProgramCard card,
  ) async {
    final routine = ref.read(programRoutineProvider);
    if (routine == null) return;
    final planUuid = await showNsActionSheet<String>(
      context,
      title: 'Choose a workout',
      actions: [
        for (final plan in routine.plans)
          NsAction(
            value: plan.uuid,
            label: plan.uuid == routine.nextPlanUuid
                ? '${plan.name} · Next'
                : plan.name,
          ),
      ],
    );
    if (planUuid == null || !context.mounted) return;
    await startProgramWorkoutFlow(
      context,
      ref,
      programUuid: card.program.uuid,
      planUuid: planUuid,
      onFailed: (message) => showNsMessage(context, message),
    );
  }

  static final _startButtonStyle = FilledButton.styleFrom(
    minimumSize: const Size(double.infinity, 46),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
  );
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

/// Prototype `.week-strip`: display-only dates of the current
/// Sunday-to-Saturday week (as on Today and Progress), today highlighted.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.today});

  /// The device's local calendar day as a UTC date.
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final muted = theme.extension<BeyondRepColors>()!.muted;
    final days = weekDays(today);
    return Row(
      children: [
        for (var i = 0; i < days.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              label:
                  '${weekdayName(days[i])} ${days[i].day}'
                  '${days[i] == today ? ', today' : ''}',
              excludeSemantics: true,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: days[i] == today
                      ? theme.colorScheme.primary
                      : theme.colorScheme.surface,
                  border: Border.all(
                    color: days[i] == today
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outline,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Text(
                      weekdayName(days[i]).substring(0, 1),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: days[i] == today
                            ? (dark ? BeyondRepPalette.heroDark : Colors.white)
                            : muted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${days[i].day}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: days[i] == today
                            ? (dark ? BeyondRepPalette.heroDark : Colors.white)
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
