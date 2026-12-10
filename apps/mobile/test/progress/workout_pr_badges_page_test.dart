import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSetRecord _set(
  String id,
  String exercise,
  int position, {
  int? load,
  int? reps,
  int? seconds,
  WorkoutSetKind kind = WorkoutSetKind.working,
  List<SetDrop> drops = const [],
}) => WorkoutSetRecord(
  uuid: id,
  exerciseUuid: exercise,
  position: position,
  kind: kind,
  status: WorkoutSetStatus.completed,
  reps: reps,
  loadGrams: load,
  durationSeconds: seconds,
  drops: drops,
  completedAtUtc: DateTime.utc(2026, 12, 1),
);

WorkoutSessionRecord _session(
  String id,
  int day,
  List<WorkoutSetRecord> sets, {
  List<(String uuid, String def, String name)> exercises = const [
    ('e1', 'def-bench', 'Bench press'),
  ],
}) => WorkoutSessionRecord(
  uuid: id,
  name: 'Workout $id',
  status: WorkoutStatus.completed,
  startedAtUtc: DateTime.utc(2026, 12, day, 9),
  completedAtUtc: DateTime.utc(2026, 12, day, 10),
  originalOffsetMinutes: 0,
  revision: 1,
  exercises: [
    for (var i = 0; i < exercises.length; i++)
      WorkoutExerciseRecord(
        uuid: exercises[i].$1,
        sessionUuid: id,
        definitionUuid: exercises[i].$2,
        nameSnapshot: exercises[i].$3,
        position: i,
      ),
  ],
  sets: sets,
);

final _past = _session('past', 1, [_set('p1', 'e1', 0, load: 80000, reps: 5)]);

void main() {
  Future<void> show(
    WidgetTester tester,
    List<WorkoutSessionRecord> all, {
    String open = 'now',
    double width = 800,
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 4000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => WorkoutHistorySnapshot(sessions: all),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: WorkoutHistoryDetailPage(sessionUuid: open),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tag(String label) =>
      find.byWidgetPredicate((w) => w is NsTag && w.label == label);

  testWidgets('a set that beats history shows the first earned badge only', (
    tester,
  ) async {
    final now = _session('now', 5, [_set('n1', 'e1', 0, load: 90000, reps: 5)]);
    await show(tester, [_past, now]);
    expect(tag('PR weight'), findsOneWidget);
    expect(tag('PR 1RM'), findsNothing);
    expect(tag('PR set'), findsNothing);
    expect(tag('Best'), findsNothing);
  });

  testWidgets('the spoken label lists every earned kind', (tester) async {
    final handle = tester.ensureSemantics();
    final now = _session('now', 5, [_set('n1', 'e1', 0, load: 90000, reps: 5)]);
    await show(tester, [_past, now]);
    expect(
      tester.getSemantics(find.byType(NsTag).first).label,
      'Set 1, 5 reps × 90.0 kg, PR weight, PR 1RM, PR set',
    );
    handle.dispose();
  });

  testWidgets('first time and ties earn no badge', (tester) async {
    final first = _session('now', 5, [
      _set('n1', 'e1', 0, load: 90000, reps: 5),
    ]);
    await show(tester, [first]);
    expect(find.textContaining('PR '), findsNothing);
    final tie = _session('now', 5, [_set('n1', 'e1', 0, load: 80000, reps: 5)]);
    await show(tester, [_past, tie]);
    expect(find.textContaining('PR '), findsNothing);
  });

  testWidgets('a later, heavier workout is not history', (tester) async {
    final now = _session('now', 5, [_set('n1', 'e1', 0, load: 90000, reps: 5)]);
    final later = _session('later', 9, [
      _set('l1', 'e1', 0, load: 120000, reps: 5),
    ]);
    await show(tester, [later, now]);
    expect(find.textContaining('PR '), findsNothing);
  });

  testWidgets('a later workout does not take away an earlier PR', (
    tester,
  ) async {
    final now = _session('now', 5, [_set('n1', 'e1', 0, load: 90000, reps: 5)]);
    final later = _session('later', 9, [
      _set('l1', 'e1', 0, load: 120000, reps: 5),
    ]);
    await show(tester, [_past, later, now]);
    expect(tag('PR weight'), findsOneWidget);
  });

  testWidgets('warm-ups are listed but never badged', (tester) async {
    final now = _session('now', 5, [
      _set('w', 'e1', 0, load: 100000, reps: 5, kind: WorkoutSetKind.warmup),
      _set('n1', 'e1', 1, load: 90000, reps: 5),
    ]);
    await show(tester, [_past, now]);
    expect(find.text('Warm-up'), findsOneWidget);
    expect(tag('PR weight'), findsOneWidget);
  });

  testWidgets('drops stay under the set and count for PR set', (tester) async {
    final now = _session('now', 5, [
      _set(
        'n1',
        'e1',
        0,
        load: 80000,
        reps: 5,
        drops: const [SetDrop(loadGrams: 60000, reps: 8)],
      ),
    ]);
    await show(tester, [_past, now]);
    expect(tag('PR set'), findsOneWidget);
    expect(find.text('↓ 60.0 × 8'), findsOneWidget);
  });

  testWidgets('a longer hold earns PR time', (tester) async {
    final plankPast = _session(
      'past',
      1,
      [_set('p1', 'e1', 0, seconds: 60)],
      exercises: const [('e1', 'def-plank', 'Plank')],
    );
    final now = _session(
      'now',
      5,
      [_set('n1', 'e1', 0, seconds: 75)],
      exercises: const [('e1', 'def-plank', 'Plank')],
    );
    await show(tester, [plankPast, now]);
    expect(tag('PR time'), findsOneWidget);
    final held = tester.widget<NsMetricValue>(
      find.byWidgetPredicate(
        (w) => w is NsMetricValue && w.value == '1 min 15 s',
      ),
    );
    expect(held.metric, NsMetric.training);
  });

  testWidgets('two exercises in one session are badged separately', (
    tester,
  ) async {
    final squatPast = _session(
      'past2',
      2,
      [_set('q1', 'e9', 0, load: 100000, reps: 5)],
      exercises: const [('e9', 'def-squat', 'Squat')],
    );
    final now = _session(
      'now',
      5,
      [
        _set('n1', 'e1', 0, load: 90000, reps: 5),
        _set('n2', 'e2', 0, load: 90000, reps: 5),
      ],
      exercises: const [
        ('e1', 'def-bench', 'Bench press'),
        ('e2', 'def-squat', 'Squat'),
      ],
    );
    await show(tester, [_past, squatPast, now]);
    expect(tag('PR weight'), findsOneWidget);
    expect(find.text('Bench press'), findsOneWidget);
    expect(find.text('Squat'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits at 320 dp and 200% text in ${brightness.name}', (
      tester,
    ) async {
      final now = _session('now', 5, [
        _set('n1', 'e1', 0, load: 90000, reps: 5),
      ]);
      await show(
        tester,
        [_past, now],
        width: 320,
        textScale: 2,
        brightness: brightness,
      );
      expect(tag('PR weight'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
