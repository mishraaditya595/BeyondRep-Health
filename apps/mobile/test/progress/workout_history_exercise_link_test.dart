import 'package:beyondrep/core/design/exercise_image.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/train/exercise_name_link.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  final start = DateTime.utc(2026, 10, 22, 10);
  final session = WorkoutSessionRecord(
    uuid: 'wk',
    name: 'Pull day',
    status: WorkoutStatus.completed,
    startedAtUtc: start,
    completedAtUtc: start.add(const Duration(minutes: 40)),
    originalOffsetMinutes: 0,
    revision: 1,
    exercises: const [
      WorkoutExerciseRecord(
        uuid: 'e1',
        sessionUuid: 'wk',
        definitionUuid: 'builtin.v1.lat pulldown',
        nameSnapshot: 'Lat Pulldown',
        equipmentSnapshot: 'Cable, Other',
        position: 0,
      ),
      WorkoutExerciseRecord(
        uuid: 'e2',
        sessionUuid: 'wk',
        nameSnapshot: 'Old custom move',
        position: 1,
      ),
    ],
    sets: [
      WorkoutSetRecord(
        uuid: 's1',
        exerciseUuid: 'e1',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: 8,
        loadGrams: 50000,
        completedAtUtc: start,
      ),
    ],
  );

  late GoRouter router;

  Future<void> mount(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3000);
    addTearDown(tester.view.reset);
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const WorkoutHistoryDetailPage(sessionUuid: 'wk'),
        ),
        GoRoute(
          path: '/train/exercises/:id',
          builder: (_, state) => Scaffold(
            body: Text('exercise page ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => WorkoutHistorySnapshot(sessions: [session]),
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('tapping the exercise name opens its page and back returns', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text('Lat Pulldown'));
    await tester.pumpAndSettle();
    expect(find.text('exercise page builtin.v1.lat pulldown'), findsOneWidget);
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/train/exercises/builtin.v1.lat%20pulldown',
    );
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Lat Pulldown'), findsOneWidget);
  });

  testWidgets('an exercise without a definition is not tappable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await mount(tester);
    await tester.tap(find.text('Old custom move'));
    await tester.pumpAndSettle();
    expect(find.textContaining('exercise page'), findsNothing);
    expect(find.bySemanticsLabel('Open Old custom move'), findsNothing);
    handle.dispose();
  });

  testWidgets('the name is a labelled button with a 48 dp target', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await mount(tester);
    final label = find.bySemanticsLabel('Open Lat Pulldown');
    expect(label, findsOneWidget);
    expect(tester.getSemantics(label).flagsCollection.isButton, isTrue);
    final target = find.ancestor(
      of: find.text('Lat Pulldown'),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(target.first).height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('each exercise card shows its picture beside the name', (
    tester,
  ) async {
    await mount(tester);
    expect(find.byType(NsExerciseImage), findsNWidgets(2));
  });

  testWidgets('each exercise card uses the exercise header at 44 dp', (
    tester,
  ) async {
    await mount(tester);
    expect(find.byType(ExerciseHeader), findsNWidgets(2));
    for (final element in find.byType(NsExerciseImage).evaluate()) {
      expect(element.size, const Size(44, 44));
    }
    expect(find.text('Cable'), findsOneWidget);
    expect(find.textContaining('Other'), findsNothing);
  });
}
