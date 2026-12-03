import 'package:beyondrep/core/design/card_title.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/features/progress/activity_route_map.dart';
import 'package:beyondrep/features/progress/activity_route_state.dart';
import 'package:beyondrep/features/progress/route_map_tiles.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:beyondrep/features/workouts/domain/route_splits.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../train/activity_test_support.dart';

const _uuid = '00000000-0000-4000-8000-0000000000b2';

const _splits3 = [
  RouteSplit(number: 1, distanceMeters: 1000, movingMs: 330000),
  RouteSplit(number: 2, distanceMeters: 1000, movingMs: 341000),
  RouteSplit(number: 3, distanceMeters: 500, movingMs: 170000),
];

ActivityRouteView _view(List<RouteSplit> splits) => ActivityRouteView(
  segments: [
    [
      const RouteFix(
        latitude: 51.5,
        longitude: 0,
        timeMs: 0,
        accuracyMeters: 5,
      ),
      const RouteFix(
        latitude: 51.501,
        longitude: 0.001,
        timeMs: 60000,
        accuracyMeters: 5,
      ),
    ],
  ],
  splits: splits,
);

void main() {
  final h = ActivityHarness();
  setUp(() {
    h.setUp(initialLocation: '/progress');
    h.now = DateTime.now().toUtc().subtract(const Duration(hours: 3));
  });
  tearDown(h.tearDown);

  /// An outdoor activity finished with [meters]; [gps] marks the distance
  /// as measured.
  void outdoor({
    ActivityKind kind = ActivityKind.run,
    int? meters = 2500,
    bool gps = true,
  }) {
    final started = h.startOutdoor(
      uuid: _uuid,
      kind: kind,
      startedAgo: const Duration(minutes: 30),
    );
    h.engine.finishActivity(
      _uuid,
      expectedRevision: started.revision,
      finishedAtUtc: h.now,
      distanceMeters: meters,
    );
    if (gps) {
      final box = h.store.box<WorkoutSessionEntity>();
      box.put(
        box.getAll().single..activityDistanceSource = DistanceSource.gps.wire,
      );
    }
  }

  Future<void> open(
    WidgetTester tester,
    ActivityRouteView? view, {
    ActivityKind kind = ActivityKind.run,
    Size size = const Size(800, 3000),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool realProvider = false,
  }) async {
    h.router.go('/progress/workouts/$_uuid');
    final List<Override> overrides = [
      routeMapTilesProvider.overrideWith((ref) => null),
      if (!realProvider)
        activityRouteProvider((sessionUuid: _uuid, kind: kind))
            .overrideWith((ref) => view),
    ];
    await h.show(
      tester,
      size: size,
      overrides: overrides,
      brightness: brightness,
      textScale: textScale,
    );
  }

  testWidgets(
    'an outdoor run with a route shows the map, the note and splits',
    (tester) async {
      outdoor();
      await open(tester, _view(_splits3));
      expect(find.byType(ActivityRouteMap), findsOneWidget);
      // The card opens the full map under the session's name.
      final title = tester
          .widget<ActivityRouteMap>(find.byType(ActivityRouteMap))
          .title;
      final name = h.store.box<WorkoutSessionEntity>().getAll().single.name;
      expect(name, isNotEmpty);
      expect(title, name);
      expect(find.widgetWithText(NsCardTitle, 'Route'), findsOneWidget);
      expect(find.byType(NsCardTitle), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(Card),
          matching: find.byType(ActivityRouteMap),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Your route is kept on your devices, not in BeyondRep backup.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(NsCardTitle, 'Splits'), findsOneWidget);
      expect(find.text('Km 1'), findsOneWidget);
      expect(find.text('Km 2'), findsOneWidget);
      expect(find.text('0.50 km'), findsOneWidget);
      // The pace is the value and /km its unit, in the distance colour.
      final pace = tester.widget<NsMetricValue>(
        find.byWidgetPredicate((w) => w is NsMetricValue && w.value == '5:30'),
      );
      expect(pace.unit, '/km');
      expect(pace.metric, NsMetric.distance);
      expect(find.text('Pace'), findsWidgets);
      expect(find.bySemanticsLabel('Km 2, 5:41 per km'), findsOneWidget);
    },
  );

  testWidgets('a ride shows splits as speed', (tester) async {
    outdoor(kind: ActivityKind.cycle, meters: 24000);
    await open(
      tester,
      _view(const [
        RouteSplit(number: 1, distanceMeters: 1000, movingMs: 150000),
        RouteSplit(number: 2, distanceMeters: 1000, movingMs: 144000),
      ]),
      kind: ActivityKind.cycle,
    );
    expect(
      find.byWidgetPredicate((w) => w is NsMetricValue && w.value == '24.0'),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate((w) => w is NsMetricValue && w.value == '25.0'),
      findsOneWidget,
    );
    expect(find.text('Speed'), findsWidgets);
  });

  testWidgets('a typed distance keeps the route and hides splits', (
    tester,
  ) async {
    outdoor(gps: false);
    await open(tester, _view(_splits3));
    expect(find.byType(ActivityRouteMap), findsOneWidget);
    expect(find.widgetWithText(NsCardTitle, 'Splits'), findsNothing);
    expect(find.text('Km 1'), findsNothing);
  });

  testWidgets('under 2 splits shows no splits section', (tester) async {
    outdoor();
    await open(tester, _view(const [_splits3Single]));
    expect(find.byType(ActivityRouteMap), findsOneWidget);
    expect(find.widgetWithText(NsCardTitle, 'Splits'), findsNothing);
  });

  testWidgets('a restored outdoor activity without a route says so', (
    tester,
  ) async {
    outdoor();
    await open(tester, null);
    expect(
      find.text(
        'No local route for this activity. A surviving paired device may restore it when route transfer is enabled.',
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.textContaining('No local route for this activity'),
          matching: find.byType(Card),
        ),
        matching: find.widgetWithText(NsCardTitle, 'Route'),
      ),
      findsOneWidget,
    );
    expect(find.byType(ActivityRouteMap), findsNothing);
    expect(find.widgetWithText(NsCardTitle, 'Splits'), findsNothing);
  });

  testWidgets('a typed distance without a route says nothing about it', (
    tester,
  ) async {
    outdoor(gps: false);
    await open(tester, null);
    expect(find.textContaining('No route'), findsNothing);
    expect(find.byType(ActivityRouteMap), findsNothing);
  });

  testWidgets('a restored outdoor football shows no route section', (
    tester,
  ) async {
    outdoor(kind: ActivityKind.football, meters: null, gps: false);
    await open(tester, null, kind: ActivityKind.football, realProvider: true);
    expect(tester.takeException(), isNull);
    expect(find.widgetWithText(NsCardTitle, 'Route'), findsNothing);
    expect(find.textContaining('No route'), findsNothing);
    expect(find.byType(ActivityRouteMap), findsNothing);
  });

  testWidgets('a split without moving time is read as no pace', (tester) async {
    outdoor();
    final handle = tester.ensureSemantics();
    await open(
      tester,
      _view(const [
        RouteSplit(number: 1, distanceMeters: 1000, movingMs: 330000),
        RouteSplit(number: 2, distanceMeters: 1000, movingMs: 0),
      ]),
    );
    expect(find.bySemanticsLabel('Km 2, no pace'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a 999.6 m tail never reads as 1.00 km', (tester) async {
    outdoor();
    await open(
      tester,
      _view(const [
        RouteSplit(number: 1, distanceMeters: 1000, movingMs: 330000),
        RouteSplit(number: 2, distanceMeters: 999.6, movingMs: 330000),
      ]),
    );
    expect(find.text('0.99 km'), findsOneWidget);
    expect(find.text('1.00 km'), findsNothing);
  });

  testWidgets('an indoor activity shows no route section', (tester) async {
    h.finishedActivity(uuid: _uuid, meters: 5000);
    await open(tester, _view(_splits3));
    expect(find.widgetWithText(NsCardTitle, 'Route'), findsNothing);
    expect(find.byType(ActivityRouteMap), findsNothing);
    expect(find.textContaining('No route'), findsNothing);
  });

  testWidgets('large text and dark mode render without overflow', (
    tester,
  ) async {
    outdoor();
    await open(
      tester,
      _view(_splits3),
      size: const Size(320, 3000),
      brightness: Brightness.dark,
      textScale: 2,
    );
    expect(find.text('Km 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the wide layout uses the taller map', (tester) async {
    outdoor();
    await open(tester, _view(_splits3), size: const Size(1024, 3000));
    expect(tester.getSize(find.byType(ActivityRouteMap)).height, 320);
  });

  testWidgets('the narrow layout uses the 220 dp map', (tester) async {
    outdoor();
    await open(tester, _view(_splits3));
    expect(tester.getSize(find.byType(ActivityRouteMap)).height, 220);
  });
}

const _splits3Single = RouteSplit(
  number: 1,
  distanceMeters: 400,
  movingMs: 120000,
);
