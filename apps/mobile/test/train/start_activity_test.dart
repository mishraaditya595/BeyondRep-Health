import 'package:flutter/material.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:flutter_test/flutter_test.dart';

import 'activity_test_support.dart';

void main() {
  final h = ActivityHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  testWidgets('train shows Start activity', (tester) async {
    await h.show(tester);
    expect(find.text('Quick workout'), findsOneWidget);
    expect(find.text('Start activity'), findsOneWidget);
  });

  testWidgets('sheet starts an indoor run', (tester) async {
    await h.show(tester);
    await tester.tap(find.text('Start activity'));
    await tester.pumpAndSettle();
    for (final label in ['Walk', 'Run', 'Cycle', 'Hike', 'Swim', 'Sport']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Run'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Indoor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();

    final session = h.engine.recoverActiveWorkout()!;
    expect(session.activity!.kind, ActivityKind.run);
    expect(session.activity!.indoor, isTrue);
    expect(session.name, 'Indoor run');
    expect(session.exercises, isEmpty);
    expect(find.text('Indoor run'), findsWidgets);
    expect(find.text('Moving time'), findsOneWidget);
  });

  testWidgets('a sport starts straight from its chip', (tester) async {
    await h.show(tester);
    await tester.tap(find.text('Start activity'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sport'));
    await tester.pumpAndSettle();
    for (final label in [
      'Football',
      'Cricket',
      'Basketball',
      'Tennis',
      'Badminton',
      'Other sport',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Tennis'));
    await tester.pumpAndSettle();
    expect(
      h.engine.recoverActiveWorkout()!.activity!.kind,
      ActivityKind.tennis,
    );
  });

  testWidgets('other sport needs a name', (tester) async {
    await h.show(tester);
    await tester.tap(find.text('Start activity'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sport'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other sport'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start sport'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name for the sport.'), findsOneWidget);
    expect(h.engine.recoverActiveWorkout(), isNull);

    await tester.enterText(find.byType(EditableText), 'Squash');
    await tester.tap(find.text('Start sport'));
    await tester.pumpAndSettle();
    final session = h.engine.recoverActiveWorkout()!;
    expect(session.activity!.kind, ActivityKind.otherSport);
    expect(session.name, 'Squash');
  });

  testWidgets('an unfinished workout blocks a new activity with a message', (
    tester,
  ) async {
    h.startActivity();
    await h.show(tester, size: const Size(800, 2400));
    await tester.tap(find.text('Start activity'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Walk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Indoor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not start'), findsOneWidget);
  });
}
