import 'activity.dart';

/// "5.20 km", or a dash when there is no distance.
String formatDistanceKm(int? meters) =>
    meters == null ? '—' : '${(meters / 1000).toStringAsFixed(2)} km';

/// Pace or speed for a saved activity: per km for walk, run and hike, km/h
/// for cycle, per 100 m for swim. Null without a distance and moving time,
/// and for sports.
String? formatPace(ActivitySummary a) {
  final meters = a.distanceMeters;
  final seconds = a.movingSeconds;
  if (meters == null || meters <= 0 || seconds == null || seconds <= 0) {
    return null;
  }
  String minutesSeconds(double perUnit) {
    final total = perUnit.round();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  switch (a.kind) {
    case ActivityKind.walk || ActivityKind.run || ActivityKind.hike:
      return '${minutesSeconds(seconds / (meters / 1000))} /km';
    case ActivityKind.cycle:
      return '${(meters / 1000 / (seconds / 3600)).toStringAsFixed(1)} km/h';
    case ActivityKind.swim:
      return '${minutesSeconds(seconds / (meters / 100))} /100 m';
    default:
      return null;
  }
}

/// "Speed" for a cycle, "Pace" for everything else with a pace.
String paceLabel(ActivityKind kind) =>
    kind == ActivityKind.cycle ? 'Speed' : 'Pace';

/// Shortest distance a person can type (10 m); the engine and server accept 1 m.
const minTypedDistanceMeters = 10;

/// Typed kilometres ("5.2" or "5,2") to whole metres. Null when empty, not a
/// number, or outside [minTypedDistanceMeters] to [maxActivityDistanceMeters].
int? parseDistanceKm(String text) {
  final cleaned = text.trim().replaceAll(',', '.');
  if (cleaned.isEmpty) return null;
  final km = double.tryParse(cleaned);
  if (km == null || !km.isFinite) return null;
  final meters = (km * 1000).round();
  if (meters < minTypedDistanceMeters || meters > maxActivityDistanceMeters) {
    return null;
  }
  return meters;
}
