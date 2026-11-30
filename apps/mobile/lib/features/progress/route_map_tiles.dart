import 'dart:typed_data';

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
