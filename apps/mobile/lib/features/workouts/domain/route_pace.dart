/// Pace position for each ~30 m piece of a stored route, used to colour the
/// route line from fast to slow. Pure; reads only the segments the route
/// recorder already keeps. Nothing here is stored or sent anywhere.
library;

import 'dart:math' as math;

import 'route_tracking.dart';

/// One coloured piece of the route line. [points] holds at least two fixes;
/// boundary points are interpolated, so consecutive chunks of a segment share
/// their end point.
class PaceChunk {
  const PaceChunk({required this.points, required this.t});

  final List<RouteFix> points;

  /// 0 (fastest) to 1 (slowest), snapped to one of [paceSteps] steps, or null
  /// when the segment has no usable time.
  final double? t;
}

class RoutePace {
  RoutePace(this.chunks) : assert(chunks.isNotEmpty);

  /// In route order.
  final List<PaceChunk> chunks;
}

const paceSteps = 12;

const _minRouteMeters = 400.0;
const _chunkMeters = 30.0;
const _maxChunks = 400;
const _windowMeters = 100.0;
const _minSpreadRatio = 1.03;

/// Cuts each segment into pieces and positions each piece's pace between the
/// 5th and 95th percentile of the route. Returns null when pace colouring
/// does not apply: more than 400 usable segments (segments with at least 2
/// fixes and some distance; each needs a chunk), under 400 m, timestamps that
/// go backwards or no time passing at all, or fast and slow within 3% of each
/// other.
///
/// A step's counted time is capped at the time needed at the auto-pause speed,
/// as in [routeSplits], so an auto-pause stop does not read as slow. Steps
/// with no distance are skipped. Nothing is joined across a segment gap.
RoutePace? routePace(List<List<RouteFix>> segments, RouteTuning tuning) {
  final tracks = <_Track>[];
  var total = 0.0;
  for (final segment in segments) {
    for (var i = 1; i < segment.length; i++) {
      if (segment[i].timeMs < segment[i - 1].timeMs) return null;
    }
    final track = _Track.of(segment, tuning);
    if (track == null) continue;
    tracks.add(track);
    total += track.length;
  }
  if (total < _minRouteMeters) return null;
  if (tracks.every((t) => t.movingMs <= 0)) return null;

  final chunkMeters = _chunkLength(tracks, total);
  if (chunkMeters == null) return null;
  final raw = <_RawChunk>[];
  final paces = <double>[];
  for (var s = 0; s < tracks.length; s++) {
    final track = tracks[s];
    final count = _chunkCount(track.length, chunkMeters);
    final step = track.length / count;
    for (var i = 0; i < count; i++) {
      final from = i * step;
      final to = i == count - 1 ? track.length : (i + 1) * step;
      final pace = track.movingMs <= 0 ? null : track.paceAround(from, to);
      if (pace != null) paces.add(pace);
      raw.add(_RawChunk(s, track.pointsBetween(from, to), pace));
    }
  }
  if (paces.isEmpty) return null;

  paces.sort();
  final fast = _percentile(paces, 0.05);
  final slow = _percentile(paces, 0.95);
  if (slow <= fast * _minSpreadRatio) return null;

  final chunks = <PaceChunk>[];
  var lastSegment = -1;
  for (final chunk in raw) {
    final pace = chunk.pace;
    final double? t = pace == null
        ? null
        : (((pace - fast) / (slow - fast)).clamp(0.0, 1.0) * (paceSteps - 1))
                  .round() /
              (paceSteps - 1);
    if (chunks.isNotEmpty && chunk.segment == lastSegment) {
      final previous = chunks.last;
      if (previous.t == t) {
        chunks[chunks.length - 1] = PaceChunk(
          points: [...previous.points, ...chunk.points.skip(1)],
          t: t,
        );
        continue;
      }
    }
    lastSegment = chunk.segment;
    chunks.add(PaceChunk(points: chunk.points, t: t));
  }
  return RoutePace(chunks);
}

int _chunkCount(double length, double chunkMeters) =>
    math.max(1, (length / chunkMeters).ceil());

int _totalChunks(List<_Track> tracks, double chunkMeters) =>
    tracks.fold(0, (n, t) => n + _chunkCount(t.length, chunkMeters));

/// The shortest chunk length, at least 30 m, that keeps the whole route within
/// 400 chunks. Null when even one chunk per segment is too many.
double? _chunkLength(List<_Track> tracks, double total) {
  if (tracks.length > _maxChunks) return null;
  if (_totalChunks(tracks, _chunkMeters) <= _maxChunks) return _chunkMeters;
  var low = _chunkMeters;
  var high = total;
  for (var i = 0; i < 40; i++) {
    final mid = (low + high) / 2;
    if (_totalChunks(tracks, mid) <= _maxChunks) {
      high = mid;
    } else {
      low = mid;
    }
  }
  return high;
}

/// Nearest-rank percentile of an ascending, non-empty list.
double _percentile(List<double> sorted, double p) {
  final rank = (p * sorted.length).ceil().clamp(1, sorted.length);
  return sorted[rank - 1];
}

class _RawChunk {
  const _RawChunk(this.segment, this.points, this.pace);

  final int segment;
  final List<RouteFix> points;
  final double? pace;
}

/// One segment with cumulative distance and capped moving time per fix.
class _Track {
  _Track._(this.fixes, this.distance, this.moving);

  final List<RouteFix> fixes;
  final List<double> distance;
  final List<double> moving;

  double get length => distance.last;
  double get movingMs => moving.last;

  /// Null for a segment with under two fixes or no distance.
  static _Track? of(List<RouteFix> fixes, RouteTuning tuning) {
    if (fixes.length < 2) return null;
    final distance = <double>[0];
    final moving = <double>[0];
    for (var i = 1; i < fixes.length; i++) {
      final a = fixes[i - 1];
      final b = fixes[i];
      final d = haversineMeters(
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
      );
      if (d <= 0) {
        distance.add(distance.last);
        moving.add(moving.last);
        continue;
      }
      final dt = math.max(0, b.timeMs - a.timeMs).toDouble();
      final cap = d / tuning.autoPauseBelowMps * 1000;
      distance.add(distance.last + d);
      moving.add(moving.last + math.min(dt, cap));
    }
    if (distance.last <= 0) return null;
    return _Track._(fixes, distance, moving);
  }

  /// First index whose cumulative distance is at least [d].
  int _index(double d) {
    var lo = 0;
    var hi = distance.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (distance[mid] >= d) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  double _fraction(int i, double d) =>
      (d - distance[i - 1]) / (distance[i] - distance[i - 1]);

  RouteFix _fixAt(double d) {
    final i = _index(d);
    if (i == 0) return fixes.first;
    final f = _fraction(i, d);
    final a = fixes[i - 1];
    final b = fixes[i];
    return RouteFix(
      latitude: a.latitude + (b.latitude - a.latitude) * f,
      longitude: a.longitude + (b.longitude - a.longitude) * f,
      timeMs: (a.timeMs + (b.timeMs - a.timeMs) * f).round(),
      accuracyMeters: a.accuracyMeters,
    );
  }

  double _movingAt(double d) {
    final i = _index(d);
    if (i == 0) return 0;
    return moving[i - 1] + (moving[i] - moving[i - 1]) * _fraction(i, d);
  }

  List<RouteFix> pointsBetween(double from, double to) {
    final points = [_fixAt(from)];
    for (var i = _index(from); i < fixes.length; i++) {
      if (distance[i] <= from) continue;
      if (distance[i] >= to) break;
      points.add(fixes[i]);
    }
    points.add(_fixAt(to));
    return points;
  }

  /// Moving milliseconds per metre over a window about [_windowMeters] long
  /// centred on the chunk and clipped to the segment; the segment's own
  /// average when the segment is shorter than the window.
  double paceAround(double from, double to) {
    if (length < _windowMeters) return movingMs / length;
    final centre = (from + to) / 2;
    final start = math.max(0.0, centre - _windowMeters / 2);
    final end = math.min(length, centre + _windowMeters / 2);
    return (_movingAt(end) - _movingAt(start)) / (end - start);
  }
}
