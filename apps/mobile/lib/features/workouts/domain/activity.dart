/// Phone activity kinds (walks, runs, cycles, hikes, swims and sports) saved
/// as BeyondRep workouts. Immutable values; `wire` is the cloud payload value.
library;

/// Longest distance accepted for one activity, in metres.
const maxActivityDistanceMeters = 1000000;

/// Longest moving time accepted for one activity, in seconds (the server
/// accepts at most seven digits).
const maxMovingSeconds = 9999999;

enum ActivityKind {
  walk('walk', 'Walk'),
  run('run', 'Run'),
  cycle('cycle', 'Cycle'),
  hike('hike', 'Hike'),
  swim('swim', 'Swim'),
  football('football', 'Football'),
  cricket('cricket', 'Cricket'),
  basketball('basketball', 'Basketball'),
  tennis('tennis', 'Tennis'),
  badminton('badminton', 'Badminton'),
  otherSport('other_sport', 'Other sport');

  const ActivityKind(this.wire, this.label);
  final String wire;
  final String label;

  /// Null for anything that is not exactly one of the wire values.
  static ActivityKind? fromWire(Object? value) {
    if (value is! String) return null;
    for (final kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }

  bool get isSport => switch (this) {
    football ||
    cricket ||
    basketball ||
    tennis ||
    badminton ||
    otherSport => true,
    _ => false,
  };

  bool get canBeIndoor => this != hike;

  bool get canBeOutdoor => this != swim;

  /// Kinds that can record a GPS route outdoors.
  bool get hasRoute => switch (this) {
    walk || run || cycle || hike => true,
    _ => false,
  };

  bool get takesDistance => !isSport;

  /// Standalone wearable activities are deliberately narrower than phone.
  bool get supportsWatchRecording => hasRoute;

  double get defaultIntensity => switch (this) {
    walk => 0.5,
    hike => 0.6,
    cycle || swim => 0.7,
    _ => 0.8,
  };

  double get defaultMuscleEffort => switch (this) {
    walk => 0.3,
    hike || cycle || swim => 0.6,
    _ => 0.8,
  };

  List<String> get primaryMuscles => switch (this) {
    walk || run => const ['quads', 'hamstrings', 'glutes', 'calves'],
    cycle => const ['quads', 'glutes'],
    hike => const ['quads', 'glutes', 'calves'],
    swim => const ['lats', 'shoulders'],
    tennis || badminton => const ['quads', 'calves', 'shoulders'],
    _ => const ['quads', 'hamstrings', 'glutes', 'calves'],
  };

  List<String> get secondaryMuscles => switch (this) {
    walk || run => const ['abs'],
    cycle => const ['hamstrings', 'calves'],
    hike => const ['hamstrings', 'lowerBack'],
    swim => const ['triceps', 'chest', 'abs'],
    tennis || badminton => const ['forearms', 'glutes', 'obliques'],
    _ => const ['abs'],
  };
}

/// Where a distance came from. `wire` is the cloud payload value.
enum DistanceSource {
  gps('gps'),
  typed('typed'),
  platformMeasured('platform_measured');

  const DistanceSource(this.wire);
  final String wire;

  /// Null for anything that is not exactly one of the wire values.
  static DistanceSource? fromWire(Object? value) {
    if (value is! String) return null;
    for (final source in values) {
      if (source.wire == value) return source;
    }
    return null;
  }
}

/// The activity details of one saved session. Null on a strength session.
class ActivitySummary {
  const ActivitySummary({
    required this.kind,
    required this.indoor,
    this.distanceMeters,
    this.distanceSource,
    this.movingSeconds,
    this.effort,
    this.pausedMs = 0,
    this.pausedAtUtc,
  });

  final ActivityKind kind;
  final bool indoor;
  final int? distanceMeters;
  final DistanceSource? distanceSource;
  final int? movingSeconds;
  final int? effort;

  /// Total milliseconds paused so far. Local only, never synced.
  final int pausedMs;

  /// When the current pause started, or null when not paused. Local only,
  /// never synced.
  final DateTime? pausedAtUtc;

  String get defaultName => switch (kind) {
    ActivityKind.hike => 'Hike',
    ActivityKind.swim => 'Pool swim',
    ActivityKind.walk => indoor ? 'Indoor walk' : 'Outdoor walk',
    ActivityKind.run => indoor ? 'Indoor run' : 'Outdoor run',
    ActivityKind.cycle => indoor ? 'Indoor cycle' : 'Outdoor cycle',
    _ => kind.label,
  };
}
