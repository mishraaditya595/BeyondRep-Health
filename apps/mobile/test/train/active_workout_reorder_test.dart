import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_health_overview.dart';
import 'swap_test_support.dart';

const _a = 'builtin.v1.synthetic-a';
const _b = 'builtin.v1.synthetic-b';
const _c = 'builtin.v1.synthetic-c';
const _d = 'builtin.v1.synthetic-d';
const _e = 'builtin.v1.synthetic-e';
const _all = [_a, _b, _c, _d, _e];

CatalogState _catalog() => CatalogState(
  status: CatalogStatus.ready,
  snapshot: catalogSnapshotOf([
    for (final id in _all)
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

void main() {
  late Directory directory;
  late Store store;
  late GoRouter router;
  late ObjectBoxLiveWorkoutEngine engine;
  late ObjectBoxWorkoutRepository repository;
  late ObjectBoxProgramRepository programs;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-reorder-ui-');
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

  String startDay(List<String> ids) => engine
      .startWorkout(
        sessionUuid: SecureUuidFactory().newId(),
        planUuid: importSwapProgram(programs, ids),
        startedAtUtc: DateTime.now().toUtc(),
        originalOffsetMinutes: 0,
      )
      .uuid;

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(800, 3000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          fakeHealthOverview(FakeHealthOverviewController(null)),
          ...catalogTestOverrides(state: _catalog()),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester, String id) async {
    await tester.ensureVisible(find.byTooltip('Options for Name of $id'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Options for Name of $id'));
    await tester.pumpAndSettle();
  }

  Future<void> openReorder(WidgetTester tester, String id) async {
    await openMenu(tester, id);
    await tester.tap(find.text('Reorder exercises'));
    await tester.pumpAndSettle();
  }

  Future<void> dragToTop(WidgetTester tester, String id) async {
    final handle = find.byTooltip('Drag to move Name of $id');
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  List<String> stored(String sessionUuid) => [
    for (final e in repository.getSession(sessionUuid)!.exercises)
      e.definitionUuid!,
  ];

  /// The cards on screen, top to bottom.
  List<String> shownCards(WidgetTester tester) {
    final rows = [
      for (final id in _all)
        if (find.text('Name of $id').evaluate().isNotEmpty)
          (id, tester.getTopLeft(find.text('Name of $id')).dy),
    ]..sort((x, y) => x.$2.compareTo(y.$2));
    return [for (final r in rows) r.$1];
  }

  Finder cardOf(String id) => find
      .ancestor(of: find.text('Name of $id'), matching: find.byType(Card))
      .first;

  Finder loadField(String id) => find
      .descendant(
        of: find.descendant(
          of: cardOf(id),
          matching: find.byType(SetEditorTile),
        ),
        matching: find.byType(TextField),
      )
      .first;

  /// On a phone, scrolls to the third of five exercises and types 61 in its
  /// first weight field.
  Future<String> typeInThird(WidgetTester tester) async {
    final uuid = startDay(_all);
    await show(tester, size: const Size(390, 844));
    await tester.scrollUntilVisible(
      find.byTooltip('Options for Name of $_c'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(loadField(_c));
    await tester.pumpAndSettle();
    await tester.enterText(loadField(_c), '61');
    await tester.pump();
    return uuid;
  }

  Future<void> expectThirdMovedWithItsDraft(
    WidgetTester tester,
    String uuid,
  ) async {
    expect(stored(uuid), [_c, _a, _b, _d, _e]);
    await tester.scrollUntilVisible(
      find.text('Name of $_c'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.descendant(of: cardOf(_c), matching: find.text('61')),
      findsOneWidget,
    );
    expect(shownCards(tester).take(2), [_c, _a]);
  }

  testWidgets('Reorder exercises moves the third exercise to the top and '
      'keeps its typed weight and rest on a phone', (tester) async {
    final uuid = await typeInThird(tester);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await openMenu(tester, _c);
    await tester.tap(find.text('Rest time · 150 s'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('60 seconds'));
    await tester.pumpAndSettle();

    await openReorder(tester, _c);
    expect(find.text('Hold and drag to move an exercise.'), findsOneWidget);
    await dragToTop(tester, _c);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await expectThirdMovedWithItsDraft(tester, uuid);
    await openMenu(tester, _c);
    expect(find.text('Rest time · 60 s'), findsOneWidget);
  });

  testWidgets('Reorder with the weight field still focused keeps the draft', (
    tester,
  ) async {
    final uuid = await typeInThird(tester);
    await openReorder(tester, _c);
    await dragToTop(tester, _c);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await expectThirdMovedWithItsDraft(tester, uuid);
  });

  testWidgets('moving an exercise with a focused weight field to the end '
      'keeps the draft', (tester) async {
    final uuid = startDay(_all);
    await show(tester, size: const Size(390, 844));
    await tester.enterText(loadField(_a), '61');
    await tester.pump();
    await openReorder(tester, _a);
    final handle = find.byTooltip('Drag to move Name of $_a');
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(stored(uuid), [_b, _c, _d, _e, _a]);
    await tester.scrollUntilVisible(
      find.text('Name of $_a'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.descendant(of: cardOf(_a), matching: find.text('61')),
      findsOneWidget,
    );
  });

  testWidgets('closing the sheet leaves the order', (tester) async {
    final uuid = startDay([_a, _b, _c]);
    final revision = repository.getSession(uuid)!.revision;
    await show(tester);
    await openReorder(tester, _c);
    await dragToTop(tester, _c);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('Hold and drag to move an exercise.'), findsNothing);
    expect(stored(uuid), [_a, _b, _c]);
    expect(repository.getSession(uuid)!.revision, revision);
    expect(shownCards(tester), [_a, _b, _c]);
  });

  testWidgets('Done without a change writes nothing', (tester) async {
    final uuid = startDay([_a, _b, _c]);
    final revision = repository.getSession(uuid)!.revision;
    await show(tester);
    await openReorder(tester, _a);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(repository.getSession(uuid)!.revision, revision);
  });

  testWidgets('the menu has no Reorder with one exercise', (tester) async {
    startDay([_a]);
    await show(tester);
    await openMenu(tester, _a);
    expect(find.text('Remove exercise'), findsOneWidget);
    expect(find.text('Reorder exercises'), findsNothing);
  });
}
