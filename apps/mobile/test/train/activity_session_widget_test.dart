import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'activity_test_support.dart';

String _clock(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  final h = ActivityHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  testWidgets('resume opens the activity body from the Train banner', (
    tester,
  ) async {
    h.startActivity(startedAgo: const Duration(minutes: 3));
    await h.show(tester, size: const Size(800, 2400));
    expect(find.text('Resume: Indoor run'), findsOneWidget);
    await tester.tap(find.text('Resume: Indoor run'));
    await tester.pumpAndSettle();
    expect(find.text('Moving time'), findsOneWidget);
    expect(find.text('Add exercise'), findsNothing);
    expect(_clock(tester, 'activity-moving-clock'), '00:03:00');
    // The clock keeps ticking from the stored start time.
    h.now = h.now.add(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(_clock(tester, 'activity-moving-clock'), '00:03:05');
  });

  testWidgets('resume opens the activity body from Today', (tester) async {
    h.startActivity(startedAgo: const Duration(minutes: 3));
    h.router.go('/today');
    await h.show(tester, size: const Size(800, 2400));
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(find.text('Moving time'), findsOneWidget);
    expect(find.text('Activity in progress'), findsOneWidget);
    expect(find.text('Add exercise'), findsNothing);
  });

  testWidgets('Today and the Train banner use activity wording', (
    tester,
  ) async {
    h.startActivity(startedAgo: const Duration(minutes: 3));
    h.router.go('/today');
    await h.show(tester, size: const Size(800, 2400));
    expect(find.text('ACTIVITY IN PROGRESS'), findsOneWidget);
    expect(find.text('UNFINISHED WORKOUT'), findsNothing);
    expect(find.textContaining('Pick up where'), findsNothing);
    h.router.go('/train');
    await tester.pumpAndSettle();
    expect(
      find.text('Unfinished activity saved on this device'),
      findsOneWidget,
    );
    expect(find.textContaining('Unfinished workout'), findsNothing);
  });

  testWidgets('pause and resume update the time', (tester) async {
    h.startActivity(startedAgo: const Duration(minutes: 2));
    h.router.go('/train/workout');
    await h.show(tester);
    expect(_clock(tester, 'activity-moving-clock'), '00:02:00');

    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(find.text('Resume'), findsOneWidget);
    expect(find.textContaining('PAUSED'), findsOneWidget);
    h.now = h.now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_clock(tester, 'activity-moving-clock'), '00:02:00');
    expect(_clock(tester, 'activity-elapsed-clock'), '00:03:00');

    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    h.now = h.now.add(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 1));
    expect(_clock(tester, 'activity-moving-clock'), '00:02:20');
    expect(_clock(tester, 'activity-elapsed-clock'), '00:03:20');
  });

  testWidgets('finish saves distance and effort', (tester) async {
    final session = h.startActivity(startedAgo: const Duration(minutes: 30));
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '5,2');
    await tester.tap(find.text('7'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(h.engine.recoverActiveWorkout(), isNull);
    final loaded = _completed(h, session.uuid);
    expect(loaded.status, WorkoutStatus.completed);
    expect(loaded.activity!.distanceMeters, 5200);
    expect(loaded.activity!.distanceSource, DistanceSource.typed);
    expect(loaded.activity!.effort, 7);
    expect(loaded.activity!.movingSeconds, 1800);
    expect(find.text('Activity saved.'), findsOneWidget);
  });

  testWidgets('finish uses the time of the Finish tap, not of Save', (
    tester,
  ) async {
    final session = h.startActivity(startedAgo: const Duration(minutes: 30));
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    // The sheet stays open for ten more minutes.
    h.now = h.now.add(const Duration(minutes: 10));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final loaded = _completed(h, session.uuid);
    expect(loaded.completedAtUtc, DateTime.utc(2026, 11, 29, 10));
    expect(loaded.activity!.movingSeconds, 1800);
  });

  testWidgets('a paused activity counts its open pause up to the tap only', (
    tester,
  ) async {
    final session = h.startActivity(startedAgo: const Duration(minutes: 30));
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    h.now = h.now.add(const Duration(minutes: 5));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    h.now = h.now.add(const Duration(minutes: 10));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final loaded = _completed(h, session.uuid);
    expect(loaded.completedAtUtc, DateTime.utc(2026, 11, 29, 10, 5));
    expect(loaded.activity!.movingSeconds, 1800);
  });

  testWidgets('a bad distance shows an inline error and saves nothing', (
    tester,
  ) async {
    h.startActivity(startedAgo: const Duration(minutes: 30));
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '1001');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('0.01 to 1000 km'), findsOneWidget);
    expect(h.engine.recoverActiveWorkout(), isNotNull);
  });

  testWidgets('finishing without a distance or effort is allowed', (
    tester,
  ) async {
    final session = h.startActivity(startedAgo: const Duration(minutes: 10));
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final loaded = _completed(h, session.uuid);
    expect(loaded.activity!.distanceMeters, isNull);
    expect(loaded.activity!.effort, isNull);
  });

  testWidgets('sport finish has no distance field', (tester) async {
    h.startActivity(
      kind: ActivityKind.tennis,
      startedAgo: const Duration(minutes: 40),
    );
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
    expect(find.textContaining('Distance'), findsNothing);
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('discard asks first and keeps nothing', (tester) async {
    final session = h.startActivity(startedAgo: const Duration(minutes: 1));
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.byTooltip('Discard activity'));
    await tester.pumpAndSettle();
    expect(find.text('Discard activity?'), findsOneWidget);
    await tester.tap(find.text('Keep going'));
    await tester.pumpAndSettle();
    expect(h.engine.recoverActiveWorkout(), isNotNull);

    await tester.tap(find.byTooltip('Discard activity'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard activity'));
    await tester.pumpAndSettle();
    expect(h.engine.recoverActiveWorkout(), isNull);
    expect(_completedOrNull(h, session.uuid), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('body and finish sheet fit ${scale}x text, $brightness', (
        tester,
      ) async {
        h.startActivity(
          name: 'Evening run with the club on the river path',
          startedAgo: const Duration(hours: 12, minutes: 3),
        );
        h.router.go('/train/workout');
        await h.show(
          tester,
          textScale: scale,
          brightness: brightness,
          size: const Size(360, 780),
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(find.text('Finish'), 200);
        expect(find.text('Pause'), findsOneWidget);
        await tester.tap(find.text('Finish'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Save'),
          200,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('Save'), findsOneWidget);
      });
    }
  }

  testWidgets('the body is centred and readable on a tablet', (tester) async {
    h.startActivity(startedAgo: const Duration(minutes: 5));
    h.router.go('/train/workout');
    await h.show(tester, size: const Size(1100, 800));
    expect(tester.takeException(), isNull);
    final clock = tester.getRect(
      find.byKey(const Key('activity-moving-clock')),
    );
    // The 860 dp column is centred: the clock sits inside it, not at the
    // window's left edge.
    expect(clock.left, greaterThanOrEqualTo((1100 - 860) / 2));
    expect(
      tester.getRect(find.text('Finish')).right,
      lessThanOrEqualTo((1100 + 860) / 2),
    );
  });
}

WorkoutSessionRecord _completed(ActivityHarness h, String uuid) {
  final s = _completedOrNull(h, uuid);
  expect(s, isNotNull);
  return s!;
}

WorkoutSessionRecord? _completedOrNull(ActivityHarness h, String uuid) =>
    h.history().sessions.where((s) => s.uuid == uuid).firstOrNull;
