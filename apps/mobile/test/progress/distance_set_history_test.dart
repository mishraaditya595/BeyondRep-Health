import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/progress/domain/exercise_performance.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/train/exercise_history_tab.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Carry, sled and loaded-hold sets in the finished workout and on the
/// exercise's history tab (docs/superpowers/specs/
/// 2026-12-14-carry-sled-sprint-logging-design.md, section 3).

const _def = 'builtin.v1.farmers-walk';
final _start = DateTime.utc(2026, 12, 10, 10);

WorkoutSetRecord _set(
  String id,
  int position, {
  int? metres,
  int? seconds,
  int? grams,
  LoadUnit unit = LoadUnit.kg,
}) => WorkoutSetRecord(
  uuid: id,
  exerciseUuid: 'e1',
  position: position,
  kind: WorkoutSetKind.working,
  status: WorkoutSetStatus.completed,
  durationSeconds: seconds,
  distanceMeters: metres,
  loadGrams: grams,
  inputUnit: unit,
  completedAtUtc: _start.add(Duration(minutes: position + 1)),
);

WorkoutSessionRecord _session(List<WorkoutSetRecord> sets) =>
    WorkoutSessionRecord(
      uuid: 'wk',
      name: 'Strongman',
      status: WorkoutStatus.completed,
      startedAtUtc: _start,
      completedAtUtc: _start.add(const Duration(minutes: 40)),
      originalOffsetMinutes: 0,
      revision: 1,
      exercises: [
        WorkoutExerciseRecord(
          uuid: 'e1',
          sessionUuid: 'wk',
          definitionUuid: _def,
          nameSnapshot: "Farmer's walk",
          muscleSnapshot: 'Full body',
          position: 0,
        ),
      ],
      sets: sets,
    );

final _sets = [
  _set('a', 0, metres: 20, grams: 60000),
  _set('b', 1, metres: 20),
  _set('c', 2, seconds: 45, grams: 20000),
  _set('d', 3, metres: 20, seconds: 4),
  _set(
    'e',
    4,
    metres: 1500,
    grams: LoadUnits.toGrams(135, LoadUnit.lb),
    unit: LoadUnit.lb,
  ),
];

void _size(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 3000);
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('the finished workout reads load, distance and time', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _size(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => WorkoutHistorySnapshot(sessions: [_session(_sets)]),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const WorkoutHistoryDetailPage(sessionUuid: 'wk'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('60 kg × 20 m', findRichText: true), findsOneWidget);
    expect(find.text('20 m', findRichText: true), findsOneWidget);
    expect(find.text('20 kg × 45 s', findRichText: true), findsOneWidget);
    expect(find.text('20 m in 4 s', findRichText: true), findsOneWidget);
    expect(find.text('135 lb × 1.5 km', findRichText: true), findsOneWidget);
    expect(find.bySemanticsLabel('Set 1, 60 kg × 20 m'), findsOneWidget);
    expect(find.bySemanticsLabel('Set 4, 20 m in 4 s'), findsOneWidget);
    // Never a made-up rep count.
    expect(find.textContaining('reps', findRichText: true), findsNothing);
    expect(find.textContaining('?', findRichText: true), findsNothing);
    handle.dispose();
  });

  testWidgets('the history tab reads the same, under a Distance heading', (
    tester,
  ) async {
    _size(tester);
    final performance = exercisePerformance(
      WorkoutHistorySnapshot(sessions: [_session(_sets)]),
      _def,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [progressNowProvider.overrideWithValue(_start)],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExerciseHistoryTab(performance: performance),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Distance'), findsOneWidget);
    expect(find.text('Weight & reps'), findsNothing);
    expect(find.text('60 kg × 20 m'), findsOneWidget);
    expect(find.text('20 m'), findsOneWidget);
    expect(find.text('20 kg × 45 s'), findsOneWidget);
    expect(find.text('20 m in 4 s'), findsOneWidget);
    expect(find.text('135 lb × 1.5 km'), findsOneWidget);
    expect(find.textContaining('reps'), findsNothing);
  });

  testWidgets('a timed exercise on the history tab reads under Time', (
    tester,
  ) async {
    _size(tester);
    final performance = exercisePerformance(
      WorkoutHistorySnapshot(
        sessions: [
          _session([
            _set('a', 0, seconds: 45, grams: 20000),
            _set('b', 1, seconds: 30),
          ]),
        ],
      ),
      _def,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [progressNowProvider.overrideWithValue(_start)],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExerciseHistoryTab(performance: performance),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Time'), findsOneWidget);
    expect(find.text('20 kg × 45 s'), findsOneWidget);
    expect(find.text('30 s'), findsOneWidget);
  });
}
