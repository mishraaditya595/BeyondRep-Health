import 'dart:io';

import 'package:beyondrep/features/catalog/domain/catalog_programs.dart';
import 'package:beyondrep/features/catalog/domain/catalog_templates.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/domain/readiness.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/programs_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/live_workout_engine.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_health_overview.dart';
import '../support/health_overview_fixtures.dart';
import 'program_test_support.dart';

final _wednesday = DateTime(2026, 11, 25, 10);

Section<ReadinessOverview> _ready(int value) => SectionData(
  ReadinessOverview(
    result: ReadinessReady(
      Readiness(
        value: value,
        band: readinessBandOf(value),
        parts: const [
          ReadinessPart(input: ReadinessInput.hrv, score: 40, weight: .5),
          ReadinessPart(input: ReadinessInput.sleep, score: 50, weight: .5),
        ],
      ),
    ),
    hasHrv: true,
    hasRestingHr: false,
    hasSleep: true,
    hrvVsNormal: null,
    restingHrVsNormal: null,
    hrvBaseline: null,
    restingHrBaseline: null,
    hrvIsSdnn: true,
  ),
);

HealthOverview _today(Section<ReadinessOverview> readiness) =>
    overview(readiness: readiness, readAt: DateTime(2026, 11, 25, 7));

ActiveWorkoutView _unfinished() => ActiveWorkoutView(
  WorkoutSessionRecord(
    uuid: 'open',
    name: 'Morning lift',
    status: WorkoutStatus.paused,
    startedAtUtc: DateTime.utc(2026, 11, 25, 7),
    originalOffsetMinutes: 0,
    revision: 2,
  ),
  const WorkoutRecoveryCheckpoint(sessionUuid: 'open', checkpointRevision: 1),
);

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-start-card-');
    store = Store(getObjectBoxModel(), directory: directory.path);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  /// Imports the three-day program and makes it active.
  void seedProgram() {
    final snapshot = programsSnapshot();
    final program = browsablePrograms(snapshot)
        .firstWhere((p) => p.id == 'prog.three');
    final templates = {
      for (final t in program.workouts) t: programTemplate(snapshot, t)!,
    };
    ObjectBoxProgramRepository(store).importProgram(
      requestUuid: 'seed',
      program: program,
      templateRows: {
        for (final e in templates.entries)
          e.key: templateRowInputs(e.value, snapshot),
      },
      templateNames: {for (final e in templates.entries) e.key: e.value.name},
      release: 4,
      makeActive: true,
      localToday: DateTime(2026, 11, 25),
    );
  }

  Future<List<String>> open(
    WidgetTester tester, {
    HealthOverview? health,
    FakeHealthOverviewController? controller,
    DateTime? now,
    DateTime Function()? clock,
    double textScale = 1,
    double width = 390,
    Brightness brightness = Brightness.light,
    List<Override> overrides = const [],
  }) async {
    final visited = await pumpPrograms(
      tester,
      store: store,
      directory: directory,
      initial: '/train',
      now: now ?? _wednesday,
      clock: clock,
      textScale: textScale,
      brightness: brightness,
      health: controller ?? FakeHealthOverviewController(health),
      overrides: [
        healthOwnerIdProvider.overrideWith((ref) => 'synthetic-owner'),
        ...overrides,
      ],
    );
    if (width != 390) {
      tester.view.physicalSize = Size(width, 1600);
      await tester.pumpAndSettle();
    }
    return visited;
  }

  group('top actions', () {
    testWidgets('Quick workout and Start activity sit above Start training', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      final row = find.byKey(const Key('train-top-actions'));
      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.widgetWithText(OutlinedButton, 'Quick workout'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.widgetWithText(OutlinedButton, 'Start activity'),
        ),
        findsOneWidget,
      );
      final heading = tester.getTopLeft(find.text('Start training')).dy;
      expect(tester.getBottomLeft(row).dy, lessThan(heading));
    });

    testWidgets('the program start card has one Start and no energy strip', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      expect(find.textContaining('energy.'), findsNothing);
      expect(find.text('Good energy. Good to train.'), findsNothing);
      expect(find.text('Quick workout'), findsOneWidget);
      expect(find.text('Start activity'), findsOneWidget);
      expect(find.text('Do a different workout'), findsNothing);
      expect(find.text('Next: Synthetic push'), findsWidgets);
    });

    testWidgets('no program card offers Pick a program', (tester) async {
      await open(tester, health: _today(_ready(82)));
      expect(find.text('No program yet'), findsOneWidget);
      expect(
        find.text('Follow a program to get a workout each time you train.'),
        findsOneWidget,
      );
      expect(find.text('Strength'), findsNothing);
      expect(find.text('Build the work.'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Pick a program'));
      await tester.pumpAndSettle();
      expect(find.byType(ProgramsPage), findsOneWidget);
    });

    testWidgets('Next leaves one lime button: Start', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Start'), findsOneWidget);
    });

    testWidgets('with no program the only lime button is Pick a program', (
      tester,
    ) async {
      await open(tester, health: _today(_ready(82)));
      expect(find.byType(FilledButton), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Pick a program'),
        findsOneWidget,
      );
    });

    testWidgets('Train keeps the energy overview fresh for the start note', (
      tester,
    ) async {
      final controller = FakeHealthOverviewController(_today(_ready(64)));
      await open(tester, controller: controller);
      expect(controller.refreshIfStaleCalls, 1);
    });

    testWidgets('Train refreshes the energy overview again on resume', (
      tester,
    ) async {
      final controller = FakeHealthOverviewController(_today(_ready(64)));
      await open(tester, controller: controller);
      expect(controller.refreshIfStaleCalls, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(controller.refreshIfStaleCalls, 2);
    });

    testWidgets('the top row stacks at 2x text on 390 dp without overflow', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(41)), textScale: 2);
      expect(tester.takeException(), isNull);
      final quick = tester.getTopLeft(find.text('Quick workout'));
      final activity = tester.getTopLeft(find.text('Start activity'));
      expect(activity.dy, greaterThan(quick.dy));
    });
  });

  testWidgets('Train shows the real date and week, not demo dates', (
    tester,
  ) async {
    await open(tester, now: DateTime(2026, 11, 24, 9));
    expect(find.text('Tuesday, 24 November'), findsOneWidget);
    expect(find.textContaining('23 October'), findsNothing);
    // Sunday 22 to Saturday 28 November, like Today and Progress.
    for (final day in ['22', '23', '24', '25', '26', '27', '28']) {
      expect(find.text(day), findsOneWidget);
    }
    expect(find.bySemanticsLabel(RegExp('Tuesday 24, today')), findsOneWidget);
  });

  group('Next workout', () {
    testWidgets('the card names Next and Start runs that workout', (
      tester,
    ) async {
      seedProgram();
      final visited = await open(tester, health: _today(_ready(82)));
      expect(find.text('Program'), findsNothing);
      expect(find.text('Synthetic three-day'), findsWidgets);
      expect(find.text('No program yet'), findsNothing);
      expect(find.text('Quick workout'), findsOneWidget);
      expect(find.text('Next: Synthetic push'), findsWidgets);
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(visited, ['logger']);
      final session = store.box<WorkoutSessionEntity>().getAll().single;
      expect(session.name, 'Synthetic push');
      expect(session.programDayLocalDate, '2026-11-25');
    });

    testWidgets(
      'Choose another workout lists the routine and starts the pick',
      (tester) async {
        seedProgram();
        final visited = await open(tester, health: _today(_ready(82)));
        expect(find.byType(FilledButton), findsOneWidget);
        await tester.ensureVisible(find.text('Choose another workout'));
        await tester.tap(find.text('Choose another workout'));
        await tester.pumpAndSettle();
        expect(find.text('Synthetic push · Next'), findsOneWidget);
        final names = [
          for (final t in tester.widgetList<ListTile>(find.byType(ListTile)))
            if (t.title is Text) (t.title! as Text).data,
        ];
        expect(names.take(2), ['Synthetic push · Next', 'Synthetic pull']);
        await tester.tap(find.text('Synthetic pull'));
        await tester.pumpAndSettle();
        expect(visited, ['logger']);
        expect(
          store.box<WorkoutSessionEntity>().getAll().single.name,
          'Synthetic pull',
        );
      },
    );

    testWidgets('Choose another workout is a plain text button with a label', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      expect(
        find.widgetWithText(TextButton, 'Choose another workout'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Choose another workout'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('Choose another workout hides with fewer than two workouts', (
      tester,
    ) async {
      seedProgram();
      final repository = ObjectBoxProgramRepository(store);
      final program = repository.activeProgram()!;
      final first = repository.programPlans(program.uuid).first;
      repository.saveRoutine(
        programUuid: program.uuid,
        isNew: false,
        name: program.name,
        description: program.description,
        workouts: [
          RoutineWorkoutDraft(
            planUuid: first.uuid,
            name: first.name,
            description: first.description,
            rows: first.exercises,
          ),
        ],
        localToday: DateTime(2026, 11, 25),
      );
      await open(tester, health: _today(_ready(82)));
      expect(find.text('Next: Synthetic push'), findsWidgets);
      expect(find.text('Choose another workout'), findsNothing);
    });

    testWidgets('the Next row reads "Next, <workout>" to a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      expect(
        find.bySemanticsLabel(RegExp('Next, Synthetic push')),
        findsWidgets,
      );
      semantics.dispose();
    });

    testWidgets('Quick workout still starts an empty workout', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.text('Quick workout'));
      await tester.pumpAndSettle();
      expect(find.text('Start an empty workout'), findsOneWidget);
    });

    testWidgets('no program shows the unchanged card', (tester) async {
      await open(tester, health: _today(_ready(82)));
      expect(find.text('No program yet'), findsOneWidget);
      expect(find.text('Your program'), findsNothing);
    });

    testWidgets('an unfinished workout blocks Start with the failure message', (
      tester,
    ) async {
      seedProgram();
      await open(
        tester,
        health: _today(_ready(82)),
        overrides: [
          activeWorkoutProvider.overrideWith(
            (ref) => AsyncData<ActiveWorkoutView?>(_unfinished()),
          ),
        ],
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not start this workout'),
        findsOneWidget,
      );
      expect(store.box<WorkoutSessionEntity>().count(), 0);
    });

    testWidgets('low readiness still shows the once-per-day note first', (
      tester,
    ) async {
      seedProgram();
      final visited = await open(tester, health: _today(_ready(41)));
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.text('Energy is low right now'), findsOneWidget);
      expect(store.box<WorkoutSessionEntity>().count(), 0);
      await tester.tap(find.text('Start workout'));
      await tester.pumpAndSettle();
      expect(visited, ['logger']);
      expect(store.box<WorkoutSessionEntity>().count(), 1);
    });

    testWidgets('after the first workout is finished Next is the second', (
      tester,
    ) async {
      seedProgram();
      final programUuid = store
          .box<TrainingProgramEntity>()
          .getAll()
          .first
          .uuid;
      final push = store.box<WorkoutPlanEntity>().getAll().firstWhere(
        (p) => p.name == 'Synthetic push',
      );
      store.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: 'done-first',
          name: 'Synthetic push',
          status: WorkoutStatus.completed.name,
          startedAtMs: _wednesday.millisecondsSinceEpoch,
          completedAtMs: _wednesday.millisecondsSinceEpoch,
          originalOffsetMinutes: 0,
          updatedAtMs: _wednesday.millisecondsSinceEpoch,
          planUuid: push.uuid,
          programUuid: programUuid,
          programDayLocalDate: '2026-11-25',
        ),
      );
      await open(tester, health: _today(_ready(82)));
      expect(find.text('Next: Synthetic pull'), findsWidgets);
      expect(find.text('Next: Synthetic push'), findsNothing);
      expect(find.text('Done for today'), findsNothing);
    });

    testWidgets('Your program row shows Next', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.scrollUntilVisible(
        find.text('Your program'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Next: Synthetic push'), findsWidgets);
    });

    testWidgets('fits the wide two-column layout', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)), width: 1000);
      expect(tester.takeException(), isNull);
      expect(find.text('Start'), findsOneWidget);
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets('start card fits 2x text at 390 px (${brightness.name})', (
      tester,
    ) async {
      seedProgram();
      await open(
        tester,
        health: _today(_ready(41)),
        textScale: 2,
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.text('Next: Synthetic push', skipOffstage: false),
        findsWidgets,
      );
    });
  }

  group('Train without plans', () {
    void expectNoPlans() {
      for (final text in [
        'Your plans',
        'Create training plan',
        'Better fit today',
        'No plans yet',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
    }

    testWidgets('offers Quick workout and the library cards', (tester) async {
      ObjectBoxWorkoutLibraryRepository(store).savePlan(
        uuid: 'old-1',
        name: 'Old routine',
        description: '',
        exercises: const [],
      );
      await open(tester, health: _today(_ready(82)));
      expectNoPlans();
      expect(find.text('Old routine'), findsNothing);
      expect(
        find.text('Follow a program to get a workout each time you train.'),
        findsOneWidget,
      );
      expect(find.text('Quick workout'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Exercise library'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Programs'), findsOneWidget);
      expect(find.text('Ready-made and your own'), findsOneWidget);
      expect(find.text('Workouts'), findsOneWidget);
      expect(find.text('Ready-made sessions to start'), findsOneWidget);
      expect(find.text('Exercise library'), findsOneWidget);
    });

    testWidgets('with an active program the program card stays', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      expectNoPlans();
      expect(find.text('Your program'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
    });

    testWidgets('Quick workout with an unfinished workout says to check it', (
      tester,
    ) async {
      await open(
        tester,
        health: _today(_ready(82)),
        overrides: [
          activeWorkoutProvider.overrideWith(
            (ref) => AsyncData<ActiveWorkoutView?>(_unfinished()),
          ),
        ],
      );
      await tester.tap(find.text('Quick workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start workout'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not start this workout. Check any unfinished workout.',
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('start card stays on screen at 2x text and 320 dp', (
    tester,
  ) async {
    seedProgram();
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = previous);
    await open(tester, health: _today(_ready(41)), textScale: 2, width: 320);
    expect(errors.map((e) => e.toString()), isEmpty);
    for (final text in ['Next: Synthetic push']) {
      final rect = tester.getRect(find.text(text));
      expect(rect.left, greaterThanOrEqualTo(0), reason: text);
      expect(rect.right, lessThanOrEqualTo(320), reason: text);
    }
  });
}
