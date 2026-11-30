/// Per-kilometre splits from a stored route. Pure; reads only the segments
/// the route recorder already keeps.
library;

import 'dart:math' as math;

import 'route_tracking.dart';

class RouteSplit {
  const RouteSplit({
    required this.number,
    required this.distanceMeters,
    required this.movingMs,
  });

  /// 1-based.
  final int number;

  /// The split length for a full split, less for the last.
  final double distanceMeters;
  final int movingMs;
}

const _minTailMeters = 10.0;

/// Walks consecutive fixes inside each segment only. A step's counted time is
/// capped at the time needed at the auto-pause speed, so a resume step after
/// an auto-pause does not carry the stop. A step that crosses a boundary is
/// divided linearly by distance.
List<RouteSplit> routeSplits(
  List<List<RouteFix>> segments,
  RouteTuning tuning, {
  double splitMeters = 1000,
}) {
  assert(splitMeters > 0);
  final splits = <RouteSplit>[];
  var meters = 0.0;
  var ms = 0.0;
  for (final segment in segments) {
    for (var i = 1; i < segment.length; i++) {
      final a = segment[i - 1];
      final b = segment[i];
      final d = haversineMeters(
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
      );
      if (d <= 0) continue;
      final dt = math.max(0, b.timeMs - a.timeMs).toDouble();
      final moving = dt < d / tuning.autoPauseBelowMps * 1000
          ? dt
          : d / tuning.autoPauseBelowMps * 1000;
      var left = d;
      while (meters + left >= splitMeters) {
        final part = splitMeters - meters;
        ms += moving * part / d;
        splits.add(
          RouteSplit(
            number: splits.length + 1,
            distanceMeters: splitMeters,
            movingMs: ms.round(),
          ),
        );
        left -= part;
        meters = 0;
        ms = 0;
      }
      meters += left;
      ms += moving * left / d;
    }
  }
  if (meters >= _minTailMeters) {
    splits.add(
      RouteSplit(
        number: splits.length + 1,
        distanceMeters: meters,
        movingMs: ms.round(),
      ),
    );
  }
  return splits;
}
