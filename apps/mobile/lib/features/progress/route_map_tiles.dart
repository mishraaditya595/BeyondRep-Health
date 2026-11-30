import 'package:flutter/painting.dart';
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

/// Builds the on-disk caching provider only on the first tile request, because
/// creating it starts disk work and a worker isolate.
class _LazyCachingTileProvider extends TileProvider {
  // The layer adds the User-Agent to [headers]; the inner provider sends them.
  late final NetworkTileProvider _inner = NetworkTileProvider(
    headers: headers,
    cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: _tileCacheBytes,
    ),
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _inner.getImage(coordinates, options);

  @override
  Future<void> dispose() async {}
}

/// OSM by default; tests override with a fake provider, or null for no tiles.
final routeMapTilesProvider = Provider<RouteMapTiles?>(
  (ref) => RouteMapTiles(
    urlTemplate: _tileUrlTemplate,
    attribution: _tileAttribution,
    attributionUrl: Uri.parse(_tileAttributionUrl),
    tileProvider: _LazyCachingTileProvider(),
  ),
);

/// Deletes the on-disk tile cache; never throws.
Future<void> clearRouteMapTileCache() async {
  try {
    await BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: _tileCacheBytes,
    ).destroy(deleteCache: true);
  } catch (_) {}
}
