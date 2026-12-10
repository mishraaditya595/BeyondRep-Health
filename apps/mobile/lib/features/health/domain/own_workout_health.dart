/// Heart rate and active energy Apple Health holds for one BeyondRep watch
/// workout. Read fresh, held in memory only, never stored or uploaded.
class OwnWorkoutHealth {
  const OwnWorkoutHealth({
    this.averageBpm,
    this.maxBpm,
    this.minBpm,
    this.activeKcal,
    this.samples = const [],
  });

  final int? averageBpm;
  final int? maxBpm;
  final int? minBpm;
  final double? activeKcal;

  /// The heart rate samples of the workout in time order, for the graph.
  final List<({DateTime at, int bpm})> samples;

  /// Samples alone do not make it non-empty: they only draw the graph.
  bool get isEmpty =>
      averageBpm == null && maxBpm == null && activeKcal == null;
}
