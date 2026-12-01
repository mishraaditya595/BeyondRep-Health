import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/dialogs.dart';
import '../../core/design/page_header.dart';
import '../workouts/domain/route_pace.dart';
import '../workouts/domain/route_tracking.dart';
import 'route_map_tiles.dart';

/// Opens [uri] outside the app; returns false when nothing could open it.
typedef RouteLinkOpener = Future<bool> Function(Uri uri);

Future<bool> _openInBrowser(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

const _routeLight = BeyondRepPalette.mapRouteLight;
const _routeDark = BeyondRepPalette.mapRouteDark;
const _routeOutlineLight = BeyondRepPalette.mapRouteOutlineLight;
const _routeOutlineDark = BeyondRepPalette.mapRouteOutlineDark;
const _markerInk = BeyondRepPalette.mapMarkerInk;

const _paceStops = [
  BeyondRepPalette.paceFast,
  BeyondRepPalette.paceSteady,
  BeyondRepPalette.paceEasy,
  BeyondRepPalette.paceSlow,
];

/// The route line colour for a pace position: 0 fastest (green) to 1 slowest
/// (orange); null (no usable time) is the neutral lime.
Color routePaceColor(double? t) {
  if (t == null) return BeyondRepPalette.paceSteady;
  final x = t.clamp(0.0, 1.0) * (_paceStops.length - 1);
  final i = x.floor().clamp(0, _paceStops.length - 2);
  return Color.lerp(_paceStops[i], _paceStops[i + 1], x - i)!;
}

/// The sheet's rows. OpenFreeMap and OpenMapTiles are fixed in code; the
/// OpenStreetMap row follows the configured attribution page.
List<(String, Uri)> _credits(RouteMapTiles tiles) => [
  ('OpenFreeMap', Uri.parse('https://openfreemap.org')),
  ('© OpenMapTiles', Uri.parse('https://openmaptiles.org')),
  ('© OpenStreetMap contributors', tiles.attributionUrl),
];

/// A still map of a recorded route on vector tiles: one line per segment (a
/// gap is never bridged), a start and a finish marker, and a tiny credit
/// that opens the full credits when tiles show.
class ActivityRouteMap extends ConsumerWidget {
  const ActivityRouteMap({
    required this.segments,
    this.pace,
    this.height = 220,
    this.openLink = _openInBrowser,
    super.key,
  });

  final List<List<RouteFix>> segments;
  final RoutePace? pace;
  final double height;
  final RouteLinkOpener openLink;

  void _openCredits(BuildContext context, RouteMapTiles tiles) {
    showNsSheet<void>(
      context,
      heightFactor: 0.45,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  'Map credits',
                  style: Theme.of(sheetContext).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              for (final (name, url) in _credits(tiles))
                NsListRow(
                  icon: Icons.open_in_new,
                  title: name,
                  subtitle: '',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openAttribution(context, url);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = ref.watch(routeMapTilesProvider);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final style = ref.watch(routeMapStyleProvider(theme.brightness)).value;
    final core = dark ? _routeDark : _routeLight;
    final outline = dark ? _routeOutlineDark : _routeOutlineLight;
    final lines = [
      for (final s in segments)
        if (s.isNotEmpty) [for (final f in s) LatLng(f.latitude, f.longitude)],
    ];
    final points = [for (final l in lines) ...l];
    if (points.isEmpty) return SizedBox(height: height);
    final fade = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 150);

    final pace = this.pace;
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                container: true,
                label: pace == null
                    ? 'Route map with start and finish marked'
                    : 'Route map, coloured by pace',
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
                      // The style's land colour: what shows while tiles
                      // load, offline, or when the style never loaded.
                      backgroundColor: dark
                          ? routeMapLandDark
                          : routeMapLandLight,
                    ),
                    children: [
                      if (style != null)
                        vt.VectorTileLayer(
                          key: ValueKey(style),
                          theme: style.theme,
                          tileProviders: style.providers,
                          rasterSources: style.rasterSources,
                          sprites: style.sprites,
                          glyphs: style.glyphs,
                          cachePath: routeMapCachePath,
                          diskCacheMaximumSizeInBytes: routeMapCacheBytes,
                          tileFadeDuration: fade,
                          labelFadeDuration: fade,
                        ),
                      PolylineLayer(
                        polylines: [
                          for (final l in lines) ...[
                            if (dark)
                              Polyline(
                                points: l,
                                color: _routeDark.withValues(alpha: .35),
                                strokeWidth: 14,
                              ),
                            Polyline(
                              points: l,
                              color: outline,
                              strokeWidth: 6.5,
                            ),
                            if (pace == null)
                              Polyline(
                                points: l,
                                color: core,
                                strokeWidth: 3.5,
                              ),
                          ],
                          if (pace != null)
                            for (final c in pace.chunks)
                              Polyline(
                                points: [
                                  for (final f in c.points)
                                    LatLng(f.latitude, f.longitude),
                                ],
                                color: routePaceColor(c.t),
                                strokeWidth: 3.5,
                              ),
                        ],
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: points.first,
                            width: 14,
                            height: 14,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: pace == null
                                    ? core
                                    : routePaceColor(pace.chunks.first.t),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: BeyondRepPalette.mapMarkerWhite,
                                  width: 3,
                                ),
                              ),
                            ),
                          ),
                          Marker(
                            point: points.last,
                            width: 18,
                            height: 18,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: BeyondRepPalette.mapMarkerWhite,
                                  width: 2,
                                ),
                              ),
                              child: ClipOval(
                                child: CustomPaint(
                                  painter: const _ChequerPainter(),
                                ),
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
            // Only when tiles are drawn: the credit is for their data.
            if (tiles != null && style != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: Semantics(
                    link: true,
                    excludeSemantics: true,
                    label: 'Map credits',
                    onTap: () => _openCredits(context, tiles),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => _openCredits(context, tiles),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Align(
                              alignment: Alignment.bottomRight,
                              widthFactor: 1,
                              heightFactor: 1,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                // The licence text must show in full: it
                                // shrinks to fit instead of being cut.
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.bottomRight,
                                  child: Text(
                                    tiles.attribution,
                                    maxLines: 1,
                                    style: theme.mapCreditStyle,
                                  ),
                                ),
                              ),
                            ),
                          ),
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
    if (pace == null) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        card,
        const SizedBox(height: 6),
        Text(
          'Green is your faster pace, orange your slower',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor),
        ),
      ],
    );
  }
}

/// A 2 by 2 chequered flag face: ink in the top-left and bottom-right.
class _ChequerPainter extends CustomPainter {
  const _ChequerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / 2;
    final h = size.height / 2;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = BeyondRepPalette.mapMarkerWhite,
    );
    final ink = Paint()..color = _markerInk;
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), ink);
    canvas.drawRect(Rect.fromLTWH(w, h, w, h), ink);
  }

  @override
  bool shouldRepaint(_ChequerPainter oldDelegate) => false;
}
