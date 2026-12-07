import 'dart:io';

import 'package:beyondrep/features/catalog/domain/catalog_programs.dart';
import 'package:beyondrep/features/catalog/domain/catalog_templates.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/domain/readiness.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/core/design/action_card.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/section.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/train/program_edit_page.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/train/programs_page.dart';
import 'package:beyondrep/features/train/routine_cards.dart';
import 'package:beyondrep/features/train/train_page.dart';
import 'package:beyondrep/features/train/workout_edit_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_library_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/live_workout_engine.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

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

String location(WidgetTester tester) =>
    GoRouterState.of(tester.element(find.byType(Scaffold).last)).uri.path;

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
    testWidgets(
      'Quick workout and Start activity are two equal shortcut cards',
      (tester) async {
        seedProgram();
        await open(tester, health: _today(_ready(82)));
        final row = find.byKey(const Key('train-top-actions'));
        expect(row, findsOneWidget);
        final cards = find.descendant(
          of: row,
          matching: find.byType(NsShortcutCard),
        );
        expect(cards, findsNWidgets(2));
        expect(
          tester.getSize(cards.at(0)).width,
          closeTo(tester.getSize(cards.at(1)).width, 1),
        );
        expect(
          find.widgetWithText(OutlinedButton, 'Quick workout'),
          findsNothing,
        );
        expect(find.text('Start activity'), findsOneWidget);
        final programName = tester.getTopLeft(find.text('Synthetic three-day'));
        expect(tester.getBottomLeft(row).dy, lessThan(programName.dy));
      },
    );

    testWidgets('Quick workout still starts an empty workout', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.text('Quick workout'));
      await tester.pumpAndSettle();
      expect(find.text('Start an empty workout'), findsOneWidget);
    });

    testWidgets('Quick workout asks in the input sheet', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.text('Quick workout'));
      await tester.pumpAndSettle();
      expect(find.byType(NsInputSheet), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'Quick workout',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Start workout'));
      await tester.pumpAndSettle();
      expect(
        store.box<WorkoutSessionEntity>().getAll().single.name,
        'Quick workout',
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

  group('routine list', () {
    testWidgets('cards in routine order with previews', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      final push = tester.getTopLeft(find.text('Synthetic push')).dy;
      final pull = tester.getTopLeft(find.text('Synthetic pull')).dy;
      final hidden = tester.getTopLeft(find.text('Synthetic hidden')).dy;
      expect(push, lessThan(pull));
      expect(pull, lessThan(hidden));
      expect(find.text('Synthetic move 1, Synthetic hold'), findsOneWidget);
      expect(find.text('Synthetic move 2, Synthetic move 3'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
    });

    testWidgets('a card with no preview reads just its name', (tester) async {
      final semantics = tester.ensureSemantics();
      seedProgram();
      await open(
        tester,
        health: _today(_ready(82)),
        overrides: [
          routineCardsProvider.overrideWith((ref) {
            final real = ref.watch(programRoutineProvider)!;
            return (
              program: real.program,
              cards: [
                RoutineCardData(
                  planUuid: real.plans.first.uuid,
                  name: 'Synthetic empty',
                  preview: '',
                  exerciseCount: 0,
                  isNext: false,
                ),
              ],
            );
          }),
        ],
      );
      expect(find.bySemanticsLabel('Synthetic empty'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets(
      'only Next is copper and the page has exactly one FilledButton',
      (tester) async {
        seedProgram();
        await open(tester, health: _today(_ready(82)));
        expect(find.byType(FilledButton), findsOneWidget);
        final next = find.ancestor(
          of: find.text('Synthetic push'),
          matching: find.byType(Card),
        );
        expect(
          find.descendant(of: next, matching: find.byType(FilledButton)),
          findsOneWidget,
        );
        for (final name in ['Synthetic pull', 'Synthetic hidden']) {
          final card = find.ancestor(
            of: find.text(name),
            matching: find.byType(Card),
          );
          expect(
            find.descendant(of: card, matching: find.byType(OutlinedButton)),
            findsOneWidget,
          );
          expect(
            find.descendant(of: card, matching: find.byTooltip('Start $name')),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets('Start on a non-Next card starts that workout', (tester) async {
      seedProgram();
      final visited = await open(tester, health: _today(_ready(82)));
      final pull = find.ancestor(
        of: find.text('Synthetic pull'),
        matching: find.byType(Card),
      );
      final start = find.descendant(
        of: pull,
        matching: find.byTooltip('Start Synthetic pull'),
      );
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(visited, ['logger']);
      expect(
        store.box<WorkoutSessionEntity>().getAll().single.name,
        'Synthetic pull',
      );
    });

    testWidgets('Start on Next starts it', (tester) async {
      seedProgram();
      final visited = await open(tester, health: _today(_ready(82)));
      await tester.tap(find.byTooltip('Start Synthetic push'));
      await tester.pumpAndSettle();
      expect(visited, ['logger']);
      expect(
        store.box<WorkoutSessionEntity>().getAll().single.name,
        'Synthetic push',
      );
    });

    testWidgets('low energy still shows the once-per-day note first', (
      tester,
    ) async {
      seedProgram();
      final visited = await open(tester, health: _today(_ready(41)));
      await tester.tap(find.byTooltip('Start Synthetic push'));
      await tester.pumpAndSettle();
      expect(find.text('Energy is low right now'), findsOneWidget);
      expect(store.box<WorkoutSessionEntity>().count(), 0);
      await tester.tap(find.text('Start workout'));
      await tester.pumpAndSettle();
      expect(visited, ['logger']);
    });

    testWidgets('Next card reads "Next, <workout>" to a screen reader', (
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

    testWidgets('Remove from program asks, then the list shrinks', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      final pull = find.ancestor(
        of: find.text('Synthetic pull'),
        matching: find.byType(Card),
      );
      final more = find.descendant(
        of: pull,
        matching: find.byType(NsMoreButton),
      );
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('Remove from program'), findsOneWidget);
      await tester.tap(find.text('Remove from program'));
      await tester.pumpAndSettle();
      expect(find.text('Remove Synthetic pull?'), findsOneWidget);
      expect(
        find.text(
          'It leaves Synthetic three-day. Past workouts stay in your history.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic pull'), findsOneWidget);
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from program'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic pull'), findsNothing);
      expect(find.text('Synthetic push'), findsOneWidget);
      expect(find.text('Synthetic hidden'), findsOneWidget);
    });

    testWidgets('tapping a workout card opens that workout', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.text('Synthetic push'));
      await tester.pumpAndSettle();
      expect(location(tester), contains('/train/programs/'));
      expect(location(tester), matches(RegExp(r'/workouts/[^/]+$')));
      expect(find.byType(WorkoutEditPage), findsOneWidget);
    });

    testWidgets("the card's Edit opens that workout", (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.byTooltip('More actions for Synthetic push'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit').last);
      await tester.pumpAndSettle();
      expect(location(tester), matches(RegExp(r'/workouts/[^/]+$')));
      expect(find.byType(WorkoutEditPage), findsOneWidget);
    });

    testWidgets('one workout: Remove leaves the empty-routine card', (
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
      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
      await tester.tap(find.byTooltip('More actions for Synthetic push'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from program'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Add a workout to Synthetic three-day'), findsOneWidget);
      expect(
        find.byTooltip('Add a workout to Synthetic three-day'),
        findsOneWidget,
      );
    });

    testWidgets('no program shows Pick a program and Build your own', (
      tester,
    ) async {
      await open(tester, health: _today(_ready(82)));
      expect(find.text('Start with a program'), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.byTooltip('Pick a program'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Build your own'),
        findsOneWidget,
      );
      expect(find.text('Explore'), findsNothing);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Build your own'));
      await tester.pumpAndSettle();
      expect(find.text('CREATE'), findsOneWidget);
    });

    testWidgets('Pick a program opens Programs', (tester) async {
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.byTooltip('Pick a program'));
      await tester.pumpAndSettle();
      expect(find.byType(ProgramsPage), findsOneWidget);
    });

    testWidgets('Explore lists three destinations', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.widgetWithText(OutlinedButton, 'Explore'));
      await tester.pumpAndSettle();
      expect(find.text('Ready-made programs'), findsOneWidget);
      expect(find.text('Workouts'), findsOneWidget);
      expect(find.text('Exercise library'), findsOneWidget);
    });

    testWidgets('New program opens the builder', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.widgetWithText(OutlinedButton, 'New program'));
      await tester.pumpAndSettle();
      expect(find.text('CREATE'), findsOneWidget);
    });

    testWidgets('Edit program and Switch program navigate', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      await tester.tap(find.byTooltip('Program options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch program'));
      await tester.pumpAndSettle();
      expect(find.byType(ProgramsPage), findsOneWidget);
      final router = GoRouter.of(tester.element(find.byType(ProgramsPage)));
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Program options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit program'));
      await tester.pumpAndSettle();
      expect(find.byType(ProgramEditPage), findsOneWidget);
      expect(location(tester), endsWith('/edit'));
    });

    testWidgets('Resume shows above the program when a workout is open', (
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
      final resume = tester.getTopLeft(find.text('Morning lift')).dy;
      final program = tester.getTopLeft(find.text('Synthetic three-day')).dy;
      expect(resume, lessThan(program));
    });

    testWidgets('with a workout open no card has a Start', (tester) async {
      final semantics = tester.ensureSemantics();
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
      expect(find.text('Morning lift'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Start Synthetic')), findsNothing);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.byTooltip('Resume Morning lift'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
      await tester.longPress(find.text('Synthetic pull'));
      await tester.pumpAndSettle();
      expect(find.text('Remove from program'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('program heading is a SectionHeading with a more button', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      expect(
        find.widgetWithText(SectionHeading, 'Synthetic three-day'),
        findsOneWidget,
      );
      expect(find.byTooltip('Program options'), findsOneWidget);
      expect(find.byType(NsMoreButton), findsWidgets);
    });

    testWidgets('recovery failure on Train says Couldn\'t and Try again', (
      tester,
    ) async {
      seedProgram();
      await open(
        tester,
        health: _today(_ready(82)),
        overrides: [
          activeWorkoutProvider.overrideWith(
            (ref) => AsyncError<ActiveWorkoutView?>(
              StateError('x'),
              StackTrace.empty,
            ),
          ),
        ],
      );
      expect(find.text('Retry recovery'), findsNothing);
      expect(
        find.textContaining("Couldn't recover your unfinished workout"),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Try again'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('2x text at 320 dp, long name, Next tag', (tester) async {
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
            name: 'An extremely long synthetic workout name for the next card',
            description: first.description,
            rows: first.exercises,
          ),
        ],
        localToday: DateTime(2026, 11, 25),
      );
      for (final brightness in Brightness.values) {
        await open(
          tester,
          health: _today(_ready(41)),
          textScale: 2,
          width: 320,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull, reason: brightness.name);
        expect(find.text('Next'), findsOneWidget);
      }
    });

    testWidgets('Next moves after a finished workout', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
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
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TrainPage)),
      );
      container.invalidate(localProgramsProvider);
      container.invalidate(programRoutineProvider);
      await tester.pumpAndSettle();
      final next = find.ancestor(
        of: find.text('Synthetic pull'),
        matching: find.byType(Card),
      );
      expect(
        find.descendant(of: next, matching: find.text('Next')),
        findsOneWidget,
      );
      expect(find.text('Next'), findsOneWidget);
    });

    testWidgets('removed sections are gone', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)));
      for (final text in [
        'Start training',
        'Your training week',
        'Your program',
        'Choose another workout',
        'More ways to move',
        'Tuesday, 24 November',
        'Wednesday, 25 November',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
    });

    testWidgets('2x text at 360 dp: no overflow and Start stays visible', (
      tester,
    ) async {
      seedProgram();
      await open(tester, health: _today(_ready(41)), textScale: 2, width: 360);
      expect(tester.takeException(), isNull);
      final start = find.widgetWithText(FilledButton, 'Start');
      await tester.ensureVisible(start);
      final rect = tester.getRect(start);
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(360));
    });

    for (final brightness in Brightness.values) {
      testWidgets('fits 2x text at 390 dp (${brightness.name})', (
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
      });
    }

    testWidgets('840 dp: cards in a grid', (tester) async {
      seedProgram();
      await open(tester, health: _today(_ready(82)), width: 1000);
      expect(tester.takeException(), isNull);
      Offset cardTop(String name) => tester.getTopLeft(
        find.ancestor(of: find.text(name), matching: find.byType(Card)).first,
      );
      final push = cardTop('Synthetic push');
      final pull = cardTop('Synthetic pull');
      expect(pull.dy, closeTo(push.dy, 2));
      expect(pull.dx, greaterThan(push.dx));
    });
  });

  group('Train without plans', () {
    testWidgets('an old standalone plan is not listed', (tester) async {
      ObjectBoxWorkoutLibraryRepository(store).savePlan(
        uuid: 'old-1',
        name: 'Old routine',
        description: '',
        exercises: const [],
      );
      await open(tester, health: _today(_ready(82)));
      expect(find.text('Old routine'), findsNothing);
      expect(find.text('Start with a program'), findsOneWidget);
      expect(find.text('Quick workout'), findsOneWidget);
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
        find.text("Couldn't start this workout. Check any unfinished workout."),
        findsOneWidget,
      );
    });
  });
}
