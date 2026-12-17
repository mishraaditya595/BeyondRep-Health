import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/health/application/body_weight.dart';
import 'package:beyondrep/features/progress/muscle_map.dart';
import 'package:beyondrep/features/train/session_stats_strip.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/core/design/dot_number.dart';
import 'package:beyondrep/core/design/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSessionRecord session({bool withSet = false}) => WorkoutSessionRecord(
  uuid: 's',
  name: 'Pull day',
  status: WorkoutStatus.inProgress,
  startedAtUtc: DateTime.utc(2026, 12, 11, 8),
  originalOffsetMinutes: 0,
  revision: 1,
  exercises: const [
    WorkoutExerciseRecord(
      uuid: 'e1',
      sessionUuid: 's',
      nameSnapshot: 'Barbell row',
      position: 0,
      primaryMusclesSnapshot: ['lats'],
    ),
  ],
  sets: [
    if (withSet)
      const WorkoutSetRecord(
        uuid: 'a',
        exerciseUuid: 'e1',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: 10,
        loadGrams: 50000,
      ),
  ],
);

Future<void> show(
  WidgetTester tester,
  WorkoutSessionRecord s, {
  double width = 390,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [bodyWeightGramsProvider.overrideWith((ref) async => null)],
      child: MaterialApp(
        theme: BeyondRepTheme.build(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: SessionStatsStrip(session: s)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('a new workout shows zero volume and zero sets', (tester) async {
    await show(tester, session());
    expect(find.text('Volume'), findsOneWidget);
    expect(find.text('Sets'), findsOneWidget);
    expect(find.text('0'), findsWidgets);
    expect(find.byType(MuscleMap), findsNWidgets(2));
  });

  testWidgets('a ticked set updates volume and sets', (tester) async {
    await show(tester, session(withSet: true));
    expect(find.textContaining('500'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('reads as one sentence for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester, session(withSet: true));
    expect(find.bySemanticsLabel(RegExp('Volume .*Sets 1')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('no overflow at 320 wide, 200% text, dark', (tester) async {
    await show(
      tester,
      session(withSet: true),
      width: 320,
      textScale: 2,
      brightness: Brightness.dark,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the strip is a glass card with plain-text figures', (
    tester,
  ) async {
    await show(tester, session());
    expect(find.byType(NsGlass), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(NsDotNumber), findsNothing);
    expect(find.text('Volume'), findsOneWidget);
  });
}
