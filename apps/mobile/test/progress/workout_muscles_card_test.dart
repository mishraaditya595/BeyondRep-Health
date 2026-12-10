import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/progress/data/objectbox_workout_history_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/muscle_map.dart';
import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _History implements WorkoutHistoryRepository {
  _History(this.sessions);
  final List<WorkoutSessionRecord> sessions;
  @override
  WorkoutHistorySnapshot readCompleted() =>
      WorkoutHistorySnapshot(sessions: sessions);
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() async => readCompleted();
}

final _end = DateTime.utc(2026, 11, 20, 9, 40);

WorkoutSetRecord _set(
  String id,
  int position, {
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  List<SetDrop> drops = const [],
  double? rpe = 8,
}) => WorkoutSetRecord(
  uuid: id,
  exerciseUuid: 'e',
  position: position,
  kind: kind,
  status: status,
  reps: 10,
  rpe: rpe,
  loadGrams: 60000,
  completedAtUtc: status == WorkoutSetStatus.completed ? _end : null,
  drops: drops,
);

WorkoutSessionRecord _bench({
  int sets = 10,
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  List<SetDrop> drops = const [],
  double? rpe = 8,
  ActivitySummary? activity,
  List<String> primary = const ['chest'],
  List<String> secondary = const ['triceps', 'shoulders'],
  String group = 'Chest',
}) => WorkoutSessionRecord(
  uuid: 'w-1',
  name: 'Synthetic push',
  status: WorkoutStatus.completed,
  startedAtUtc: DateTime.utc(2026, 11, 20, 9),
  completedAtUtc: _end,
  originalOffsetMinutes: 0,
  revision: 1,
  activity: activity,
  exercises: [
    WorkoutExerciseRecord(
      uuid: 'e',
      sessionUuid: 'w-1',
      nameSnapshot: 'Bench press',
      muscleSnapshot: group,
      position: 0,
      primaryMusclesSnapshot: primary,
      secondaryMusclesSnapshot: secondary,
    ),
  ],
  sets: [
    for (var i = 0; i < sets; i++)
      _set('s$i', i, kind: kind, status: status, drops: drops, rpe: rpe),
  ],
);

void main() {
  Future<void> show(
    WidgetTester tester,
    WorkoutSessionRecord session, {
    Brightness brightness = Brightness.light,
    double width = 800,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 3000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutHistoryRepositoryProvider.overrideWithValue(
            _History([session]),
          ),
          workoutSyncFlagsProvider.overrideWithValue(const {}),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const WorkoutHistoryDetailPage(sessionUuid: 'w-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('bench session: chest heavy, secondary muscles moderate', (
    tester,
  ) async {
    await show(tester, _bench());
    expect(find.text('Muscles worked'), findsOneWidget);
    expect(find.byType(MuscleMap), findsNWidgets(2));
    expect(find.text('Heavy: Chest'), findsOneWidget);
    expect(find.text('Moderate: Shoulders, Triceps'), findsOneWidget);
    for (final label in ['Not worked', 'Light', 'Moderate', 'Heavy']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('card sits after Workout details and before Exercises', (
    tester,
  ) async {
    await show(tester, _bench());
    final details = tester.getTopLeft(find.text('Workout details')).dy;
    final muscles = tester.getTopLeft(find.text('Muscles worked')).dy;
    final exercises = tester.getTopLeft(find.text('Exercises').last).dy;
    expect(details, lessThan(muscles));
    expect(muscles, lessThan(exercises));
  });

  testWidgets('one spoken label names the muscles by level', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester, _bench());
    expect(
      tester.getSemantics(find.text('Heavy: Chest')).label,
      'Muscles worked. Heavy: Chest. Moderate: Shoulders, Triceps.',
    );
    handle.dispose();
  });

  testWidgets('warm-up sets and unticked sets are ignored', (tester) async {
    await show(tester, _bench(kind: WorkoutSetKind.warmup));
    expect(find.text('Muscles worked'), findsNothing);
    await show(tester, _bench(status: WorkoutSetStatus.skipped));
    expect(find.text('Muscles worked'), findsNothing);
  });

  testWidgets('drops raise the level', (tester) async {
    // Three sets at RPE 8: 3 / 10 = light for chest without drops.
    await show(tester, _bench(sets: 3, secondary: const []));
    expect(find.text('Light: Chest'), findsOneWidget);
    await show(
      tester,
      _bench(
        sets: 3,
        secondary: const [],
        drops: const [
          SetDrop(loadGrams: 40000, reps: 8),
          SetDrop(loadGrams: 30000, reps: 8),
        ],
      ),
    );
    // 3 * 1.5 / 10 = .45: moderate.
    expect(find.text('Moderate: Chest'), findsOneWidget);
  });

  testWidgets('a custom exercise is named by its group', (tester) async {
    await show(
      tester,
      _bench(primary: const [], secondary: const [], group: 'Legs'),
    );
    expect(find.text('Heavy: Legs'), findsOneWidget);
  });

  testWidgets('hidden for a walk', (tester) async {
    await show(
      tester,
      _bench(
        activity: const ActivitySummary(
          kind: ActivityKind.walk,
          indoor: true,
          movingSeconds: 1800,
        ),
      ),
    );
    expect(find.text('Muscles worked'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits in ${brightness.name} mode at 840 dp and at 320 dp', (
      tester,
    ) async {
      await show(tester, _bench(), brightness: brightness, width: 840);
      expect(find.text('Muscles worked'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await show(
        tester,
        _bench(),
        brightness: brightness,
        width: 320,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
