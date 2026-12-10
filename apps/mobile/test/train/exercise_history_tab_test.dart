import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/train/exercise_history_tab.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const def = 'builtin.v1.lat-pulldown';
final now = DateTime.utc(2026, 12, 10, 12);

WorkoutSetRecord set(
  String id,
  int position, {
  int? reps,
  int? seconds,
  double? kg,
  double? lb,
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  List<SetDrop> drops = const [],
}) => WorkoutSetRecord(
  uuid: id,
  exerciseUuid: 'e1',
  position: position,
  kind: kind,
  status: status,
  reps: reps,
  durationSeconds: seconds,
  loadGrams: kg != null
      ? LoadUnits.toGrams(kg, LoadUnit.kg)
      : lb != null
      ? LoadUnits.toGrams(lb, LoadUnit.lb)
      : null,
  inputUnit: lb != null ? LoadUnit.lb : LoadUnit.kg,
  completedAtUtc: status == WorkoutSetStatus.completed
      ? DateTime.utc(2026, 1, 1)
      : null,
  drops: drops,
);

WorkoutSessionRecord session(
  String id,
  String name,
  DateTime at,
  List<WorkoutSetRecord> sets,
) => WorkoutSessionRecord(
  uuid: id,
  name: name,
  status: WorkoutStatus.completed,
  startedAtUtc: at.subtract(const Duration(hours: 1)),
  completedAtUtc: at,
  originalOffsetMinutes: 0,
  revision: 1,
  exercises: [
    WorkoutExerciseRecord(
      uuid: 'e1',
      sessionUuid: id,
      definitionUuid: def,
      nameSnapshot: 'Lat Pulldown',
      position: 0,
    ),
  ],
  sets: sets,
);

Future<GoRouter> pump(
  WidgetTester tester,
  List<WorkoutSessionRecord> sessions, {
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(
          body: SingleChildScrollView(
            child: ExerciseHistoryView(exerciseId: def),
          ),
        ),
      ),
      GoRoute(
        path: '/progress/workouts/:id',
        builder: (_, state) =>
            Scaffold(body: Text('detail ${state.pathParameters['id']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        progressNowProvider.overrideWithValue(now),
        if (overrides.isEmpty)
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => WorkoutHistorySnapshot(sessions: sessions),
          ),
        ...overrides,
      ],
      child: MaterialApp.router(
        theme: BeyondRepTheme.build(Brightness.light),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  final older = DateTime.utc(2026, 11, 24, 18, 5);
  final newer = DateTime.utc(2026, 12, 1, 12);

  List<WorkoutSessionRecord> two() => [
    session('s1', 'Back day', older, [
      set('a', 0, reps: 10, kg: 40, kind: WorkoutSetKind.warmup),
      set('b', 1, reps: 8, kg: 45),
      set('c', 2, reps: 6, kg: 50, status: WorkoutSetStatus.skipped),
    ]),
    session('s2', 'Pull day', newer, [
      set('d', 0, reps: 8, kg: 50, drops: [SetDrop(loadGrams: 35000, reps: 4)]),
      set('e', 1, reps: 5, lb: 100),
    ]),
  ];

  testWidgets('newest session first with name, date and time', (tester) async {
    await pump(tester, two());
    final pull = tester.getTopLeft(find.text('Pull day')).dy;
    final back = tester.getTopLeft(find.text('Back day')).dy;
    expect(pull, lessThan(back));
    expect(find.text('Tue 1 Dec · 12:00 PM'), findsOneWidget);
    expect(find.text('Tue 24 Nov · 6:05 PM'), findsOneWidget);
    expect(find.text('Set'), findsNWidgets(2));
    expect(find.text('Weight & reps'), findsNWidgets(2));
  });

  testWidgets('sets, warm-ups, drops, units; skipped sets are left out', (
    tester,
  ) async {
    await pump(tester, two());
    expect(find.text('Warm-up'), findsOneWidget);
    expect(find.text('40 kg × 10'), findsOneWidget);
    expect(find.text('45 kg × 8'), findsOneWidget);
    expect(find.text('50 kg × 6'), findsNothing);
    expect(find.text('50 kg × 8'), findsOneWidget);
    expect(find.text('↓ 35 × 4'), findsOneWidget);
    expect(find.text('100 lb × 5'), findsOneWidget);
    // Working sets are numbered by position + 1.
    expect(find.text('2'), findsNWidgets(2));
    expect(find.text('1'), findsOneWidget);
    expect(find.text('3'), findsNothing);
  });

  testWidgets('set rows read as sentences, drops and warm-ups included', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, [
      session('s1', 'Back day', older, [
        set('a', 0, reps: 10, kg: 40, kind: WorkoutSetKind.warmup),
        set(
          'b',
          1,
          reps: 7,
          kg: 45,
          drops: [SetDrop(loadGrams: 35000, reps: 4)],
        ),
      ]),
    ]);
    expect(find.bySemanticsLabel('Warm-up, 40 kg × 10'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Set 2, 45 kg × 7, drop 35 kg × 4'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('timed and bodyweight sets read naturally', (tester) async {
    await pump(tester, [
      session('s1', 'Core', newer, [
        set('a', 0, seconds: 40),
        set('b', 1, reps: 12),
      ]),
    ]);
    expect(find.text('40 s'), findsOneWidget);
    expect(find.text('12 reps'), findsOneWidget);
  });

  testWidgets('tapping a card opens that workout', (tester) async {
    await pump(tester, two());
    await tester.tap(find.text('Back day'));
    await tester.pumpAndSettle();
    expect(find.text('detail s1'), findsOneWidget);
  });

  testWidgets('a card is a labelled button for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, two());
    expect(
      find.bySemanticsLabel(RegExp('Pull day.*Tue 1 Dec', dotAll: true)),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('never logged says so', (tester) async {
    await pump(tester, const []);
    expect(find.text('No sets logged yet.'), findsOneWidget);
  });

  testWidgets('a failed read shows Try again', (tester) async {
    var reads = 0;
    await pump(
      tester,
      const [],
      overrides: [
        completedWorkoutHistoryProvider.overrideWith((ref) async {
          reads++;
          if (reads == 1) throw StateError('synthetic');
          return const WorkoutHistorySnapshot(sessions: []);
        }),
      ],
    );
    expect(find.text("Couldn't load your history."), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No sets logged yet.'), findsOneWidget);
  });
}
