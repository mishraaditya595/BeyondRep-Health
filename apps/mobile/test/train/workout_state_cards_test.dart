import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/features/train/workout_state_cards.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSessionRecord _session(WorkoutStatus status) => WorkoutSessionRecord(
  uuid: 's',
  name: 'Morning lift',
  status: status,
  startedAtUtc: DateTime.utc(2026, 11, 24, 8),
  originalOffsetMinutes: 0,
  revision: 1,
);

Future<void> _show(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: BeyondRepTheme.build(Brightness.light),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  testWidgets('unfinished card tags Paused or Unfinished', (tester) async {
    var resumed = 0;
    await _show(
      tester,
      UnfinishedWorkoutCard(
        session: _session(WorkoutStatus.paused),
        onResume: () => resumed++,
      ),
    );
    expect(find.widgetWithText(NsTag, 'Paused'), findsOneWidget);
    await tester.tap(find.byTooltip('Resume Morning lift'));
    expect(resumed, 1);

    await _show(
      tester,
      UnfinishedWorkoutCard(
        session: _session(WorkoutStatus.inProgress),
        onResume: () => resumed++,
      ),
    );
    expect(find.widgetWithText(NsTag, 'Unfinished'), findsOneWidget);
    expect(find.text('Morning lift'), findsOneWidget);
  });

  testWidgets('a paused activity says time is paused, not counting', (
    tester,
  ) async {
    final activity = WorkoutSessionRecord(
      uuid: 'a',
      name: 'Morning run',
      status: WorkoutStatus.paused,
      startedAtUtc: DateTime.utc(2026, 11, 24, 8),
      originalOffsetMinutes: 0,
      revision: 1,
      activity: const ActivitySummary(kind: ActivityKind.run, indoor: false),
    );
    await _show(
      tester,
      UnfinishedWorkoutCard(session: activity, onResume: () {}),
    );
    expect(find.textContaining('Time is paused'), findsOneWidget);
    expect(find.textContaining('keeps counting'), findsNothing);
  });

  testWidgets('recovery and load errors say Couldn\'t with Try again', (
    tester,
  ) async {
    var retries = 0;
    for (final card in <Widget>[
      WorkoutRecoveryErrorCard(onRetry: () => retries++),
      ProgramLoadErrorCard(onRetry: () => retries++),
    ]) {
      await _show(tester, card);
      final insight = tester.widget<InsightCard>(find.byType(InsightCard));
      expect(insight.text.toPlainText(), startsWith("Couldn't"));
      await tester.tap(find.text('Try again'));
    }
    expect(retries, 2);
  });

  testWidgets('no-program card offers Quick workout only when given', (
    tester,
  ) async {
    await _show(tester, NoProgramCard(onPick: () {}, onBuild: () {}));
    expect(find.text('Quick workout'), findsNothing);
    expect(find.byTooltip('Pick a program'), findsOneWidget);
    expect(find.text('Build your own'), findsOneWidget);

    await _show(
      tester,
      NoProgramCard(onPick: () {}, onBuild: () {}, onQuick: () {}),
    );
    expect(find.text('Quick workout'), findsOneWidget);
    expect(find.byTooltip('Pick a program'), findsOneWidget);
    expect(find.text('Build your own'), findsOneWidget);
  });

  testWidgets('empty program card asks to add a workout', (tester) async {
    var added = 0;
    await _show(
      tester,
      EmptyProgramCard(programName: 'Synthetic program', onAdd: () => added++),
    );
    expect(find.text('Add a workout to Synthetic program'), findsOneWidget);
    await tester.tap(find.byTooltip('Add a workout to Synthetic program'));
    expect(added, 1);
  });
}
