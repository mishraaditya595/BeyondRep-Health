/// Pure GPS route tracking for outdoor activities: filters raw fixes, sums
/// distance, detects auto-pause and measures current speed. No platform or
/// storage access; route data never leaves the phone.
library;

import 'dart:math';

import 'activity.dart';

const _earthRadiusMeters = 6371008.8;

/// Great-circle distance in metres.
double haversineMeters(double lat1, double lon1, double lat2, double lon2) {
  final p1 = lat1 * pi / 180;
  final p2 = lat2 * pi / 180;
  final dLat = p2 - p1;
  final dLon = (lon2 - lon1) * pi / 180;
  final a = pow(sin(dLat / 2), 2) + cos(p1) * cos(p2) * pow(sin(dLon / 2), 2);
  return 2 * _earthRadiusMeters * asin(min(1.0, sqrt(a)));
}

/// One raw position reading. `timeMs` is UTC epoch milliseconds.
class RouteFix {
  const RouteFix({
    required this.latitude,
    required this.longitude,
    required this.timeMs,
    required this.accuracyMeters,
  });

  final double latitude;
  final double longitude;
  final int timeMs;
  final double accuracyMeters;
}

/// An accepted fix; `startsSegment` is true when no distance joins it to the
/// previous point (first fix, after a break, restore or re-anchor).
class RoutePoint {
  const RoutePoint(this.fix, {this.startsSegment = false});
  final RouteFix fix;
  final bool startsSegment;
}

/// Per-kind filter limits.
class RouteTuning {
  const RouteTuning({
    required this.maxAccuracyMeters,
    required this.maxSpeedMps,
    required this.autoPauseBelowMps,
    this.autoPauseAfterMs = 10000,
    this.paceWindowMs = 30000,
    this.minChordMeters = 2,
    this.chordAccuracyFactor = 0.5,
    this.chordUsesNewestAccuracy = false,
  });

  final double maxAccuracyMeters;
  final double maxSpeedMps;
  final double autoPauseBelowMps;
  final int autoPauseAfterMs;
  final int paceWindowMs;

  /// Moves shorter than `max(minChordMeters, chordAccuracyFactor * accuracy)`
  /// are jitter. Walking uses the newest fix's accuracy alone, the others the
  /// worse of anchor and newest.
  final double minChordMeters;
  final double chordAccuracyFactor;
  final bool chordUsesNewestAccuracy;

  double minChord(double anchorAccuracy, double fixAccuracy) {
    final accuracy = chordUsesNewestAccuracy
        ? fixAccuracy
        : max(anchorAccuracy, fixAccuracy);
    return max(minChordMeters, chordAccuracyFactor * accuracy);
  }

  /// Throws [ArgumentError] for kinds that have no route (swim, sports).
  static RouteTuning forKind(ActivityKind kind) => switch (kind) {
    ActivityKind.walk || ActivityKind.hike => const RouteTuning(
      maxAccuracyMeters: 25,
      maxSpeedMps: 4,
      autoPauseBelowMps: 0.5,
      minChordMeters: 5,
      chordAccuracyFactor: 1,
      chordUsesNewestAccuracy: true,
    ),
    ActivityKind.run => const RouteTuning(
      maxAccuracyMeters: 25,
      maxSpeedMps: 12,
      autoPauseBelowMps: 0.8,
    ),
    ActivityKind.cycle => const RouteTuning(
      maxAccuracyMeters: 25,
      maxSpeedMps: 30,
      autoPauseBelowMps: 1.5,
    ),
    _ => throw ArgumentError.value(kind, 'kind', 'has no route tracking'),
  };
}

/// What survives a process death.
class RouteTrackerSnapshot {
  const RouteTrackerSnapshot({
    required this.distanceMeters,
    required this.autoPausedMs,
    this.lastAccepted,
  });
  final double distanceMeters;
  final int autoPausedMs;
  final RouteFix? lastAccepted;
}

enum RouteFixVerdict { accepted, inaccurate, jitter, implausible }

class RouteTracker {
  RouteTracker(this.tuning, {RouteTrackerSnapshot? restored}) {
    if (restored != null) {
      _distance = restored.distanceMeters;
      _autoPausedMs = restored.autoPausedMs;
      _lastAccepted = restored.lastAccepted;
      _lastTimeMs = restored.lastAccepted?.timeMs;
    }
  }

  static const _reanchorAfter = 5;
  static const _staleSpeedMs = 10000;
  static const _smoothingFixes = 5;
  static const _smoothingSpanMs = 10000;

  final RouteTuning tuning;
  double _distance = 0;
  int _autoPausedMs = 0;
  // The anchor and every measured point are smoothed positions.
  RouteFix? _anchor;
  RouteFix? _lastAccepted;
  // Newest smoothed point, measured or not; `settle` counts the tail to it.
  RouteFix? _latest;
  int? _lastTimeMs;
  int? _lastFixAtMs;
  double? _lastAccuracy;
  int? _pauseStartMs;
  int _lastStillMs = 0;
  // Where the person stopped: the smoothed point when the pause began.
  RouteFix? _pauseCentre;
  final List<RoutePoint> _buffer = [];
  final List<RouteFix> _recent = [];
  final List<RouteFix> _window = [];
  final List<RouteFix> _implausible = [];
  // Accepted points of the pace window with the running distance at each.
  final List<(RouteFix, double)> _pace = [];

  double get distanceMeters => _distance;
  bool get autoPaused => _pauseStartMs != null;
  int? get lastFixAtMs => _lastFixAtMs;
  double? get lastAccuracyMeters => _lastAccuracy;

  int autoPausedMsAt(int nowMs) {
    final start = _pauseStartMs;
    return _autoPausedMs + (start == null ? 0 : max(0, nowMs - start));
  }

  RouteTrackerSnapshot snapshot() => RouteTrackerSnapshot(
    distanceMeters: _distance,
    autoPausedMs: _pauseStartMs == null
        ? _autoPausedMs
        : autoPausedMsAt(_lastTimeMs ?? _pauseStartMs!),
    lastAccepted: _lastAccepted,
  );

  List<RoutePoint> takeAccepted() {
    final out = List<RoutePoint>.unmodifiable(_buffer);
    _buffer.clear();
    return out;
  }

  /// Counts the tail between the anchor and the newest smoothed point, which
  /// the chord gate held back. Call when the activity finishes.
  void settle() {
    final anchor = _anchor;
    final latest = _latest;
    if (autoPaused || anchor == null || latest == null) return;
    final d = _between(anchor, latest);
    if (d > max(2.0, 0.5 * latest.accuracyMeters)) _accept(latest, d);
  }

  void breakSegment() {
    settle();
    _closePause(_lastTimeMs);
    _anchor = null;
    _latest = null;
    _recent.clear();
    _window.clear();
    _implausible.clear();
    _pace.clear();
  }

  double? currentSpeedMps(int nowMs) {
    if (autoPaused || _pace.isEmpty) return null;
    if (nowMs - _pace.last.$1.timeMs > _staleSpeedMs) return null;
    final inWindow = _pace
        .where((e) => e.$1.timeMs >= nowMs - tuning.paceWindowMs)
        .toList();
    if (inWindow.length < 2) return null;
    final span = inWindow.last.$1.timeMs - inWindow.first.$1.timeMs;
    if (span <= 0) return null;
    return (inWindow.last.$2 - inWindow.first.$2) * 1000 / span;
  }

  RouteFixVerdict add(RouteFix fix) {
    final previousTime = _lastTimeMs;
    if (previousTime != null && fix.timeMs <= previousTime) {
      return RouteFixVerdict.inaccurate;
    }
    _lastTimeMs = fix.timeMs;
    _lastFixAtMs = fix.timeMs;
    _lastAccuracy = fix.accuracyMeters;
    if (fix.accuracyMeters > tuning.maxAccuracyMeters) {
      return RouteFixVerdict.inaccurate;
    }

    final anchor = _anchor;
    if (anchor == null) {
      _startSegment(fix);
      return RouteFixVerdict.accepted;
    }

    final point = _smooth(fix);
    final d = _between(anchor, point);
    final dtSeconds = (point.timeMs - anchor.timeMs) / 1000;
    final paused = _pauseStartMs;
    final jitterLimit = tuning.minChord(
      anchor.accuracyMeters,
      fix.accuracyMeters,
    );

    if (paused != null) {
      if (d < max(10.0, 2 * fix.accuracyMeters)) {
        _remember(fix);
        _latest = point;
        if (_between(_pauseCentre ?? anchor, fix) <
            max(3.0, 0.3 * fix.accuracyMeters)) {
          _lastStillMs = fix.timeMs;
        }
        return RouteFixVerdict.jitter;
      }
      if (d / dtSeconds > tuning.maxSpeedMps) return _implausibleFix(fix);
      // The person stopped moving when the last still fix arrived; the walk
      // away since then is not paused time.
      _closePause(_lastStillMs);
      _window.clear();
      _pace.clear();
      _remember(fix);
      _latest = point;
      _accept(point, d);
      return RouteFixVerdict.accepted;
    }

    if (d < jitterLimit) {
      _remember(fix);
      _latest = point;
      _pushWindow(point);
      _evaluateAutoPause();
      return RouteFixVerdict.jitter;
    }
    if (d / dtSeconds > tuning.maxSpeedMps) return _implausibleFix(fix);
    _remember(fix);
    _latest = point;
    _accept(point, d);
    _pushWindow(point);
    _evaluateAutoPause();
    return RouteFixVerdict.accepted;
  }

  void _remember(RouteFix fix) {
    _recent.add(fix);
    if (_recent.length > _smoothingFixes) _recent.removeAt(0);
  }

  /// Accuracy-weighted (1 / accuracy squared) mean position of the recent
  /// accurate fixes and `fix`, stamped with the newest fix's time.
  RouteFix _smooth(RouteFix fix) {
    // Fixes older than the smoothing span (a tunnel gap) do not drag the
    // position back.
    final fresh = [
      for (final f in _recent)
        if (f.timeMs >= fix.timeMs - _smoothingSpanMs) f,
      fix,
    ];
    final used = fresh.length > _smoothingFixes
        ? fresh.sublist(fresh.length - _smoothingFixes)
        : fresh;
    var weights = 0.0;
    var lat = 0.0;
    var lon = 0.0;
    for (final f in used) {
      final a = max(1.0, f.accuracyMeters);
      final w = 1 / (a * a);
      weights += w;
      lat += w * f.latitude;
      lon += w * f.longitude;
    }
    return RouteFix(
      latitude: lat / weights,
      longitude: lon / weights,
      timeMs: fix.timeMs,
      accuracyMeters: fix.accuracyMeters,
    );
  }

  double _between(RouteFix a, RouteFix b) =>
      haversineMeters(a.latitude, a.longitude, b.latitude, b.longitude);

  void _startSegment(RouteFix fix) {
    _anchor = fix;
    _latest = fix;
    _lastAccepted = fix;
    _implausible.clear();
    _recent
      ..clear()
      ..add(fix);
    _window
      ..clear()
      ..add(fix);
    _pace
      ..clear()
      ..add((fix, _distance));
    _buffer.add(RoutePoint(fix, startsSegment: true));
  }

  void _accept(RouteFix fix, double d) {
    _distance += d;
    _anchor = fix;
    _lastAccepted = fix;
    _implausible.clear();
    _pace.add((fix, _distance));
    final cutoff = fix.timeMs - tuning.paceWindowMs;
    while (_pace.length > 2 && _pace[1].$1.timeMs < cutoff) {
      _pace.removeAt(0);
    }
    _buffer.add(RoutePoint(fix));
  }

  RouteFixVerdict _implausibleFix(RouteFix fix) {
    if (_implausible.isNotEmpty) {
      final prev = _implausible.last;
      final dt = (fix.timeMs - prev.timeMs) / 1000;
      if (_between(prev, fix) / dt > tuning.maxSpeedMps) _implausible.clear();
    }
    // Jitter or inaccurate fixes in between do not reset this count.
    _implausible.add(fix);
    if (_implausible.length >= _reanchorAfter) {
      _closePause(fix.timeMs);
      _startSegment(fix);
    }
    return RouteFixVerdict.implausible;
  }

  void _pushWindow(RouteFix fix) {
    _window.add(fix);
    while (_window.length >= 2 &&
        _window[1].timeMs <= fix.timeMs - tuning.autoPauseAfterMs) {
      _window.removeAt(0);
    }
  }

  void _evaluateAutoPause() {
    if (_window.length < 2) return;
    final oldest = _window.first;
    final newest = _window.last;
    final span = newest.timeMs - oldest.timeMs;
    if (span < tuning.autoPauseAfterMs) return;
    final speed = _between(oldest, newest) * 1000 / span;
    if (speed < tuning.autoPauseBelowMps) {
      _pauseStartMs = oldest.timeMs;
      _lastStillMs = newest.timeMs;
      _pauseCentre = newest;
    }
  }

  void _closePause(int? atMs) {
    final start = _pauseStartMs;
    if (start == null) return;
    _autoPausedMs += max(0, (atMs ?? start) - start);
    _pauseStartMs = null;
  }
}
