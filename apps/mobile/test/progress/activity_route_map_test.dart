import 'package:beyondrep/features/progress/activity_route_map.dart';
import 'package:beyondrep/features/progress/route_map_tiles.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

RouteMapTiles _tiles() => RouteMapTiles(
  tileJsonUrl: 'https://tiles.example.test/planet',
  glyphsUrl: 'https://tiles.example.test/fonts/{fontstack}/{range}.pbf',
  attribution: '© OpenStreetMap',
  attributionUrl: Uri.parse('https://www.openstreetmap.org/copyright'),
);

RouteFix _fix(double dLat, double dLon, int t) => RouteFix(
  latitude: 51.5 + dLat,
  longitude: dLon,
  timeMs: t,
  accuracyMeters: 5,
);

final _segments = [
  [_fix(0, 0, 0), _fix(0.001, 0.001, 1000), _fix(0.002, 0.001, 2000)],
  [_fix(0.003, 0.002, 9000), _fix(0.004, 0.003, 10000)],
];

Widget _app(
  RouteMapTiles? tiles, {
  RouteLinkOpener? openLink,
  ThemeData? theme,
  List<List<RouteFix>>? segments,
  double width = 360,
  double textScale = 1,
}) {
  return ProviderScope(
    overrides: [routeMapTilesProvider.overrideWithValue(tiles)],
    child: MaterialApp(
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: ActivityRouteMap(
              segments: segments ?? _segments,
              openLink: openLink ?? (_) async => true,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('draws one polyline per segment and both markers', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_tiles()));
    final lines = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(lines.polylines, hasLength(2));
    expect(lines.polylines.every((p) => p.strokeWidth == 4), isTrue);
    final markers = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(markers.markers, hasLength(2));
    expect(markers.markers.first.point, const LatLng(51.5, 0));
    expect(markers.markers.last.point, LatLng(51.5 + 0.004, 0.003));
  });

  testWidgets('shows the attribution and opens the copyright page', (
    tester,
  ) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      _app(
        _tiles(),
        openLink: (uri) async {
          opened.add(uri);
          return true;
        },
      ),
    );
    await tester.tap(find.text('© OpenStreetMap'));
    await tester.pump();
    expect(opened, [Uri.parse('https://www.openstreetmap.org/copyright')]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a link that cannot open shows a message', (tester) async {
    await tester.pumpWidget(_app(_tiles(), openLink: (_) async => false));
    await tester.tap(find.text('© OpenStreetMap'));
    await tester.pump();
    expect(find.text('Could not open the map credits page.'), findsOneWidget);
  });

  testWidgets('a throwing opener shows a message', (tester) async {
    await tester.pumpWidget(
      _app(_tiles(), openLink: (_) async => throw StateError('x')),
    );
    await tester.tap(find.text('© OpenStreetMap'));
    await tester.pump();
    expect(find.text('Could not open the map credits page.'), findsOneWidget);
  });

  testWidgets('without tiles the route still renders, with no attribution', (
    tester,
  ) async {
    await tester.pumpWidget(_app(null));
    expect(find.byType(TileLayer), findsNothing);
    expect(find.text('© OpenStreetMap'), findsNothing);
    expect(
      tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
      hasLength(2),
    );
    expect(find.byType(MarkerLayer), findsOneWidget);
  });

  testWidgets('the map takes no gestures', (tester) async {
    await tester.pumpWidget(_app(_tiles()));
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.interactionOptions.flags, InteractiveFlag.none);
  });

  testWidgets('tabbing never focuses a node inside the map', (tester) async {
    await tester.pumpWidget(_app(_tiles()));
    final options = tester.widget<FlutterMap>(find.byType(FlutterMap)).options;
    expect(
      options.interactionOptions.keyboardOptions.enableArrowKeysPanning,
      isFalse,
    );
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focus = FocusManager.instance.primaryFocus?.context;
      expect(focus?.findAncestorWidgetOfExactType<FlutterMap>(), isNull);
      expect(
        focus != null &&
            find
                .descendant(
                  of: find.byType(FlutterMap),
                  matching: find.byWidgetPredicate((w) => w is Focus),
                )
                .evaluate()
                .any((e) => e == focus),
        isFalse,
      );
    }
  });

  testWidgets('the attribution wraps inside a narrow map at 200% text', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_tiles(), width: 320, textScale: 2));
    expect(tester.takeException(), isNull);
    final map = tester.getRect(find.byType(ActivityRouteMap));
    final text = tester.getRect(find.text('© OpenStreetMap'));
    expect(text.left, greaterThanOrEqualTo(map.left));
    expect(text.right, lessThanOrEqualTo(map.right));
    expect(text.bottom, lessThanOrEqualTo(map.bottom));
  });

  testWidgets('the map is one labelled region', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(_tiles()));
    expect(
      find.bySemanticsLabel('Route map with start and finish marked'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a single-fix segment renders with both markers at that point', (
    tester,
  ) async {
    final one = [
      [_fix(0.001, 0.001, 0)],
    ];
    await tester.pumpWidget(_app(_tiles(), segments: one));
    expect(tester.takeException(), isNull);
    final markers = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(markers.markers.map((m) => m.point).toSet(), {
      LatLng(51.501, 0.001),
    });
    expect(markers.markers, hasLength(2));
  });
}
