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
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/core/formats.dart';
import 'package:beyondrep/core/design/charts/line_chart.dart';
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
final _at = DateTime.utc(2026, 11, 20, 9);

OwnWorkoutHealth _health(List<int> bpm, {int? avg}) => OwnWorkoutHealth(
  averageBpm: avg ?? 130,
  maxBpm: bpm.reduce((a, b) => a > b ? a : b),
  minBpm: bpm.reduce((a, b) => a < b ? a : b),
  samples: [
    for (var i = 0; i < bpm.length; i++)
      (at: _at.add(Duration(minutes: 5 + i * 10)), bpm: bpm[i]),
  ],
);

WorkoutSessionRecord _session({ActivitySummary? activity}) =>
    WorkoutSessionRecord(
      activity: activity,
      uuid: 'w-1',
      name: 'Synthetic push',
      status: WorkoutStatus.completed,
      startedAtUtc: _at,
      completedAtUtc: _end,
      originalOffsetMinutes: 0,
      revision: 1,
      origin: WorkoutOrigin.watch,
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
        WorkoutSetRecord(
          uuid: 's0',
          exerciseUuid: 'e',
          position: 0,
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
    bool ios = true,
    double width = 800,
    double textScale = 1,
    Brightness brightness = Brightness.light,
    ActivitySummary? activity,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 3000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutHistoryRepositoryProvider.overrideWithValue(
            _History([_session(activity: activity)]),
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

  NsMetricValue metric(WidgetTester tester, String value) =>
      tester.widget<NsMetricValue>(
        find.byWidgetPredicate((w) => w is NsMetricValue && w.value == value),
      );

  testWidgets('shows the graph and Low, Avg and High in bpm', (tester) async {
    fake.ownWorkout = SeriesData(_health([98, 128, 161], avg: 129));
    await show(tester);
    expect(find.text('Heart rate'), findsOneWidget);
    expect(find.byType(NsLineChart), findsOneWidget);
    for (final entry in {'98': 'Low', '129': 'Avg', '161': 'High'}.entries) {
      final m = metric(tester, entry.key);
      expect(m.metric, NsMetric.heart);
      expect(m.unit, 'bpm');
      expect(find.text(entry.value), findsOneWidget);
    }
    expect(find.text('From Apple Health'), findsOneWidget);
    // The graph is labelled with the first and last sample times.
    final chart = tester.widget<NsLineChart>(find.byType(NsLineChart));
    expect(chart.values, [98, 128, 161]);
    expect(
      chart.startLabel,
      formatTimeOfDay(
        _at.add(const Duration(minutes: 5)).toLocal(),
        use24h: false,
      ),
    );
    expect(
      chart.endLabel,
      formatTimeOfDay(
        _at.add(const Duration(minutes: 25)).toLocal(),
        use24h: false,
      ),
    );
  });

  testWidgets('the card sits after Muscles worked and before How it felt', (
    tester,
  ) async {
    fake.ownWorkout = SeriesData(_health([98, 128, 161]));
    await show(tester);
    final heart = tester.getTopLeft(find.text('Heart rate')).dy;
    final felt = tester.getTopLeft(find.text('How it felt')).dy;
    final details = tester.getTopLeft(find.text('Workout details')).dy;
    final muscles = tester.getTopLeft(find.text('Muscles worked')).dy;
    expect(details, lessThan(muscles));
    expect(muscles, lessThan(heart));
    expect(heart, lessThan(felt));
  });

  testWidgets('a watch walk with samples shows the card, no muscles or sets', (
    tester,
  ) async {
    fake.ownWorkout = SeriesData(_health([98, 128, 161]));
    await show(
      tester,
      activity: const ActivitySummary(
        kind: ActivityKind.walk,
        indoor: true,
        movingSeconds: 1800,
      ),
    );
    expect(find.text('Heart rate'), findsOneWidget);
    expect(find.text('Muscles worked'), findsNothing);
    expect(find.text('Exercises'), findsNothing);
    expect(find.textContaining('Working sets'), findsNothing);
  });

  testWidgets('Android names Health Connect as the source', (tester) async {
    fake.ownWorkout = SeriesData(_health([98, 128, 161]));
    await show(tester, ios: false);
    expect(find.text('Heart rate'), findsOneWidget);
    expect(find.text('From Health Connect'), findsOneWidget);
  });

  for (final count in [0, 1]) {
    testWidgets('hidden with $count samples, no invented values', (
      tester,
    ) async {
      fake.ownWorkout = SeriesData(
        OwnWorkoutHealth(
          averageBpm: 128,
          maxBpm: 128,
          minBpm: 128,
          samples: [for (var i = 0; i < count; i++) (at: _at, bpm: 128)],
        ),
      );
      await show(tester);
      expect(find.text('Heart rate'), findsNothing);
      expect(find.byType(NsLineChart), findsNothing);
    });
  }

  testWidgets('hidden without health data', (tester) async {
    fake.ownWorkout = const SeriesData(null);
    await show(tester);
    expect(find.text('Heart rate'), findsNothing);
  });

  testWidgets('one spoken summary for the card', (tester) async {
    final handle = tester.ensureSemantics();
    fake.ownWorkout = SeriesData(_health([98, 128, 161], avg: 129));
    await show(tester);
    expect(
      tester.getSemantics(find.text('Low')).label,
      'Heart rate. Low 98, average 129, high 161 beats per minute.',
    );
    handle.dispose();
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits at 840 dp, and at 320 dp with 200% text, '
        '${brightness.name}', (tester) async {
      fake.ownWorkout = SeriesData(_health([98, 128, 161]));
      await show(tester, width: 840, brightness: brightness);
      expect(find.text('Heart rate'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await show(tester, width: 320, textScale: 2, brightness: brightness);
      expect(find.text('Heart rate'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
