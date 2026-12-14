import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/card_title.dart';
import '../../core/design/charts/bar_series.dart';
import '../../core/design/charts/trend_label.dart';
import '../../core/design/fact_grid.dart';
import '../../core/design/inputs.dart';
import '../../core/design/layout.dart';
import '../../core/design/metric_colors.dart';
import '../../core/design/metric_value.dart';
import '../../core/design/beyondrep_theme.dart';
import '../../core/design/page_header.dart';
import '../../core/design/section.dart';
import '../../core/design/session_row.dart';
import '../../core/design/skeleton.dart';
import '../../core/units/load_units.dart';

import '../../core/design/stats.dart';
import '../watch/domain/watch_platform.dart';
import '../health/application/body_weight.dart';
import '../health/application/health_overview.dart';
import '../health/application/health_summary_controller.dart';
import '../health/health_format.dart';
import '../health/application/workout_heart_rate.dart';
import '../health/domain/outside_workouts.dart';
import '../health/widgets/health_card_frame.dart';
import '../health/widgets/outside_workout_ui.dart';
import '../workouts/data/objectbox_workout_outbox.dart';
import '../workouts/domain/workout_models.dart';
import 'domain/progress_overview.dart';
import 'domain/training_calendar.dart';
import 'finished_workout_format.dart';
import 'muscle_map.dart';
import '../../core/formats.dart';
import 'outside_workout_detail_page.dart';
import 'training_day_sheet.dart';
import 'training_trends_card.dart';
import 'workout_history_detail_page.dart';
import 'domain/workout_history_models.dart';
import 'workout_history_state.dart';

class ProgressPage extends ConsumerStatefulWidget {
  const ProgressPage({super.key});

  @override
  ConsumerState<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends ConsumerState<ProgressPage>
    with WidgetsBindingObserver {
  WorkoutHistoryPeriod _period = WorkoutHistoryPeriod.last30Days;
  String? _selectedExerciseKey;
  LoadUnit? _selectedLoadUnit;
  DateTime? _month;

  /// Wide windows: the history item open in the detail pane
  /// (`/progress/workouts/<uuid>` or `/progress/health-workouts/<id>`).
  String? _selectedRoute;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The tab may stay mounted during days in background. Recalculate the
      // rolling period without discarding the cached ObjectBox history.
      ref.invalidate(progressNowProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(completedWorkoutHistoryProvider);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isWideWindow(context) ? double.infinity : 920,
        ),
        child: history.when(
          loading: () => _statusList(context, const [
            NsSkeletonCard(height: 110),
            SizedBox(height: 10),
            NsSkeletonCard(height: 360),
            SizedBox(height: 10),
            NsSkeletonCard(height: 300),
          ]),
          error: (_, _) => _statusList(context, [
            InsightCard(
              icon: Icons.error_outline,
              text: const TextSpan(
                text:
                    "Couldn't load your finished workouts. "
                    'Your local workout records were not changed.',
              ),
              actionLabel: 'Try again',
              onAction: () => ref.invalidate(completedWorkoutHistoryProvider),
            ),
          ]),
          data: (data) => NsListDetail(
            list: _content(context, data),
            detail: _detail(data),
            emptyDetail: const Center(
              child: HealthCaption('Pick a workout to see its sets.'),
            ),
            selectedRoute: _selectedRoute,
            onCollapsed: _collapse,
          ),
        ),
      ),
    );
  }

  /// The Progress header over [children], for the loading and error states.
  Widget _statusList(BuildContext context, List<Widget> children) => ListView(
    padding: EdgeInsets.fromLTRB(16, 16, 16, navClearedBottomPadding(context)),
    children: [
      const PageHeader(title: 'Progress'),
      const SizedBox(height: 20),
      ...children,
    ],
  );

  void _select(String route) => setState(() => _selectedRoute = route);

  /// The window narrowed with an item open: it becomes a pushed page.
  void _collapse(String route) {
    if (!mounted) return;
    setState(() => _selectedRoute = null);
    context.push(route);
  }

  /// The pane's page for [_selectedRoute], or null (clearing the selection)
  /// when that item is gone.
  Widget? _detail(WorkoutHistorySnapshot data) {
    final route = _selectedRoute;
    if (route == null) return null;
    final id = route.split('/').last;
    final Widget? page;
    if (route.startsWith('/progress/health-workouts/')) {
      final overview = ref.watch(healthOverviewProvider).value;
      var gone = false;
      if (overview != null &&
          overview.ownerId == ref.watch(healthOwnerIdProvider)) {
        final workouts = overview.workouts;
        gone =
            workouts is SectionData<WorkoutsOverview> &&
            !workouts.value.outside.any((w) => w.id == id);
      }
      page = gone
          ? null
          : OutsideWorkoutDetailPage(
              key: ValueKey(route),
              workoutId: id,
              embedded: true,
            );
    } else {
      page = data.sessions.any((s) => s.uuid == id)
          ? WorkoutHistoryDetailPage(
              key: ValueKey(route),
              sessionUuid: id,
              embedded: true,
            )
          : null;
    }
    if (page == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedRoute == route) {
          setState(() => _selectedRoute = null);
        }
      });
    }
    return page;
  }

  Widget _overview(
    BuildContext context,
    WorkoutHistorySnapshot data,
    LoadUnit unit,
    List<OutsideWorkout> outside,
  ) {
    final local = ref.watch(progressNowProvider).toLocal();
    final today = DateTime.utc(local.year, local.month, local.day);
    final week = weekOverview(
      data,
      today,
      outside: outside,
      bodyGrams: ref.watch(bodyWeightGramsProvider).value,
    );
    final month = _month ?? DateTime.utc(today.year, today.month);
    final consistency = monthConsistency(data, today, month, outside: outside);
    final days = trainingCalendar(data, outside, month);
    final volume = week.volumeGramReps;
    final unitLabel = unit == LoadUnit.lb ? 'lb' : 'kg';
    NsTrend? trendOf(int? percent) => percent == null
        ? null
        : percent > 0
        ? NsTrend.up
        : percent < 0
        ? NsTrend.down
        : NsTrend.flat;
    final volumeTrend = trendOf(week.volumeChangePercent);
    final timeTrend = trendOf(week.timeChangePercent);
    final atCurrentMonth =
        month.year == today.year && month.month == today.month;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: StatTile(
                label: 'Volume',
                value: volume == null ? '—' : _volume(volume, unit),
                unit: volume == null ? null : unitLabel,
                metric: NsMetric.training,
                trend: volumeTrend,
                trendLabel: volumeTrend == null
                    ? null
                    : '${week.volumeChangePercent!.abs()}%',
                trendTone: NsTrendTone.neutral,
                caption: volume == null && week.sessions > 0
                    ? 'No loaded sets this week'
                    : 'This week',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: StatTile(
                label: 'Time',
                value: formatTotalDuration(week.workoutTime),
                metric: NsMetric.time,
                trend: timeTrend,
                trendLabel: timeTrend == null
                    ? null
                    : '${week.timeChangePercent!.abs()}%',
                trendTone: NsTrendTone.neutral,
                caption: 'This week',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NsMonthCalendar(
                  month: month,
                  levels: {for (final e in days.entries) e.key: e.value.level},
                  marked: {
                    for (final e in days.entries)
                      if (e.value.outside > 0) e.key,
                  },
                  dayLabel: (d) {
                    final date = DateTime.utc(month.year, month.month, d);
                    final label = trainingDayLabel(date, days[d]);
                    return date == today ? '$label, today' : label;
                  },
                  onDay: (d) => _openDay(
                    context,
                    DateTime.utc(month.year, month.month, d),
                    data,
                    outside,
                    unit,
                  ),
                  today: today,
                  onPrevious: () => setState(
                    () => _month = DateTime.utc(month.year, month.month - 1),
                  ),
                  onNext: atCurrentMonth
                      ? null
                      : () => setState(
                          () => _month = DateTime.utc(
                            month.year,
                            month.month + 1,
                          ),
                        ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: NsFact(
                        label: 'Sessions',
                        value: '${consistency.totalSessions}',
                        metric: NsMetric.training,
                      ),
                    ),
                    Expanded(
                      child: NsFact(
                        label: 'Week streak',
                        value: consistency.weekStreak == 0
                            ? null
                            : '${consistency.weekStreak}',
                        unit: consistency.weekStreak == 0
                            ? null
                            : consistency.weekStreak == 1
                            ? 'week'
                            : 'weeks',
                        metric: NsMetric.training,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        const MuscleRecoveryCard(),
      ],
    );
  }

  /// One workout opens its page; several open the day sheet.
  void _openDay(
    BuildContext context,
    DateTime date,
    WorkoutHistorySnapshot data,
    List<OutsideWorkout> outside,
    LoadUnit unit,
  ) {
    bool same(DateTime d) =>
        d.year == date.year && d.month == date.month && d.day == date.day;
    final sessions = [
      for (final s in finishedSessions(data))
        if (same(originalLocalDay(s))) s,
    ];
    final others = [
      for (final w in outside)
        if (same(outsideLocalDay(w))) w,
    ];
    void open(String route) =>
        openListItem(context, route: route, select: () => _select(route));
    if (sessions.length + others.length == 1) {
      open(
        sessions.isNotEmpty
            ? '/progress/workouts/${sessions.first.uuid}'
            : '/progress/health-workouts/${others.first.id}',
      );
    } else if (sessions.length + others.length > 1) {
      showTrainingDaySheet(
        context,
        date: date,
        sessions: sessions,
        outside: others,
        unit: unit,
        bodyGrams: ref.read(bodyWeightGramsProvider).value,
        open: open,
      );
    }
  }

  Widget _outsideRow(BuildContext context, OutsideWorkout w, DateTime today) {
    final headline = outsideHeadline(w);
    return NsSessionRow(
      icon: outsideWorkoutIcon(w.kind),
      metric: headline.metric,
      title: outsideWorkoutName(w.kind),
      value: headline.value,
      unit: headline.unit,
      trailing: formatDayLabel(w.start.toLocal(), today: today),
      subtitle: 'From ${w.source}',
      onTap: () => openListItem(
        context,
        route: '/progress/health-workouts/${w.id}',
        select: () => _select('/progress/health-workouts/${w.id}'),
      ),
    );
  }

  /// BeyondRep session rows with outside workouts between them by start,
  /// newest first; the sessions keep their own order.
  List<Widget> _trainingList(
    BuildContext context,
    List<WorkoutSessionRecord> sessions,
    List<OutsideWorkout> outside,
    Map<String, List<OutsideWorkout>> merged,
    LoadUnit unit,
  ) {
    final today = _localToday(ref.watch(progressNowProvider));
    final syncFlags = ref.watch(workoutSyncFlagsProvider);
    final rows = <Widget>[];
    var next = 0;
    void addOutsideBefore(DateTime? startUtc) {
      while (next < outside.length &&
          (startUtc == null || outside[next].start.isAfter(startUtc))) {
        rows
          ..add(_outsideRow(context, outside[next++], today))
          ..add(const SizedBox(height: 10));
      }
    }

    for (final session in sessions) {
      addOutsideBefore(session.startedAtUtc);
      rows
        ..add(
          _SessionRow(
            session: session,
            unit: unit,
            today: today,
            syncFlag: syncFlags[session.uuid],
            merged: merged[session.uuid] ?? const [],
            onOpen: () => openListItem(
              context,
              route: '/progress/workouts/${session.uuid}',
              select: () => _select('/progress/workouts/${session.uuid}'),
            ),
          ),
        )
        ..add(const SizedBox(height: 10));
    }
    addOutsideBefore(null);
    return rows;
  }

  /// The spacer and note under the strength trend when working sets were
  /// recorded with a 0 kg load; empty otherwise.
  List<Widget> _zeroLoadNote(ThemeData theme, int count) => [
    if (count > 0) ...[
      const SizedBox(height: 8),
      Text(
        '$count working sets recorded with 0 kg are excluded from loaded '
        'volume and strength trends.',
        style: theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor),
      ),
    ],
  ];

  Widget _strengthTrend(
    BuildContext context,
    List<ExerciseStrengthTrend> trends,
    ExerciseStrengthTrend selected,
    LoadUnit displayUnit,
    int zeroLoadWorkingSets,
    DateTime today,
  ) {
    final theme = Theme.of(context);
    final points = selected.points.length <= 8
        ? selected.points
        : selected.points.sublist(selected.points.length - 8);
    final spoken = points
        .map(
          (p) =>
              '${formatDayLabel(p.originalLocalDay, today: today)}: '
              '${_mass(p.grams, displayUnit)} for ${p.reps} reps',
        )
        .join('; ');
    final muted = theme.mutedColor;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const NsCardTitle('Strength trend'),
            const SizedBox(height: 2),
            Text(switch (_period) {
              WorkoutHistoryPeriod.last30Days => 'Last 30 days',
              WorkoutHistoryPeriod.last90Days => 'Last 90 days',
              WorkoutHistoryPeriod.all => 'All time',
            }, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
            const SizedBox(height: 12),
            NsDropdown<String>(
              key: ValueKey(selected.key),
              value: selected.key,
              label: 'Exercise',
              options: [
                for (final trend in trends) NsOption(trend.key, trend.name),
              ],
              onChanged: (value) =>
                  setState(() => _selectedExerciseKey = value),
            ),
            const SizedBox(height: 12),
            Text(
              'Best logged load',
              style: theme.textTheme.labelMedium?.copyWith(color: muted),
            ),
            NsMetricValue(
              _decimalLoad(selected.bestLoadGrams, displayUnit),
              unit: displayUnit == LoadUnit.lb ? 'lb' : 'kg',
              metric: NsMetric.training,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final unit in [LoadUnit.kg, LoadUnit.lb])
                  NsChip(
                    label: unit == LoadUnit.kg ? 'kg' : 'lb',
                    selected: displayUnit == unit,
                    onSelected: (_) => setState(() => _selectedLoadUnit = unit),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            NsBarChart(
              bars: [
                for (final p in points)
                  NsBar(
                    segments: [
                      (
                        value: p.grams.toDouble(),
                        color: theme.trainingShade(
                          p == points.last
                              ? NsTrainingShade.high
                              : NsTrainingShade.mid,
                        ),
                      ),
                    ],
                  ),
              ],
              height: 120,
              axisLabels: [
                for (final p in points.map((p) => p.originalLocalDay))
                  '${p.day}/${p.month}',
              ],
              semanticsLabel:
                  'Recent best working-set loads for ${selected.name}: $spoken',
            ),
            const SizedBox(height: 8),
            Text(
              'Last: ${_mass(points.last.grams, displayUnit)} × '
              '${points.last.reps} reps · '
              '${formatDayLabel(points.last.originalLocalDay, today: today)}',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 4),
            Text(
              'Top working-set weight per workout · actual logs, '
              'not an estimated 1-rep maximum',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            ..._zeroLoadNote(theme, zeroLoadWorkingSets),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context, WorkoutHistorySnapshot data) {
    final sessions = workoutsInPeriod(
      data,
      _period,
      ref.watch(progressNowProvider),
    );
    final summary = calculateWorkoutHistory(
      sessions,
      bodyGrams: ref.watch(bodyWeightGramsProvider).value,
    );
    final trends = summary.exerciseTrends;
    final selected = trends.isEmpty
        ? null
        : trends.firstWhere(
            (t) => t.key == _selectedExerciseKey,
            orElse: () => trends.first,
          );
    // Workouts from other apps show only when the overview for this account
    // holds them; otherwise the page is exactly what it was without health.
    final overview = ref.watch(healthOverviewProvider).value;
    final merge = ref.watch(workoutMergeProvider);
    final showOutside =
        overview != null &&
        overview.ownerId == ref.watch(healthOwnerIdProvider) &&
        overview.workouts is SectionData &&
        merge != null;
    final nowUtc = ref.watch(progressNowProvider);
    final allOutside = showOutside
        ? merge.standalone
        : const <OutsideWorkout>[];
    final outside = [
      if (showOutside)
        for (final w in merge.standalone)
          if (_outsideInPeriod(w, _period, nowUtc)) w,
    ];
    final outsideRows = [
      for (final w in outside) ...[
        _outsideRow(context, w, _localToday(nowUtc)),
        const SizedBox(height: 10),
      ],
    ];
    final platformName = showOutside
        ? healthPlatformName(overview.platform)
        : null;
    final fromOtherApps = platformName != null && outside.isNotEmpty
        ? Text(
            'Workouts from other apps are read from $platformName and never '
            'saved.${_period == WorkoutHistoryPeriod.all ? ' They go back 90 days.' : ''}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Theme.of(context).mutedColor),
          )
        : null;
    final theme = Theme.of(context);
    // Trends look back months, so they use every finished workout, not only
    // the period picked for the list.
    final finished = finishedSessions(data).toList();
    final displayUnit =
        _selectedLoadUnit ??
        (selected != null && selected.points.last.inputUnit == LoadUnit.lb
            ? LoadUnit.lb
            : LoadUnit.kg);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        navClearedBottomPadding(context),
      ),
      children: [
        PageHeader(
          title: 'Progress',
          actions: [
            SquareButton(
              tooltip: 'Refresh completed workouts',
              onPressed: () => ref.invalidate(completedWorkoutHistoryProvider),
              child: const Icon(Icons.refresh, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 20),
        _overview(context, data, displayUnit, allOutside),
        if (sessions.isNotEmpty) ...[
          const SizedBox(height: 10),
          if (selected == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const NsCardTitle('Strength trend'),
                    const SizedBox(height: 12),
                    Text(
                      'Record a completed working set with weight to see '
                      'exercise-level load history.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.mutedColor,
                      ),
                    ),
                    ..._zeroLoadNote(theme, summary.zeroLoadWorkingSets),
                  ],
                ),
              ),
            )
          else
            _strengthTrend(
              context,
              trends,
              selected,
              displayUnit,
              summary.zeroLoadWorkingSets,
              _localToday(nowUtc),
            ),
        ],
        if (finished.isNotEmpty) ...[
          const SizedBox(height: 10),
          TrainingTrendsCard(
            sessions: finished,
            today: _localToday(nowUtc),
            unit: displayUnit,
            bodyGrams: ref.watch(bodyWeightGramsProvider).value,
          ),
        ],
        const SizedBox(height: 24),
        const SectionHeading('Sessions'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final (period, title) in [
              (WorkoutHistoryPeriod.last30Days, '30 days'),
              (WorkoutHistoryPeriod.last90Days, '90 days'),
              (WorkoutHistoryPeriod.all, 'All time'),
            ])
              NsChip(
                selected: _period == period,
                label: title,
                onSelected: (_) => setState(() => _period = period),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (data.sessions.isEmpty) ...[
          const _EmptyProgress(
            title: 'Nothing logged yet',
            message:
                'Finish a workout in Train and it shows here. Only finished '
                'workouts count; paused and discarded ones are left out.',
          ),
          const SizedBox(height: 10),
          ...outsideRows,
          ?fromOtherApps,
        ] else if (sessions.isEmpty) ...[
          const _EmptyProgress(
            title: 'No sessions in this period',
            message: 'Try 90 days or All time to find older workouts.',
          ),
          const SizedBox(height: 10),
          ...outsideRows,
          ?fromOtherApps,
        ] else ...[
          ..._trainingList(
            context,
            sessions,
            outside,
            merge?.mergedIntoSession ?? const {},
            displayUnit,
          ),
          ?fromOtherApps,
        ],
      ],
    );
  }
}

bool _outsideInPeriod(
  OutsideWorkout w,
  WorkoutHistoryPeriod period,
  DateTime nowUtc,
) {
  final days = switch (period) {
    WorkoutHistoryPeriod.last30Days => 30,
    WorkoutHistoryPeriod.last90Days => 90,
    WorkoutHistoryPeriod.all => null,
  };
  return days == null ||
      !w.start.isBefore(nowUtc.toUtc().subtract(Duration(days: days)));
}

/// The calendar day of the page clock in the phone's time zone.
DateTime _localToday(DateTime nowUtc) {
  final local = nowUtc.toLocal();
  return DateTime.utc(local.year, local.month, local.day);
}

/// User-facing values are rounded for readability. Integer grams remain the
/// canonical source of truth; never round and re-store displayed values.
String _decimalLoad(int grams, LoadUnit unit) => formatLoadAmount(grams, unit);

String _volume(int gramReps, LoadUnit unit) => _decimalLoad(gramReps, unit);

String _mass(int grams, LoadUnit unit) =>
    '${_decimalLoad(grams, unit)} ${unit == LoadUnit.lb ? 'lb' : 'kg'}';

/// One finished BeyondRep workout. Merged outside workouts add a line with
/// their source, energy and the average heart rate inside the session window.
class _SessionRow extends ConsumerWidget {
  const _SessionRow({
    required this.session,
    required this.unit,
    required this.today,
    required this.onOpen,
    this.syncFlag,
    this.merged = const [],
  });

  final WorkoutSessionRecord session;

  /// Workouts from other apps that merged into this session.
  final List<OutsideWorkout> merged;
  final LoadUnit unit;
  final DateTime today;
  final VoidCallback onOpen;
  final WorkoutSyncFlag? syncFlag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final headline = sessionHeadline(
      session,
      unit,
      bodyGrams: ref.watch(bodyWeightGramsProvider).value,
    );
    return NsSessionRow(
      icon: sessionIcon(session),
      metric: headline.metric,
      title: session.name,
      value: headline.value,
      unit: headline.unit,
      trailing: formatDayLabel(originalLocalDay(session), today: today),
      subtitle: _mergedLine(ref),
      tags: [
        if (session.origin == WorkoutOrigin.watch)
          watchName(defaultTargetPlatform),
      ],
      warningTag: syncFlag?.label,
      onTap: onOpen,
    );
  }

  /// `From Apple Watch · 131 kcal · avg 112 bpm`; each part is left out when
  /// unknown.
  String? _mergedLine(WidgetRef ref) {
    final summary = mergedSummary(merged);
    if (summary == null) return null;
    final hr = ref
        .watch(
          workoutAverageHrProvider((
            start: session.startedAtUtc,
            end: session.completedAtUtc!,
          )),
        )
        .value;
    return [
      'From ${summary.source}',
      if (summary.kcal != null) '${summary.kcal!.round()} kcal',
      if (hr != null) 'avg ${hr.round()} bpm',
    ].join(' · ');
  }
}

class _EmptyProgress extends StatelessWidget {
  const _EmptyProgress({required this.title, required this.message});
  final String title;
  final String message;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NsCardTitle(title),
            const SizedBox(height: 8),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.mutedColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
