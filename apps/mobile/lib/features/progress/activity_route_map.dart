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
import 'route_map_full_page.dart';
import 'route_map_tiles.dart';

/// Opens [uri] outside the app; returns false when nothing could open it.
typedef RouteLinkOpener = Future<bool> Function(Uri uri);

Future<bool> defaultRouteLinkOpener(Uri uri) =>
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
/// (orange); null (no usable time) is the neutral copper.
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

/// The lines of [segments] (empty segments dropped, a gap never bridged).
List<List<LatLng>> _routeLines(List<List<RouteFix>> segments) => [
  for (final s in segments)
    if (s.isNotEmpty) [for (final f in s) LatLng(f.latitude, f.longitude)],
];

/// Every point of [segments], in order.
List<LatLng> routeMapPoints(List<List<RouteFix>> segments) => [
  for (final l in _routeLines(segments)) ...l,
];

/// The camera fit shared by the card and the full-screen map.
CameraFit routeMapFit(List<LatLng> points) => CameraFit.coordinates(
  coordinates: points,
  padding: const EdgeInsets.all(28),
  maxZoom: 17,
);

/// The map itself: background, vector tiles, route lines and the start and
/// finish markers. Still (no gestures) unless [interactive]. It never takes
/// keyboard focus.
class RouteMapView extends ConsumerWidget {
  const RouteMapView({
    required this.segments,
    this.pace,
    this.interactive = false,
    this.controller,
    this.onMovedByGesture,
    super.key,
  });

  final List<List<RouteFix>> segments;
  final RoutePace? pace;
  final bool interactive;
  final MapController? controller;
  final VoidCallback? onMovedByGesture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final style = ref.watch(routeMapStyleProvider(theme.brightness)).value;
    final core = dark ? _routeDark : _routeLight;
    final outline = dark ? _routeOutlineDark : _routeOutlineLight;
    final lines = _routeLines(segments);
    final points = [for (final l in lines) ...l];
    if (points.isEmpty) return const SizedBox.shrink();
    final fade = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 150);
    final pace = this.pace;
    return ExcludeFocus(
      child: FlutterMap(
        mapController: controller,
        options: MapOptions(
          initialCameraFit: routeMapFit(points),
          minZoom: interactive ? 3 : null,
          maxZoom: interactive ? 18 : null,
          interactionOptions: InteractionOptions(
            flags: interactive
                ? InteractiveFlag.drag |
                      InteractiveFlag.pinchZoom |
                      InteractiveFlag.pinchMove |
                      InteractiveFlag.doubleTapZoom |
                      InteractiveFlag.scrollWheelZoom
                : InteractiveFlag.none,
            // Reduced motion: a double tap jumps instead of animating.
            doubleTapZoomDuration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            keyboardOptions: KeyboardOptions.disabled(),
            cursorKeyboardRotationOptions:
                CursorKeyboardRotationOptions.disabled(),
          ),
          onPositionChanged: (_, hasGesture) {
            if (hasGesture) onMovedByGesture?.call();
          },
          // The style's land colour: what shows while tiles load, offline,
          // or when the style never loaded.
          backgroundColor: dark ? routeMapLandDark : routeMapLandLight,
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
                Polyline(points: l, color: outline, strokeWidth: 6.5),
                if (pace == null)
                  Polyline(points: l, color: core, strokeWidth: 3.5),
              ],
              if (pace != null)
                for (final c in pace.chunks)
                  Polyline(
                    points: [
                      for (final f in c.points) LatLng(f.latitude, f.longitude),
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
                    child: CustomPaint(painter: const _ChequerPainter()),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The tiny credit line that opens the full credits sheet. Callers show it
/// only while tiles are drawn: the credit is for their data.
class RouteMapCredit extends StatelessWidget {
  const RouteMapCredit({
    required this.tiles,
    required this.openLink,
    super.key,
  });

  final RouteMapTiles tiles;
  final RouteLinkOpener openLink;

  void _openCredits(BuildContext context) {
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
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomRight,
      child: Semantics(
        link: true,
        excludeSemantics: true,
        label: 'Map credits',
        onTap: () => _openCredits(context),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => _openCredits(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Align(
                  alignment: Alignment.bottomRight,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    // The licence text must show in full: it shrinks to fit
                    // instead of being cut.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomRight,
                      child: Text(
                        tiles.attribution,
                        maxLines: 1,
                        style: Theme.of(context).mapCreditStyle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The pace legend line shared by the card and the full-screen map.
const routePaceLegend = 'Green is your faster pace, orange your slower';

/// The screen-reader label of the map, shared by the card and the full page.
String routeMapLabel(RoutePace? pace) => pace == null
    ? 'Route map with start and finish marked'
    : 'Route map, coloured by pace';

/// A still map of a recorded route on vector tiles: one line per segment (a
/// gap is never bridged), a start and a finish marker, and a tiny credit
/// that opens the full credits when tiles show. With a [title] the whole card
/// opens the full-screen map.
class ActivityRouteMap extends ConsumerWidget {
  const ActivityRouteMap({
    required this.segments,
    this.pace,
    this.height = 220,
    this.title,
    this.openLink = defaultRouteLinkOpener,
    super.key,
  });

  final List<List<RouteFix>> segments;
  final RoutePace? pace;
  final double height;
  final String? title;
  final RouteLinkOpener openLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = ref.watch(routeMapTilesProvider);
    final theme = Theme.of(context);
    final style = ref.watch(routeMapStyleProvider(theme.brightness)).value;
    if (routeMapPoints(segments).isEmpty) return SizedBox(height: height);

    final pace = this.pace;
    final title = this.title;
    final view = RouteMapView(segments: segments, pace: pace);
    final label = routeMapLabel(pace);
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                container: true,
                button: title != null,
                label: title == null
                    ? label
                    : '$label. Tap to open the full map.',
                excludeSemantics: true,
                onTap: title == null ? null : () => _openFull(context, title),
                child: title == null
                    ? view
                    : Stack(
                        children: [
                          Positioned.fill(child: IgnorePointer(child: view)),
                          Positioned.fill(
                            child: Material(
                              type: MaterialType.transparency,
                              child: InkWell(
                                onTap: () => _openFull(context, title),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            // Only when tiles are drawn: the credit is for their data.
            if (tiles != null && style != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: RouteMapCredit(tiles: tiles, openLink: openLink),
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
          routePaceLegend,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor),
        ),
      ],
    );
  }

  void _openFull(BuildContext context, String title) => pushNsFullPage<void>(
    context,
    builder: (_) => RouteMapFullPage(
      title: title,
      segments: segments,
      pace: pace,
      openLink: openLink,
    ),
  );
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
