import 'dart:async';
import 'dart:io';

import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/core/design/charts/bar_series.dart';
import 'package:beyondrep/core/design/charts/trend_label.dart';
import 'package:beyondrep/core/design/fact_grid.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/design/session_row.dart';
import 'package:beyondrep/core/design/skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/progress/progress_page.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/progress/data/objectbox_workout_history_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/today/today_page.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_account_auth.dart';

import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';

/// Progress now stacks overview, calendar and body map above the history, so
/// lower sections need a tall viewport to be built, as they are when scrolled.
void tallView(WidgetTester tester, {double? width}) {
  final view = tester.view;
  view.devicePixelRatio = 1;
  view.physicalSize = Size(width ?? 800, 4200);
  addTearDown(view.resetPhysicalSize);
  addTearDown(view.resetDevicePixelRatio);
}

/// The strength trend's chart; the Trends card on Progress has its own.
final _strengthChart = find.byWidgetPredicate(
  (w) =>
      w is NsBarChart &&
      w.semanticsLabel.startsWith('Recent best working-set loads'),
);

void main() {
  late Directory directory;
  late Store store;
  late GoRouter router;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-progress-ui-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    router = GoRouter(
      initialLocation: '/progress',
      routes: [
        GoRoute(
          path: '/train',
          builder: (_, _) => const Scaffold(body: Text('Train')),
        ),
        GoRoute(
          path: '/train/workout',
          builder: (_, _) => const ActiveWorkoutPage(),
        ),
        GoRoute(
          path: '/today',
          builder: (_, _) => const Scaffold(body: TodayPage()),
        ),
        GoRoute(
          path: '/progress',
          builder: (_, _) => const Scaffold(body: ProgressPage()),
        ),
        GoRoute(
          path: '/progress/workouts/:id',
          builder: (_, state) => WorkoutHistoryDetailPage(
            sessionUuid: state.pathParameters['id']!,
          ),
        ),
      ],
    );
  });

  tearDown(() {
    router.dispose();
    store.close();
    directory.deleteSync(recursive: true);
  });

  void writeWorkout(
    String id, {
    bool finish = true,
    bool pause = false,
    int? loadGrams = 62500,
    int? reps = 8,
    int? seconds,
    bool warmup = false,
    bool bodyweight = false,
    DateTime? startedAtUtc,
    List<WorkoutSetRecord Function(String exerciseUuid)> extraSets = const [],
  }) {
    final started =
        startedAtUtc ??
        DateTime.now().toUtc().subtract(const Duration(hours: 2));
    // Only the route-driven completion uses the production cloud outbox.
    // Supply canonical UUIDs there; other read-only test fixtures remain local.
    final sessionId = id == 'finishing'
        ? '00000000-0000-4000-8000-000000000101'
        : id;
    final movementId = id == 'finishing'
        ? '00000000-0000-4000-8000-000000000201'
        : 'movement-$id';
    final setId = id == 'finishing'
        ? '00000000-0000-4000-8000-000000000301'
        : 'set-$id';
    final engine = ObjectBoxLiveWorkoutEngine(store);
    final editor = ObjectBoxWorkoutRepository(store);
    engine.startWorkout(
      sessionUuid: sessionId,
      quickName: 'Workout $id',
      startedAtUtc: started,
      originalOffsetMinutes: 330,
    );
    editor.addExercise(
      WorkoutExerciseRecord(
        uuid: movementId,
        sessionUuid: sessionId,
        definitionUuid: bodyweight ? null : 'builtin.v1.bench-press',
        nameSnapshot: bodyweight ? 'Push-up' : 'Bench press',
        muscleSnapshot: 'Chest',
        equipmentSnapshot: bodyweight ? 'Bodyweight' : '',
        position: 0,
      ),
    );
    final active = editor.getSession(sessionId)!;
    editor.saveSet(
      sessionUuid: sessionId,
      expectedRevision: active.revision,
      set: WorkoutSetRecord(
        uuid: setId,
        exerciseUuid: movementId,
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: seconds == null ? reps : null,
        durationSeconds: seconds,
        loadGrams: seconds == null ? loadGrams : null,
        completedAtUtc: started.add(const Duration(minutes: 5)),
      ),
    );
    if (warmup) {
      editor.saveSet(
        sessionUuid: sessionId,
        expectedRevision: editor.getSession(sessionId)!.revision,
        set: WorkoutSetRecord(
          uuid: 'warm-$id',
          exerciseUuid: movementId,
          position: 1,
          kind: WorkoutSetKind.warmup,
          status: WorkoutSetStatus.completed,
          reps: 10,
          loadGrams: 20000,
          completedAtUtc: started.add(const Duration(minutes: 6)),
        ),
      );
    }
    for (final build in extraSets) {
      editor.saveSet(
        sessionUuid: sessionId,
        expectedRevision: editor.getSession(sessionId)!.revision,
        set: build(movementId),
      );
    }
    if (finish) {
      engine.finishWorkout(
        sessionId,
        expectedRevision: editor.getSession(sessionId)!.revision,
        finishedAtUtc: started.add(const Duration(minutes: 30)),
      );
    } else if (pause) {
      engine.pauseWorkout(
        sessionId,
        expectedRevision: editor.getSession(sessionId)!.revision,
      );
    }
  }

  Future<void> showProgress(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> showProgressAt(
    WidgetTester tester,
    DateTime nowUtc, {
    Brightness brightness = Brightness.light,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
          ),
          progressNowProvider.overrideWithValue(nowUtc),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(brightness),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('overview, consistency, body map and summary show real history', (
    tester,
  ) async {
    tallView(tester);
    // Thursday 22 Oct 2026 10:00 UTC; the clock says Saturday 24 Oct.
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));

    expect(find.text('Volume'), findsWidgets);
    expect(find.text('Time'), findsOneWidget);
    expect(find.text('Workout time'), findsNothing);
    expect(find.text('30m'), findsWidgets); // this week's workout time
    expect(find.text('October 2026'), findsOneWidget);
    expect(
      find.bySemanticsLabel('22 October, 30 minutes, 1 workout'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('24 October, no workout, today'),
      findsOneWidget,
    );
    expect(find.text('Sessions'), findsNWidgets(2)); // fact and list heading
    expect(find.text('Total sessions'), findsNothing);
    expect(find.text('Week streak'), findsOneWidget);
    expect(find.byIcon(Icons.local_fire_department), findsNothing);
    expect(find.text('Muscle recovery'), findsOneWidget);
    expect(find.text('Muscle Recovery'), findsNothing);
    // One set finished about 50 hours before the clock is already below the
    // recovered threshold, so the body map lists no group.
    expect(find.text('Sample data'), findsNothing);
    expect(find.text('Chest'), findsNothing);
    expect(find.text('No muscle group trained recently'), findsOneWidget);
    expect(find.text('Training summary'), findsNothing);
    expect(find.text('Workout wk'), findsOneWidget);
    expect(find.byType(NsSessionRow), findsOneWidget);
    expect(find.text('View details'), findsNothing);
  });

  testWidgets('Trends shows weekly volume once a workout is finished', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));

    await tester.scrollUntilVisible(find.text('Trends'), 200);
    expect(find.text('Trends'), findsOneWidget);
    expect(find.text('Weekly'), findsOneWidget);
    expect(find.text('Training volume'), findsOneWidget);
  });

  testWidgets('empty Progress has no Trends card', (tester) async {
    tallView(tester);
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    expect(find.text('Trends'), findsNothing);
  });

  testWidgets('week tiles use training and time colours, neutral trends', (
    tester,
  ) async {
    tallView(tester);
    // This week and last week, so both tiles carry a trend.
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    writeWorkout('prev', startedAtUtc: DateTime.utc(2026, 10, 15, 10));
    await showProgressAt(
      tester,
      DateTime.utc(2026, 10, 24, 12),
      brightness: Brightness.dark,
    );
    final theme = Theme.of(tester.element(find.text('Volume').first));
    final volume = tester.widget<NsMetricValue>(
      find
          .byWidgetPredicate(
            (w) => w is NsMetricValue && w.unit == 'kg' && w.value == '500',
          )
          .first, // the tile; the session row shows the same volume
    );
    expect(volume.metric, NsMetric.training);
    final time = tester.widget<NsMetricValue>(
      find.byWidgetPredicate((w) => w is NsMetricValue && w.value == '30m'),
    );
    expect(time.metric, NsMetric.time);
    final labels = tester
        .widgetList<NsTrendLabel>(find.byType(NsTrendLabel))
        .toList();
    expect(labels, hasLength(2));
    for (final label in labels) {
      expect(label.tone, NsTrendTone.neutral);
      final text = tester.widget<Text>(
        find.descendant(of: find.byWidget(label), matching: find.byType(Text)),
      );
      expect(text.style?.color, theme.mutedColor);
    }
  });

  testWidgets('calendar card facts read as one phrase each', (tester) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    expect(find.byType(NsFact), findsWidgets);
    expect(find.bySemanticsLabel('Sessions, 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Week streak, 1 week'), findsOneWidget);
  });

  testWidgets('strength trend: last bar is high copper, earlier bars mid', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('wk1', startedAtUtc: DateTime.utc(2026, 10, 20, 10));
    writeWorkout('wk2', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    final theme = Theme.of(tester.element(_strengthChart));
    final bars = tester.widget<NsBarChart>(_strengthChart).bars;
    expect(bars, hasLength(2));
    expect(
      bars.first.segments.single.color,
      theme.trainingShade(NsTrainingShade.mid),
    );
    expect(
      bars.last.segments.single.color,
      theme.trainingShade(NsTrainingShade.high),
    );
  });

  testWidgets('a zero streak keeps the muted dash', (tester) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 9, 1, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    expect(find.bySemanticsLabel('Week streak, no data'), findsOneWidget);
  });

  testWidgets('strength trend card shows the best load and a bar chart', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    expect(find.text('Strength trend'), findsOneWidget);
    expect(find.text('Last 30 days'), findsOneWidget);
    expect(find.text('Best logged load'), findsOneWidget);
    final best = tester.widget<NsMetricValue>(
      find.byWidgetPredicate((w) => w is NsMetricValue && w.value == '62.5'),
    );
    expect(best.unit, 'kg');
    expect(best.metric, NsMetric.training);
    expect(_strengthChart, findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp('Recent best working-set loads for .*62.5 kg for 8 reps'),
      ),
      findsOneWidget,
    );
    expect(find.text('8 reps'), findsNothing);
    expect(find.text('22/10'), findsOneWidget);
    expect(find.text('Last: 62.5 kg × 8 reps · Thu 22 Oct'), findsOneWidget);
    expect(
      find.text(
        'Top working-set weight per workout · actual logs, '
        'not an estimated 1-rep maximum',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('90 days'));
    await tester.pumpAndSettle();
    expect(find.text('Last 90 days'), findsOneWidget);
    await tester.tap(find.text('All time'));
    await tester.pumpAndSettle();
    expect(find.text('Last 30 days'), findsNothing);
    expect(find.text('All time'), findsNWidgets(2));
    await tester.tap(find.text('lb'));
    await tester.pumpAndSettle();
    final lb = tester.widget<NsMetricValue>(
      find.byWidgetPredicate((w) => w is NsMetricValue && w.value == '137.79'),
    );
    expect(lb.unit, 'lb');
  });

  testWidgets('loading shows skeleton cards and no spinner', (tester) async {
    tallView(tester);
    final gate = Completer<WorkoutHistorySnapshot>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _GatedHistoryRepository(gate),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(NsSkeletonCard), findsNWidgets(3));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Progress'), findsOneWidget);
    gate.complete(const WorkoutHistorySnapshot(sessions: []));
    await tester.pumpAndSettle();
  });

  testWidgets('a failed load shows an InsightCard with Try again', (
    tester,
  ) async {
    tallView(tester);
    final gate = Completer<WorkoutHistorySnapshot>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _GatedHistoryRepository(gate),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    gate.completeError(StateError('boom'));
    await tester.pumpAndSettle();
    expect(find.byType(InsightCard), findsOneWidget);
    expect(
      find.text(
        "Couldn't load your finished workouts. "
        'Your local workout records were not changed.',
      ),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('View details opens the session with its exercises', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    await tester.ensureVisible(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    // The name is the page title; "Workout details" is the card title.
    expect(find.text('Workout details'), findsOneWidget);
    expect(find.text('Workout wk'), findsOneWidget);
    expect(find.textContaining('started at'), findsNothing);
    expect(find.textContaining('Finished at'), findsNothing);
    // The headline is the volume in the training colour.
    final headline = tester.widget<NsMetricValue>(
      find.byWidgetPredicate(
        (w) => w is NsMetricValue && w.size == NsMetricSize.large,
      ),
    );
    expect(headline.value, '500');
    expect(headline.unit, 'kg');
    expect(headline.metric, NsMetric.training);
    expect(headline.size, NsMetricSize.large);
    expect(
      find.textContaining('Thu 22 Oct · 3:30 PM–4:00 PM'),
      findsOneWidget,
    ); // 10:00Z at +05:30
    expect(find.textContaining('· iPhone'), findsNothing);
    expect(find.bySemanticsLabel('Workout time, 30:00'), findsOneWidget);
    expect(find.bySemanticsLabel('Volume, 500 kg'), findsOneWidget);
    expect(find.bySemanticsLabel('Working sets, 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Exercises, 1'), findsOneWidget);
    expect(find.textContaining('From Apple Health'), findsNothing);
    expect(find.text('Historical snapshots are read-only.'), findsNothing);
    // Saved at +05:30; the suffix shows unless this machine is also at +05:30
    // at that instant.
    final machineOffset = DateTime.utc(
      2026,
      10,
      22,
      10,
      30,
    ).toLocal().timeZoneOffset;
    expect(
      find.textContaining('(UTC+05:30)'),
      machineOffset == const Duration(hours: 5, minutes: 30)
          ? findsNothing
          : findsOneWidget,
    );
    expect(find.text('1 exercise'), findsNothing);
    expect(find.text('Exercises'), findsNWidgets(2)); // grid label and heading
    expect(find.text('Bench press'), findsOneWidget);
    expect(find.textContaining('Historical snapshots'), findsNothing);
    // With no earlier workout there is nothing to beat: no badge, no accent.
    final set = tester.widget<NsMetricValue>(
      find.byWidgetPredicate(
        (w) => w is NsMetricValue && w.value == '8 × 62.5',
      ),
    );
    expect(set.unit, 'kg');
    expect(set.metric, isNull);
    expect(set.size, NsMetricSize.small);
    expect(
      find.byWidgetPredicate(
        (w) => w is NsTag && (w.label == 'Best' || w.label.startsWith('PR ')),
      ),
      findsNothing,
    );
  });

  testWidgets('a warm-up row says Warm-up in muted text and is never badged', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout(
      'wk',
      warmup: true,
      startedAtUtc: DateTime.utc(2026, 10, 22, 10),
    );
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    await tester.ensureVisible(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    expect(find.text('W'), findsNothing);
    final label = tester.widget<Text>(find.text('Warm-up'));
    expect(
      label.style?.color,
      Theme.of(tester.element(find.text('Warm-up'))).mutedColor,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is NsTag && (w.label == 'Best' || w.label.startsWith('PR ')),
      ),
      findsNothing,
    );
    final warm = tester.widget<NsMetricValue>(
      find.byWidgetPredicate(
        (w) => w is NsMetricValue && w.value == '10 × 20.0',
      ),
    );
    expect(warm.metric, isNull);
  });

  testWidgets('Progress with sessions at 2x text on 320 wide has no overflow', (
    tester,
  ) async {
    tallView(tester, width: 320);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    await tester.scrollUntilVisible(
      find.byType(NsSessionRow),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(NsSessionRow), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty Progress at 2x text on 320 wide has no overflow', (
    tester,
  ) async {
    tallView(tester, width: 320);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    expect(find.text('Nothing logged yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('strength detail with warm-up at 2x text on 320 wide fits', (
    tester,
  ) async {
    tallView(tester, width: 320);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    writeWorkout(
      'wk',
      warmup: true,
      startedAtUtc: DateTime.utc(2026, 10, 22, 10),
    );
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    router.go('/progress/workouts/wk');
    await tester.pumpAndSettle();
    expect(find.text('Warm-up'), findsOneWidget);
    // The label stays on one line instead of being squeezed into 64 dp.
    final style = tester.widget<Text>(find.text('Warm-up')).style!;
    final oneLine = TextPainter(
      text: TextSpan(text: 'Warm-up', style: style),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(2),
    )..layout();
    expect(
      tester.getSize(find.text('Warm-up')).height,
      closeTo(oneLine.height, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('planned and skipped set rows read on the exercise card', (
    tester,
  ) async {
    tallView(tester);
    WorkoutSetRecord Function(String) extra(
      String id,
      int position,
      WorkoutSetStatus status, {
      double? rpe,
    }) =>
        (exerciseUuid) => WorkoutSetRecord(
          uuid: id,
          exerciseUuid: exerciseUuid,
          position: position,
          kind: WorkoutSetKind.working,
          status: status,
          rpe: rpe,
        );
    writeWorkout(
      'wk',
      startedAtUtc: DateTime.utc(2026, 10, 22, 10),
      extraSets: [
        extra('planned', 1, WorkoutSetStatus.planned),
        extra('skipped', 2, WorkoutSetStatus.skipped),
      ],
    );
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    router.go('/progress/workouts/wk');
    await tester.pumpAndSettle();
    expect(find.text('Not recorded'), findsOneWidget);
    expect(find.text('Skipped'), findsOneWidget);
    final muted = Theme.of(tester.element(find.text('Skipped'))).mutedColor;
    expect(tester.widget<Text>(find.text('Skipped')).style?.color, muted);
    expect(tester.widget<Text>(find.text('Not recorded')).style?.color, muted);
    expect(
      find.byWidgetPredicate(
        (w) => w is NsTag && (w.label == 'Best' || w.label.startsWith('PR ')),
      ),
      findsNothing,
    );
  });

  testWidgets('the workout name is a header', (tester) async {
    tallView(tester);
    final handle = tester.ensureSemantics();
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    router.go('/progress/workouts/wk');
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('Workout wk')),
      matchesSemantics(label: 'Workout wk', isHeader: true),
    );
    handle.dispose();
  });

  testWidgets('a set with RPE shows it muted after the value', (tester) async {
    tallView(tester);
    writeWorkout(
      'wk',
      startedAtUtc: DateTime.utc(2026, 10, 22, 10),
      extraSets: [
        (ex) => WorkoutSetRecord(
          uuid: 'rpe-set',
          exerciseUuid: ex,
          position: 1,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.completed,
          reps: 5,
          loadGrams: 40000,
          rpe: 8,
          completedAtUtc: DateTime.utc(2026, 10, 22, 10, 20),
        ),
      ],
    );
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    router.go('/progress/workouts/wk');
    await tester.pumpAndSettle();
    final rpe = tester.widget<Text>(find.textContaining('RPE'));
    expect(rpe.data, contains('RPE 8'));
    expect(
      rpe.style?.color,
      Theme.of(tester.element(find.textContaining('RPE'))).mutedColor,
    );
  });

  testWidgets('the quiet when line uses 24 hour time when the system does', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 14));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
          ),
          progressNowProvider.overrideWithValue(DateTime.utc(2026, 10, 24, 12)),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!,
          ),
          home: const WorkoutHistoryDetailPage(sessionUuid: 'wk'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 14:00 UTC at +05:30 is 19:30.
    expect(find.textContaining('19:30–20:00'), findsOneWidget);
    expect(find.textContaining('PM'), findsNothing);
  });

  testWidgets('a bodyweight set shows reps and no Best tag', (tester) async {
    tallView(tester);
    writeWorkout(
      'wk',
      loadGrams: null,
      bodyweight: true,
      startedAtUtc: DateTime.utc(2026, 10, 22, 10),
    );
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    await tester.ensureVisible(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    final set = tester.widget<NsMetricValue>(
      find.byWidgetPredicate((w) => w is NsMetricValue && w.value == '8'),
    );
    expect(set.unit, 'reps');
    expect(set.metric, isNull);
    expect(
      find.byWidgetPredicate((w) => w is NsTag && w.label == 'Best'),
      findsNothing,
    );
  });

  testWidgets('a timed set shows its seconds in the session detail', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout(
      'wk',
      seconds: 45,
      startedAtUtc: DateTime.utc(2026, 10, 22, 10),
    );
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    await tester.ensureVisible(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('45 s'), findsOneWidget);
    expect(find.textContaining('reps'), findsNothing);
  });

  testWidgets('unsynced and local-only workouts are tagged', (tester) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    writeWorkout('old', startedAtUtc: DateTime.utc(2026, 10, 21, 10));
    writeWorkout('ok', startedAtUtc: DateTime.utc(2026, 10, 20, 10));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
          ),
          progressNowProvider.overrideWithValue(DateTime.utc(2026, 10, 24, 12)),
          workoutSyncFlagsProvider.overrideWithValue({
            'wk': WorkoutSyncFlag.notSynced,
            'old': WorkoutSyncFlag.localOnly,
            'ok': WorkoutSyncFlag.needsReview,
          }),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not synced'), findsOneWidget);
    expect(find.text('Local only'), findsOneWidget);
    expect(find.text('Needs review'), findsOneWidget);
    await tester.ensureVisible(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    expect(find.text('Workout details'), findsOneWidget);
    expect(find.text('Not synced'), findsOneWidget);
    final tag = tester.widget<NsTag>(find.widgetWithText(NsTag, 'Not synced'));
    expect(tag.warning, isTrue);
  });

  void markWatch(String id) {
    final sessions = store.box<WorkoutSessionEntity>();
    sessions.put(
      sessions.getAll().singleWhere((e) => e.uuid == id)
        ..origin = 'beyondrep_watch',
    );
  }

  testWidgets('a watch workout row and detail show the Apple Watch tag', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    markWatch('wk');
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    expect(find.text('Apple Watch'), findsOneWidget);
    await tester.ensureVisible(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    expect(find.text('Workout details'), findsOneWidget);
    expect(find.text('Apple Watch'), findsOneWidget);
    // The watch is the tag; the line carries no source.
    expect(find.textContaining('· iPhone'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('on Android a watch workout shows the Watch tag', (tester) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    markWatch('wk');
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    expect(find.text('Watch'), findsOneWidget);
    expect(find.text('Apple Watch'), findsNothing);
    await tester.ensureVisible(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    expect(find.text('Watch'), findsOneWidget);
  });

  testWidgets('a phone workout on iOS names the iPhone in the line', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    await tester.ensureVisible(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('· iPhone'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a failed history shows the card and Try again re-reads', (
    tester,
  ) async {
    tallView(tester);
    final fake = _FlakyHistoryRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(fake),
        ],
        child: const MaterialApp(
          home: WorkoutHistoryDetailPage(sessionUuid: 'none'),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    fake.initialRead.completeError(StateError('synthetic read failure'));
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't load this workout. Your workout was not changed."),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(fake.calls, 2);
    expect(find.text('This completed workout is unavailable.'), findsOneWidget);
  });

  testWidgets('a phone workout shows no Apple Watch tag', (tester) async {
    tallView(tester);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    expect(find.text('Apple Watch'), findsNothing);
    await tester.ensureVisible(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NsSessionRow).first);
    await tester.pumpAndSettle();
    expect(find.text('Workout details'), findsOneWidget);
    expect(find.text('Apple Watch'), findsNothing);
  });

  testWidgets('the watch row at text scale 2.0 on 320 wide has no overflow', (
    tester,
  ) async {
    tallView(tester, width: 320);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    writeWorkout('wk', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    markWatch('wk');
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    await tester.scrollUntilVisible(
      find.text('Apple Watch'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Apple Watch'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the month arrows browse history and stop at this month', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('old', startedAtUtc: DateTime.utc(2026, 9, 10, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    IconButton next() => tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.chevron_right).first,
    );
    expect(next().onPressed, isNull);
    expect(
      find.bySemanticsLabel('10 September, 30 minutes, 1 workout'),
      findsNothing,
    );

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('September 2026'), findsOneWidget);
    expect(
      find.bySemanticsLabel('10 September, 30 minutes, 1 workout'),
      findsOneWidget,
    );
    expect(next().onPressed, isNotNull);

    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    expect(find.text('October 2026'), findsOneWidget);
  });

  testWidgets('empty history is honest and contains no fictional best set', (
    tester,
  ) async {
    tallView(tester);
    await showProgress(tester);
    expect(find.text('Nothing logged yet'), findsOneWidget);
    expect(find.textContaining('Squat · demo'), findsNothing);
    expect(find.text('Workout history'), findsNothing);
  });

  testWidgets('one completed session supplies real progress and detail', (
    tester,
  ) async {
    tallView(tester);
    // A fixed Thursday and Saturday clock: with "now" the +5:30 session can
    // fall into next week on a Saturday evening UTC.
    writeWorkout('first', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    // 8 × 62.5 kg, in the week tile and in the session row.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is NsMetricValue &&
            w.value == '500' &&
            w.unit == 'kg' &&
            w.metric == NsMetric.training,
      ),
      findsNWidgets(2),
    );
    await tester.scrollUntilVisible(
      find.textContaining('Best logged load'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Best logged load'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is NsMetricValue && w.value == '62.5' && w.unit == 'kg',
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Workout first'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Workout first'));
    await tester.pumpAndSettle();
    expect(find.text('Workout details'), findsOneWidget);
    expect(find.text('Bench press'), findsOneWidget);
    expect(find.textContaining('8 × 62.5'), findsOneWidget);
  });

  testWidgets('paused workout is excluded even when a set was completed', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('unfinished', finish: false, pause: true);
    expect(
      ObjectBoxWorkoutRepository(store).getSession('unfinished')!.status,
      WorkoutStatus.paused,
    );
    await showProgress(tester);
    expect(find.text('Nothing logged yet'), findsOneWidget);
    expect(find.text('Workout unfinished'), findsNothing);
  });

  testWidgets('history handles tablet width and dark theme', (tester) async {
    tallView(tester);
    tallView(tester, width: 1200);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    writeWorkout('wide');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.dark),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1'), findsWidgets);
    expect(find.byType(ChoiceChip), findsAtLeastNWidgets(3));
    expect(find.text('Best logged load'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Workout wide'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Workout wide'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'completed unloaded session shows missing volume instead of zero',
    (tester) async {
      tallView(tester);
      writeWorkout('unloaded', loadGrams: null, bodyweight: true);
      await showProgress(tester);
      // Missing volume shows as a dash wherever it appears, never as zero.
      expect(find.text('—'), findsWidgets);
      expect(find.text('Strength trend'), findsOneWidget);
      expect(
        find.text(
          'Record a completed working set with weight to see '
          'exercise-level load history.',
        ),
        findsOneWidget,
      );
      expect(find.text('0'), findsNothing);
      expect(find.textContaining('0 kg'), findsNothing);
    },
  );

  test('a zero-load weighted set is rejected before entering history', () {
    expect(() => writeWorkout('zero', loadGrams: 0), throwsArgumentError);
  });

  testWidgets('date and reps are visible on trend, with an lb toggle', (
    tester,
  ) async {
    tallView(tester, width: 1024);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    writeWorkout('trend', startedAtUtc: DateTime.utc(2026, 10, 22, 10));
    await showProgressAt(tester, DateTime.utc(2026, 10, 24, 12));
    await tester.scrollUntilVisible(
      find.textContaining('Best logged load'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('8 reps'), findsNothing);
    final session = ObjectBoxWorkoutRepository(store).getSession('trend')!;
    final local = session.completedAtUtc!.add(const Duration(minutes: 330));
    expect(find.text('${local.day}/${local.month}'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'lb'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (w) => w is NsMetricValue && w.value == '137.79' && w.unit == 'lb',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('lb'), findsWidgets);
    // The week tile and the session row follow the chosen unit.
    expect(
      find.byWidgetPredicate(
        (w) => w is NsMetricValue && w.value == '1102.31' && w.unit == 'lb',
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('period filter honors injected UTC clock and boundary', (
    tester,
  ) async {
    tallView(tester);
    final anchor = DateTime.utc(2026, 10, 24, 12);
    writeWorkout(
      'recent',
      startedAtUtc: anchor.subtract(const Duration(days: 10)),
    );
    writeWorkout(
      'older',
      startedAtUtc: anchor.subtract(const Duration(days: 65)),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          progressNowProvider.overrideWithValue(anchor),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Workout recent'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Workout older'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('90 days'),
      -240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('90 days'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Workout older'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Workout older'), findsOneWidget);
  });

  testWidgets(
    'later Progress visit samples a fresh clock without re-reading history',
    (tester) async {
      tallView(tester);
      var clock = DateTime.utc(2026, 10, 24, 12);
      var sampled = 0;
      final repository = _CountingLoadedHistoryRepository(store);
      writeWorkout(
        'aging',
        startedAtUtc: clock.subtract(const Duration(days: 29)),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            objectBoxStoreProvider.overrideWithValue(store),
            workoutHistoryRepositoryProvider.overrideWithValue(repository),
            progressNowProvider.overrideWith((ref) {
              sampled++;
              return clock;
            }),
          ],
          child: MaterialApp.router(
            theme: BeyondRepTheme.build(Brightness.light),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Workout aging'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Workout aging'), findsOneWidget);
      expect(sampled, 1);
      expect(repository.calls, 1);
      router.go('/train');
      await tester.pumpAndSettle();
      clock = clock.add(const Duration(days: 3));
      router.go('/progress');
      await tester.pumpAndSettle();
      expect(find.text('No sessions in this period'), findsOneWidget);
      expect(sampled, 2);
      // History remains cached while the autoDisposed clock is resampled.
      expect(repository.calls, 1);
    },
  );

  testWidgets('returning from background updates 30-day boundary in place', (
    tester,
  ) async {
    tallView(tester);
    var clock = DateTime.utc(2026, 10, 24, 12);
    var sampled = 0;
    final repository = _CountingLoadedHistoryRepository(store);
    writeWorkout(
      'background',
      startedAtUtc: clock.subtract(const Duration(days: 29)),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(repository),
          progressNowProvider.overrideWith((ref) {
            sampled++;
            return clock;
          }),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No sessions in this period'), findsNothing);
    expect(sampled, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = clock.add(const Duration(days: 3));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('No sessions in this period'), findsOneWidget);
    expect(sampled, 2);
    expect(repository.calls, 1);
  });

  testWidgets('finish through ActiveWorkoutPage refreshes cached Progress', (
    tester,
  ) async {
    tallView(tester);
    writeWorkout('finishing', finish: false);
    await showProgress(tester);
    expect(find.text('Nothing logged yet'), findsOneWidget);
    router.go('/train/workout');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('logger-finish')), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    router.go('/progress');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Workout finishing'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Workout finishing'), findsOneWidget);
  });

  testWidgets(
    'finishing an invalid-backup workout refreshes the Today blocked notice',
    (tester) async {
      tallView(tester);
      writeWorkout('finishing', finish: false);
      final exerciseBox = store.box<WorkoutExerciseEntity>();
      final exercise = exerciseBox.getAll().single;
      // This exceeds the server's 160-codepoint exercise-name limit but
      // must not prevent an otherwise valid offline workout from finishing.
      exercise.nameSnapshot = '🏋️' * 161;
      exerciseBox.put(exercise);

      final api = FakeAuthApi()..sessionId = accountA;
      final binding = FakeBoundAccountStore()..saved = accountA;
      final auth = controller(api, binding);
      addTearDown(auth.dispose);
      await auth.restore();

      final container = ProviderContainer(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            _ImmediateHistoryRepository(store),
          ),
          accountAuthControllerProvider.overrideWithValue(auth),
          blockedWorkoutCountProvider.overrideWith(
            (ref) => ref.watch(workoutOutboxProvider).blockedCount(),
          ),
          ...catalogTestOverrides(),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: BeyondRepTheme.build(Brightness.light),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Prime the count while no receipt exists. This specifically guards
      // against the old never-invalidated cached provider behavior.
      expect(container.read(blockedWorkoutCountProvider), 0);
      router.go('/train/workout');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish workout'));
      await tester.pumpAndSettle();
      expect(container.read(blockedWorkoutCountProvider), 1);
      expect(
        store.box<WorkoutSyncOutboxEntity>().getAll().single.state,
        'blocked',
      );

      router.go('/today');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('1 completed workout saved on this phone'),
        findsOneWidget,
      );
      expect(
        find.textContaining('No upload will be attempted'),
        findsOneWidget,
      );
      // Dispose before the test ends: the clock's midnight timer must be gone.
      await tester.pumpWidget(const SizedBox());
      container.dispose();
    },
  );

  testWidgets('history is cached across navigation and refresh is explicit', (
    tester,
  ) async {
    tallView(tester);
    final fake = _CountingHistoryRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(fake),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fake.calls, 1);
    expect(find.text('Nothing logged yet'), findsOneWidget);
    router.go('/train');
    await tester.pumpAndSettle();
    router.go('/progress');
    await tester.pumpAndSettle();
    expect(fake.calls, 1);
    await tester.tap(find.byTooltip('Refresh completed workouts'));
    await tester.pumpAndSettle();
    expect(fake.calls, 2);
  });

  testWidgets('initial loading, error and retry recover without false data', (
    tester,
  ) async {
    tallView(tester);
    final fake = _FlakyHistoryRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(fake),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    // A pending first read must show skeleton cards, not an empty history or
    // invented numbers.
    expect(find.byType(NsSkeletonCard), findsNWidgets(3));
    expect(find.text('Nothing logged yet'), findsNothing);
    fake.initialRead.completeError(StateError('synthetic read failure'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining("Couldn't load your finished workouts"),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing logged yet'), findsOneWidget);
    expect(fake.calls, 2);
  });
}

/// Widget tests use immediate native read of the same ObjectBox Store;
/// worker-isolate behavior is independently tested by the native suite.
class _ImmediateHistoryRepository implements WorkoutHistoryRepository {
  _ImmediateHistoryRepository(Store store)
    : _native = ObjectBoxWorkoutHistoryRepository(store);
  final ObjectBoxWorkoutHistoryRepository _native;
  @override
  WorkoutHistorySnapshot readCompleted() => _native.readCompleted();
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() async => readCompleted();
}

class _FlakyHistoryRepository implements WorkoutHistoryRepository {
  final initialRead = Completer<WorkoutHistorySnapshot>();
  int calls = 0;
  @override
  WorkoutHistorySnapshot readCompleted() =>
      const WorkoutHistorySnapshot(sessions: []);
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() {
    calls++;
    if (calls == 1) return initialRead.future;
    return Future.value(readCompleted());
  }
}

class _CountingHistoryRepository implements WorkoutHistoryRepository {
  int calls = 0;
  @override
  WorkoutHistorySnapshot readCompleted() =>
      const WorkoutHistorySnapshot(sessions: []);
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() async {
    calls++;
    return readCompleted();
  }
}

class _CountingLoadedHistoryRepository implements WorkoutHistoryRepository {
  _CountingLoadedHistoryRepository(Store store)
    : _native = ObjectBoxWorkoutHistoryRepository(store);
  final ObjectBoxWorkoutHistoryRepository _native;
  int calls = 0;

  @override
  WorkoutHistorySnapshot readCompleted() => _native.readCompleted();
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() async {
    calls++;
    return readCompleted();
  }
}

class _GatedHistoryRepository implements WorkoutHistoryRepository {
  _GatedHistoryRepository(this.gate);
  final Completer<WorkoutHistorySnapshot> gate;
  @override
  WorkoutHistorySnapshot readCompleted() => throw UnimplementedError();
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() => gate.future;
}
