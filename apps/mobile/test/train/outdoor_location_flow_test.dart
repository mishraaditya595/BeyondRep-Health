import 'package:beyondrep/features/workouts/data/location_feed.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'activity_test_support.dart';

class _FakeAccess implements LocationAccess {
  _FakeAccess(this.state, {this.afterRequest});
  LocationAccessState state;
  final LocationAccessState? afterRequest;
  int requests = 0;
  int checks = 0;
  int settingsOpened = 0;

  @override
  Future<LocationAccessState> check() async {
    checks++;
    return state;
  }

  @override
  Future<LocationAccessState> request() async {
    requests++;
    return state = afterRequest ?? state;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}

class _FakeNotifications implements NotificationPermission {
  int asked = 0;
  @override
  Future<void> requestIfNeeded() async => asked++;
}

void main() {
  final h = ActivityHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  late _FakeNotifications notes;

  Future<void> open(
    WidgetTester tester,
    _FakeAccess access, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    notes = _FakeNotifications();
    await h.show(
      tester,
      brightness: brightness,
      textScale: textScale,
      size: const Size(800, 2400),
      overrides: [
        locationAccessProvider.overrideWithValue(access),
        notificationPermissionProvider.overrideWithValue(notes),
      ],
    );
    await tester.tap(find.text('Start activity'));
    await tester.pumpAndSettle();
  }

  Future<void> startRun(WidgetTester tester) async {
    await tester.tap(find.text('Run'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
  }

  testWidgets('granted starts an outdoor run with no sheet', (tester) async {
    final access = _FakeAccess(LocationAccessState.granted);
    await open(tester, access);
    await startRun(tester);
    final session = h.engine.recoverActiveWorkout()!;
    expect(session.activity!.kind, ActivityKind.run);
    expect(session.activity!.indoor, isFalse);
    expect(access.requests, 0);
    expect(notes.asked, 1);
    expect(find.text('Track your route with GPS'), findsNothing);
  });

  testWidgets('first outdoor start explains first, then asks', (tester) async {
    final access = _FakeAccess(
      LocationAccessState.denied,
      afterRequest: LocationAccessState.granted,
    );
    await open(tester, access);
    await startRun(tester);
    expect(find.text('Track your route with GPS'), findsOneWidget);
    expect(
      find.text(
        'BeyondRep uses your location only while an outdoor activity is '
        'recording, to measure distance and pace. Your route stays on this '
        'phone. It is never uploaded or shared.',
      ),
      findsOneWidget,
    );
    expect(access.requests, 0);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(access.requests, 1);
    expect(notes.asked, 1);
    expect(h.engine.recoverActiveWorkout()!.activity!.indoor, isFalse);
  });

  testWidgets('denied offers to record indoors and starts indoors', (
    tester,
  ) async {
    final access = _FakeAccess(
      LocationAccessState.denied,
      afterRequest: LocationAccessState.denied,
    );
    await open(tester, access);
    await startRun(tester);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Location is off for BeyondRep'), findsOneWidget);
    expect(
      find.text(
        'Without location this activity is recorded indoors: time only, and '
        'you can type the distance at the end.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Record indoors'));
    await tester.pumpAndSettle();
    expect(h.engine.recoverActiveWorkout()!.activity!.indoor, isTrue);
    expect(notes.asked, 0);
  });

  testWidgets('record indoors instead on the explanation starts indoors', (
    tester,
  ) async {
    final access = _FakeAccess(LocationAccessState.denied);
    await open(tester, access);
    await startRun(tester);
    await tester.tap(find.text('Record indoors instead'));
    await tester.pumpAndSettle();
    expect(access.requests, 0);
    expect(h.engine.recoverActiveWorkout()!.activity!.indoor, isTrue);
  });

  testWidgets(
    'permanently denied skips the explanation and can open settings',
    (tester) async {
      final access = _FakeAccess(LocationAccessState.deniedForever);
      await open(tester, access);
      await startRun(tester);
      expect(find.text('Location is off for BeyondRep'), findsOneWidget);
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(access.settingsOpened, 1);
      expect(h.engine.recoverActiveWorkout(), isNull);
    },
  );

  testWidgets('approximate location offers settings or indoors', (
    tester,
  ) async {
    final access = _FakeAccess(LocationAccessState.approximateOnly);
    await open(tester, access);
    await startRun(tester);
    expect(find.text('Precise location is off'), findsOneWidget);
    expect(
      find.text(
        'Distance needs precise location. Turn on Precise Location for '
        'BeyondRep in Settings, or record indoors.',
      ),
      findsOneWidget,
    );
    expect(find.text('Open settings'), findsOneWidget);
    await tester.tap(find.text('Record indoors'));
    await tester.pumpAndSettle();
    expect(h.engine.recoverActiveWorkout()!.activity!.indoor, isTrue);
  });

  testWidgets('location services off offers settings or indoors', (
    tester,
  ) async {
    final access = _FakeAccess(LocationAccessState.serviceOff);
    await open(tester, access);
    await startRun(tester);
    expect(find.text('Location services are off'), findsOneWidget);
    expect(
      find.text(
        'Turn on Location Services to track distance, or record indoors.',
      ),
      findsOneWidget,
    );
    expect(find.text('Open settings'), findsOneWidget);
    expect(find.text('Record indoors'), findsOneWidget);
  });

  testWidgets('dismissing the sheet starts nothing', (tester) async {
    final access = _FakeAccess(LocationAccessState.serviceOff);
    await open(tester, access);
    await startRun(tester);
    await tester.tapAt(const Offset(400, 20));
    await tester.pumpAndSettle();
    expect(find.text('Location services are off'), findsNothing);
    expect(h.engine.recoverActiveWorkout(), isNull);
  });

  testWidgets('indoor chip starts an indoor walk without asking', (
    tester,
  ) async {
    final access = _FakeAccess(LocationAccessState.denied);
    await open(tester, access);
    await tester.tap(find.text('Walk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Indoor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(access.requests, 0);
    expect(access.checks, 0);
    expect(find.text('Track your route with GPS'), findsNothing);
    final session = h.engine.recoverActiveWorkout()!;
    expect(session.activity!.kind, ActivityKind.walk);
    expect(session.activity!.indoor, isTrue);
  });

  testWidgets('hike is outdoor only and swim never asks for location', (
    tester,
  ) async {
    final access = _FakeAccess(LocationAccessState.granted);
    await open(tester, access);
    expect(find.text('Hike'), findsOneWidget);
    await tester.tap(find.text('Swim'));
    await tester.pumpAndSettle();
    expect(h.engine.recoverActiveWorkout()!.activity!.kind, ActivityKind.swim);
    expect(access.requests, 0);
    expect(access.checks, 0);
    expect(notes.asked, 0);
  });

  testWidgets('hike starts outdoors', (tester) async {
    final access = _FakeAccess(LocationAccessState.granted);
    await open(tester, access);
    await tester.tap(find.text('Hike'));
    await tester.pumpAndSettle();
    final session = h.engine.recoverActiveWorkout()!;
    expect(session.activity!.kind, ActivityKind.hike);
    expect(session.activity!.indoor, isFalse);
  });

  testWidgets('type sheet works at 200% text and in dark mode', (tester) async {
    final access = _FakeAccess(LocationAccessState.granted);
    await open(tester, access, brightness: Brightness.dark, textScale: 2);
    await tester.tap(find.text('Cycle'));
    await tester.pumpAndSettle();
    expect(find.text('Outdoor'), findsOneWidget);
    expect(find.text('Indoor'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('a sport never checks location', (tester) async {
    final access = _FakeAccess(LocationAccessState.granted);
    await open(tester, access);
    await tester.tap(find.text('Sport'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tennis'));
    await tester.pumpAndSettle();
    expect(access.checks, 0);
    expect(access.requests, 0);
    expect(h.engine.recoverActiveWorkout()!.activity!.indoor, isTrue);
  });

  testWidgets('dismissing the explanation starts nothing and never asks', (
    tester,
  ) async {
    final access = _FakeAccess(LocationAccessState.denied);
    await open(tester, access);
    await startRun(tester);
    expect(find.text('Track your route with GPS'), findsOneWidget);
    await tester.tapAt(const Offset(400, 20));
    await tester.pumpAndSettle();
    expect(find.text('Track your route with GPS'), findsNothing);
    expect(access.requests, 0);
    expect(h.engine.recoverActiveWorkout(), isNull);
  });

  testWidgets('a double tap on Continue asks once and keeps Train', (
    tester,
  ) async {
    final access = _FakeAccess(
      LocationAccessState.denied,
      afterRequest: LocationAccessState.granted,
    );
    await open(tester, access);
    await startRun(tester);
    final continueButton = find.text('Continue');
    await tester.tap(continueButton);
    await tester.tap(continueButton, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(access.requests, 1);
    expect(h.engine.recoverActiveWorkout()!.activity!.indoor, isFalse);
  });

  testWidgets('a double tap on Record indoors keeps the page underneath', (
    tester,
  ) async {
    final access = _FakeAccess(LocationAccessState.deniedForever);
    await open(tester, access);
    await startRun(tester);
    final button = find.text('Record indoors');
    await tester.tap(button);
    await tester.tap(button, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(h.engine.recoverActiveWorkout()!.activity!.indoor, isTrue);
  });

  testWidgets('a denied hike records an indoor walk named Hike', (
    tester,
  ) async {
    final access = _FakeAccess(LocationAccessState.deniedForever);
    await open(tester, access);
    await tester.tap(find.text('Hike'));
    await tester.pumpAndSettle();
    expect(find.text('Location is off for BeyondRep'), findsOneWidget);
    await tester.tap(find.text('Record indoors'));
    await tester.pumpAndSettle();
    final session = h.engine.recoverActiveWorkout()!;
    expect(session.activity!.kind, ActivityKind.walk);
    expect(session.activity!.indoor, isTrue);
    expect(session.name, 'Hike');
  });
  testWidgets('a double tap on Open settings opens once and keeps Train', (
    tester,
  ) async {
    final access = _FakeAccess(LocationAccessState.deniedForever);
    await open(tester, access);
    await startRun(tester);
    final button = find.text('Open settings');
    await tester.tap(button);
    await tester.tap(button, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(access.settingsOpened, 1);
    expect(find.text('Start activity'), findsOneWidget);
  });
}
