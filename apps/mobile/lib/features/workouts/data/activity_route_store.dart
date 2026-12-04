import 'dart:typed_data';

import 'package:crypto/crypto.dart';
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

enum CompletedRouteImport { stored, duplicate, unknown, rejected }

/// Local GPS route storage for outdoor activities. Nothing here is ever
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

  /// Import a completed watch-owned route into the already account-bound
  /// store. Only call from the account-checking importer in a write
  /// transaction. A committed header and its exact chunks are the durable
  /// evidence for an independent route receipt; never replace existing data.
  CompletedRouteImport importCompletedWatchRouteInTransaction({
    required String sessionUuid,
    required int startedAtMs,
    required int completedAtMs,
    required Uint8List packet,
    required String sha256Hex,
    required int nowMs,
  }) {
    final query = _sessions
        .query(WorkoutSessionEntity_.uuid.equals(sessionUuid))
        .build();
    final WorkoutSessionEntity? session;
    try {
      session = query.findFirst();
    } finally {
      query.close();
    }
    if (session == null) return CompletedRouteImport.unknown;
    if (session.deletedAtMs != null ||
        !const {
          'beyondrep_watch',
          'northstar_phone',
        }.contains(session.origin) ||
        session.status != WorkoutStatus.completed.name ||
        session.activityIndoor != false ||
        !(ActivityKind.fromWire(session.activityKind)?.hasRoute ?? false) ||
        session.startedAtMs != startedAtMs ||
        session.completedAtMs != completedAtMs ||
        completedAtMs < startedAtMs) {
      return CompletedRouteImport.rejected;
    }
    final elapsed = (completedAtMs - startedAtMs) ~/ 100;
    final List<Int32List> segments;
    try {
      segments = ActivityRoutePacket.decode(
        packet,
        sha256Hex: sha256Hex,
        maxElapsedDeciseconds: elapsed,
      );
    } on FormatException {
      return CompletedRouteImport.rejected;
    }

    final existing = _header(sessionUuid);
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
    if (existing != null || chunks.isNotEmpty) {
      if (existing == null || existing.chunkCount != chunks.length) {
        return CompletedRouteImport.rejected;
      }
      final canonical = completedPacket(session);
      if (canonical == null ||
          ActivityRoutePacket.digest(canonical) != sha256Hex) {
        return CompletedRouteImport.rejected;
      }
      return CompletedRouteImport.duplicate;
    }

    for (var i = 0; i < segments.length; i++) {
      _chunks.put(
        ActivityRouteChunkEntity(
          sessionUuid: sessionUuid,
          sequence: i,
          startsSegment: true,
          points: segments[i],
        ),
      );
    }
    final tail = segments.last;
    final last = tail.length - 4;
    _headers.put(
      ActivityRouteEntity(
        sessionUuid: sessionUuid,
        distanceMeters: session.activityDistanceMeters?.toDouble() ?? 0,
        chunkCount: segments.length,
        lastLatitude: tail[last] / 1e7,
        lastLongitude: tail[last + 1] / 1e7,
        lastFixAtMs: startedAtMs + tail[last + 2] * 100,
        lastAccuracyMeters: tail[last + 3] / 10,
        updatedAtMs: nowMs,
      ),
    );
    return CompletedRouteImport.stored;
  }

  /// The phone is authoritative for the completed-workout manifest, including
  /// tombstones. No coordinates are exposed by this query.
  List<WorkoutSessionEntity> routeManifest() =>
      _sessions
          .getAll()
          .where(
            (s) =>
                s.deletedAtMs != null ||
                (s.status == WorkoutStatus.completed.name &&
                    s.activityIndoor == false &&
                    (ActivityKind.fromWire(s.activityKind)?.hasRoute ?? false)),
          )
          .toList()
        // Newest first, so a backfill offers recent routes before old ones.
        ..sort((a, b) {
          final byTime = _manifestAt(b).compareTo(_manifestAt(a));
          return byTime != 0 ? byTime : a.uuid.compareTo(b.uuid);
        });

  /// Watch-recorded workouts deleted at or after [sinceMs], newest deletion
  /// first, so a watch can drop what it still keeps of them. A tombstone has
  /// lost its activity fields, so strength workouts are listed too; a watch
  /// only matches the activities it recorded.
  List<String> deletedWatchActivityIds({
    required int sinceMs,
    int limit = 100,
  }) {
    final query =
        _sessions
            .query(
              WorkoutSessionEntity_.deletedAtMs
                  .greaterOrEqual(sinceMs)
                  .and(WorkoutSessionEntity_.origin.equals('beyondrep_watch')),
            )
            .order(WorkoutSessionEntity_.deletedAtMs, flags: Order.descending)
            .build()
          ..limit = limit;
    try {
      return [for (final s in query.find()) s.uuid];
    } finally {
      query.close();
    }
  }

  static int _manifestAt(WorkoutSessionEntity s) =>
      s.deletedAtMs ?? s.completedAtMs ?? s.startedAtMs;

  /// Only finished, non-deleted route packets leave this account's store.
  Uint8List? completedPacket(WorkoutSessionEntity session) {
    if (session.deletedAtMs != null ||
        session.status != WorkoutStatus.completed.name ||
        session.activityIndoor != false ||
        session.completedAtMs == null) {
      return null;
    }
    final segments = readSegments(session.uuid);
    if (segments.isEmpty) return null;
    try {
      final packet = ActivityRoutePacket.encode([
        for (final segment in segments)
          RoutePointCodec.pack(segment, session.startedAtMs),
      ]);
      ActivityRoutePacket.decode(
        packet,
        sha256Hex: ActivityRoutePacket.digest(packet),
        maxElapsedDeciseconds:
            (session.completedAtMs! - session.startedAtMs) ~/ 100,
      );
      return packet;
    } on FormatException {
      return null;
    }
  }

  /// Purge only the route, never the completed summary or its outbox.
  void purgeRoute(String workoutUuid) => _store.runInTransaction(
    TxMode.write,
    () => deleteActivityRouteInTransaction(_store, workoutUuid),
  );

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
    if (session == null || session.deletedAtMs != null) return const [];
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

/// Wire codec only. The account-bound receiver must also check the paired
/// peer, completed workout identity, receipt and deletion tombstone.
abstract final class ActivityRoutePacket {
  static const maxBytes = 4 * 1024 * 1024;
  static const maxPoints = 200000;
  static const maxSegments = 4096;
  static const maxElapsedDeciseconds = 99999990;
  static const _magic = 0x42524152;

  static void _validate(
    int lat,
    int lon,
    int time,
    int accuracy,
    int previous,
    int limit,
  ) {
    if (lat < -900000000 ||
        lat > 900000000 ||
        lon < -1800000000 ||
        lon > 1800000000 ||
        time < 0 ||
        time < previous ||
        time > limit ||
        accuracy < 0 ||
        accuracy > 250) {
      throw const FormatException('Invalid route packet');
    }
  }

  static String digest(Uint8List bytes) => sha256.convert(bytes).toString();

  static Uint8List encode(List<Int32List> segments) {
    if (segments.isEmpty || segments.length > maxSegments) {
      throw const FormatException('Invalid route packet');
    }
    var total = 0;
    for (final segment in segments) {
      if (segment.isEmpty ||
          segment.length % 4 != 0 ||
          segment.length ~/ 4 > maxPoints - total) {
        throw const FormatException('Invalid route packet');
      }
      total += segment.length ~/ 4;
    }
    final length = 16 + segments.length * 4 + total * 16;
    if (length > maxBytes) {
      throw const FormatException('Invalid route packet');
    }
    final data = ByteData(length);
    var offset = 0;
    void write(int value) {
      data.setInt32(offset, value, Endian.big);
      offset += 4;
    }

    write(_magic);
    write(1);
    write(segments.length);
    write(total);
    var previous = -1;
    for (final segment in segments) {
      write(segment.length ~/ 4);
      for (var i = 0; i < segment.length; i += 4) {
        _validate(
          segment[i],
          segment[i + 1],
          segment[i + 2],
          segment[i + 3],
          previous,
          maxElapsedDeciseconds,
        );
        previous = segment[i + 2];
        for (var j = 0; j < 4; j++) {
          write(segment[i + j]);
        }
      }
    }
    return data.buffer.asUint8List();
  }

  static List<Int32List> decode(
    Uint8List bytes, {
    required String sha256Hex,
    required int maxElapsedDeciseconds,
  }) {
    if (bytes.length < 36 ||
        bytes.length > maxBytes ||
        maxElapsedDeciseconds < 0 ||
        maxElapsedDeciseconds > ActivityRoutePacket.maxElapsedDeciseconds ||
        sha256Hex.length != 64 ||
        digest(bytes) != sha256Hex) {
      throw const FormatException('Invalid route packet');
    }
    final data = ByteData.sublistView(bytes);
    var offset = 0;
    int read() {
      if (offset > bytes.length - 4) {
        throw const FormatException('Invalid route packet');
      }
      final value = data.getInt32(offset, Endian.big);
      offset += 4;
      return value;
    }

    if (read() != _magic || read() != 1) {
      throw const FormatException('Invalid route packet');
    }
    final count = read();
    final total = read();
    if (count < 1 ||
        count > maxSegments ||
        total < 1 ||
        total > maxPoints ||
        count > total ||
        16 + count * 4 + total * 16 != bytes.length) {
      throw const FormatException('Invalid route packet');
    }
    var left = total;
    var previous = -1;
    final result = <Int32List>[];
    for (var s = 0; s < count; s++) {
      final points = read();
      if (points < 1 || points > left) {
        throw const FormatException('Invalid route packet');
      }
      final segment = Int32List(points * 4);
      for (var i = 0; i < segment.length; i += 4) {
        for (var j = 0; j < 4; j++) {
          segment[i + j] = read();
        }
        _validate(
          segment[i],
          segment[i + 1],
          segment[i + 2],
          segment[i + 3],
          previous,
          maxElapsedDeciseconds,
        );
        previous = segment[i + 2];
      }
      left -= points;
      result.add(segment);
    }
    if (left != 0 || offset != bytes.length) {
      throw const FormatException('Invalid route packet');
    }
    return result;
  }
}
