import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/application/own_workout_health.dart';
import 'package:beyondrep/features/health/data/health_connection_repository.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/health/data/health_workout_writer.dart';
import 'package:beyondrep/features/health/domain/own_workout_health.dart';
import 'package:beyondrep/features/progress/data/objectbox_workout_history_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_health_reader.dart';
import '../support/fake_health_workout_writer.dart';

class _History implements WorkoutHistoryRepository {
  _History(this.sessions);
  final List<WorkoutSessionRecord> sessions;
  @override
  WorkoutHistorySnapshot readCompleted() =>
      WorkoutHistorySnapshot(sessions: sessions);
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() async => readCompleted();
}

class _Connected implements HealthConnectionRepository {
  @override
  bool isConnected(String ownerAccountId) => true;
  @override
  DateTime? connectedAt(String ownerAccountId) => null;
  @override
  void connect(String ownerAccountId, DateTime at) {}
  @override
  void disconnect(String ownerAccountId) {}
  @override
  int accessScope(String ownerAccountId) => 0;
  @override
  void recordAccessScope(String ownerAccountId, int scope) {}
}

final _end = DateTime.utc(2026, 11, 20, 9, 40);

WorkoutSessionRecord _session({ActivitySummary? activity}) =>
    WorkoutSessionRecord(
      uuid: 'w-1',
      name: 'Synthetic push',
      status: WorkoutStatus.completed,
      startedAtUtc: DateTime.utc(2026, 11, 20, 9),
      completedAtUtc: _end,
      originalOffsetMinutes: 0,
      revision: 1,
      origin: WorkoutOrigin.watch,
      activity: activity,
      exercises: const [
        WorkoutExerciseRecord(
          uuid: 'e',
          sessionUuid: 'w-1',
          nameSnapshot: 'Bench press',
          muscleSnapshot: 'Chest',
          position: 0,
        ),
      ],
      sets: [
        for (var i = 0; i < 3; i++)
          WorkoutSetRecord(
            uuid: 's$i',
            exerciseUuid: 'e',
            position: i,
            kind: WorkoutSetKind.working,
            status: WorkoutSetStatus.completed,
            reps: 10,
            loadGrams: 60000,
            completedAtUtc: _end,
          ),
      ],
    );

void main() {
  late FakeHealthReader fake;
  setUp(() => fake = FakeHealthReader());

  Future<void> show(
    WidgetTester tester, {
    WorkoutSessionRecord? session,
    bool ios = true,
    double width = 800,
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutHistoryRepositoryProvider.overrideWithValue(
            _History([session ?? _session()]),
          ),
          workoutSyncFlagsProvider.overrideWithValue(const {}),
          healthReaderProvider.overrideWithValue(fake),
          healthWorkoutWriterProvider.overrideWithValue(
            FakeHealthWorkoutWriter(isIos: ios),
          ),
          healthConnectionRepositoryProvider.overrideWithValue(_Connected()),
          healthOwnerIdProvider.overrideWithValue('owner-a'),
          watchWorkoutPlatformIdProvider.overrideWith((ref, uuid) => 'hk-1'),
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

  testWidgets('volume, sets and exercises share a row above the energy row', (
    tester,
  ) async {
    fake.ownWorkout = const SeriesData(OwnWorkoutHealth(activeKcal: 212.6));
    await show(tester);
    final volume = tester.getTopLeft(find.bySemanticsLabel('Volume, 1800 kg'));
    final sets = tester.getTopLeft(find.bySemanticsLabel('Working sets, 3'));
    final exercises = tester.getTopLeft(find.bySemanticsLabel('Exercises, 1'));
    expect(sets.dy, volume.dy);
    expect(exercises.dy, volume.dy);
    expect(sets.dx, greaterThan(volume.dx));
    expect(exercises.dx, greaterThan(sets.dx));
    final energy = find.bySemanticsLabel('Active energy, 213 kcal');
    expect(energy, findsOneWidget);
    expect(tester.getTopLeft(energy).dy, greaterThan(volume.dy));
    expect(find.bySemanticsLabel('Workout time, 40:00'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
    expect(find.text('From Apple Health'), findsOneWidget);
  });

  testWidgets('the grid no longer carries heart rate or energy facts', (
    tester,
  ) async {
    fake.ownWorkout = const SeriesData(
      OwnWorkoutHealth(averageBpm: 128, maxBpm: 161, activeKcal: 212),
    );
    await show(tester);
    expect(find.bySemanticsLabel('Avg heart rate, 128 bpm'), findsNothing);
    expect(find.bySemanticsLabel('Max heart rate, 161 bpm'), findsNothing);
  });

  testWidgets('without energy there is no energy row, divider or source', (
    tester,
  ) async {
    fake.ownWorkout = const SeriesData(OwnWorkoutHealth(averageBpm: 128));
    await show(tester);
    expect(find.textContaining('Active energy'), findsNothing);
    expect(find.byIcon(Icons.favorite), findsNothing);
    expect(find.byType(Divider), findsNothing);
    expect(find.text('From Apple Health'), findsNothing);
    expect(find.bySemanticsLabel('Working sets, 3'), findsOneWidget);
  });

  testWidgets('Android calls the row Calories', (tester) async {
    fake.ownWorkout = const SeriesData(OwnWorkoutHealth(activeKcal: 212.6));
    await show(tester, ios: false);
    expect(find.bySemanticsLabel('Calories, 213 kcal'), findsOneWidget);
    expect(find.textContaining('Active energy'), findsNothing);
    expect(find.text('From Health Connect'), findsOneWidget);
  });

  testWidgets('an activity keeps its own facts', (tester) async {
    fake.ownWorkout = const SeriesData(OwnWorkoutHealth(activeKcal: 212.6));
    await show(
      tester,
      session: _session(
        activity: const ActivitySummary(
          kind: ActivityKind.walk,
          indoor: true,
          movingSeconds: 1800,
        ),
      ),
    );
    expect(find.bySemanticsLabel('Moving time, 30:00'), findsOneWidget);
    expect(find.bySemanticsLabel('Workout time, 40:00'), findsOneWidget);
    expect(find.textContaining('Working sets'), findsNothing);
    expect(find.bySemanticsLabel('Active energy, 213 kcal'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits at 320 dp and 200% text in ${brightness.name}', (
      tester,
    ) async {
      fake.ownWorkout = const SeriesData(OwnWorkoutHealth(activeKcal: 212.6));
      await show(tester, width: 320, textScale: 2, brightness: brightness);
      expect(find.bySemanticsLabel('Active energy, 213 kcal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
