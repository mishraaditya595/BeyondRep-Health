import 'dart:io';

import 'package:beyondrep/features/catalog/domain/catalog_programs.dart';
import 'package:beyondrep/features/catalog/domain/catalog_templates.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/domain/readiness.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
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

/// Wednesday 25 Nov 2026: day 1 of a program seeded to start on Wednesday.
final _wednesday = DateTime(2026, 11, 25, 10);
final _thursday = DateTime(2026, 11, 26, 10);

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

  /// Imports the three-day program starting Wednesday and makes it active.
  void seedProgram() {
    final snapshot = programsSnapshot();
    final program = browsablePrograms(snapshot)
        .firstWhere((p) => p.id == 'prog.three');
    final templates = {
      for (final t in program.week.whereType<String>())
        t: programTemplate(snapshot, t)!,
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
      firstDayWeekday: 3,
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
      expect(find.text('Do a different workout'), findsOneWidget);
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

    testWidgets('a program workout due today leaves one lime button', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      expect(find.byType(FilledButton), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Start Synthetic push'),
        findsOneWidget,
      );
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

    testWidgets('a rest day has no lime button', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)), now: _thursday);
      expect(find.text('Rest day'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('the rest day card does not repeat the program name', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)), now: _thursday);
      expect(find.text('Synthetic three-day'), findsOneWidget);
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

  group('program workout today', () {
    testWidgets('the card names the workout and Start runs the program day', (
      tester,
    ) async {
      seedProgram();
      final visited = await open(tester, health: _today(_ready(82)));
      expect(find.text('Program'), findsNothing);
      expect(find.text('Synthetic three-day'), findsWidgets);
      expect(find.text('No program yet'), findsNothing);
      expect(find.text('Quick workout'), findsOneWidget);
      await tester.tap(find.text('Start Synthetic push'));
      await tester.pumpAndSettle();
      expect(visited, ['logger']);
      final session = store.box<WorkoutSessionEntity>().getAll().single;
      expect(session.name, 'Synthetic push');
      expect(session.programDayLocalDate, '2026-11-25');
    });

    testWidgets('Quick workout still starts an empty workout', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.text('Quick workout'));
      await tester.pumpAndSettle();
      expect(find.text('Start an empty workout'), findsOneWidget);
    });

    testWidgets('a rest day falls back to Quick workout', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)), now: _thursday);
      expect(find.text('Rest day'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Quick workout'), findsOne);
      expect(find.textContaining('Start Synthetic'), findsNothing);
    });

    testWidgets('an unavailable day falls back to Quick workout', (
      tester,
    ) async {
      seedProgram();
      final plan = store.box<WorkoutPlanEntity>().getAll().firstWhere(
        (p) => p.name == 'Synthetic push',
      );
      plan.archivedAtMs = 1;
      store.box<WorkoutPlanEntity>().put(plan);
      await open(tester, health: _today(_ready(82)));
      expect(find.text('Workout unavailable'), findsOneWidget);
      expect(find.textContaining('Start Synthetic'), findsNothing);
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
      await tester.tap(find.text('Start Synthetic push'));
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
      await tester.tap(find.text('Start Synthetic push'));
      await tester.pumpAndSettle();
      expect(find.text('Energy is low right now'), findsOneWidget);
      expect(store.box<WorkoutSessionEntity>().count(), 0);
      await tester.tap(find.text('Start workout'));
      await tester.pumpAndSettle();
      expect(visited, ['logger']);
      expect(store.box<WorkoutSessionEntity>().count(), 1);
    });

    testWidgets('after today is done the card falls back to Quick workout', (
      tester,
    ) async {
      seedProgram();
      final programUuid = store
          .box<TrainingProgramEntity>()
          .getAll()
          .first
          .uuid;
      store.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: 'done-today',
          name: 'Synthetic push',
          status: WorkoutStatus.completed.name,
          startedAtMs: _wednesday.millisecondsSinceEpoch,
          completedAtMs: _wednesday.millisecondsSinceEpoch,
          originalOffsetMinutes: 0,
          updatedAtMs: _wednesday.millisecondsSinceEpoch,
          programUuid: programUuid,
          programDayLocalDate: '2026-11-25',
        ),
      );
      await open(tester, health: _today(_ready(82)));
      expect(find.text('Start Synthetic push'), findsNothing);
      expect(find.text('Done for today'), findsOneWidget);
      expect(find.text('Quick workout'), findsOneWidget);
    });

    testWidgets('Your program row is still shown', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.scrollUntilVisible(
        find.text('Your program'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Today: Synthetic push'), findsOneWidget);
    });
  });

  group('do a different workout', () {
    const button = 'Do a different workout';

    void archiveExcept(String keep) {
      final plans = store.box<WorkoutPlanEntity>();
      for (final p in plans.getAll().where((p) => p.name != keep)) {
        p.archivedAtMs = 1;
        plans.put(p);
      }
    }

    testWidgets('is offered on a training day with another workout', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      expect(find.widgetWithText(TextButton, button), findsOneWidget);
    });

    testWidgets('is one neutral text link under Start', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      expect(
        tester.getTopLeft(find.text('Start Synthetic push')).dy,
        lessThan(tester.getTopLeft(find.text(button)).dy),
      );
      expect(find.widgetWithText(TextButton, 'Quick workout'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Start activity'), findsNothing);
    });

    testWidgets('is hidden on a rest day', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)), now: _thursday);
      expect(find.text(button), findsNothing);
    });

    testWidgets('is hidden when today is done', (tester) async {
      seedProgram();
      final programUuid = store
          .box<TrainingProgramEntity>()
          .getAll()
          .first
          .uuid;
      store.box<WorkoutSessionEntity>().put(
        WorkoutSessionEntity(
          uuid: 'done-today',
          name: 'Synthetic push',
          status: WorkoutStatus.completed.name,
          startedAtMs: _wednesday.millisecondsSinceEpoch,
          completedAtMs: _wednesday.millisecondsSinceEpoch,
          originalOffsetMinutes: 0,
          updatedAtMs: _wednesday.millisecondsSinceEpoch,
          programUuid: programUuid,
          programDayLocalDate: '2026-11-25',
        ),
      );
      await open(tester, health: _today(_ready(82)));
      expect(find.text(button), findsNothing);
    });

    testWidgets('is hidden with only one workout', (tester) async {
      seedProgram();
      archiveExcept('Synthetic push');
      await open(tester, health: _today(_ready(82)));
      expect(find.text('Start Synthetic push'), findsOneWidget);
      expect(find.text(button), findsNothing);
    });

    testWidgets('picking one starts it as today and keeps the schedule', (
      tester,
    ) async {
      seedProgram();
      List<String?> schedule() =>
          ObjectBoxProgramRepository(store)
              .listPrograms()
              .single
              .days
              .map((d) => d.planUuid)
              .toList();
      final before = schedule();
      final visited = await open(tester, health: _today(_ready(82)));
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Friday'));
      await tester.pumpAndSettle();
      expect(visited, ['logger']);
      final session = store.box<WorkoutSessionEntity>().getAll().single;
      expect(session.name, 'Synthetic pull');
      expect(session.programDayLocalDate, '2026-11-25');
      expect(schedule(), before);
    });

    testWidgets('an unfinished workout blocks it with the usual message', (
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
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Friday'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not start this workout'),
        findsOneWidget,
      );
      expect(store.box<WorkoutSessionEntity>().count(), 0);
    });

    testWidgets('the day changing before the pick starts nothing', (
      tester,
    ) async {
      seedProgram();
      var clock = _wednesday;
      final visited = await open(
        tester,
        health: _today(_ready(82)),
        clock: () => clock,
      );
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      clock = _thursday;
      await tester.tap(find.textContaining('Friday'));
      await tester.pumpAndSettle();
      expect(visited, isEmpty);
      expect(store.box<WorkoutSessionEntity>().count(), 0);
      expect(
        find.text("Today's workout changed. Check it and try again."),
        findsOneWidget,
      );
    });

    testWidgets('fits 2x text and the sheet opens', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(41)), textScale: 2);
      await tester.ensureVisible(find.text(button));
      await tester.pumpAndSettle();
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Friday'), findsOneWidget);
    });

    testWidgets('fits the wide two-column layout', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)), width: 1000);
      expect(tester.takeException(), isNull);
      expect(find.text(button), findsOneWidget);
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
        find.text('Start Synthetic push', skipOffstage: false),
        findsOneWidget,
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
      expect(find.text('Start Synthetic push'), findsOneWidget);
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
    for (final text in ['Start Synthetic push']) {
      final rect = tester.getRect(find.text(text));
      expect(rect.left, greaterThanOrEqualTo(0), reason: text);
      expect(rect.right, lessThanOrEqualTo(320), reason: text);
    }
  });
}
