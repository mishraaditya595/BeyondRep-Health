import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/features/progress/route_map_tiles.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _tiles = RouteMapTiles(
  tileJsonUrl: 'https://tiles.invalid/planet',
  glyphsUrl: 'https://tiles.invalid/fonts/{fontstack}/{range}.pbf',
  attribution: '© OpenMapTiles © OpenStreetMap',
  attributionUrl: Uri.parse('https://www.openstreetmap.org/copyright'),
);

class _FakeStyle implements vt.Style {
  bool disposed = false;

  @override
  void dispose() => disposed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the default source is OpenFreeMap', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final tiles = container.read(routeMapTilesProvider)!;
    expect(tiles.tileJsonUrl, 'https://tiles.openfreemap.org/planet');
    expect(
      tiles.glyphsUrl,
      'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf',
    );
    expect(tiles.attribution, '© OpenMapTiles © OpenStreetMap');
    expect(
      tiles.attributionUrl,
      Uri.parse('https://www.openstreetmap.org/copyright'),
    );
    expect(routeMapHeaders['User-Agent'], 'BeyondRep (in.beyondrep.app)');
    expect(routeMapCacheBytes, 50000000);
  });

  test('style json substitutes both placeholders', () {
    final json = routeMapStyleJson(
      '{"a":"{{TILEJSON_URL}}","g":"{{GLYPHS_URL}}"}',
      tileJsonUrl: 'https://t.test/x',
      glyphsUrl: 'https://g.test/{fontstack}/{range}.pbf',
    );
    expect(jsonDecode(json), {
      'a': 'https://t.test/x',
      'g': 'https://g.test/{fontstack}/{range}.pbf',
    });
  });

  test('both bundled styles load with no placeholder left', () async {
    for (final mode in ['light', 'dark']) {
      final template = await rootBundle.loadString(
        'assets/map/route_$mode.json',
      );
      final json = routeMapStyleJson(
        template,
        tileJsonUrl: _tiles.tileJsonUrl,
        glyphsUrl: _tiles.glyphsUrl,
      );
      expect(json, isNot(contains('{{')));
      final style = jsonDecode(json) as Map<String, dynamic>;
      // The land colour shown before tiles arrive is the style's own.
      final background = (style['layers'] as List).cast<Map>().firstWhere(
        (l) => l['type'] == 'background',
      );
      final hex = (background['paint'] as Map)['background-color'] as String;
      expect(
        Color(0xFF000000 | int.parse(hex.substring(1), radix: 16)),
        mode == 'light' ? routeMapLandLight : routeMapLandDark,
      );
    }
  });

  test('style provider is null without tiles', () async {
    final container = ProviderContainer(
      overrides: [routeMapTilesProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);
    expect(
      await container.read(routeMapStyleProvider(Brightness.light).future),
      isNull,
    );
  });

  test('style load failure yields null', () async {
    final container = ProviderContainer(
      overrides: [
        routeMapTilesProvider.overrideWithValue(_tiles),
        routeMapStyleLoaderProvider.overrideWithValue(
          (_) async => throw StateError('no network'),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(
      await container.read(routeMapStyleProvider(Brightness.dark).future),
      isNull,
    );
  });

  testWidgets('a style that resolves after the 15 s limit is disposed', (
    tester,
  ) async {
    final late = Completer<vt.Style>();
    final container = ProviderContainer(
      overrides: [
        routeMapTilesProvider.overrideWithValue(_tiles),
        routeMapStyleLoaderProvider.overrideWithValue((_) => late.future),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(
      routeMapStyleProvider(Brightness.light),
      (_, _) {},
    );
    addTearDown(sub.close);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(seconds: 16));
    expect(sub.read().value, isNull);
    final style = _FakeStyle();
    late.complete(style);
    await tester.pump();
    expect(style.disposed, isTrue);
  });

  testWidgets('a style load that never completes yields null after 15 s', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        routeMapTilesProvider.overrideWithValue(_tiles),
        routeMapStyleLoaderProvider.overrideWithValue(
          (_) => Completer<vt.Style>().future,
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(
      routeMapStyleProvider(Brightness.light),
      (_, _) {},
    );
    addTearDown(sub.close);
    // The asset read is real I/O that fake time cannot advance: let it finish
    // so only the loader is left waiting.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(seconds: 14));
    expect(sub.read().isLoading, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(sub.read().hasValue, isTrue);
    expect(sub.read().value, isNull);
  });

  group('clearRouteMapTileCache', () {
    test('clear deletes the folder', () async {
      final dir = Directory.systemTemp.createTempSync('route_map_tiles_');
      File('${dir.path}/a.bin').writeAsBytesSync([1, 2, 3]);
      await clearRouteMapTileCache(path: () async => dir.path);
      expect(dir.existsSync(), isFalse);
    });

    test('clear never throws', () async {
      await clearRouteMapTileCache(path: () async => throw StateError('x'));
      await clearRouteMapTileCache(
        path: () async => '${Directory.systemTemp.path}/route_map_missing_x',
      );
    });
  });

  test('the cache path creates its folder so a later write works', () async {
    final base = Directory.systemTemp.createTempSync('route_map_base_');
    addTearDown(() => base.deleteSync(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => base.path);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final path = await routeMapCachePath();
    expect(path, '${base.path}/route_map_tiles');
    expect(Directory(path).existsSync(), isTrue);
    await clearRouteMapTileCache(path: () async => path);
    expect(Directory(path).existsSync(), isFalse);
    expect(await routeMapCachePath(), path);
    expect(Directory(path).existsSync(), isTrue);
  });

  test('the real loader sends the headers on every request, from a local '
      'server only', () async {
    // The test binding answers every HttpClient with 400; this test talks to
    // a loopback server it started itself, never to the internet.
    await HttpOverrides.runWithHttpOverrides(_loopbackOnly, _RealHttp());
  });
}

class _RealHttp extends HttpOverrides {}

Future<void> _loopbackOnly() async {
  final base = Directory.systemTemp.createTempSync('route_map_real_');
  addTearDown(() => base.deleteSync(recursive: true));
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async => base.path);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

  final seen = <String, String?>{};
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final origin = 'http://127.0.0.1:${server.port}';
  server.listen((request) {
    seen[request.uri.path] = request.headers.value('user-agent');
    if (request.uri.path == '/planet') {
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'tiles': ['$origin/{z}/{x}/{y}.pbf'],
            'maxzoom': 14,
          }),
        );
    } else {
      request.response.statusCode = 404;
    }
    request.response.close();
  });

  final container = ProviderContainer(
    overrides: [
      routeMapTilesProvider.overrideWithValue(
        RouteMapTiles(
          tileJsonUrl: '$origin/planet',
          glyphsUrl: '$origin/fonts/{fontstack}/{range}.pbf',
          attribution: '© OpenMapTiles © OpenStreetMap',
          attributionUrl: Uri.parse('https://www.openstreetmap.org/'),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  final sub = container.listen(
    routeMapStyleProvider(Brightness.light),
    (_, _) {},
  );
  final style = await container.read(
    routeMapStyleProvider(Brightness.light).future,
  );
  expect(style, isNotNull);
  final provider = style!.providers['openmaptiles']!;
  expect((provider as vt.NetworkVectorTileProvider).headers, routeMapHeaders);
  await provider.load(const vt.TileKey(0, 0, 0));
  await Future<void>.delayed(const Duration(milliseconds: 200));
  expect(seen['/planet'], routeMapHeaders['User-Agent']);
  expect(seen['/0/0/0.pbf'], routeMapHeaders['User-Agent']);
  expect(seen.entries.where((e) => e.key.startsWith('/fonts/')), isNotEmpty);
  for (final ua in seen.values) {
    expect(ua, routeMapHeaders['User-Agent']);
  }
  final allowed = RegExp(r'^/\d+/\d+/\d+\.pbf$');
  for (final path in seen.keys) {
    expect(
      path == '/planet' || path.startsWith('/fonts/') || allowed.hasMatch(path),
      isTrue,
      reason: 'unexpected request path $path',
    );
  }
  sub.close();
}
