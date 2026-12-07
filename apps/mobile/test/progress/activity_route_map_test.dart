import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/progress/activity_route_map.dart';
import 'package:beyondrep/features/progress/route_map_full_page.dart';
import 'package:beyondrep/features/progress/route_map_tiles.dart';
import 'package:beyondrep/features/workouts/domain/route_pace.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

RouteMapTiles _tiles() => RouteMapTiles(
  tileJsonUrl: 'https://tiles.example.test/planet',
  glyphsUrl: 'https://tiles.example.test/fonts/{fontstack}/{range}.pbf',
  attribution: '© OpenMapTiles © OpenStreetMap',
  attributionUrl: Uri.parse('https://osm.example.test/copyright'),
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

/// A real style from the bundled asset, with no tile source so nothing
/// touches the network.
Future<vt.Style> _style(WidgetTester tester, Brightness brightness) async {
  final mode = brightness == Brightness.dark ? 'dark' : 'light';
  final template = (await tester.runAsync(
    () => rootBundle.loadString('assets/map/route_$mode.json'),
  ))!;
  final json = jsonDecode(
    routeMapStyleJson(
      template,
      tileJsonUrl: _tiles().tileJsonUrl,
      glyphsUrl: _tiles().glyphsUrl,
    ),
  ) as Map<String, Object?>;
  return vt.Style(
    theme: const vt.ThemeReader().read(json),
    providers: const vt.TileProviders({}),
  );
}

Widget _app(
  RouteMapTiles? tiles, {
  Map<Brightness, vt.Style>? styles,
  List<Brightness>? requested,
  bool disableAnimations = false,
  RouteLinkOpener? openLink,
  ThemeData? theme,
  List<List<RouteFix>>? segments,
  double width = 360,
  double textScale = 1,
  bool loading = false,
  RoutePace? pace,
  String? title,
}) {
  return ProviderScope(
    overrides: [
      routeMapTilesProvider.overrideWithValue(tiles),
      routeMapStyleProvider.overrideWith((ref, brightness) {
        requested?.add(brightness);
        if (loading) return Completer<vt.Style?>().future;
        return tiles == null ? null : styles?[brightness];
      }),
    ],
    child: MaterialApp(
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: ActivityRouteMap(
              segments: segments ?? _segments,
              pace: pace,
              title: title,
              openLink: openLink ?? (_) async => true,
            ),
          ),
        ),
      ),
    ),
  );
}

const _green = Color(0xFF3DDC84);
const _orange = Color(0xFFFF8A3D);
const _legend = 'Green is your faster pace, orange your slower';

RoutePace _pace() => RoutePace([
  PaceChunk(points: _segments[0], t: 0),
  PaceChunk(points: _segments[1], t: 1),
]);

const _copper = Color(0xFFE49160);
const _sand = Color(0xFFE8C8A0);
const _copperLight = Color(0xFFA05228);
const _canvas = Color(0xFF171513);

PolylineLayer _polylineLayer(WidgetTester tester) =>
    tester.widget<PolylineLayer>(find.byType(PolylineLayer));

Color? _background(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap)).options.backgroundColor;

Finder _credit() => find.text('© OpenMapTiles © OpenStreetMap');

void main() {
  group('background and tiles', () {
    testWidgets('no tiles: route on land colour', (tester) async {
      await tester.pumpWidget(_app(null));
      expect(_background(tester), routeMapLandLight);
      expect(find.byType(vt.VectorTileLayer), findsNothing);
      expect(_credit(), findsNothing);
      expect(_polylineLayer(tester).polylines, hasLength(4));
      await tester.pumpWidget(_app(null, theme: ThemeData.dark()));
      await tester.pumpAndSettle();
      expect(_background(tester), routeMapLandDark);
      expect(_polylineLayer(tester).polylines, hasLength(6));
    });

    testWidgets('while the style loads the land colour shows, no credit', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_tiles(), loading: true));
      expect(_background(tester), routeMapLandLight);
      expect(find.byType(vt.VectorTileLayer), findsNothing);
      expect(_credit(), findsNothing);
    });

    testWidgets('draws a vector layer when the style is loaded', (
      tester,
    ) async {
      final style = await _style(tester, Brightness.light);
      await tester.pumpWidget(
        _app(_tiles(), styles: {Brightness.light: style}),
      );
      await tester.pump();
      final layer = tester.widget<vt.VectorTileLayer>(
        find.byType(vt.VectorTileLayer),
      );
      expect(layer.diskCacheMaximumSizeInBytes, 50000000);
      expect(layer.cachePath, routeMapCachePath);
      expect(layer.theme, same(style.theme));
      expect(layer.tileProviders, same(style.providers));
      expect(layer.tileFadeDuration, isNot(Duration.zero));
    });

    testWidgets('reduced motion turns the tile and label fades off', (
      tester,
    ) async {
      final style = await _style(tester, Brightness.light);
      await tester.pumpWidget(
        _app(
          _tiles(),
          styles: {Brightness.light: style},
          disableAnimations: true,
        ),
      );
      await tester.pump();
      final layer = tester.widget<vt.VectorTileLayer>(
        find.byType(vt.VectorTileLayer),
      );
      expect(layer.tileFadeDuration, Duration.zero);
      expect(layer.labelFadeDuration, Duration.zero);
    });

    testWidgets('no colour filter in dark mode', (tester) async {
      final style = await _style(tester, Brightness.dark);
      await tester.pumpWidget(
        _app(
          _tiles(),
          theme: ThemeData.dark(),
          styles: {Brightness.dark: style},
        ),
      );
      await tester.pump();
      expect(find.byType(ColorFiltered), findsNothing);
    });

    testWidgets('switching brightness swaps the style', (tester) async {
      final light = await _style(tester, Brightness.light);
      final dark = await _style(tester, Brightness.dark);
      final requested = <Brightness>[];
      final styles = {Brightness.light: light, Brightness.dark: dark};
      await tester.pumpWidget(
        _app(_tiles(), styles: styles, requested: requested),
      );
      await tester.pump();
      expect(
        tester
            .widget<vt.VectorTileLayer>(find.byType(vt.VectorTileLayer))
            .theme,
        same(light.theme),
      );
      await tester.pumpWidget(
        _app(
          _tiles(),
          theme: ThemeData.dark(),
          styles: styles,
          requested: requested,
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(requested.last, Brightness.dark);
      expect(
        tester
            .widget<vt.VectorTileLayer>(find.byType(vt.VectorTileLayer))
            .theme,
        same(dark.theme),
      );
      expect(find.byType(vt.VectorTileLayer), findsOneWidget);
    });

    testWidgets('no style still draws the route', (tester) async {
      await tester.pumpWidget(_app(_tiles()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(vt.VectorTileLayer), findsNothing);
      expect(_polylineLayer(tester).polylines, hasLength(4));
      expect(
        tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers,
        hasLength(2),
      );
    });
  });

  group('route line', () {
    testWidgets('light route: white outline under green core', (tester) async {
      await tester.pumpWidget(_app(null));
      final lines = _polylineLayer(tester).polylines;
      expect(lines, hasLength(4));
      for (var i = 0; i < 2; i++) {
        final outline = lines[i * 2];
        final core = lines[i * 2 + 1];
        expect(outline.color, Colors.white);
        expect(outline.strokeWidth, 6.5);
        expect(core.color, _copperLight);
        expect(core.strokeWidth, 3.5);
        expect(outline.points, core.points);
      }
      expect(lines[0].points, hasLength(3));
      expect(lines[2].points, hasLength(2));
    });

    testWidgets('dark route: glow, outline, core', (tester) async {
      await tester.pumpWidget(_app(null, theme: ThemeData.dark()));
      final lines = _polylineLayer(tester).polylines;
      expect(lines, hasLength(6));
      for (var i = 0; i < 2; i++) {
        final glow = lines[i * 3];
        final outline = lines[i * 3 + 1];
        final core = lines[i * 3 + 2];
        expect(glow.color, _copper.withValues(alpha: .35));
        expect(glow.strokeWidth, 14);
        expect(outline.color, _canvas);
        expect(outline.strokeWidth, 6.5);
        expect(core.color, _copper);
        expect(core.strokeWidth, 3.5);
      }
      // A gap between segments is never bridged.
      expect(lines[0].points, hasLength(3));
      expect(lines[3].points, hasLength(2));
    });
  });

  group('markers', () {
    testWidgets('start and finish markers', (tester) async {
      await tester.pumpWidget(_app(null));
      final markers = tester
          .widget<MarkerLayer>(find.byType(MarkerLayer))
          .markers;
      expect(markers, hasLength(2));
      expect(markers.first.point, const LatLng(51.5, 0));
      expect(markers.last.point, LatLng(51.5 + 0.004, 0.003));

      final start = markers.first;
      expect([start.width, start.height], [14, 14]);
      final startDecoration =
          (start.child as DecoratedBox).decoration as BoxDecoration;
      expect(startDecoration.shape, BoxShape.circle);
      expect(startDecoration.color, _copperLight);
      expect(startDecoration.border, Border.all(color: Colors.white, width: 3));

      final finish = markers.last;
      expect([finish.width, finish.height], [18, 18]);
      final ring = finish.child as DecoratedBox;
      final ringDecoration = ring.decoration as BoxDecoration;
      expect(ringDecoration.shape, BoxShape.circle);
      expect(ringDecoration.border, Border.all(color: Colors.white, width: 2));
      expect((ring.child! as ClipOval).child, isA<CustomPaint>());
    });

    testWidgets('dark start marker takes the copper core', (tester) async {
      await tester.pumpWidget(_app(null, theme: ThemeData.dark()));
      final start = tester
          .widget<MarkerLayer>(find.byType(MarkerLayer))
          .markers
          .first;
      final d = (start.child as DecoratedBox).decoration as BoxDecoration;
      expect(d.color, _copper);
    });

    testWidgets(
      'a single-fix segment renders with both markers at that point',
      (tester) async {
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
      },
    );
  });

  group('credit', () {
    Future<void> pumpWithStyle(
      WidgetTester tester, {
      RouteLinkOpener? openLink,
      double width = 360,
      double textScale = 1,
    }) async {
      final style = await _style(tester, Brightness.light);
      await tester.pumpWidget(
        _app(
          _tiles(),
          styles: {Brightness.light: style},
          openLink: openLink,
          width: width,
          textScale: textScale,
        ),
      );
      await tester.pump();
    }

    for (final b in Brightness.values) {
      testWidgets('the credit has a surface halo in $b', (tester) async {
        final theme = BeyondRepTheme.build(b);
        final shadows = theme.mapCreditStyle!.shadows;
        expect(shadows, isNotEmpty);
        expect(
          shadows!.every((s) => s.color == theme.colorScheme.surface),
          isTrue,
        );
      });
    }

    testWidgets('tiny credit with no box', (tester) async {
      await pumpWithStyle(tester);
      final text = tester.widget<Text>(_credit());
      expect(text.style!.fontSize, lessThanOrEqualTo(10));
      final boxes = <Widget>[];
      tester.element(_credit()).visitAncestorElements((e) {
        if (e.widget is ActivityRouteMap) return false;
        if (e.widget is DecoratedBox ||
            e.widget is Container ||
            e.widget is ColoredBox) {
          boxes.add(e.widget);
        }
        return true;
      });
      expect(boxes, isEmpty);
      final target = tester.getSize(
        find.ancestor(of: _credit(), matching: find.byType(InkWell)),
      );
      expect(target.width, greaterThanOrEqualTo(48));
      expect(target.height, greaterThanOrEqualTo(48));
    });

    testWidgets('credit opens the credits sheet and each row opens its page', (
      tester,
    ) async {
      final opened = <Uri>[];
      await pumpWithStyle(
        tester,
        openLink: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      const rows = {
        'OpenFreeMap': 'https://openfreemap.org',
        '© OpenMapTiles': 'https://openmaptiles.org',
        '© OpenStreetMap contributors': 'https://osm.example.test/copyright',
      };
      for (final entry in rows.entries) {
        await tester.tap(_credit());
        await tester.pumpAndSettle();
        for (final label in rows.keys) {
          expect(find.text(label), findsOneWidget);
        }
        await tester.tap(find.text(entry.key));
        await tester.pumpAndSettle();
        expect(opened.last, Uri.parse(entry.value));
      }
      expect(opened, hasLength(3));
    });

    testWidgets('a link that cannot open shows a message', (tester) async {
      await pumpWithStyle(tester, openLink: (_) async => false);
      await tester.tap(_credit());
      await tester.pumpAndSettle();
      await tester.tap(find.text('OpenFreeMap'));
      await tester.pumpAndSettle();
      expect(find.text('Could not open the map credits page.'), findsOneWidget);
    });

    testWidgets('a throwing opener shows a message', (tester) async {
      await pumpWithStyle(tester, openLink: (_) async => throw StateError('x'));
      await tester.tap(_credit());
      await tester.pumpAndSettle();
      await tester.tap(find.text('© OpenMapTiles'));
      await tester.pumpAndSettle();
      expect(find.text('Could not open the map credits page.'), findsOneWidget);
    });

    testWidgets('credit shrinks to one full line at 200%', (tester) async {
      await pumpWithStyle(tester, width: 280, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(tester.widget<Text>(_credit()).maxLines, 1);
      // The full licence text shrinks to fit; it is never cut with an ellipsis.
      expect(
        tester.renderObject<RenderParagraph>(_credit()).didExceedMaxLines,
        isFalse,
      );
      final map = tester.getRect(find.byType(ActivityRouteMap));
      final text = tester.getRect(_credit());
      expect(text.left, greaterThanOrEqualTo(map.left));
      expect(text.right, lessThanOrEqualTo(map.right));
      expect(text.bottom, lessThanOrEqualTo(map.bottom));
      expect(text.height, lessThan(30));
    });

    testWidgets('the credit is a labelled link', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpWithStyle(tester);
      expect(find.bySemanticsLabel('Map credits'), findsOneWidget);
      handle.dispose();
    });
  });

  group('the card', () {
    testWidgets('the map takes no gestures', (tester) async {
      await tester.pumpWidget(_app(_tiles()));
      final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(map.options.interactionOptions.flags, InteractiveFlag.none);
    });

    testWidgets('tabbing never focuses a node inside the map', (tester) async {
      await tester.pumpWidget(_app(_tiles()));
      final options = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .options;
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

    testWidgets('the map is one labelled region', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(_tiles()));
      expect(
        find.bySemanticsLabel('Route map with start and finish marked'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('tappable card', () {
    testWidgets('a titled card is a button with the tap label', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(null, title: 'Morning run'));
      expect(
        find.bySemanticsLabel(
          'Route map with start and finish marked. Tap to open the full map.',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(_app(null, title: 'Morning run', pace: _pace()));
      expect(
        find.bySemanticsLabel(
          'Route map, coloured by pace. Tap to open the full map.',
        ),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('Tap to open'))),
        isSemantics(isButton: true),
      );
      handle.dispose();
    });

    testWidgets('without a title the card is not a button', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(null));
      expect(find.byType(InkWell), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Tap to open')), findsNothing);
      handle.dispose();
    });

    testWidgets('tapping the card opens the full page', (tester) async {
      await tester.pumpWidget(_app(null, title: 'Morning run'));
      await tester.tap(find.byType(ActivityRouteMap));
      await tester.pumpAndSettle();
      expect(find.byType(RouteMapFullPage), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Morning run'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('back from the full page restores a still card', (
      tester,
    ) async {
      await tester.pumpWidget(_app(null, title: 'Morning run'));
      await tester.tap(find.byType(ActivityRouteMap));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(RouteMapFullPage), findsNothing);
      expect(
        tester
            .widget<FlutterMap>(find.byType(FlutterMap))
            .options
            .interactionOptions
            .flags,
        InteractiveFlag.none,
      );
    });

    testWidgets('the credit opens its sheet, not the full page', (
      tester,
    ) async {
      final style = await _style(tester, Brightness.light);
      await tester.pumpWidget(
        _app(_tiles(), styles: {Brightness.light: style}, title: 'Run'),
      );
      await tester.pump();
      await tester.tap(_credit());
      await tester.pumpAndSettle();
      expect(find.text('Map credits'), findsOneWidget);
      expect(find.byType(RouteMapFullPage), findsNothing);
    });
  });

  group('pace', () {
    testWidgets('pace draws one line per chunk in its colour', (tester) async {
      await tester.pumpWidget(_app(null, pace: _pace()));
      final lines = _polylineLayer(tester).polylines;
      final cores = lines.where((l) => l.strokeWidth == 3.5).toList();
      expect(cores.map((l) => l.color), [_green, _orange]);
      expect(cores.map((l) => l.points.length), [3, 2]);
      expect(lines.where((l) => l.color == _copperLight), isEmpty);
      // The per-segment outline stays under the chunks.
      expect(lines.where((l) => l.strokeWidth == 6.5), hasLength(2));
      expect(lines.take(2).map((l) => l.strokeWidth), [6.5, 6.5]);
      expect(lines.skip(2).every((l) => l.strokeWidth == 3.5), isTrue);
    });

    testWidgets('pace keeps the dark glow per segment', (tester) async {
      await tester.pumpWidget(
        _app(null, pace: _pace(), theme: ThemeData.dark()),
      );
      final lines = _polylineLayer(tester).polylines;
      expect(lines.where((l) => l.strokeWidth == 14), hasLength(2));
      expect(lines.where((l) => l.strokeWidth == 6.5), hasLength(2));
      expect(lines.where((l) => l.strokeWidth == 3.5), hasLength(2));
      expect(lines.take(4).every((l) => l.strokeWidth != 3.5), isTrue);
    });

    testWidgets('pace colours the start marker', (tester) async {
      await tester.pumpWidget(_app(null, pace: _pace()));
      final start = tester
          .widget<MarkerLayer>(find.byType(MarkerLayer))
          .markers
          .first;
      final d = (start.child as DecoratedBox).decoration as BoxDecoration;
      expect(d.color, routePaceColor(0));
      expect(d.color, _green);
    });

    testWidgets('no pace keeps the accent line and hides the legend', (
      tester,
    ) async {
      await tester.pumpWidget(_app(null));
      final cores = _polylineLayer(tester).polylines
          .where((l) => l.strokeWidth == 3.5);
      expect(cores.every((l) => l.color == _copperLight), isTrue);
      expect(find.text(_legend), findsNothing);
      await tester.pumpWidget(_app(null, theme: ThemeData.dark()));
      await tester.pumpAndSettle();
      final dark = _polylineLayer(tester).polylines
          .where((l) => l.strokeWidth == 3.5);
      expect(dark.every((l) => l.color == _copper), isTrue);
    });

    testWidgets('legend shows once below the map with pace', (tester) async {
      await tester.pumpWidget(_app(null, pace: _pace()));
      expect(find.text(_legend), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(_legend)).dy,
        greaterThanOrEqualTo(tester.getRect(find.byType(FlutterMap)).bottom),
      );
    });

    testWidgets('semantics label follows pace', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(null, pace: _pace()));
      expect(
        find.bySemanticsLabel('Route map, coloured by pace'),
        findsOneWidget,
      );
      await tester.pumpWidget(_app(null));
      expect(
        find.bySemanticsLabel('Route map with start and finish marked'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('legend wraps at 200% on a narrow phone', (tester) async {
      await tester.pumpWidget(
        _app(null, pace: _pace(), width: 320, textScale: 2),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester
            .renderObject<RenderParagraph>(find.text(_legend))
            .didExceedMaxLines,
        isFalse,
      );
      final text = tester.getRect(find.text(_legend));
      final card = tester.getRect(find.byType(ActivityRouteMap));
      expect(text.right, lessThanOrEqualTo(card.right));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text(_legend),
      );
      final lines = paragraph
          .getBoxesForSelection(
            TextSelection(
              baseOffset: 0,
              extentOffset: paragraph.text.toPlainText().length,
            ),
          )
          .map((box) => box.top)
          .toSet();
      expect(lines.length, greaterThanOrEqualTo(2));
    });

    test('routePaceColor ends, blend and neutral', () {
      expect(routePaceColor(0), _green);
      expect(routePaceColor(1), _orange);
      expect(routePaceColor(null), _sand);
      expect(routePaceColor(1 / 3), _sand);
      expect(routePaceColor(2 / 3), const Color(0xFFFFC83D));
      expect(routePaceColor(1 / 6), Color.lerp(_green, _sand, .5));
    });
  });
}
