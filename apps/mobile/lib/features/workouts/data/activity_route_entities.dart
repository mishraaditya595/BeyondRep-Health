import 'dart:typed_data';

import 'package:objectbox/objectbox.dart';

/// Header of one outdoor activity's GPS route. Phone only: never backed up,
/// uploaded, exported or logged. Deleted with its session.
@Entity()
class ActivityRouteEntity {
  @Id()
  int id = 0;

  @Unique()
  @Index()
  String sessionUuid;

  /// Smoothed running total in metres from the route tracker.
  double distanceMeters;

  /// Total milliseconds the tracker auto-paused.
  int autoPausedMs;

  /// Number of route chunks written for this session (next sequence).
  int chunkCount;

  /// The tracker's last accepted (smoothed) fix, null before the first one.
  double? lastLatitude;
  double? lastLongitude;
  int? lastFixAtMs;
  double? lastAccuracyMeters;

  int updatedAtMs;

  ActivityRouteEntity({
    this.id = 0,
    required this.sessionUuid,
    this.distanceMeters = 0,
    this.autoPausedMs = 0,
    this.chunkCount = 0,
    this.lastLatitude,
    this.lastLongitude,
    this.lastFixAtMs,
    this.lastAccuracyMeters,
    required this.updatedAtMs,
  });
}

/// A run of accepted route points inside one segment, packed by
/// `RoutePointCodec`. A chunk starts at a segment boundary or continues the
/// previous chunk's segment. Phone only, like [ActivityRouteEntity].
@Entity()
class ActivityRouteChunkEntity {
  @Id()
  int id = 0;

  @Index()
  String sessionUuid;

  int sequence;

  /// True when the first point begins a new segment (no distance joins it to
  /// the previous chunk).
  bool startsSegment;

  /// Four int32 per point: latitude and longitude in 1e-7 degrees, deciseconds
  /// since the session start, accuracy in decimetres.
  Int32List points;

  ActivityRouteChunkEntity({
    this.id = 0,
    required this.sessionUuid,
    required this.sequence,
    required this.startsSegment,
    required this.points,
  });
}
