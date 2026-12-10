import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../train/activity_test_support.dart';

Finder _metric(String value, String unit, NsMetric metric) =>
    find.byWidgetPredicate(
      (w) =>
          w is NsMetricValue &&
          w.value == value &&
          w.unit == unit &&
          w.metric == metric,
    );

void main() {
  final h = ActivityHarness();
  setUp(() {
    h.setUp(initialLocation: '/progress');
    h.now = DateTime.now().toUtc().subtract(const Duration(hours: 3));
  });
  tearDown(h.tearDown);

  testWidgets('history shows distance and pace', (tester) async {
    h.finishedActivity(meters: 5000, minutes: 30);
    await h.show(tester, size: const Size(800, 4200));
    // The row's headline is the distance, in the distance colour.
    expect(_metric('5.00', 'km', NsMetric.distance), findsOneWidget);
    expect(find.text('0 exercises'), findsNothing);
    expect(find.text('Exercises'), findsNothing);
    expect(find.text('Pace'), findsNothing);
  });

  testWidgets('history shows speed for a cycle and pace per 100 m for a swim', (
    tester,
  ) async {
    h.finishedActivity(
      uuid: '00000000-0000-4000-8000-0000000000c1',
      kind: ActivityKind.cycle,
      meters: 24000,
      minutes: 60,
    );
    h.finishedActivity(
      uuid: '00000000-0000-4000-8000-0000000000c2',
      kind: ActivityKind.swim,
      meters: 1500,
      length: const Duration(seconds: 1875),
    );
    await h.show(tester, size: const Size(800, 4200));
    expect(_metric('24.00', 'km', NsMetric.distance), findsOneWidget);
    expect(_metric('1.50', 'km', NsMetric.distance), findsOneWidget);
    expect(find.text('Speed'), findsNothing);
  });

  testWidgets('missing distance shows a time headline and no pace', (
    tester,
  ) async {
    h.finishedActivity(minutes: 20);
    await h.show(tester, size: const Size(800, 4200));
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is NsMetricValue &&
            w.value == '20:00' &&
            w.metric == NsMetric.time,
      ),
      findsOneWidget,
    );
    expect(find.text('0.00 km'), findsNothing);
    expect(find.text('Pace'), findsNothing);
    expect(find.textContaining('/km'), findsNothing);
  });

  testWidgets('a sport row shows no tag and no distance', (tester) async {
    h.finishedActivity(kind: ActivityKind.tennis, minutes: 45);
    await h.show(tester, size: const Size(800, 4200));
    expect(find.text('Tennis'), findsWidgets);
    expect(find.widgetWithText(NsTag, 'Tennis'), findsNothing);
    expect(find.text('Distance'), findsNothing);
  });

  testWidgets('detail shows the facts, no exercise list, and deletes', (
    tester,
  ) async {
    final s = h.finishedActivity(meters: 5200, minutes: 30, effort: 7);
    h.router.go('/progress/workouts/${s.uuid}');
    await h.show(tester, size: const Size(800, 2400));
    expect(find.text('Workout details'), findsOneWidget);
    expect(find.byIcon(Icons.directions_run_outlined), findsOneWidget);
    expect(
      tester
          .widget<Icon>(find.byIcon(Icons.directions_run_outlined))
          .semanticLabel,
      isNull,
    );
    // The distance is the headline and a grid fact.
    final headline = tester.widget<NsMetricValue>(
      find.byWidgetPredicate(
        (w) => w is NsMetricValue && w.size == NsMetricSize.large,
      ),
    );
    expect(headline.value, '5.20');
    expect(headline.unit, 'km');
    expect(headline.metric, NsMetric.distance);
    expect(find.bySemanticsLabel('Workout time, 30:00'), findsOneWidget);
    expect(find.bySemanticsLabel('Moving time, 30:00'), findsOneWidget);
    expect(find.bySemanticsLabel('Distance, 5.20 km'), findsOneWidget);
    expect(find.bySemanticsLabel('Pace, 5:46 /km'), findsOneWidget);
    expect(find.bySemanticsLabel('Effort, 7 out of 10'), findsOneWidget);
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.text(s.name)),
      matchesSemantics(label: s.name, isHeader: true),
    );
    handle.dispose();
    expect(find.textContaining('xercise'), findsNothing);
    expect(find.text('Volume'), findsNothing);
    // Only how it felt can be edited, never the recorded facts (issue #126).
    expect(find.byTooltip('Edit how it felt'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Delete workout'), 200);
    await tester.tap(find.text('Delete workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete workout').last);
    await tester.pumpAndSettle();
    expect(h.history().sessions, isEmpty);
  });
}
