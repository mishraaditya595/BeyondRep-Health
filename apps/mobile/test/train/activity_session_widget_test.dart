import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/features/train/outdoor_route_recorder.dart';
import 'package:beyondrep/features/workouts/data/activity_route_store.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'activity_test_support.dart';

/// Opens the workout options menu in the top bar and taps [label].
Future<void> _menu(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const Key('logger-more')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
}

/// The text of the [Text] inside the metric value keyed [key].
Text _clockText(WidgetTester tester, String key) => tester.widget<Text>(
  find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)),
);

String _clock(WidgetTester tester, String key) =>
    _clockText(tester, key).textSpan!.toPlainText();

/// The value span (first child) of a metric value text.
TextSpan _valueSpan(Text text) =>
    (text.textSpan! as TextSpan).children!.first as TextSpan;

/// A metric value drawn as [value] then [unit] (thin space between).
Finder _metric(String value, [String? unit]) => find.byWidgetPredicate(
  (w) =>
      w is Text &&
      w.textSpan != null &&
      w.textSpan!.toPlainText() == (unit == null ? value : '$value\u2009$unit'),
);

Color _metricColor(WidgetTester tester, NsMetric metric) =>
    Theme.of(tester.element(find.byType(Scaffold).first)).metricColor(metric);

Color _muted(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).first)).mutedColor;

void main() {
  final h = ActivityHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  testWidgets('resume opens the activity body from the Train banner', (
    tester,
  ) async {
    h.startActivity(startedAgo: const Duration(minutes: 3));
    await h.show(tester, size: const Size(800, 2400));
    expect(find.byTooltip('Resume Indoor run'), findsOneWidget);
    await tester.tap(find.byTooltip('Resume Indoor run'));
    await tester.pumpAndSettle();
    expect(find.text('Moving time'), findsOneWidget);
    expect(find.text('Add exercise'), findsNothing);
    expect(_clock(tester, 'activity-moving-clock'), '3:00');
    // The clock keeps ticking from the stored start time.
    h.now = h.now.add(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(_clock(tester, 'activity-moving-clock'), '3:05');
  });

  testWidgets('resume opens the activity body from Today', (tester) async {
    h.startActivity(startedAgo: const Duration(minutes: 3));
    h.router.go('/today');
    await h.show(tester, size: const Size(800, 2400));
    await tester.tap(find.byTooltip('Resume Indoor run'));
    await tester.pumpAndSettle();
    expect(find.text('Moving time'), findsOneWidget);
    expect(find.byKey(const Key('logger-finish')), findsOneWidget);
    expect(find.text('Add exercise'), findsNothing);
  });

  testWidgets('Today and the Train banner use activity wording', (
    tester,
  ) async {
    h.startActivity(startedAgo: const Duration(minutes: 3));
    h.router.go('/today');
    await h.show(tester, size: const Size(800, 2400));
    expect(find.text('ACTIVITY IN PROGRESS'), findsNothing);
    expect(find.text('UNFINISHED WORKOUT'), findsNothing);
    expect(find.textContaining('Pick up where'), findsNothing);
    h.router.go('/train');
    await tester.pumpAndSettle();
    expect(find.text('Unfinished'), findsOneWidget);
    expect(
      find.text('Saved on this device. Time keeps counting.'),
      findsOneWidget,
    );
    expect(find.textContaining('Unfinished workout'), findsNothing);
  });

  testWidgets('moving time and distance are large in their colours', (
    tester,
  ) async {
    h.startOutdoor(startedAgo: const Duration(minutes: 10));
    final recorder = FakeOutdoorRecorder(outdoorLive(distanceMeters: 5200));
    h.router.go('/train/workout');
    await h.show(tester, overrides: [recorder.asOverride]);
    final time = _valueSpan(_clockText(tester, 'activity-moving-clock'));
    expect(time.style!.fontSize, 34);
    expect(time.style!.color, _metricColor(tester, NsMetric.time));
    final elapsed = _valueSpan(_clockText(tester, 'activity-elapsed-clock'));
    expect(elapsed.style!.fontSize, 24);
    expect(elapsed.style!.color, _metricColor(tester, NsMetric.time));
    final distance = tester.widget<Text>(_metric('5.20', 'km'));
    expect(_valueSpan(distance).style!.fontSize, 34);
    expect(
      _valueSpan(distance).style!.color,
      _metricColor(tester, NsMetric.distance),
    );
  });

  testWidgets('moving time reads as one phrase with its label', (tester) async {
    h.startActivity(startedAgo: const Duration(minutes: 3));
    h.router.go('/train/workout');
    final handle = tester.ensureSemantics();
    await h.show(tester);
    expect(
      find.bySemanticsLabel(RegExp(r'^Moving time\s+\d+:\d\d$')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Elapsed\s+\d+:\d\d$')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('pause and resume update the time', (tester) async {
    h.startActivity(startedAgo: const Duration(minutes: 2));
    h.router.go('/train/workout');
    await h.show(tester);
    expect(_clock(tester, 'activity-moving-clock'), '2:00');

    await _menu(tester, 'Pause');
    await tester.pumpAndSettle();
    expect(find.text('Paused'), findsOneWidget);
    await tester.tap(find.byKey(const Key('logger-more')));
    await tester.pumpAndSettle();
    expect(find.text('Resume'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    h.now = h.now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_clock(tester, 'activity-moving-clock'), '2:00');
    expect(_clock(tester, 'activity-elapsed-clock'), '3:00');

    await _menu(tester, 'Resume');
    await tester.pumpAndSettle();
    h.now = h.now.add(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 1));
    expect(_clock(tester, 'activity-moving-clock'), '2:20');
    expect(_clock(tester, 'activity-elapsed-clock'), '3:20');
  });

  testWidgets('finish saves distance and effort', (tester) async {
    final session = h.startActivity(startedAgo: const Duration(minutes: 30));
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '5,2');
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

  testWidgets('the effort chips are one labelled group', (tester) async {
    h.startActivity(startedAgo: const Duration(minutes: 30));
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    final group = find.byWidgetPredicate(
      (w) =>
          w is Semantics && w.properties.label == 'How hard was it? (optional)',
    );
    expect(
      find.descendant(of: group, matching: find.byType(NsChip)),
      findsNWidgets(10),
    );
  });

  testWidgets('finish saves a note and never a feel', (tester) async {
    final session = h.startActivity(startedAgo: const Duration(minutes: 30));
    h.router.go('/train/workout');
    await h.show(tester);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.text('Note'), findsWidgets);
    expect(find.text('How did it feel?'), findsNothing);
    await tester.enterText(find.byType(EditableText).last, ' Easy loop ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final loaded = _completed(h, session.uuid);
    expect(loaded.status, WorkoutStatus.completed);
    expect(loaded.note, 'Easy loop');
    expect(loaded.feel, isNull);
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
    await _menu(tester, 'Pause');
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
    await tester.enterText(find.byType(EditableText).first, '1001');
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
    expect(find.byType(EditableText), findsOneWidget);
    expect(find.textContaining('Distance'), findsNothing);
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('discard asks first and keeps nothing', (tester) async {
    final session = h.startActivity(startedAgo: const Duration(minutes: 1));
    h.router.go('/train/workout');
    await h.show(tester);
    await _menu(tester, 'Discard activity');
    await tester.pumpAndSettle();
    expect(find.text('Discard activity?'), findsOneWidget);
    await tester.tap(find.text('Keep going'));
    await tester.pumpAndSettle();
    expect(h.engine.recoverActiveWorkout(), isNotNull);

    await _menu(tester, 'Discard activity');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard activity').last);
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
        await tester.tap(find.byKey(const Key('logger-more')));
        await tester.pumpAndSettle();
        expect(find.text('Pause'), findsOneWidget);
        expect(find.text('Discard activity'), findsOneWidget);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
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
    // Finish is in the full-width top bar, inside the window, and tappable.
    final finish = tester.getRect(find.byKey(const Key('logger-finish')));
    final bar = tester.getRect(find.byType(AppBar));
    expect(bar.contains(finish.topLeft), isTrue);
    expect(bar.contains(finish.bottomRight), isTrue);
    expect(
      const Rect.fromLTWH(0, 0, 1100, 800).contains(finish.center),
      isTrue,
    );
    expect(finish.right, lessThanOrEqualTo(1100));
    await tester.tap(find.byKey(const Key('logger-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
  });

  group('outdoor', () {
    Future<FakeOutdoorRecorder> showOutdoor(
      WidgetTester tester,
      OutdoorLiveState? live, {
      Duration startedAgo = const Duration(minutes: 10),
      ActivityKind kind = ActivityKind.run,
      Size? size,
      double textScale = 1,
      Brightness brightness = Brightness.light,
      String? name,
    }) async {
      h.startOutdoor(kind: kind, startedAgo: startedAgo, name: name);
      final recorder = FakeOutdoorRecorder(live);
      h.router.go('/train/workout');
      await h.show(
        tester,
        overrides: [recorder.asOverride],
        size: size,
        textScale: textScale,
        brightness: brightness,
      );
      return recorder;
    }

    /// Writes the route header the engine reads the GPS distance from.
    void recordedMeters(double meters) {
      final written = ObjectBoxActivityRouteStore(h.store).appendCheckpoint(
        '00000000-0000-4000-8000-0000000000a2',
        points: const [],
        snapshot: RouteTrackerSnapshot(distanceMeters: meters, autoPausedMs: 0),
      );
      expect(written, isTrue);
    }

    testWidgets(
      'outdoor screen shows distance, pace and GPS state from the recorder',
      (tester) async {
        final recorder = await showOutdoor(
          tester,
          outdoorLive(distanceMeters: 2410, currentSpeedMps: 1000 / 312),
        );
        expect(find.text('Recording your route'), findsOneWidget);
        expect(find.text('Distance'), findsOneWidget);
        expect(_metric('2.41', 'km'), findsOneWidget);
        expect(find.text('Pace'), findsOneWidget);
        expect(_metric('5:12', '/km'), findsOneWidget);
        expect(find.text('Average pace'), findsOneWidget);
        // 2.41 km in 10 minutes of moving time.
        expect(_metric('4:09', '/km'), findsOneWidget);
        expect(find.text('GPS good'), findsOneWidget);

        for (final (live, text) in [
          (outdoorLive(signal: GpsSignal.weak), 'Weak GPS signal'),
          (
            outdoorLive(signal: GpsSignal.unavailable),
            'GPS unavailable. Time is still recording.',
          ),
          (
            outdoorLive(signal: GpsSignal.waiting),
            'Waiting for GPS. You can start moving.',
          ),
          (outdoorLive(autoPaused: true), 'Auto-paused'),
        ]) {
          recorder.emit(live);
          await tester.pump();
          expect(find.text(text), findsOneWidget);
        }

        await _menu(tester, 'Pause');
        await tester.pumpAndSettle();
        expect(find.text('Paused'), findsOneWidget);
        expect(find.text('Auto-paused'), findsNothing);
      },
    );

    testWidgets('cycle shows speed', (tester) async {
      await showOutdoor(
        tester,
        outdoorLive(distanceMeters: 4000, currentSpeedMps: 18.4 / 3.6),
        kind: ActivityKind.cycle,
      );
      expect(find.text('Speed'), findsOneWidget);
      expect(_metric('18.4', 'km/h'), findsOneWidget);
      final speed = tester.widget<Text>(_metric('18.4', 'km/h'));
      expect(
        _valueSpan(speed).style!.color,
        _metricColor(tester, NsMetric.distance),
      );
      expect(find.text('Average speed'), findsOneWidget);
      expect(_metric('24.0', 'km/h'), findsOneWidget);
    });

    testWidgets('moving clock subtracts auto-pause time', (tester) async {
      final recorder = await showOutdoor(
        tester,
        outdoorLive(distanceMeters: 1200, autoPausedMs: 90000),
      );
      expect(_clock(tester, 'activity-moving-clock'), '8:30');
      expect(_clock(tester, 'activity-elapsed-clock'), '10:00');
      recorder.emit(outdoorLive(autoPausedMs: 11 * 60 * 1000));
      await tester.pump();
      expect(_clock(tester, 'activity-moving-clock'), '0:00');
    });

    testWidgets('distance shows a dash before the first fix, never 0.00 km', (
      tester,
    ) async {
      final recorder = await showOutdoor(
        tester,
        outdoorLive(signal: GpsSignal.waiting),
      );
      expect(find.text('Distance'), findsOneWidget);
      expect(find.text('0.00 km'), findsNothing);
      expect(find.textContaining('0.00'), findsNothing);
      // Distance, pace and average pace are all missing: muted, no unit.
      expect(_metric('—'), findsNWidgets(3));
      for (final dash in tester.widgetList<Text>(_metric('—'))) {
        expect(_valueSpan(dash).style!.color, _muted(tester));
      }
      expect(find.textContaining('km'), findsNothing);
      recorder.emit(null);
      await tester.pump();
      expect(find.textContaining('0.00'), findsNothing);
      expect(_metric('—'), findsNWidgets(3));
    });

    testWidgets('finish holds the recorder and cancelling releases it', (
      tester,
    ) async {
      final recorder = await showOutdoor(
        tester,
        outdoorLive(distanceMeters: 2410),
      );
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      expect(recorder.holds, [h.now]);
      expect(recorder.releases, 0);
      expect(find.text('GPS distance'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: _metric('2.41', 'km'),
        ),
        findsOneWidget,
      );
      expect(find.text('Type the distance instead'), findsOneWidget);

      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.text('Save activity'), findsNothing);
      expect(recorder.releases, 1);
      expect(h.engine.recoverActiveWorkout(), isNotNull);
    });

    testWidgets('the sheet says when there is no GPS distance', (tester) async {
      await showOutdoor(tester, outdoorLive(signal: GpsSignal.unavailable));
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      expect(find.text('No GPS distance'), findsOneWidget);
      expect(find.text('GPS distance'), findsNothing);
    });

    testWidgets('the sheet reads the GPS distance as one phrase', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await showOutdoor(tester, outdoorLive(distanceMeters: 5200));
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(RegExp(r'^GPS distance\s+5\.20\s*km$')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('a GPS distance under 1 m reads as no GPS distance', (
      tester,
    ) async {
      await showOutdoor(tester, outdoorLive(distanceMeters: 0));
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      expect(find.text('No GPS distance'), findsOneWidget);
      expect(find.text('GPS distance'), findsNothing);
    });

    testWidgets('the sheet caps the GPS distance like the engine', (
      tester,
    ) async {
      await showOutdoor(tester, outdoorLive(distanceMeters: 1200000));
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      expect(_metric('1000.00', 'km'), findsOneWidget);
    });

    testWidgets('a hold that throws releases and opens no sheet', (
      tester,
    ) async {
      final recorder = FakeOutdoorRecorder(outdoorLive(distanceMeters: 2410))
        ..holdError = StateError('disk full');
      h.startOutdoor(startedAgo: const Duration(minutes: 10));
      h.router.go('/train/workout');
      await h.show(tester, overrides: [recorder.asOverride]);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(recorder.holds, hasLength(1));
      expect(recorder.releases, 1);
      expect(find.text('Save activity'), findsNothing);
      expect(h.engine.recoverActiveWorkout(), isNotNull);
    });

    testWidgets('finish without typing saves the GPS distance', (tester) async {
      final recorder = await showOutdoor(
        tester,
        outdoorLive(distanceMeters: 2410),
      );
      recordedMeters(2410.4);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final loaded = _completed(h, '00000000-0000-4000-8000-0000000000a2');
      expect(loaded.activity!.distanceMeters, 2410);
      expect(loaded.activity!.distanceSource, DistanceSource.gps);
      expect(loaded.activity!.movingSeconds, 600);
      expect(recorder.releases, 0);
      expect(find.text('Activity saved.'), findsOneWidget);
    });

    testWidgets('typed distance replaces the GPS distance', (tester) async {
      await showOutdoor(tester, outdoorLive(distanceMeters: 2410));
      recordedMeters(2410);
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, '3,1');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final loaded = _completed(h, '00000000-0000-4000-8000-0000000000a2');
      expect(loaded.activity!.distanceMeters, 3100);
      expect(loaded.activity!.distanceSource, DistanceSource.typed);
    });

    testWidgets('a bad typed distance keeps the sheet open', (tester) async {
      final recorder = await showOutdoor(
        tester,
        outdoorLive(distanceMeters: 2410),
      );
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, '1001');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('0.01 to 1000 km'), findsOneWidget);
      expect(recorder.releases, 0);
      expect(h.engine.recoverActiveWorkout(), isNotNull);
    });

    testWidgets('a failed finish releases the recorder', (tester) async {
      final recorder = await showOutdoor(
        tester,
        outdoorLive(distanceMeters: 2410),
      );
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      // Changed elsewhere while the sheet is open: the save conflicts.
      final stored = h.engine.recoverActiveWorkout()!;
      h.engine.pauseWorkout(stored.uuid, expectedRevision: stored.revision);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('changed elsewhere'), findsOneWidget);
      expect(recorder.holds, hasLength(1));
      expect(recorder.releases, 1);
      expect(h.engine.recoverActiveWorkout(), isNotNull);
    });

    testWidgets('outdoor screen at 200% text, dark mode and 860 dp width', (
      tester,
    ) async {
      await showOutdoor(
        tester,
        outdoorLive(
          signal: GpsSignal.unavailable,
          distanceMeters: 12345,
          currentSpeedMps: 3,
        ),
        name: 'Evening run with the club on the river path',
        startedAgo: const Duration(hours: 12, minutes: 3),
        size: const Size(860, 900),
        textScale: 2,
        brightness: Brightness.dark,
      );
      expect(tester.takeException(), isNull);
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
      expect(find.text('GPS distance'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: _metric('12.35', 'km'),
        ),
        findsOneWidget,
      );
    });

    for (final brightness in Brightness.values) {
      testWidgets('outdoor screen at 320x640 and 2x text, ${brightness.name}', (
        tester,
      ) async {
        await showOutdoor(
          tester,
          outdoorLive(distanceMeters: 12345, currentSpeedMps: 3),
          name: 'Evening run with the club on the river path',
          startedAgo: const Duration(hours: 12, minutes: 3),
          size: const Size(320, 640),
          textScale: 2,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Finish'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.drag(
          find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              )
              .first,
          const Offset(0, -600),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('indoor screen is unchanged', (tester) async {
    h.startActivity(startedAgo: const Duration(minutes: 10));
    h.router.go('/train/workout');
    await h.show(tester);
    expect(find.textContaining('RECORDING'), findsNothing);
    expect(find.text('Recording your route'), findsNothing);
    expect(find.text('Distance'), findsNothing);
    expect(find.textContaining('GPS'), findsNothing);
    expect(_clock(tester, 'activity-moving-clock'), '10:00');
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.text('Distance (km, optional)'), findsOneWidget);
    expect(find.textContaining('GPS'), findsNothing);
    expect(find.text('Type the distance instead'), findsNothing);
  });
}

WorkoutSessionRecord _completed(ActivityHarness h, String uuid) {
  final s = _completedOrNull(h, uuid);
  expect(s, isNotNull);
  return s!;
}

WorkoutSessionRecord? _completedOrNull(ActivityHarness h, String uuid) =>
    h.history().sessions.where((s) => s.uuid == uuid).firstOrNull;
