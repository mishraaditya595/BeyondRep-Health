import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Sent as `flutter_map (in.beyondrep.app)`: no version, device or account.
const routeMapUserAgentPackage = 'in.beyondrep.app';

const _tileUrlTemplate = String.fromEnvironment(
  'MAP_TILE_URL_TEMPLATE',
  defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
);
const _tileAttribution = String.fromEnvironment(
  'MAP_TILE_ATTRIBUTION',
  defaultValue: '© OpenStreetMap contributors',
);
const _tileAttributionUrl = String.fromEnvironment(
  'MAP_TILE_ATTRIBUTION_URL',
  defaultValue: 'https://www.openstreetmap.org/copyright',
);
const _tileCacheBytes = 50000000;

/// Where the route map gets its tiles and what it must credit.
class RouteMapTiles {
  const RouteMapTiles({
    required this.urlTemplate,
    required this.attribution,
    required this.attributionUrl,
    required this.tileProvider,
  });

  final String urlTemplate;
  final String attribution;
  final Uri attributionUrl;
  final TileProvider tileProvider;
}

/// The built-in disk cache, fetched per call: creating it starts disk work and
/// a worker isolate, and after [clearRouteMapTileCache] the next call makes a
/// fresh one.
class _LazyTileCache implements MapCachingProvider {
  const _LazyTileCache();

  MapCachingProvider get _cache =>
      BuiltInMapCachingProvider.getOrCreateInstance(
        maxCacheSize: _tileCacheBytes,
      );

  @override
  bool get isSupported => _cache.isSupported;

  @override
  Future<CachedMapTile?> getTile(String url) => _cache.getTile(url);

  @override
  Future<void> putTile({
    required String url,
    required CachedMapTileMetadata metadata,
    Uint8List? bytes,
  }) => _cache.putTile(url: url, metadata: metadata, bytes: bytes);
}

/// One app-wide provider: flutter_map disposes the provider with every
/// [TileLayer], which would close the shared http client after the first map.
class _SharedNetworkTileProvider extends NetworkTileProvider {
  _SharedNetworkTileProvider() : super(cachingProvider: const _LazyTileCache());

  @override
  Future<void> dispose() async {}
}

/// OSM by default; tests override with a fake provider, or null for no tiles.
final routeMapTilesProvider = Provider<RouteMapTiles?>(
  (ref) => RouteMapTiles(
    urlTemplate: _tileUrlTemplate,
    attribution: _tileAttribution,
    attributionUrl: Uri.parse(_tileAttributionUrl),
    tileProvider: _SharedNetworkTileProvider(),
  ),
);

/// Deletes the on-disk tile cache; never throws.
Future<void> clearRouteMapTileCache() async {
  try {
    await BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: _tileCacheBytes,
    ).destroy(deleteCache: true).timeout(const Duration(seconds: 5));
  } catch (_) {}
}

/// A colour matrix that turns light map tiles into a calm grey dark map.
///
/// Each pixel's brightness is inverted and spread from [low] to [high]: the
/// white of minor roads becomes [low], plain land stays close to it,
/// buildings, water and coloured roads and paths come out a few steps lighter,
/// and dark labels reach [high] or a little past it, so they stay readable.
/// Every output sits on the line through [low] and [high], so no tile colour
/// leaks through and nothing goes darker than [low]. Alpha is kept. It
/// assumes a light tile style such as OpenStreetMap's standard tiles.
List<double> darkRouteTileMatrix({required Color low, required Color high}) {
  // t = gain * (1 - brightness): white -> 0, brightness 0.29 or less -> 1.
  const gain = 1.4;
  const weights = [0.2126, 0.7152, 0.0722];
  final lo = [low.r, low.g, low.b];
  final hi = [high.r, high.g, high.b];
  return [
    for (var c = 0; c < 3; c++) ...[
      for (final w in weights) -(hi[c] - lo[c]) * gain * w,
      0,
      (lo[c] + (hi[c] - lo[c]) * gain) * 255,
    ],
    0,
    0,
    0,
    1,
    0,
  ];
}
