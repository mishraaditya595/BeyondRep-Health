import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../workouts/domain/route_tracking.dart';
import 'route_map_tiles.dart';

/// Opens [uri] outside the app; returns false when nothing could open it.
typedef RouteLinkOpener = Future<bool> Function(Uri uri);

Future<bool> _openInBrowser(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// A still map of a recorded route: one line per segment (a gap is never
/// bridged), a start and a finish marker, and the tile credit when tiles show.
class ActivityRouteMap extends ConsumerWidget {
  const ActivityRouteMap({
    required this.segments,
    this.height = 220,
    this.openLink = _openInBrowser,
    super.key,
  });

  final List<List<RouteFix>> segments;
  final double height;
  final RouteLinkOpener openLink;

  Future<void> _openAttribution(BuildContext context, Uri url) async {
    bool opened;
    try {
      opened = await openLink(url);
    } catch (_) {
      opened = false;
    }
    if (!opened && context.mounted) {
      showNsMessage(context, 'Could not open the map credits page.');
    }
  }

  /// In dark mode the whole tile layer goes through one colour filter.
  static Widget _darkFiltered(
    ThemeData theme, {
    required bool enabled,
    required Widget child,
  }) {
    if (!enabled) return child;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix(
        darkRouteTileMatrix(
          low: theme.scaffoldBackgroundColor,
          high: theme.mutedColor,
        ),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = ref.watch(routeMapTilesProvider);
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final dark = theme.brightness == Brightness.dark;
    final lines = [
      for (final s in segments)
        if (s.isNotEmpty) [for (final f in s) LatLng(f.latitude, f.longitude)],
    ];
    final points = [for (final l in lines) ...l];
    if (points.isEmpty) return SizedBox(height: height);

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                container: true,
                label: 'Route map with start and finish marked',
                excludeSemantics: true,
                child: ExcludeFocus(
                  child: FlutterMap(
                    options: MapOptions(
                      initialCameraFit: CameraFit.coordinates(
                        coordinates: points,
                        padding: const EdgeInsets.all(28),
                        maxZoom: 17,
                      ),
                      interactionOptions: InteractionOptions(
                        flags: InteractiveFlag.none,
                        keyboardOptions: KeyboardOptions.disabled(),
                        cursorKeyboardRotationOptions:
                            CursorKeyboardRotationOptions.disabled(),
                      ),
                      backgroundColor: theme.colorScheme.surfaceContainer,
                    ),
                    children: [
                      if (tiles != null)
                        _darkFiltered(
                          theme,
                          enabled: dark,
                          child: TileLayer(
                            urlTemplate: tiles.urlTemplate,
                            userAgentPackageName: routeMapUserAgentPackage,
                            maxZoom: 18,
                            panBuffer: 0,
                            tileDisplay: MediaQuery.disableAnimationsOf(context)
                                ? const TileDisplay.instantaneous()
                                : const TileDisplay.fadeIn(),
                            tileProvider: tiles.tileProvider,
                          ),
                        ),
                      PolylineLayer(
                        polylines: [
                          for (final l in lines)
                            Polyline(points: l, color: accent, strokeWidth: 4),
                        ],
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: points.first,
                            width: 16,
                            height: 16,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: theme.colorScheme.onPrimary,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                          Marker(
                            point: points.last,
                            width: 28,
                            height: 28,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: theme.colorScheme.onSurface,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.flag,
                                size: 16,
                                color: theme.colorScheme.surface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (tiles != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface.withValues(alpha: 0.8),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(12),
                      ),
                    ),
                    child: Semantics(
                      link: true,
                      button: false,
                      excludeSemantics: true,
                      label: tiles.attribution,
                      onTap: () =>
                          _openAttribution(context, tiles.attributionUrl),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        onPressed: () =>
                            _openAttribution(context, tiles.attributionUrl),
                        child: Text(
                          tiles.attribution,
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
