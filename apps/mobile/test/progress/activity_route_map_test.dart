import 'dart:async';
import 'dart:convert';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/progress/activity_route_map.dart';
import 'package:beyondrep/features/progress/route_map_tiles.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

// 1x1 transparent PNG.
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=',
);

class _FakeTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_pixel);
}

class _FailingTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _ErrorImage();
}

class _ErrorImage extends ImageProvider<_ErrorImage> {
  @override
  Future<_ErrorImage> obtainKey(ImageConfiguration configuration) =>
      Future.value(this);

  @override
  ImageStreamCompleter loadImage(_ErrorImage key, ImageDecoderCallback decode) {
    return OneFrameImageStreamCompleter(
      Future<ImageInfo>.error(StateError('tile failed')),
    );
  }
}

RouteMapTiles _tiles(TileProvider provider) => RouteMapTiles(
  urlTemplate: 'https://tiles.example.test/{z}/{x}/{y}.png',
  attribution: '© OpenStreetMap contributors',
  attributionUrl: Uri.parse('https://www.openstreetmap.org/copyright'),
  tileProvider: provider,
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
    await tester.pumpWidget(_app(_tiles(_FakeTiles())));
    final lines = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(lines.polylines, hasLength(2));
    expect(lines.polylines.every((p) => p.strokeWidth == 4), isTrue);
    final markers = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(markers.markers, hasLength(2));
    expect(markers.markers.first.point, const LatLng(51.5, 0));
    expect(markers.markers.last.point, LatLng(51.5 + 0.004, 0.003));
  });

  testWidgets('the tile layer identifies the app and caps zoom', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_tiles(_FakeTiles())));
    final layer = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(
      layer.tileProvider.headers['User-Agent'],
      'flutter_map (in.beyondrep.app)',
    );
    expect(layer.maxZoom, 18);
    expect(layer.urlTemplate, 'https://tiles.example.test/{z}/{x}/{y}.png');
  });

  testWidgets('shows the attribution and opens the copyright page', (
    tester,
  ) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      _app(
        _tiles(_FakeTiles()),
        openLink: (uri) async {
          opened.add(uri);
          return true;
        },
      ),
    );
    await tester.tap(find.text('© OpenStreetMap contributors'));
    await tester.pump();
    expect(opened, [Uri.parse('https://www.openstreetmap.org/copyright')]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a link that cannot open shows a message', (tester) async {
    await tester.pumpWidget(
      _app(_tiles(_FakeTiles()), openLink: (_) async => false),
    );
    await tester.tap(find.text('© OpenStreetMap contributors'));
    await tester.pump();
    expect(find.text('Could not open the map credits page.'), findsOneWidget);
  });

  testWidgets('a throwing opener shows a message', (tester) async {
    await tester.pumpWidget(
      _app(_tiles(_FakeTiles()), openLink: (_) async => throw StateError('x')),
    );
    await tester.tap(find.text('© OpenStreetMap contributors'));
    await tester.pump();
    expect(find.text('Could not open the map credits page.'), findsOneWidget);
  });

  testWidgets('without tiles the route still renders, with no attribution', (
    tester,
  ) async {
    await tester.pumpWidget(_app(null));
    expect(find.byType(TileLayer), findsNothing);
    expect(find.text('© OpenStreetMap contributors'), findsNothing);
    expect(
      tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines,
      hasLength(2),
    );
    expect(find.byType(MarkerLayer), findsOneWidget);
  });

  testWidgets('a failing tile image throws nothing', (tester) async {
    await tester.pumpWidget(_app(_tiles(_FailingTiles())));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.byType(PolylineLayer), findsOneWidget);
  });

  // Applies a 4x5 colour matrix to an opaque colour the way the engine does.
  List<int> applyMatrix(List<double> matrix, int r, int g, int b) => [
    for (var row = 0; row < 3; row++)
      (matrix[row * 5] * r +
              matrix[row * 5 + 1] * g +
              matrix[row * 5 + 2] * b +
              matrix[row * 5 + 4])
          .round()
          .clamp(0, 255),
  ];

  List<int> rgb(Color c) => [
    (c.r * 255).round(),
    (c.g * 255).round(),
    (c.b * 255).round(),
  ];

  testWidgets('dark mode greys the tile layer with one filter', (tester) async {
    final filters = find.ancestor(
      of: find.byType(TileLayer),
      matching: find.byType(ColorFiltered),
    );
    await tester.pumpWidget(_app(_tiles(_FakeTiles())));
    expect(filters, findsNothing);
    expect(
      tester.widget<TileLayer>(find.byType(TileLayer)).tileBuilder,
      isNull,
    );

    final dark = BeyondRepTheme.build(Brightness.dark);
    await tester.pumpWidget(_app(_tiles(_FakeTiles()), theme: dark));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<TileLayer>(find.byType(TileLayer)).tileBuilder,
      isNull,
    );
    expect(filters, findsOneWidget);
    // The engine's ColorFilter keeps its matrix private; compare through the
    // public matrix and check what it does to the extremes of a light tile.
    final matrix = darkRouteTileMatrix(
      low: dark.scaffoldBackgroundColor,
      high: dark.mutedColor,
    );
    expect(
      tester.widget<ColorFiltered>(filters).colorFilter,
      ColorFilter.matrix(matrix),
    );
    expect(
      applyMatrix(matrix, 255, 255, 255),
      rgb(dark.scaffoldBackgroundColor),
    );
    expect(applyMatrix(matrix, 0x49, 0x49, 0x49), rgb(dark.mutedColor));
  });

  group('darkRouteTileMatrix', () {
    const low = Color(0xFF0B0F13);
    const high = Color(0xFFA5B0B8);
    final matrix = darkRouteTileMatrix(low: low, high: high);
    List<int> apply(int r, int g, int b) => applyMatrix(matrix, r, g, b);
    int grey(List<int> c) => c[1]; // outputs share one tint, green suffices

    // OpenStreetMap Carto colours.
    final white = apply(0xFF, 0xFF, 0xFF); // minor roads
    final land = apply(0xF2, 0xEF, 0xE9);
    final residential = apply(0xE0, 0xDF, 0xDF);
    final building = apply(0xD9, 0xD0, 0xC9);
    final water = apply(0xAA, 0xD3, 0xDF);
    final motorway = apply(0xE8, 0x92, 0xA2);
    final trunk = apply(0xF9, 0xB2, 0x9C);
    final primary = apply(0xFC, 0xD6, 0xA4);
    final footway = apply(0xFA, 0x80, 0x72);
    final label = apply(0x33, 0x33, 0x33);

    test('the lightest tile colour becomes the canvas', () {
      expect(white, rgb(low));
    });

    test('land stays close to the canvas', () {
      expect(grey(land), lessThan(rgb(low)[1] + 20));
      expect(grey(residential), greaterThan(grey(land)));
    });

    test('buildings and water stand out a step from land', () {
      expect(grey(building), greaterThan(grey(land)));
      expect(grey(water), greaterThan(grey(land)));
    });

    test('every coloured road and path is lighter than land, never black', () {
      for (final way in [motorway, trunk, primary, footway]) {
        expect(grey(way), greaterThan(grey(land)));
      }
      expect(grey(motorway), greaterThan(grey(primary)));
    });

    test('dark labels reach the light end, readable on land', () {
      expect(apply(0x49, 0x49, 0x49), rgb(high));
      for (var i = 0; i < 3; i++) {
        expect(label[i], greaterThanOrEqualTo(rgb(high)[i]));
      }
      expect(grey(label) - grey(land), greaterThan(100));
    });

    test('nothing goes darker than the canvas', () {
      for (final c in [white, land, building, water, motorway, label]) {
        for (var i = 0; i < 3; i++) {
          expect(c[i], greaterThanOrEqualTo(rgb(low)[i]));
        }
      }
    });

    test('colour never leaks through: outputs stay on the low-high tint', () {
      final park = apply(0xC8, 0xFA, 0xCC); // saturated green
      final t = (park[0] - rgb(low)[0]) / (rgb(high)[0] - rgb(low)[0]);
      for (var i = 1; i < 3; i++) {
        final expected = rgb(low)[i] + t * (rgb(high)[i] - rgb(low)[i]);
        expect(park[i], closeTo(expected, 1.5));
      }
    });

    test('alpha passes through', () {
      expect(matrix.sublist(15), [0, 0, 0, 1, 0]);
    });
  });

  testWidgets('the map takes no gestures', (tester) async {
    await tester.pumpWidget(_app(_tiles(_FakeTiles())));
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.interactionOptions.flags, InteractiveFlag.none);
  });

  testWidgets('tabbing never focuses a node inside the map', (tester) async {
    await tester.pumpWidget(_app(_tiles(_FakeTiles())));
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
    await tester.pumpWidget(
      _app(_tiles(_FakeTiles()), width: 320, textScale: 2),
    );
    expect(tester.takeException(), isNull);
    final map = tester.getRect(find.byType(ActivityRouteMap));
    final text = tester.getRect(find.text('© OpenStreetMap contributors'));
    expect(text.left, greaterThanOrEqualTo(map.left));
    expect(text.right, lessThanOrEqualTo(map.right));
    expect(text.bottom, lessThanOrEqualTo(map.bottom));
  });

  testWidgets('the tile layer keeps no pan buffer', (tester) async {
    await tester.pumpWidget(_app(_tiles(_FakeTiles())));
    final layer = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(layer.panBuffer, 0);
    expect(layer.tileDisplay, const TileDisplay.fadeIn());
  });

  testWidgets('reduced motion shows tiles instantly', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(_app(_tiles(_FakeTiles())));
    expect(
      tester.widget<TileLayer>(find.byType(TileLayer)).tileDisplay,
      const TileDisplay.instantaneous(),
    );
  });

  testWidgets('the map is one labelled region', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(_tiles(_FakeTiles())));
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
    await tester.pumpWidget(_app(_tiles(_FakeTiles()), segments: one));
    expect(tester.takeException(), isNull);
    final markers = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(markers.markers.map((m) => m.point).toSet(), {
      LatLng(51.501, 0.001),
    });
    expect(markers.markers, hasLength(2));
  });

  group('the real default provider', () {
    ImageProvider imageFor(TileProvider p) {
      const coords = TileCoordinates(1, 1, 2);
      final layer = TileLayer(
        urlTemplate: 'https://t.example.test/{z}/{x}/{y}',
      );
      return p.supportsCancelLoading
          ? p.getImageWithCancelLoadingSupport(
              coords,
              layer,
              Completer<void>().future,
            )
          : p.getImage(coords, layer);
    }

    test('yields an image provider without throwing', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final p = container.read(routeMapTilesProvider)!.tileProvider;
      expect(imageFor(p), isA<ImageProvider>());
    });

    test("still works after dispose was called once", () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final p = container.read(routeMapTilesProvider)!.tileProvider;
      p.dispose();
      expect(imageFor(p), isA<ImageProvider>());
    });
  });

  test('the default source is OpenStreetMap', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final tiles = container.read(routeMapTilesProvider)!;
    expect(tiles.urlTemplate, 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
    expect(tiles.attribution, '© OpenStreetMap contributors');
    expect(
      tiles.attributionUrl,
      Uri.parse('https://www.openstreetmap.org/copyright'),
    );
    expect(routeMapUserAgentPackage, 'in.beyondrep.app');
  });
}
