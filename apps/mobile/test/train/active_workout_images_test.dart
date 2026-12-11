import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/exercise_image.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/exercise_image_providers.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/catalog/data/exercise_image_repository.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/train/exercise_name_link.dart';
import 'package:beyondrep/features/train/session_stats_strip.dart';
import 'package:beyondrep/features/train/train_page.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_health_overview.dart';

void main() {
  late Directory directory;
  late Directory cache;
  late Store store;
  late GoRouter router;
  late List<Uri> requested;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-images-ui-');
    cache = Directory.systemTemp.createTempSync('beyondrep-images-cache-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    requested = [];
    router = GoRouter(
      initialLocation: '/train',
      routes: [
        GoRoute(path: '/train', builder: (_, _) => const TrainPage()),
        GoRoute(
          path: '/train/workout',
          builder: (_, _) => const ActiveWorkoutPage(),
        ),
        GoRoute(
          path: '/train/exercises/:id',
          builder: (_, state) => Scaffold(
            body: Text('exercise page ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );
  });

  tearDown(() {
    router.dispose();
    store.close();
    directory.deleteSync(recursive: true);
    cache.deleteSync(recursive: true);
  });

  Future<void> startWorkoutWith(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          fakeHealthOverview(FakeHealthOverviewController(null)),
          exerciseImageRepositoryProvider.overrideWith(
            (ref) async => ExerciseImageRepository(
              client: MockClient((request) async {
                requested.add(request.url);
                return http.Response('', 404);
              }),
              cacheDir: cache,
              baseUrl: Uri.parse('https://example.invalid'),
            ),
          ),
          ...catalogTestOverrides(
            state: CatalogState(
              snapshot: catalogSnapshotOf([
                catalogExercise('builtin.v1.hip-thrust', 'Hip thrust'),
              ]),
              status: CatalogStatus.ready,
            ),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quick workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hip thrust'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
    await tester.pumpAndSettle();
  }

  testWidgets('a logger row shows the exercise tile and opens its page', (
    tester,
  ) async {
    await startWorkoutWith(tester);
    expect(find.byType(NsExerciseImage), findsOneWidget);
    expect(find.byKey(const Key('exercise-image-fallback')), findsOneWidget);
    await tester.tap(find.byType(NsExerciseImage));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/train/exercises/${Uri.encodeComponent('builtin.v1.hip-thrust')}',
    );
  });

  testWidgets(
    'the card header is the exercise header with the options button',
    (tester) async {
      await startWorkoutWith(tester);
      final header = find.byType(ExerciseHeader);
      expect(header, findsOneWidget);
      expect(tester.getSize(find.byType(NsExerciseImage)), const Size(52, 52));
      expect(
        find.descendant(of: header, matching: find.text('Barbell, Bench')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: header, matching: find.byType(NsMoreButton)),
        findsOneWidget,
      );
    },
  );

  testWidgets('the workout exercise drawings are prefetched once', (
    tester,
  ) async {
    await startWorkoutWith(tester);
    final indexRequests = requested.where(
      (u) => u.path.endsWith('/v1/index.json'),
    );
    expect(indexRequests, hasLength(1));
    expect(
      requested.every((u) => u.path.contains('exercise-images/v1/')),
      isTrue,
    );
  });

  testWidgets('the logger shows the stats strip at the top of the list', (
    tester,
  ) async {
    await startWorkoutWith(tester);
    expect(find.byType(SessionStatsStrip), findsOneWidget);
    expect(find.text('Volume'), findsOneWidget);
    expect(find.text('Sets'), findsOneWidget);
  });
}
