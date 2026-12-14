import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/charts/line_chart.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/features/progress/domain/exercise_performance.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/train/exercise_summary_section.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

const def = 'builtin.v1.lat-pulldown';
final now = DateTime.utc(2026, 12, 10, 12);

WorkoutSetRecord set(
  String id,
  int position, {
  int? reps,
  int? seconds,
  int? metres,
  double? kg,
  double? lb,
  WorkoutSetKind kind = WorkoutSetKind.working,
  List<SetDrop> drops = const [],
}) => WorkoutSetRecord(
  uuid: id,
  exerciseUuid: 'e1',
  position: position,
  kind: kind,
  status: WorkoutSetStatus.completed,
  reps: reps,
  durationSeconds: seconds,
  distanceMeters: metres,
  loadGrams: kg != null
      ? LoadUnits.toGrams(kg, LoadUnit.kg)
      : lb != null
      ? LoadUnits.toGrams(lb, LoadUnit.lb)
      : null,
  inputUnit: lb != null ? LoadUnit.lb : LoadUnit.kg,
  completedAtUtc: DateTime.utc(2026, 1, 1),
  drops: drops,
);

WorkoutSessionRecord session(
  String id,
  DateTime at,
  List<WorkoutSetRecord> sets,
) => WorkoutSessionRecord(
  uuid: id,
  name: 'Pull day',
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

/// 20 Apr (outside 6M), 20 Sep (inside 3M, outside 1M), 1 Dec (latest).
List<WorkoutSessionRecord> pulldownHistory() => [
  session('old', DateTime.utc(2026, 4, 20, 12), [set('a', 0, reps: 8, kg: 30)]),
  session('mid', DateTime.utc(2026, 9, 20, 12), [set('b', 0, reps: 8, kg: 40)]),
  session('new', DateTime.utc(2026, 12, 1, 12), [
    set('c', 0, reps: 6, kg: 50),
    set('d', 1, reps: 7, kg: 50),
    set('e', 2, reps: 12, kg: 40),
    set('f', 3, reps: 10, kg: 26),
    set('w', 4, reps: 10, kg: 90, kind: WorkoutSetKind.warmup),
  ]),
];

Future<void> pump(
  WidgetTester tester,
  List<WorkoutSessionRecord> sessions, {
  double width = 400,
  double? paneWidth,
  Brightness brightness = Brightness.light,
  Widget? leading,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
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
      child: MaterialApp(
        theme: BeyondRepTheme.build(brightness),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: paneWidth,
              child: ExercisePerformanceView(exerciseId: def, leading: leading),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder metricPill(String label) => find.descendant(
  of: find.byType(NsChoicePills<ExerciseMetric>),
  matching: find.text(label),
);

double cardLeft(WidgetTester tester, String title) => tester
    .getTopLeft(
      find.ancestor(of: find.text(title), matching: find.byType(Card)),
    )
    .dx;

Finder inKey(String key, String text) =>
    find.descendant(of: find.byKey(ValueKey(key)), matching: find.text(text));

List<double?> chartValues(WidgetTester tester) =>
    tester.widget<NsLineChart>(find.byType(NsLineChart)).values;

NsMetricValue headline(WidgetTester tester) =>
    tester.widgetList<NsMetricValue>(find.byType(NsMetricValue)).first;

void main() {
  testWidgets('headline shows the latest value and its date', (tester) async {
    await pump(tester, pulldownHistory());
    expect(headline(tester).value, '50');
    expect(headline(tester).unit, 'kg');
    expect(find.text('1 Dec'), findsWidgets);
  });

  testWidgets('range pills change the chart series, 3M by default', (
    tester,
  ) async {
    await pump(tester, pulldownHistory());
    for (final label in ['1M', '3M', '6M', '1Y', 'All']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(chartValues(tester), [40, 50]);
    await tester.tap(find.text('1M'));
    await tester.pumpAndSettle();
    expect(chartValues(tester), [50]);
    await tester.tap(find.text('1Y'));
    await tester.pumpAndSettle();
    expect(chartValues(tester), [30, 40, 50]);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(chartValues(tester), [30, 40, 50]);
  });

  testWidgets('metric pills switch the headline', (tester) async {
    await pump(tester, pulldownHistory());
    await tester.tap(metricPill('One rep max'));
    await tester.pumpAndSettle();
    expect(headline(tester).value, '61.7');
    await tester.tap(metricPill('Best set volume'));
    await tester.pumpAndSettle();
    expect(headline(tester).value, '480');
    await tester.tap(metricPill('Heaviest weight'));
    await tester.pumpAndSettle();
    expect(headline(tester).value, '50');
  });

  testWidgets('personal records and set records, warm-up excluded', (
    tester,
  ) async {
    await pump(tester, pulldownHistory());
    expect(find.text('Personal records'), findsOneWidget);
    expect(inKey('record-heaviest', '50 kg'), findsOneWidget);
    expect(inKey('record-1rm', '61.7 kg'), findsOneWidget);
    expect(inKey('record-set-volume', '40 kg × 12'), findsOneWidget);
    expect(inKey('record-session-volume', '1,390 kg'), findsOneWidget);
    expect(find.text('Set records'), findsOneWidget);
    expect(inKey('set-record-6', '50 kg'), findsOneWidget);
    expect(inKey('set-record-12', '40 kg'), findsOneWidget);
    // The 90 kg warm-up set is in no record.
    expect(find.text('90 kg'), findsNothing);
    expect(find.byKey(const ValueKey('set-record-10')), findsOneWidget);
  });

  testWidgets('the set records card collapses and expands', (tester) async {
    await pump(tester, pulldownHistory());
    expect(find.byKey(const ValueKey('set-record-6')), findsOneWidget);
    await tester.tap(find.text('Set records'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('set-record-6')), findsNothing);
    await tester.tap(find.text('Set records'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('set-record-6')), findsOneWidget);
  });

  testWidgets('the chart has a summary label', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, pulldownHistory());
    expect(
      find.bySemanticsLabel(RegExp('Heaviest weight.*40.*50')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a pound exercise shows lb', (tester) async {
    await pump(tester, [
      session('s', DateTime.utc(2026, 12, 1, 12), [
        set('a', 0, reps: 5, lb: 100),
      ]),
    ]);
    expect(headline(tester).unit, 'lb');
    expect(inKey('record-heaviest', '100 lb'), findsOneWidget);
    expect(inKey('set-record-5', '100 lb'), findsOneWidget);
  });

  testWidgets('a timed exercise shows time records and no weight', (
    tester,
  ) async {
    await pump(tester, [
      session('s', DateTime.utc(2026, 12, 1, 12), [
        set('a', 0, seconds: 40),
        set('b', 1, seconds: 80),
      ]),
    ]);
    expect(find.text('Longest time'), findsOneWidget);
    expect(find.text('Best session time'), findsOneWidget);
    expect(find.text('Heaviest weight'), findsNothing);
    expect(find.text('Set records'), findsNothing);
    expect(inKey('record-longest', '1 min 20 s'), findsOneWidget);
    expect(inKey('record-session-time', '2 min'), findsOneWidget);
  });

  testWidgets('a carry shows distance records and the heaviest load', (
    tester,
  ) async {
    await pump(tester, [
      session('s', DateTime.utc(2026, 12, 1, 12), [
        set('a', 0, metres: 40, kg: 60),
        set('b', 1, metres: 1500, kg: 40),
      ]),
    ]);
    expect(headline(tester).value, '1.5 km');
    expect(headline(tester).unit, isNull);
    expect(find.text('Longest distance'), findsOneWidget);
    expect(inKey('record-longest-distance', '1.5 km'), findsOneWidget);
    expect(inKey('record-session-distance', '1.54 km'), findsOneWidget);
    expect(inKey('record-heaviest', '60 kg'), findsOneWidget);
    expect(find.text('Set records'), findsNothing);
    expect(find.text('Most reps'), findsNothing);
    expect(find.byType(NsChoicePills<ExerciseMetric>), findsNothing);
  });

  testWidgets('a loaded hold shows its heaviest load next to its time', (
    tester,
  ) async {
    await pump(tester, [
      session('s', DateTime.utc(2026, 12, 1, 12), [
        set('a', 0, seconds: 45, kg: 20),
      ]),
    ]);
    expect(inKey('record-longest', '45 s'), findsOneWidget);
    expect(inKey('record-heaviest', '20 kg'), findsOneWidget);
  });

  testWidgets('a bodyweight exercise shows most reps', (tester) async {
    await pump(tester, [
      session('s', DateTime.utc(2026, 12, 1, 12), [
        set('a', 0, reps: 10),
        set('b', 1, reps: 12),
      ]),
    ]);
    expect(find.text('Most reps'), findsOneWidget);
    expect(inKey('record-most-reps', '12'), findsOneWidget);
    expect(inKey('record-most-reps-session', '22'), findsOneWidget);
    expect(find.text('Heaviest weight'), findsNothing);
    expect(find.text('One rep max'), findsNothing);
  });

  testWidgets('one session shows one point and a number', (tester) async {
    await pump(tester, [
      session('s', DateTime.utc(2026, 12, 1, 12), [
        set('a', 0, reps: 5, kg: 60),
      ]),
    ]);
    expect(chartValues(tester), [60]);
    expect(headline(tester).value, '60');
  });

  testWidgets('an exercise never logged says so', (tester) async {
    await pump(tester, const [], leading: const Text('LEADING'));
    expect(find.text('No sets logged yet.'), findsOneWidget);
    expect(find.text('LEADING'), findsOneWidget);
    expect(find.byType(NsLineChart), findsNothing);
  });

  testWidgets('a range with no sessions says so instead of an empty chart', (
    tester,
  ) async {
    await pump(tester, [
      session('s', DateTime.utc(2026, 4, 20, 12), [
        set('a', 0, reps: 5, kg: 60),
      ]),
    ]);
    expect(find.text('No sessions in this range.'), findsOneWidget);
    expect(find.byType(NsLineChart), findsNothing);
    await tester.tap(find.text('1Y'));
    await tester.pumpAndSettle();
    expect(chartValues(tester), [60]);
  });

  testWidgets('two columns from 840 dp, one below', (tester) async {
    await pump(
      tester,
      pulldownHistory(),
      width: 900,
      leading: const Text('LEADING'),
    );
    final leading = tester.getTopLeft(find.text('LEADING')).dx;
    expect(cardLeft(tester, 'Personal records'), lessThan(leading));
    expect(cardLeft(tester, 'Set records'), leading);

    await pump(
      tester,
      pulldownHistory(),
      width: 400,
      leading: const Text('LEADING'),
    );
    expect(
      cardLeft(tester, 'Personal records'),
      tester.getTopLeft(find.text('LEADING')).dx,
    );
  });

  testWidgets('loading shows a progress indicator, not a blank page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          progressNowProvider.overrideWithValue(now),
          completedWorkoutHistoryProvider.overrideWith(
            (ref) => Future<WorkoutHistorySnapshot>.delayed(
              const Duration(hours: 1),
              () => const WorkoutHistorySnapshot(sessions: []),
            ),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const Scaffold(
            body: ExercisePerformanceView(
              exerciseId: def,
              leading: Text('LEADING'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('LEADING'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(hours: 2));
  });

  testWidgets('a failed read shows Try again, which reads again', (
    tester,
  ) async {
    var reads = 0;
    await pump(
      tester,
      const [],
      leading: const Text('LEADING'),
      overrides: [
        completedWorkoutHistoryProvider.overrideWith((ref) async {
          reads++;
          if (reads == 1) throw StateError('synthetic');
          return const WorkoutHistorySnapshot(sessions: []);
        }),
      ],
    );
    expect(find.text("Couldn't load your history."), findsOneWidget);
    expect(find.text('LEADING'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('No sets logged yet.'), findsOneWidget);
  });

  testWidgets('a narrow pane in a wide window keeps one column', (
    tester,
  ) async {
    await pump(
      tester,
      pulldownHistory(),
      width: 900,
      paneWidth: 420,
      leading: const Text('LEADING'),
    );
    expect(
      cardLeft(tester, 'Personal records'),
      tester.getTopLeft(find.text('LEADING')).dx,
    );
  });

  testWidgets('best set volume says how many drops it includes', (
    tester,
  ) async {
    await pump(tester, [
      session('s', DateTime.utc(2026, 12, 1, 12), [
        set(
          'a',
          0,
          reps: 8,
          kg: 45,
          drops: const [SetDrop(loadGrams: 35000, reps: 4)],
        ),
        set('b', 1, reps: 8, kg: 40),
      ]),
    ]);
    expect(inKey('record-set-volume', '45 kg × 8 + 1 drop'), findsOneWidget);
  });

  testWidgets('best set volume pluralises drops', (tester) async {
    await pump(tester, [
      session('s', DateTime.utc(2026, 12, 1, 12), [
        set(
          'a',
          0,
          reps: 8,
          kg: 45,
          drops: const [
            SetDrop(loadGrams: 35000, reps: 4),
            SetDrop(loadGrams: 30000, reps: 4),
          ],
        ),
      ]),
    ]);
    expect(inKey('record-set-volume', '45 kg × 8 + 2 drops'), findsOneWidget);
  });

  testWidgets('set record rows read as a sentence', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, [
      session('s', DateTime.utc(2026, 12, 1, 12), [
        set('a', 0, reps: 6, kg: 50),
        set('b', 1, reps: 1, kg: 60),
      ]),
    ]);
    expect(find.bySemanticsLabel('6 reps, 50 kg'), findsOneWidget);
    expect(find.bySemanticsLabel('1 rep, 60 kg'), findsOneWidget);
    handle.dispose();
  });

  for (final brightness in Brightness.values) {
    testWidgets('no overflow at text scale 2, ${brightness.name}', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, pulldownHistory(), brightness: brightness);
      expect(tester.takeException(), isNull);
    });
  }
}
