import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/clock.dart';
import '../../core/date_labels.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/beyondrep_theme.dart';
import '../../core/design/action_card.dart';
import '../../core/design/card_title.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/metric_value.dart';
import '../../core/formats.dart';
import '../../core/design/layout.dart';
import '../../core/design/page_header.dart';
import '../../core/design/section.dart';
import '../account/account_auth_provider.dart';
import '../health/widgets/today_health_row.dart';
import '../programs/application/program_providers.dart';
import '../train/routine_cards.dart';
import '../train/quick_workout.dart';
import '../train/start_activity.dart';
import '../programs/presentation/start_program_workout.dart';
import '../progress/domain/progress_overview.dart';
import '../progress/workout_history_state.dart';
import '../sync/workout_upload_coordinator.dart';
import '../sync/workout_conflict_resolution.dart';
import '../train/active_workout_state.dart';
import '../watch/widgets/watch_status_banner.dart';
import '../watch/widgets/live_watch_workout_card.dart';
import '../watch/widgets/watch_status_footer.dart';
import '../workouts/data/objectbox_workout_outbox.dart';
import 'backup_status_notice.dart';
import 'today_overview.dart';
import 'today_program_card.dart';

class TodayPage extends ConsumerStatefulWidget {
  const TodayPage({super.key});

  @override
  ConsumerState<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends ConsumerState<TodayPage> {
  /// A program-day start is in flight, or its logger is still open: a second
  /// tap must not start again or show an error over the logger.
  var _starting = false;

  int _count(WorkoutSyncFlag flag) => ref
      .watch(workoutSyncFlagsProvider)
      .values
      .where((value) => value == flag)
      .length;

  /// Starts the Next workout of the active program.
  Future<void> _startNext(String programUuid, String planUuid) async {
    if (_starting) return;
    _starting = true;
    try {
      await startProgramWorkoutFlow(
        context,
        ref,
        programUuid: programUuid,
        planUuid: planUuid,
        onFailed: (message) => showNsMessage(context, message),
      );
    } finally {
      _starting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(localNowProvider);
    final routine = ref.watch(programRoutineProvider);
    final nextCount =
        ref
            .watch(routineCardsProvider)
            ?.cards
            .where((c) => c.isNext)
            .firstOrNull
            ?.exerciseCount ??
        0;
    final today = DateTime.utc(now.year, now.month, now.day);
    final history = ref.watch(completedWorkoutHistoryProvider);
    final active = ref.watch(activeWorkoutProvider);
    final unfinished = active.value;
    void open(String route) => context.push<void>(route);
    final Widget hero = unfinished != null
        ? NsActionCard(
            icon: unfinished.session.activity != null
                ? Icons.directions_run
                : Icons.fitness_center,
            metric: NsMetric.training,
            tag: 'Unfinished',
            title: unfinished.session.name,
            subtitle: unfinished.session.activity != null
                ? 'Saved on this device. Time keeps counting.'
                : 'Saved on this device. Pick up where you left off.',
            primary: NsActionCardButton(
              'Resume',
              () => context.push('/train/workout'),
              icon: Icons.play_arrow,
            ),
            onTap: () => context.push('/train/workout'),
          )
        // Starting would fail while an unfinished workout can't be recovered.
        : active.hasError
        ? InsightCard(
            icon: Icons.warning_amber_rounded,
            text: const TextSpan(
              text:
                  "Couldn't recover your unfinished workout. "
                  'No local data was deleted.',
            ),
            actionLabel: 'Open Train',
            onAction: () => context.go('/train'),
          )
        : routine != null
        ? TodayProgramHero(
            routine: routine,
            exerciseCount: nextCount,
            onStart: (planUuid) => _startNext(routine.program.uuid, planUuid),
            onOpenTrain: () => context.go('/train'),
            onOpenProgram: () async {
              await context.push<void>(
                '/train/programs/${routine.program.uuid}/edit',
              );
              invalidatePrograms(ref);
            },
          )
        : ref.watch(programsLoadFailedProvider)
        ? InsightCard(
            icon: Icons.warning_amber_rounded,
            text: const TextSpan(
              text:
                  "Couldn't load your program. "
                  'Your local workouts were not changed.',
            ),
            actionLabel: 'Try again',
            onAction: () => invalidatePrograms(ref),
          )
        : NsActionCard(
            icon: Icons.fitness_center,
            metric: NsMetric.training,
            title: 'Start with a program',
            subtitle: 'A program gives you a workout each time you train.',
            primary: NsActionCardButton(
              'Pick a program',
              () => open('/train/programs'),
              icon: Icons.arrow_forward,
              semanticsLabel: 'Pick a program',
            ),
            secondary: [
              NsActionCardButton(
                'Build your own',
                () => open('/train/programs/new'),
              ),
              NsActionCardButton(
                'Quick workout',
                () => startQuickWorkout(context, ref),
              ),
            ],
          );
    // Starting would conflict with an unfinished or unrecoverable workout.
    final activityButton = unfinished == null && !active.hasError
        ? Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => startActivity(context, ref),
                icon: const Icon(Icons.directions_run),
                label: const Text('Start activity'),
              ),
            ),
          )
        : const SizedBox.shrink();
    final healthHeading = SectionHeading(
      'Health',
      action: 'Open',
      onAction: () => context.push('/health'),
    );
    final weekCard = _WeekCard(
      today: today,
      perDay: history.hasValue ? sessionsPerDay(history.value!, today) : null,
      time: history.hasValue ? timePerWeek(history.value!, today) : null,
      failed: !history.hasValue && history.hasError,
      onRetry: () => ref.invalidate(completedWorkoutHistoryProvider),
    );
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
          title: 'Today',
          actions: [
            SquareButton(
              tooltip: 'Account and backup',
              onPressed: () => context.push('/today/account'),
              child: const Icon(Icons.manage_accounts_outlined, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          longDayLabel(now),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).extension<BeyondRepColors>()!.muted,
          ),
        ),
      ],
    );
    final backup = BackupStatusNotice(
      controller: ref.watch(accountAuthControllerProvider),
      blockedCount: ref.watch(blockedWorkoutCountProvider),
      unsyncedCount: _count(WorkoutSyncFlag.notSynced),
      reviewCount: _count(WorkoutSyncFlag.needsReview),
      restoreBlocked: ref.watch(workoutRestoreBlockedCodeProvider) != null,
      onSyncNow: ref.watch(workoutUploadKickProvider),
      onReview: () => context.push('/today/sync/review'),
    );
    final padding = EdgeInsets.fromLTRB(
      16,
      16,
      16,
      navClearedBottomPadding(context),
    );
    if (isWideWindow(context)) {
      return ListView(
        padding: padding,
        children: [
          header,
          const SizedBox(height: 24),
          const WatchStatusBanner(),
          backup,
          const LiveWatchWorkoutCard(),
          NsSplitColumns(
            mainFlex: 1,
            sideFlex: 1,
            main: [hero, activityButton, const SizedBox(height: 10), weekCard],
            side: [healthHeading, const TodayHealthRow()],
          ),
          const WatchStatusFooter(),
        ],
      );
    }
    return ListView(
      padding: padding,
      children: [
        header,
        const SizedBox(height: 24),
        const WatchStatusBanner(),
        backup,
        const LiveWatchWorkoutCard(),
        hero,
        activityButton,
        const SizedBox(height: 24),
        healthHeading,
        const TodayHealthRow(),
        const SizedBox(height: 10),
        weekCard,
        const WatchStatusFooter(),
      ],
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.today,
    required this.perDay,
    required this.time,
    required this.failed,
    required this.onRetry,
  });

  final DateTime today;

  /// Finished sessions per day, Sunday first; null while loading.
  final List<int>? perDay;
  final Duration? time;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return InsightCard(
        icon: Icons.warning_amber_rounded,
        text: const TextSpan(text: "Couldn't load finished workouts."),
        actionLabel: 'Try again',
        onAction: onRetry,
      );
    }
    final theme = Theme.of(context);
    final counts = perDay;
    final total = counts?.fold(0, (a, b) => a + b) ?? 0;
    final days = weekDays(today);
    void open() => context.go('/progress');
    Widget stat(String label, Widget value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.mutedColor,
            ),
          ),
          value,
        ],
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NsCardTitle('This week', onTap: open),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  stat(
                    'Workouts',
                    NsMetricValue(
                      counts == null ? null : '$total',
                      metric: NsMetric.training,
                      semanticsLabel: counts == null ? 'Loading' : null,
                    ),
                  ),
                  stat(
                    'Time',
                    NsMetricValue(
                      time == null ? null : formatTotalDuration(time!),
                      metric: NsMetric.time,
                      semanticsLabel: time == null ? 'Loading' : null,
                    ),
                  ),
                ],
              ),
              if (counts != null) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < days.length; i++)
                        _Day(
                          name: weekdayName(days[i]),
                          isToday: days[i] == today,
                          trained: counts[i] > 0,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({
    required this.name,
    required this.isToday,
    required this.trained,
  });

  final String name;
  final bool isToday;
  final bool trained;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: [name, if (isToday) 'today', if (trained) 'trained'].join(', '),
      excludeSemantics: true,
      child: Column(
        children: [
          // Every day has the same ring box so today's ring shifts nothing.
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: isToday
                  ? Border.all(color: theme.colorScheme.onSurface, width: 2)
                  : null,
            ),
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: trained ? theme.metricColor(NsMetric.training) : null,
                border: trained
                    ? null
                    : Border.all(color: theme.colorScheme.outline),
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            name.substring(0, 3),
            style: theme.textTheme.labelSmall?.copyWith(
              color: isToday ? theme.colorScheme.onSurface : theme.mutedColor,
            ),
          ),
        ],
      ),
    );
  }
}
