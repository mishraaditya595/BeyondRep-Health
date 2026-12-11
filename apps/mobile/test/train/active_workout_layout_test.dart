import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/train/session_stats_strip.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/watch/application/watch_status_provider.dart';
import 'package:beyondrep/features/watch/domain/watch_status.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_health_overview.dart';
import 'swap_test_support.dart';

const _press = 'builtin.v1.synthetic-press';
const _fly = 'builtin.v1.synthetic-fly';
const _alt = 'builtin.v1.synthetic-alt';

CatalogState _catalog() => CatalogState(
  status: CatalogStatus.ready,
  snapshot: catalogSnapshotOf([
    for (final id in [_press, _fly, _alt])
      catalogExercise(
        id,
        'Name of $id',
        category: 'push_horizontal',
        group: 'Chest',
        primary: const ['chest'],
        equipment: const ['dumbbell'],
      ),
  ]),
);

class _Link extends WatchLinkStateNotifier {
  _Link(this.installed);
  final bool installed;

  @override
  WatchLinkState build() => WatchLinkState(
    device: WatchDeviceStatus(
      supported: true,
      paired: true,
      installed: installed,
      reachable: true,
    ),
  );
}

void main() {
  late Directory directory;
  late Store store;
  late GoRouter router;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutRepository repository;
  late ObjectBoxProgramRepository programs;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-layout-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    engine = ObjectBoxLiveWorkoutEngine(store);
    repository = ObjectBoxWorkoutRepository(store);
    programs = ObjectBoxProgramRepository(store);
    router = GoRouter(
      initialLocation: '/train/workout',
      routes: [
        GoRoute(
          path: '/train',
          builder: (_, _) => const Scaffold(body: Text('Train home')),
        ),
        GoRoute(
          path: '/train/workout',
          builder: (_, _) => const ActiveWorkoutPage(),
        ),
      ],
    );
  });

  tearDown(() {
    router.dispose();
    store.close();
    directory.deleteSync(recursive: true);
  });

  late String current;

  String startDay(List<String> ids) {
    final planUuid = importSwapProgram(programs, ids);
    return current = engine
        .startWorkout(
          sessionUuid: SecureUuidFactory().newId(),
          planUuid: planUuid,
          startedAtUtc: DateTime.now().toUtc(),
          originalOffsetMinutes: 0,
        )
        .uuid;
  }

  Future<void> show(
    WidgetTester tester, {
    double textScale = 1,
    Size size = const Size(800, 3000),
    bool? watchInstalled,
    Brightness brightness = Brightness.light,
    CatalogState? catalog,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          fakeHealthOverview(FakeHealthOverviewController(null)),
          ...catalogTestOverrides(state: catalog ?? _catalog()),
          ...overrides,
          if (watchInstalled != null)
            watchLinkStateProvider.overrideWith(() => _Link(watchInstalled)),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(brightness),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openWorkoutMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('logger-more')));
    await tester.pumpAndSettle();
  }

  Future<void> openExerciseMenu(WidgetTester tester, String id) async {
    final exercise = repository
        .getSession(current)!
        .exercises
        .firstWhere((e) => e.definitionUuid == id);
    await tester.tap(find.byKey(ValueKey('exercise-more-${exercise.uuid}')));
    await tester.pumpAndSettle();
  }

  Future<void> recordFirstSet(WidgetTester tester) async {
    final fields = find.descendant(
      of: find.byType(SetEditorTile),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '60');
    await tester.enterText(fields.at(1), '5');
    // The stats strip and the drawing push the table down on small screens.
    await tester.ensureVisible(find.byTooltip('Save set 1').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save set 1').first);
    await tester.pumpAndSettle();
  }

  testWidgets('the first exercise is the first thing under the app bar', (
    tester,
  ) async {
    startDay([_press]);
    await show(tester);
    expect(find.textContaining('completed of'), findsNothing);
    expect(find.text('Follow on watch'), findsNothing);
    expect(find.text('60s'), findsNothing);
    expect(find.text('90s'), findsNothing);
    expect(find.text('120s'), findsNothing);
    expect(find.textContaining('Rest timer'), findsNothing);
    expect(find.textContaining('Rest:'), findsNothing);
    expect(find.byTooltip('Reload workout'), findsNothing);
    // Only the session stats strip sits above the first exercise.
    final body = tester.getTopLeft(find.text('Name of $_press')).dy;
    final strip = tester.getBottomLeft(find.byType(SessionStatsStrip)).dy;
    final bar = tester.getBottomLeft(find.byType(AppBar)).dy;
    expect(strip - bar, lessThan(100));
    expect(body - strip, lessThan(60));
  });

  testWidgets('Finish in the top bar opens the finish confirmation', (
    tester,
  ) async {
    final uuid = startDay([_press]);
    await show(tester);
    await tester.tap(find.byKey(const Key('logger-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Finish workout?'), findsOneWidget);
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.status, WorkoutStatus.completed);
  });

  testWidgets('the top bar shows the name and the elapsed clock', (
    tester,
  ) async {
    startDay([_press]);
    await show(tester);
    expect(find.text('Day A'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('logger-elapsed'))).data,
      matches(RegExp(r'^\d+:\d\d(:\d\d)?$')),
    );
  });

  testWidgets('workout options has Pause and Discard, and the watch entry '
      'only with the watch app installed', (tester) async {
    startDay([_press]);
    await show(tester, watchInstalled: false);
    await openWorkoutMenu(tester);
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Discard workout'), findsOneWidget);
    expect(find.text('Follow on watch'), findsNothing);
  });

  testWidgets('workout options offers Follow on watch when installed', (
    tester,
  ) async {
    startDay([_press]);
    await show(tester, watchInstalled: true);
    await openWorkoutMenu(tester);
    expect(find.text('Follow on watch'), findsOneWidget);
  });

  testWidgets('Discard workout from the menu asks, then discards', (
    tester,
  ) async {
    final uuid = startDay([_press]);
    await show(tester);
    await openWorkoutMenu(tester);
    await tester.tap(find.text('Discard workout'));
    await tester.pumpAndSettle();
    expect(find.text('Discard workout?'), findsOneWidget);
    await tester.tap(find.text('Discard workout').last);
    await tester.pumpAndSettle();
    expect(
      repository.getSession(uuid)?.status,
      isNot(WorkoutStatus.inProgress),
    );
  });

  testWidgets('Pause from the menu shows Paused in the top bar, disables set '
      'rows and exercise menus, and keeps Finish enabled', (tester) async {
    final uuid = startDay([_press]);
    await show(tester);
    await openWorkoutMenu(tester);
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.status, WorkoutStatus.paused);
    expect(
      tester.widget<Text>(find.byKey(const Key('logger-elapsed'))).data,
      'Paused',
    );
    final exercise = repository.getSession(uuid)!.exercises.single;
    expect(
      tester
          .widget<IconButton>(
            find.descendant(
              of: find.byKey(ValueKey('exercise-more-${exercise.uuid}')),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
    final fields = find.descendant(
      of: find.byType(SetEditorTile),
      matching: find.byType(TextField),
    );
    expect(fields, findsWidgets);
    for (final field in tester.widgetList<TextField>(fields)) {
      expect(field.enabled, isFalse);
    }
    for (final check in tester.widgetList<NsCheckButton>(
      find.byType(NsCheckButton),
    )) {
      expect(check.onPressed, isNull);
    }
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('logger-finish')))
          .onPressed,
      isNotNull,
    );
    await openWorkoutMenu(tester);
    expect(find.text('Resume'), findsOneWidget);
  });

  testWidgets('the elapsed clock stops ticking while paused and restarts on '
      'resume', (tester) async {
    startDay([_press]);
    var reads = 0;
    await show(
      tester,
      overrides: [
        workoutClockProvider.overrideWithValue(() {
          reads++;
          return DateTime.now();
        }),
      ],
    );
    await tester.pump(const Duration(seconds: 2));
    expect(reads, greaterThan(0));
    await openWorkoutMenu(tester);
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    reads = 0;
    await tester.pump(const Duration(seconds: 5));
    expect(reads, 0);
    await openWorkoutMenu(tester);
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    reads = 0;
    await tester.pump(const Duration(seconds: 2));
    expect(reads, greaterThan(0));
  });

  testWidgets('exercise options has Rest time and Remove exercise', (
    tester,
  ) async {
    startDay([_press]);
    await show(tester);
    await openExerciseMenu(tester, _press);
    expect(find.text('Rest time · 150 s'), findsOneWidget);
    expect(find.text('Remove exercise'), findsOneWidget);
    await tester.tap(find.text('Rest time · 150 s'));
    await tester.pumpAndSettle();
    expect(find.text('Rest after a recorded set'), findsOneWidget);
    await tester.tap(find.text('60 seconds'));
    await tester.pumpAndSettle();
    await openExerciseMenu(tester, _press);
    expect(find.text('Rest time · 60 s'), findsOneWidget);
  });

  testWidgets('Swap appears when the swap applies and opens the swap sheet', (
    tester,
  ) async {
    final uuid = startDay([_press]);
    await show(tester);
    await openExerciseMenu(tester, _press);
    await tester.tap(find.text('Swap'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name of $_fly'));
    await tester.pumpAndSettle();
    expect(
      [
        for (final e in repository.getSession(uuid)!.exercises)
          e.definitionUuid,
      ],
      [_fly],
    );
    expect(find.byTooltip('Swap Name of $_fly'), findsNothing);
  });

  testWidgets('Remove exercise confirms with the recorded-set count and '
      'removes it', (tester) async {
    final uuid = startDay([_press, _fly]);
    await show(tester);
    await recordFirstSet(tester);
    await openExerciseMenu(tester, _press);
    await tester.tap(find.text('Remove exercise'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Name of $_press?'), findsOneWidget);
    expect(
      find.text('Its 1 recorded set will be removed too.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep exercise'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.exercises, hasLength(2));
    await openExerciseMenu(tester, _press);
    await tester.tap(find.text('Remove exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove exercise').last);
    await tester.pumpAndSettle();
    expect(
      [
        for (final e in repository.getSession(uuid)!.exercises)
          e.definitionUuid,
      ],
      [_fly],
    );
  });

  testWidgets('adding an exercise after removing the first one works and '
      'keeps the order', (tester) async {
    final uuid = startDay([_press, _fly]);
    await show(tester);
    await openExerciseMenu(tester, _press);
    await tester.tap(find.text('Remove exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove exercise').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name of $_alt'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('open the exercise library'), findsNothing);
    final exercises = [...repository.getSession(uuid)!.exercises]
      ..sort((a, b) => a.position.compareTo(b.position));
    expect([for (final e in exercises) e.definitionUuid], [_fly, _alt]);
  });

  testWidgets('removing an exercise with no recorded sets says so', (
    tester,
  ) async {
    startDay([_press]);
    await show(tester);
    await openExerciseMenu(tester, _press);
    await tester.tap(find.text('Remove exercise'));
    await tester.pumpAndSettle();
    expect(find.text('It has no recorded sets.'), findsOneWidget);
  });

  testWidgets('ticking a set shows the rest bar, and +15 restarts rest', (
    tester,
  ) async {
    startDay([_press]);
    await show(tester);
    expect(find.byKey(const Key('rest-bar')), findsNothing);
    await recordFirstSet(tester);
    expect(find.byKey(const Key('rest-bar')), findsOneWidget);
    final before = store
        .box<WorkoutSessionStateEntity>()
        .getAll()
        .single
        .restDeadlineUtcMs!;
    await tester.tap(find.text('+15 s'));
    await tester.pumpAndSettle();
    final after = store
        .box<WorkoutSessionStateEntity>()
        .getAll()
        .single
        .restDeadlineUtcMs!;
    expect(after - before, inInclusiveRange(10000, 20000));
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rest-bar')), findsNothing);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('no overflow at text scale 2.0 on ${width.toInt()} dp, with '
        'Finish hit-testable', (tester) async {
      startDay([_press]);
      await show(tester, textScale: 2, size: Size(width, 800));
      expect(tester.takeException(), isNull);
      await recordFirstSet(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('logger-finish')));
      await tester.pumpAndSettle();
      expect(find.text('Finish workout?'), findsOneWidget);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('320 dp at 2x with a warm-up row has no overflow '
        '(${brightness.name})', (tester) async {
      final uuid = startDay([_press]);
      final session = repository.getSession(uuid)!;
      final first = session.sets.first;
      repository.saveSet(
        sessionUuid: uuid,
        expectedRevision: session.revision,
        set: WorkoutSetRecord(
          uuid: first.uuid,
          exerciseUuid: first.exerciseUuid,
          position: first.position,
          kind: WorkoutSetKind.warmup,
          status: WorkoutSetStatus.planned,
        ),
      );
      await show(
        tester,
        textScale: 2,
        size: const Size(320, 640),
        brightness: brightness,
      );
      expect(find.text('W'), findsOneWidget);
      expect(find.text('Add set'), findsWidgets);
      expect(tester.takeException(), isNull);
      await recordFirstSet(tester);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [320.0, 390.0]) {
    testWidgets('with rest running at text scale 2.0 on ${width.toInt()} dp, '
        'Add exercise can be scrolled to and tapped', (tester) async {
      startDay([_press]);
      await show(tester, textScale: 2, size: Size(width, 800));
      await recordFirstSet(tester);
      expect(find.byKey(const Key('rest-bar')), findsOneWidget);
      final add = find.text('Add exercise');
      await tester.scrollUntilVisible(
        add,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(add).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const Key('rest-bar'))).dy,
        ),
      );
      await tester.tap(add);
      await tester.pumpAndSettle();
      // The picker page's title.
      expect(find.text('Add exercises'), findsOneWidget);
    });
  }

  testWidgets('a draft in another set row survives the rest bar appearing '
      'and going away', (tester) async {
    startDay([_press]);
    await show(tester);
    final fields = find.descendant(
      of: find.byType(SetEditorTile),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(2), '77');
    await recordFirstSet(tester);
    expect(find.byKey(const Key('rest-bar')), findsOneWidget);
    expect(find.text('77'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rest-bar')), findsNothing);
    expect(find.text('77'), findsOneWidget);
  });

  testWidgets('exactly one primary filled button on the logger', (
    tester,
  ) async {
    startDay([_press, _fly]);
    await show(tester);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byKey(const Key('logger-finish')), findsOneWidget);
  });

  testWidgets('activity top bar has Finish and options (Pause, Discard), and '
      'the body has no Pause/Finish row', (tester) async {
    engine.startActivity(
      sessionUuid: SecureUuidFactory().newId(),
      kind: ActivityKind.run,
      indoor: true,
      startedAtUtc: DateTime.now().toUtc(),
      originalOffsetMinutes: 0,
    );
    await show(tester);
    expect(find.byKey(const Key('logger-finish')), findsOneWidget);
    expect(find.text('Finish'), findsOneWidget);
    expect(find.text('Pause'), findsNothing);
    expect(find.byTooltip('Discard activity'), findsNothing);
    await openWorkoutMenu(tester);
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Discard activity'), findsOneWidget);
  });
}
