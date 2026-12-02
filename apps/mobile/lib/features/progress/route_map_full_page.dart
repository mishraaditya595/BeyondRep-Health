import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/floating_icon_button.dart';
import '../../core/design/page_header.dart';
import '../workouts/domain/route_pace.dart';
import '../workouts/domain/route_tracking.dart';
import 'activity_route_map.dart';
import 'route_map_tiles.dart';

/// The recorded route on a full-screen map: drag and zoom (no rotation), a
/// re-centre button once the map was moved, the pace legend and the credit.
class RouteMapFullPage extends ConsumerStatefulWidget {
  const RouteMapFullPage({
    required this.title,
    required this.segments,
    this.pace,
    this.openLink = defaultRouteLinkOpener,
    super.key,
  });

  final String title;
  final List<List<RouteFix>> segments;
  final RoutePace? pace;
  final RouteLinkOpener openLink;

  @override
  ConsumerState<RouteMapFullPage> createState() => _RouteMapFullPageState();
}

class _RouteMapFullPageState extends ConsumerState<RouteMapFullPage> {
  final _controller = MapController();
  bool _moved = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _recentre() {
    _controller.fitCamera(routeMapFit(routeMapPoints(widget.segments)));
    setState(() => _moved = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tiles = ref.watch(routeMapTilesProvider);
    final style = ref.watch(routeMapStyleProvider(theme.brightness)).value;
    final pace = widget.pace;
    return Scaffold(
      appBar: AppBar(leading: const NsBackButton(), title: Text(widget.title)),
      body: Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              container: true,
              label: pace == null
                  ? 'Route map with start and finish marked'
                  : 'Route map, coloured by pace',
              excludeSemantics: true,
              child: RouteMapView(
                segments: widget.segments,
                pace: pace,
                interactive: true,
                controller: _controller,
                onMovedByGesture: () {
                  if (!_moved) setState(() => _moved = true);
                },
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Stack(
                children: [
                  if (_moved)
                    Align(
                      alignment: Alignment.topRight,
                      child: NsFloatingIconButton(
                        icon: Icons.center_focus_strong,
                        tooltip: 'Re-centre map',
                        onPressed: _recentre,
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (pace != null)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Text(
                                routePaceLegend,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.mutedColor,
                                ),
                              ),
                            ),
                          ),
                        if (tiles != null && style != null)
                          RouteMapCredit(
                            tiles: tiles,
                            openLink: widget.openLink,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
