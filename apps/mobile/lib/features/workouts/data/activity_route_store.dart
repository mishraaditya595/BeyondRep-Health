import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/objectbox_store_provider.dart';
import '../../../objectbox.g.dart';
import '../domain/activity.dart';
import '../domain/route_tracking.dart';
import '../domain/workout_models.dart' show WorkoutStatus;
import 'activity_route_entities.dart';
import 'workout_entities.dart';

final activityRouteStoreProvider = Provider<ObjectBoxActivityRouteStore>(
  (ref) => ObjectBoxActivityRouteStore(ref.watch(objectBoxStoreProvider)),
);

/// Packs route points four int32 per point: latitude and longitude in 1e-7
/// degrees (about 1 cm), deciseconds since the session start, and accuracy in
/// decimetres.
abstract final class RoutePointCodec {
  static Int32List pack(List<RouteFix> fixes, int sessionStartMs) {
    final out = Int32List(fixes.length * 4);
    for (var i = 0; i < fixes.length; i++) {
      final f = fixes[i];
      out[i * 4] = (f.latitude * 1e7).round();
      out[i * 4 + 1] = (f.longitude * 1e7).round();
      out[i * 4 + 2] = ((f.timeMs - sessionStartMs) / 100).round();
      out[i * 4 + 3] = (f.accuracyMeters * 10).round();
    }
    return out;
  }

  static List<RouteFix> unpack(List<int> packed, int sessionStartMs) {
    return [
      for (var i = 0; i + 3 < packed.length; i += 4)
        RouteFix(
          latitude: packed[i] / 1e7,
          longitude: packed[i + 1] / 1e7,
          timeMs: sessionStartMs + packed[i + 2] * 100,
          accuracyMeters: packed[i + 3] / 10,
        ),
    ];
  }
}

/// Removes an activity's route header and chunks. Call only inside a write
/// transaction, next to the change that deletes or discards the session.
void deleteActivityRouteInTransaction(Store store, String sessionUuid) {
  final headers = store.box<ActivityRouteEntity>();
  final chunks = store.box<ActivityRouteChunkEntity>();
  final headerQuery = headers
      .query(ActivityRouteEntity_.sessionUuid.equals(sessionUuid))
      .build();
  final chunkQuery = chunks
      .query(ActivityRouteChunkEntity_.sessionUuid.equals(sessionUuid))
      .build();
  try {
    headers.removeMany(headerQuery.findIds());
    chunks.removeMany(chunkQuery.findIds());
  } finally {
    headerQuery.close();
    chunkQuery.close();
  }
}

/// Phone-only GPS route storage for outdoor activities. Nothing here is ever
/// part of an outbox payload, export or log.
class ObjectBoxActivityRouteStore {
  ObjectBoxActivityRouteStore(Store store)
    : _store = store,
      _sessions = store.box<WorkoutSessionEntity>(),
      _headers = store.box<ActivityRouteEntity>(),
      _chunks = store.box<ActivityRouteChunkEntity>();

  final Store _store;
  final Box<WorkoutSessionEntity> _sessions;
  final Box<ActivityRouteEntity> _headers;
  final Box<ActivityRouteChunkEntity> _chunks;

  ActivityRouteEntity? _header(String sessionUuid) {
    final query = _headers
        .query(ActivityRouteEntity_.sessionUuid.equals(sessionUuid))
        .build();
    try {
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  /// Writes [points] and the tracker [snapshot] in one transaction. Returns
  /// false and writes nothing unless the session is an outdoor activity that
  /// is in progress or paused. A point that starts a segment anywhere but
  /// first splits the write into two chunks.
  bool appendCheckpoint(
    String sessionUuid, {
    required List<RoutePoint> points,
    required RouteTrackerSnapshot snapshot,
  }) {
    return _store.runInTransaction(TxMode.write, () {
      final sessionQuery = _sessions
          .query(WorkoutSessionEntity_.uuid.equals(sessionUuid))
          .build();
      final WorkoutSessionEntity? session;
      try {
        session = sessionQuery.findFirst();
      } finally {
        sessionQuery.close();
      }
      if (session == null ||
          session.deletedAtMs != null ||
          ActivityKind.fromWire(session.activityKind) == null ||
          session.activityIndoor != false ||
          (session.status != WorkoutStatus.inProgress.name &&
              session.status != WorkoutStatus.paused.name)) {
        return false;
      }
      final header =
          _header(sessionUuid) ??
          ActivityRouteEntity(sessionUuid: sessionUuid, updatedAtMs: 0);
      var sequence = header.chunkCount;
      void flush(List<RoutePoint> run, {required bool startsSegment}) {
        if (run.isEmpty) return;
        _chunks.put(
          ActivityRouteChunkEntity(
            sessionUuid: sessionUuid,
            sequence: sequence++,
            startsSegment: startsSegment,
            points: RoutePointCodec.pack([
              for (final p in run) p.fix,
            ], session!.startedAtMs),
          ),
        );
      }

      var run = <RoutePoint>[];
      var runStarts = false;
      for (var i = 0; i < points.length; i++) {
        final p = points[i];
        if (i == 0) {
          runStarts = p.startsSegment;
        } else if (p.startsSegment) {
          flush(run, startsSegment: runStarts);
          run = <RoutePoint>[];
          runStarts = true;
        }
        run.add(p);
      }
      flush(run, startsSegment: runStarts);

      final last = snapshot.lastAccepted;
      header
        ..distanceMeters = snapshot.distanceMeters
        ..autoPausedMs = snapshot.autoPausedMs
        ..chunkCount = sequence
        ..lastLatitude = last?.latitude
        ..lastLongitude = last?.longitude
        ..lastFixAtMs = last?.timeMs
        ..lastAccuracyMeters = last?.accuracyMeters
        ..updatedAtMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      _headers.put(header);
      return true;
    });
  }

  /// The tracker state last written for [sessionUuid], or null when none.
  RouteTrackerSnapshot? readSnapshot(String sessionUuid) {
    final header = _header(sessionUuid);
    if (header == null) return null;
    final lat = header.lastLatitude;
    final lon = header.lastLongitude;
    final at = header.lastFixAtMs;
    final accuracy = header.lastAccuracyMeters;
    return RouteTrackerSnapshot(
      distanceMeters: header.distanceMeters,
      autoPausedMs: header.autoPausedMs,
      lastAccepted: lat == null || lon == null || at == null || accuracy == null
          ? null
          : RouteFix(
              latitude: lat,
              longitude: lon,
              timeMs: at,
              accuracyMeters: accuracy,
            ),
    );
  }

  /// The stored route as ordered segments of fixes.
  List<List<RouteFix>> readSegments(String sessionUuid) {
    final sessionQuery = _sessions
        .query(WorkoutSessionEntity_.uuid.equals(sessionUuid))
        .build();
    final WorkoutSessionEntity? session;
    try {
      session = sessionQuery.findFirst();
    } finally {
      sessionQuery.close();
    }
    if (session == null) return const [];
    final chunkQuery = _chunks
        .query(ActivityRouteChunkEntity_.sessionUuid.equals(sessionUuid))
        .order(ActivityRouteChunkEntity_.sequence)
        .build();
    final List<ActivityRouteChunkEntity> chunks;
    try {
      chunks = chunkQuery.find();
    } finally {
      chunkQuery.close();
    }
    final segments = <List<RouteFix>>[];
    for (final chunk in chunks) {
      if (chunk.startsSegment || segments.isEmpty) segments.add([]);
      segments.last.addAll(
        RoutePointCodec.unpack(chunk.points, session.startedAtMs),
      );
    }
    return segments;
  }
}
