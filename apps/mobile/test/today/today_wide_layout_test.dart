import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'today_program_test_support.dart';

void main() {
  testWidgets('wide Today puts Health beside the Next card', (tester) async {
    await pumpTodayProgram(
      tester,
      routine: programRoutineFixture(),
      size: const Size(1194, 834),
    );
    final health = tester.getTopLeft(find.text('Health'));
    final week = tester.getTopLeft(find.text('This week'));
    expect(health.dy, lessThan(week.dy));
    expect(health.dx, greaterThan(1194 / 2));
  });

  testWidgets('wide Today keeps the Next card in the main column', (
    tester,
  ) async {
    await pumpTodayProgram(
      tester,
      routine: programRoutineFixture(),
      size: const Size(1194, 834),
    );
    final next = tester.getTopLeft(find.text('Pull day'));
    expect(next.dx, lessThan(1194 / 2));
    expect(tester.getTopLeft(find.text('Health')).dx, greaterThan(next.dx));
  });

  testWidgets('Health heading Open pushes /health', (tester) async {
    await pumpTodayProgram(tester, routine: programRoutineFixture());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Route'), findsOneWidget);
  });

  testWidgets('portrait iPad Today keeps one column', (tester) async {
    await pumpTodayProgram(
      tester,
      routine: programRoutineFixture(),
      size: const Size(820, 1180),
    );
    final health = tester.getTopLeft(find.text('Health'));
    final week = tester.getTopLeft(find.text('This week'));
    expect(health.dy, lessThan(week.dy));
    final weekCard = tester.getTopLeft(
      find.ancestor(of: find.text('This week'), matching: find.byType(Card)),
    );
    expect(health.dx, weekCard.dx);
    // Narrow order: the Next card is above Health.
    expect(tester.getTopLeft(find.text('Today').first).dy, lessThan(health.dy));
  });

  testWidgets('wide Today at 2x text has no overflow', (tester) async {
    await pumpTodayProgram(
      tester,
      routine: programRoutineFixture(),
      size: const Size(1366, 1024),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone Today spreads the seven days across the card', (
    tester,
  ) async {
    await pumpTodayProgram(tester, routine: programRoutineFixture());
    final days = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_Day',
    );
    expect(days, findsNWidgets(7));
    // As with the old Row: first day at the card's left, last at its right.
    expect(tester.getRect(days.last).right, greaterThan(390 - 40));
    expect(tester.getRect(days.first).left, lessThan(50));
  });
}
