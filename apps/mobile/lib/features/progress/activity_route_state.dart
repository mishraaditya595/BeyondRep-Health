import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../workouts/data/activity_route_store.dart';
import '../workouts/domain/activity.dart';
import '../workouts/domain/route_pace.dart';
import '../workouts/domain/route_splits.dart';
import '../workouts/domain/route_tracking.dart';

/// The stored GPS route of one finished session with its per-km splits.
class ActivityRouteView {
  const ActivityRouteView({
    required this.segments,
    required this.splits,
    this.pace,
  });

  /// Only segments with at least one fix.
  final List<List<RouteFix>> segments;
  final List<RouteSplit> splits;

  /// Null when pace colouring does not apply to this route.
  final RoutePace? pace;

  int get pointCount => segments.fold(0, (sum, s) => sum + s.length);
}

/// Null when the session has fewer than 2 stored points or its kind has no
/// route.
final activityRouteProvider = Provider.autoDispose
    .family<ActivityRouteView?, ({String sessionUuid, ActivityKind kind})>((
      ref,
      args,
    ) {
      if (!args.kind.hasRoute) return null;
      final segments = ref
          .watch(activityRouteStoreProvider)
          .readSegments(args.sessionUuid)
          .where((s) => s.isNotEmpty)
          .toList();
      final tuning = RouteTuning.forKind(args.kind);
      final view = ActivityRouteView(
        segments: segments,
        splits: routeSplits(segments, tuning),
        pace: routePace(segments, tuning),
      );
      return view.pointCount < 2 ? null : view;
    });
