import 'package:beyondrep/core/design/floating_icon_button.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/features/progress/activity_route_map.dart'
    show routeMapLabel, routePaceLegend;
import 'package:beyondrep/features/progress/route_map_full_page.dart';
import 'package:beyondrep/features/progress/route_map_tiles.dart';
import 'package:beyondrep/features/workouts/domain/route_pace.dart';
import 'package:beyondrep/features/workouts/domain/route_tracking.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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

RoutePace _pace() => RoutePace([
  PaceChunk(points: _segments[0], t: 0),
  PaceChunk(points: _segments[1], t: 1),
]);

Finder _credit() => find.text('© OpenMapTiles © OpenStreetMap');

Future<void> _open(
  WidgetTester tester, {
  RouteMapTiles? tiles,
  bool withStyle = false,
  RoutePace? pace,
  List<List<RouteFix>>? segments,
  double width = 360,
  double textScale = 1,
  bool disableAnimations = false,
}) async {
  await tester.pumpWidget(const SizedBox());
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final style = withStyle
      ? vt.Style(
          theme: vt.ThemeReader().read({
            'version': 8,
            'layers': <Object?>[],
            'sources': <String, Object?>{},
          }),
          providers: const vt.TileProviders({}),
        )
      : null;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        routeMapTilesProvider.overrideWithValue(tiles),
        routeMapStyleProvider.overrideWith((ref, b) => style),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => RouteMapFullPage(
                    title: 'Morning run',
                    segments: segments ?? _segments,
                    pace: pace,
                    openLink: (_) async => true,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

FlutterMap _map(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap));

Finder _recentre() => find.byTooltip('Re-centre map');

void main() {
  testWidgets('the app bar shows the title and a back button', (tester) async {
    await _open(tester);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Morning run'),
      ),
      findsOneWidget,
    );
    expect(find.byType(NsBackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(RouteMapFullPage), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('drag, pinch and double-tap zoom, no rotation, zoom limits', (
    tester,
  ) async {
    await _open(tester);
    final options = _map(tester).options;
    final flags = options.interactionOptions.flags;
    expect(InteractiveFlag.hasDrag(flags), isTrue);
    expect(InteractiveFlag.hasPinchZoom(flags), isTrue);
    expect(InteractiveFlag.hasDoubleTapZoom(flags), isTrue);
    expect(InteractiveFlag.hasRotate(flags), isFalse);
    expect(InteractiveFlag.hasPinchMove(flags), isTrue);
    expect(InteractiveFlag.hasScrollWheelZoom(flags), isTrue);
    expect(options.minZoom, 3);
    expect(options.maxZoom, 18);
  });

  testWidgets('double-tap zoom animates, and jumps with reduced motion', (
    tester,
  ) async {
    await _open(tester);
    expect(
      _map(tester).options.interactionOptions.doubleTapZoomDuration,
      isNot(Duration.zero),
    );
    await _open(tester, disableAnimations: true);
    expect(
      _map(tester).options.interactionOptions.doubleTapZoomDuration,
      Duration.zero,
    );
  });

  testWidgets('the map label is routeMapLabel', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, pace: _pace());
    expect(find.bySemanticsLabel(routeMapLabel(_pace())), findsOneWidget);
    handle.dispose();
  });

  testWidgets('re-centre hides until a drag, then refits and hides', (
    tester,
  ) async {
    await _open(tester);
    expect(_recentre(), findsNothing);
    final before = MapCamera.of(tester.element(find.byType(PolylineLayer)));
    await tester.drag(find.byType(FlutterMap), const Offset(120, 60));
    await tester.pumpAndSettle();
    expect(_recentre(), findsOneWidget);
    final moved = MapCamera.of(tester.element(find.byType(PolylineLayer)));
    expect(
      (moved.center.latitude - before.center.latitude).abs(),
      greaterThan(1e-6),
    );
    await tester.tap(_recentre());
    await tester.pumpAndSettle();
    final after = MapCamera.of(tester.element(find.byType(PolylineLayer)));
    expect(
      (after.center.latitude - before.center.latitude).abs(),
      lessThan(1e-6),
    );
    expect(
      (after.center.longitude - before.center.longitude).abs(),
      lessThan(1e-6),
    );
    expect(_recentre(), findsNothing);
  });

  testWidgets('legend shows only with pace', (tester) async {
    await _open(tester);
    expect(find.text(routePaceLegend), findsNothing);
    await _open(tester, pace: _pace());
    expect(find.text(routePaceLegend), findsOneWidget);
  });

  testWidgets('the legend sits bottom-left with or without the credit', (
    tester,
  ) async {
    await _open(tester, pace: _pace(), width: 800);
    final alone = tester.getRect(find.text(routePaceLegend));
    expect(alone.left, lessThanOrEqualTo(24));
    await _open(
      tester,
      tiles: _tiles(),
      withStyle: true,
      pace: _pace(),
      width: 800,
    );
    expect(tester.getRect(find.text(routePaceLegend)).left, alone.left);
  });

  testWidgets('credit shows only with tiles and a style', (tester) async {
    await _open(tester, tiles: _tiles());
    expect(_credit(), findsNothing);
    await _open(tester, withStyle: true);
    expect(_credit(), findsNothing);
    await _open(tester, tiles: _tiles(), withStyle: true);
    expect(_credit(), findsOneWidget);
    await tester.tap(_credit());
    await tester.pumpAndSettle();
    expect(find.text('Map credits'), findsOneWidget);
  });

  testWidgets('with no style the route and markers still draw', (tester) async {
    await _open(tester, tiles: _tiles());
    expect(find.byType(vt.VectorTileLayer), findsNothing);
    expect(find.byType(PolylineLayer), findsOneWidget);
    expect(find.byType(MarkerLayer), findsOneWidget);
  });

  testWidgets('a one-fix route opens', (tester) async {
    await _open(
      tester,
      segments: [
        [_fix(0, 0, 0)],
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(FlutterMap), findsOneWidget);
  });

  testWidgets('legend and credit never overlap at 320 dp and 200%', (
    tester,
  ) async {
    await _open(
      tester,
      tiles: _tiles(),
      withStyle: true,
      pace: _pace(),
      width: 320,
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    final legend = tester.getRect(find.text(routePaceLegend));
    final credit = tester.getRect(_credit());
    expect(legend.overlaps(credit), isFalse);
    final screen = Offset.zero & const Size(320, 800);
    for (final r in [legend, credit]) {
      expect(r.left, greaterThanOrEqualTo(screen.left));
      expect(r.right, lessThanOrEqualTo(screen.right));
      expect(r.bottom, lessThanOrEqualTo(screen.bottom));
    }
  });

  testWidgets('the map label has no tap text', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    expect(
      find.bySemanticsLabel('Route map with start and finish marked'),
      findsOneWidget,
    );
    await _open(tester, pace: _pace());
    expect(
      find.bySemanticsLabel('Route map, coloured by pace'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('Tap')), findsNothing);
    handle.dispose();
  });

  testWidgets('back and re-centre take focus, the map does not', (
    tester,
  ) async {
    await _open(tester);
    await tester.drag(find.byType(FlutterMap), const Offset(120, 60));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(FlutterMap),
        matching: find.byType(ExcludeFocus),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.byType(FlutterMap),
        matching: find.byType(ExcludeFocus),
      ),
      findsOneWidget,
    );
    for (final f in [
      find.byType(BackButton),
      find.byType(NsFloatingIconButton),
    ]) {
      final focus = find.descendant(of: f, matching: find.byType(Focus));
      expect(focus, findsWidgets);
      expect(
        tester
            .widgetList<Focus>(focus)
            .every((w) => w.canRequestFocus != false),
        isTrue,
      );
      expect(
        find.ancestor(of: f, matching: find.byType(ExcludeFocus)),
        findsNothing,
      );
    }
  });
}
