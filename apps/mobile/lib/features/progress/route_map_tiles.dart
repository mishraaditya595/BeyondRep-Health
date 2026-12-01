import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Brightness;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/design/beyondrep_theme.dart' show BeyondRepPalette;

/// Sent on style, TileJSON, glyph and tile requests: no version, device or
/// account.
const routeMapHeaders = {'User-Agent': 'BeyondRep (in.beyondrep.app)'};

/// The most the map's disk cache keeps.
const routeMapCacheBytes = 50000000;

/// The land colour of the bundled styles: what shows before tiles arrive, with
/// no network, or when the style fails to load.
const routeMapLandLight = BeyondRepPalette.mapLandLight;
const routeMapLandDark = BeyondRepPalette.mapLandDark;

const _tileJsonUrl = String.fromEnvironment(
  'MAP_VECTOR_TILEJSON_URL',
  defaultValue: 'https://tiles.openfreemap.org/planet',
);
const _glyphsUrl = String.fromEnvironment(
  'MAP_GLYPHS_URL',
  defaultValue: 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf',
);
const _tileAttribution = String.fromEnvironment(
  'MAP_TILE_ATTRIBUTION',
  defaultValue: '© OpenMapTiles © OpenStreetMap',
);
const _tileAttributionUrl = String.fromEnvironment(
  'MAP_TILE_ATTRIBUTION_URL',
  defaultValue: 'https://www.openstreetmap.org/copyright',
);

/// Where the route map gets its vector tiles and what it must credit.
class RouteMapTiles {
  const RouteMapTiles({
    required this.tileJsonUrl,
    required this.glyphsUrl,
    required this.attribution,
    required this.attributionUrl,
  });

  final String tileJsonUrl;
  final String glyphsUrl;
  final String attribution;
  final Uri attributionUrl;
}

/// OpenFreeMap by default; tests override with a fake source, or null for no
/// tiles.
final routeMapTilesProvider = Provider<RouteMapTiles?>(
  (ref) => RouteMapTiles(
    tileJsonUrl: _tileJsonUrl,
    glyphsUrl: _glyphsUrl,
    attribution: _tileAttribution,
    attributionUrl: Uri.parse(_tileAttributionUrl),
  ),
);

/// The bundled style text with both placeholders replaced.
String routeMapStyleJson(
  String template, {
  required String tileJsonUrl,
  required String glyphsUrl,
}) => template
    .replaceAll('{{TILEJSON_URL}}', tileJsonUrl)
    .replaceAll('{{GLYPHS_URL}}', glyphsUrl);

/// Turns finished style text into a loaded style.
typedef RouteMapStyleLoader = Future<vt.Style> Function(String styleJson);

/// The real loader reads through [vt.StyleReader] with [routeMapHeaders] and
/// the on-disk cache; tests replace it so no style load touches the network.
@visibleForTesting
final routeMapStyleLoaderProvider = Provider<RouteMapStyleLoader>(
  (ref) => _readStyle,
);

const _styleLoadLimit = Duration(seconds: 15);

/// The loaded style for [Brightness], or null when tiles are off or loading
/// failed. The style is disposed when no longer watched.
final routeMapStyleProvider = FutureProvider.autoDispose
    .family<vt.Style?, Brightness>((ref, brightness) async {
      final tiles = ref.watch(routeMapTilesProvider);
      if (tiles == null) return null;
      try {
        final mode = brightness == Brightness.dark ? 'dark' : 'light';
        final template = await rootBundle.loadString(
          'assets/map/route_$mode.json',
        );
        final styleJson = routeMapStyleJson(
          template,
          tileJsonUrl: tiles.tileJsonUrl,
          glyphsUrl: tiles.glyphsUrl,
        );
        // A load that never answers (a stalled connection) must not leave
        // the card waiting: after the limit it falls back to the plain map.
        final pending = ref.read(routeMapStyleLoaderProvider)(styleJson);
        final vt.Style style;
        try {
          style = await pending.timeout(_styleLoadLimit);
        } on TimeoutException {
          // A style that resolves later is still a live resource: free it.
          unawaited(pending.then((late) => late.dispose(), onError: (_) {}));
          return null;
        }
        if (!ref.mounted) {
          style.dispose();
          return null;
        }
        ref.onDispose(style.dispose);
        return style;
      } catch (_) {
        // Never logged: a URL or a message may carry where the user looked.
        return null;
      }
    });

/// One client for the app: glyph requests outlive the style read and the
/// style has no hook to close it.
final _network = http.Client();

const _styleHost = 'beyondrep.invalid';

/// Serves the edited style text for its one fixed URL and sends everything
/// else (TileJSON, glyphs) to the network.
class _StyleDocumentClient extends http.BaseClient {
  _StyleDocumentClient(this._url, this._bytes);

  final Uri _url;
  final List<int> _bytes;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url == _url) {
      return Future.value(
        http.StreamedResponse(
          Stream.value(_bytes),
          200,
          contentLength: _bytes.length,
        ),
      );
    }
    return _network.send(request);
  }
}

Future<vt.Style> _readStyle(String styleJson) {
  final bytes = utf8.encode(styleJson);
  // The URL carries a hash of the text: the style cache is keyed by URL, so a
  // changed asset or define must not be shadowed by an older cached copy.
  final hash = sha256.convert(bytes).toString().substring(0, 16);
  final url = Uri.parse('https://$_styleHost/route_$hash.json');
  return vt.StyleReader(
    uri: url.toString(),
    headers: routeMapHeaders,
    httpClient: _StyleDocumentClient(url, bytes),
    cache: true,
    // Its own folder: the style cache sweeps its folder to 8 MB, and the tile
    // cache sweeps its own to [routeMapCacheBytes]; apart, neither evicts the
    // other.
    cachePath: () async =>
        '${await routeMapCachePath()}${Platform.pathSeparator}style',
  ).read();
}

/// `<OS cache dir>/route_map_tiles`, created when missing.
///
/// The package keeps one disk cache object per folder for the life of the
/// process and never recreates the folder, so a write after
/// [clearRouteMapTileCache] would fail for good. Every map asks for this path
/// when it starts, so recreating the folder here is what makes the next map
/// cache again.
Future<String> routeMapCachePath() async {
  final base = (await getApplicationCacheDirectory()).path;
  final path = '$base${Platform.pathSeparator}route_map_tiles';
  await Directory(path).create(recursive: true);
  return path;
}

/// Deletes the on-disk map cache; never throws.
Future<void> clearRouteMapTileCache({
  Future<String> Function() path = routeMapCachePath,
}) async {
  try {
    final dir = Directory(await path());
    if (await dir.exists()) {
      await dir.delete(recursive: true).timeout(const Duration(seconds: 5));
    }
  } catch (_) {}
}
