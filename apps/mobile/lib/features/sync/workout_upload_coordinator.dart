import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../account/account_auth_controller.dart';
import '../account/account_auth_provider.dart';
import '../programs/data/objectbox_program_outbox.dart';
import '../programs/data/objectbox_program_restore_importer.dart';
import '../programs/application/program_providers.dart';
import '../programs/data/program_restore_transport.dart';
import '../programs/data/program_upload_transport.dart';
import '../programs/domain/program_remote_models.dart';
import '../../core/storage/objectbox_store_provider.dart';
import '../progress/workout_history_state.dart';
import '../workouts/data/objectbox_workout_outbox.dart';
import '../workouts/domain/workout_models.dart' show WorkoutOrigin;
import 'cloud_session_guard.dart';
import 'objectbox_workout_restore_importer.dart';
import 'workout_restore_feed.dart';
import 'workout_restore_transport.dart';
import 'workout_conflict_resolution.dart';

/// Supabase RPC authorization is decided by the server JWT + RLS. The mobile
/// binary only contains its public publishable key, never privileged tokens.
abstract class WorkoutUploadTransport {
  Future<Map<String, dynamic>> send(
    WorkoutSyncOperation operation, {
    required int expectedServerRevision,
  });
}

class SupabaseWorkoutUploadTransport implements WorkoutUploadTransport {
  SupabaseWorkoutUploadTransport(this.client, this.accountId);

  final SupabaseClient client;
  final String accountId;

  @override
  Future<Map<String, dynamic>> send(
    WorkoutSyncOperation operation, {
    required int expectedServerRevision,
  }) async {
    final session = client.auth.currentSession;
    if (!matchesCloudWorkoutSession(
      sessionUserId: session?.user.id,
      anonymous: session?.user.isAnonymous ?? true,
      expiresAtSeconds: session?.expiresAt,
      accountId: accountId,
      nowSeconds: DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
    )) {
      throw const AuthException('Cloud session unavailable');
    }
    // Do not accept a caller-supplied owner ID; the server derives auth.uid().
    final data = await client.rpc(
      'sync_workout',
      params: {
        'p_operation_id': operation.operationUuid,
        'p_workout_id': operation.sessionUuid,
        'p_expected_revision': expectedServerRevision,
        'p_action': operation.action,
        'p_payload': jsonDecode(operation.payloadJson),
      },
    );
    if (data is! Map) {
      throw const FormatException('Unexpected sync response');
    }
    return Map<String, dynamic>.from(data);
  }
}

/// Optional trigger in isolated widget tests; production overrides it.
final workoutUploadKickProvider = Provider<void Function()?>((ref) => null);

/// Testable transport factory; no real Supabase accounts are created in tests.
final workoutUploadTransportProvider =
    Provider<WorkoutUploadTransport Function(String)>(
      (ref) =>
          (owner) =>
              SupabaseWorkoutUploadTransport(Supabase.instance.client, owner),
    );

final workoutUploadCoordinatorProvider = Provider<WorkoutUploadCoordinator>((
  ref,
) {
  final auth = ref.watch(accountAuthControllerProvider);
  final owner = auth?.userId;
  if (auth == null || owner == null) {
    throw StateError('Workout uploads require a bound account');
  }
  final coordinator = WorkoutUploadCoordinator(
    accountId: owner,
    auth: auth,
    outbox: ref.watch(workoutOutboxProvider),
    transport: ref.watch(workoutUploadTransportProvider)(owner),
    restoreTransport: ref.watch(workoutRestoreTransportProvider)(owner),
    restoreImporter: ref.watch(workoutRestoreImporterProvider)(
      owner,
      () => auth.userId,
    ),
    programOutbox: ref.watch(programOutboxProvider),
    programTransport: ref.watch(programUploadTransportProvider)(owner),
    programImporter: ObjectBoxProgramRestoreImporter(
      ref.watch(objectBoxStoreProvider),
      accountId: owner,
    ),
    programRestoreTransport: ref.watch(programRestoreTransportProvider)(owner),
    onProgramsChanged: () => invalidateProgramsFrom(ref),
    onQueueChanged: () {
      ref.invalidate(blockedWorkoutCountProvider);
      ref.invalidate(programBackupStatusProvider);
      // A first drain can add backup records for older workouts.
      ref.invalidate(workoutUntrackedProvider);
    },
    // Rebuild tagged UI only when a workout's sync state actually changed.
    onSyncStateChanged: () {
      // The restore cursor can become blocked even when no workout flag
      // changes. Keep Today and an open Review page in sync after each drain.
      ref.invalidate(programBackupStatusProvider);
      ref.invalidate(programRestoreBlockedCodeProvider);
      ref.invalidate(workoutRestoreCursorProvider);
      ref.invalidate(workoutRestoreBlockedCodeProvider);
      ref.invalidate(workoutConflictCandidatesProvider);
      final outbox = ref.read(workoutOutboxProvider);
      if (!mapEquals(outbox.syncFlags(), ref.read(workoutSyncFlagsProvider))) {
        ref.invalidate(workoutSyncFlagsProvider);
      }
    },
    onRestored: () {
      ref.invalidate(completedWorkoutHistoryProvider);
      ref.invalidate(workoutRestoreCursorProvider);
      ref.invalidate(workoutRestoreBlockedCodeProvider);
      ref.invalidate(workoutConflictCandidatesProvider);
    },
  );
  ref.onDispose(coordinator.dispose);
  // Never perform ObjectBox writes or RPCs while Riverpod builds a provider.
  scheduleMicrotask(coordinator.start);
  return coordinator;
});

/// Foreground-only serialized upload-then-restore on account entry, refresh,
/// app resume and bounded periodic retry. OS background work is not implied.
class WorkoutUploadCoordinator with WidgetsBindingObserver {
  WorkoutUploadCoordinator({
    required this.accountId,
    required this.auth,
    required this.outbox,
    required this.transport,
    this.restoreTransport,
    this.restoreImporter,
    this.onRestored,
    this.programOutbox,
    this.programTransport,
    this.programImporter,
    this.programRestoreTransport,
    this.onProgramConflict,
    this.onProgramsChanged,
    DateTime Function()? clock,
    this.onQueueChanged,
    this.onSyncStateChanged,
    this.pollInterval = const Duration(seconds: 45),
  }) : assert((restoreTransport == null) == (restoreImporter == null)),
       assert(
         (programOutbox == null) == (programTransport == null) &&
             (programOutbox == null) == (programImporter == null),
       ),
       _clock = clock ?? DateTime.now;

  final String accountId;
  final AccountAuthController auth;
  final ObjectBoxWorkoutOutbox outbox;
  final WorkoutUploadTransport transport;

  /// Both fields must be provided together. Null keeps legacy upload-only
  /// tests and the uploader's non-restore behavior unchanged.
  final WorkoutRestoreTransport? restoreTransport;
  final ObjectBoxWorkoutRestoreImporter? restoreImporter;
  final void Function()? onRestored;
  final void Function()? onQueueChanged;

  /// Program backup lane (ADR-0017): all three together, or none. It runs after
  /// the workout batch and shares this worker's session guard.
  final ObjectBoxProgramOutbox? programOutbox;
  final ProgramUploadTransport? programTransport;
  final ObjectBoxProgramRestoreImporter? programImporter;

  /// The program feed. Optional even with the lane above: without it programs
  /// upload but nothing is restored.
  final ProgramRestoreTransport? programRestoreTransport;

  /// Replaces the built-in kept-both resolution after an edit conflict marked a
  /// program entry `conflict` (tests).
  final Future<void> Function(String programUuid)? onProgramConflict;

  /// Program rows changed because of cloud state (restore, tombstone, kept-both
  /// copy): programs UI must reload.
  final void Function()? onProgramsChanged;

  /// After each serialized drain, when per-workout sync tags may change.
  final void Function()? onSyncStateChanged;
  final DateTime Function() _clock;
  final Duration pollInterval;

  Timer? _poller;
  bool _running = false;
  bool _disposed = false;
  bool _started = false;
  bool _backfillChecked = false;
  bool _programBackfillChecked = false;
  bool _newerSchemaBlockChecked = false;
  bool _rerunRequested = false;
  bool _foreground = true;

  /// Stable non-sensitive diagnostic category, never a raw exception/payload.
  String? lastFailureKind;

  /// Stable non-sensitive restore diagnostic; the blockedCode itself remains
  /// durable in the owner-specific ObjectBox Store.
  String? lastRestoreFailureKind;

  /// Stable non-sensitive diagnostic of the program upload lane.
  String? lastProgramFailureKind;

  /// Same for the program feed and skipped-change refetch.
  String? lastProgramRestoreFailureKind;

  bool get isUploading => _running;
  bool get isStopped => _disposed;

  bool get _isAuthorized =>
      !_disposed &&
      _foreground &&
      auth.userId == accountId &&
      auth.cloudBackupReady;

  void start() {
    if (_started || _disposed) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    auth.addListener(kick);
    _poller = Timer.periodic(pollInterval, (_) => kick());
    kick();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) kick();
  }

  void kick() {
    if (!_isAuthorized) return;
    if (_running) {
      // A newly completed workout or resumed session must not lose its kick
      // just because the previous RPC is awaiting a network response.
      _rerunRequested = true;
      return;
    }
    unawaited(drain());
  }

  /// Serialized, per-account drain. Testing can call this without any timers.
  /// A process/account switch can stop this worker while the RPC is in flight:
  /// check disposal and identity before *every* subsequent ObjectBox write.
  Future<void> drain() async {
    if (!_isAuthorized) return;
    if (_running) {
      _rerunRequested = true;
      return;
    }
    _running = true;
    try {
      do {
        _rerunRequested = false;
        await _drainBatch();
        if (_isAuthorized) await _drainPrograms();
        if (_isAuthorized) await _refetchSkippedPrograms();
        // Serialize pull with the SAME foreground worker as uploads.
        // No upload RPC can interleave between restore fetch and import.
        if (_isAuthorized) await _pullBatch();
        if (_isAuthorized) await _pullPrograms();
      } while (_rerunRequested && _isAuthorized);
    } finally {
      _running = false;
      // ACKs and restore skips change which workouts show as not synced.
      if (!_disposed) onSyncStateChanged?.call();
    }
  }

  Future<void> _drainBatch() async {
    // One invalid historical record must never prevent uploads of newly
    // completed workouts. We attempt backfill once per bound app session.
    if (!_backfillChecked) {
      try {
        if (outbox.backfillCompleted() > 0) onQueueChanged?.call();
      } catch (_) {
        lastFailureKind = 'backfill_failed';
      } finally {
        _backfillChecked = true;
      }
    }
    try {
      for (var sent = 0; sent < 25 && _isAuthorized; sent++) {
        final reserved = outbox.reserveNext(
          nowMs: _clock().toUtc().millisecondsSinceEpoch,
          onBlocked: onQueueChanged,
        );
        if (reserved == null) break;
        final operation = reserved.operation;
        if (!_isValidUploadOperation(operation)) {
          if (_isAuthorized) {
            outbox.markBlocked(
              operationUuid: operation.operationUuid,
              localRevision: operation.localRevision,
              code: 'invalid_snapshot',
            );
            onQueueChanged?.call();
            lastFailureKind = 'invalid_local_snapshot';
          }
          continue;
        }
        try {
          final result = await transport
              .send(
                operation,
                expectedServerRevision: reserved.expectedServerRevision,
              )
              .timeout(const Duration(seconds: 20));
          if (!_isAuthorized) break;
          if (result['result'] == 'conflict') {
            outbox.markConflict(
              operationUuid: operation.operationUuid,
              localRevision: operation.localRevision,
            );
            onQueueChanged?.call();
            lastFailureKind = 'revision_conflict';
            continue;
          }
          final revision = result['revision'];
          final cursor = result['change_seq'];
          if (result['result'] != 'applied' ||
              revision is! int ||
              revision != reserved.expectedServerRevision + 1 ||
              cursor is! int ||
              cursor <= 0 ||
              result['processing'] != 'processed' ||
              result['replay'] is! bool) {
            // The server may have applied the operation, but no local
            // acknowledgement is safe without the complete response.
            lastFailureKind = 'invalid_server_ack';
            break;
          }
          final acknowledged = outbox.acknowledge(
            operationUuid: operation.operationUuid,
            localRevision: operation.localRevision,
            serverRevision: revision,
            serverChangeSeq: cursor,
          );
          if (!acknowledged) {
            lastFailureKind = 'ack_persist_failed';
          } else if (lastFailureKind != 'backfill_failed') {
            lastFailureKind = null;
          }
          if (!acknowledged) break;
        } on PostgrestException catch (error) {
          if (!_isAuthorized) break;
          if (error.code == '22023') {
            // Terminal malformed payload; keep a local-only blocked receipt.
            outbox.markBlocked(
              operationUuid: operation.operationUuid,
              localRevision: operation.localRevision,
              code: 'server_validation',
            );
            onQueueChanged?.call();
            lastFailureKind = 'server_validation';
            continue;
          }
          // Auth errors, unavailable network, rate limits and 5xx leave the
          // operation pending. It is retried after persisted backoff.
          lastFailureKind = 'rpc_unavailable';
          break;
        } on AuthException {
          lastFailureKind = 'auth_unavailable';
          break;
        } on FormatException {
          // An uncertain response is never treated as a successful ACK.
          lastFailureKind = 'invalid_rpc_response';
          break;
        } on TimeoutException {
          lastFailureKind = 'rpc_timeout';
          break;
        } catch (_) {
          // Neither a payload nor raw exception is exposed in diagnostics.
          lastFailureKind = 'rpc_unexpected_failure';
          break;
        }
      }
    } catch (_) {
      // Do not expose a raw ObjectBox exception or account data.
      lastFailureKind = 'local_queue_failure';
    }
  }

  /// Program upload lane. Each operation is marked attempted before the RPC, so
  /// a crash resends the same operation UUID. Identity and disposal are checked
  /// after every await before any ObjectBox write.
  Future<void> _drainPrograms() async {
    final queue = programOutbox;
    final send = programTransport;
    final importer = programImporter;
    if (queue == null || send == null || importer == null) return;
    try {
      if (!_programBackfillChecked) {
        _programBackfillChecked = true;
        try {
          if (queue.backfillPrograms() > 0) onQueueChanged?.call();
        } catch (_) {
          lastProgramFailureKind = 'backfill_failed';
        }
      }
      await _resolveLeftoverProgramConflicts(queue);
      // Ten per pass: the workout pull and the program pull run in between,
      // and the rest go on the next pass.
      const perPass = 10;
      var sent = 0;
      while (_isAuthorized && sent < perPass) {
        final batch = queue.nextBatch(perPass);
        if (batch.isEmpty) break;
        var stop = false;
        for (final operation in batch) {
          if (!_isAuthorized || sent >= perPass) {
            stop = true;
            break;
          }
          sent++;
          if (!await _sendProgram(queue, send, importer, operation)) {
            stop = true;
            break;
          }
        }
        if (stop) break;
      }
      if (sent >= perPass && _isAuthorized && queue.nextBatch(1).isNotEmpty) {
        _rerunRequested = true;
      }
    } catch (_) {
      // Neither a payload nor a raw exception is exposed in diagnostics.
      if (!_disposed) lastProgramFailureKind = 'local_queue_failure';
    }
  }

  /// Returns false when the lane must stop (transport trouble or a failed
  /// local write); true to continue with the next program.
  Future<bool> _sendProgram(
    ObjectBoxProgramOutbox queue,
    ProgramUploadTransport send,
    ObjectBoxProgramRestoreImporter importer,
    ProgramSyncOperation operation,
  ) async {
    queue.markAttempted(
      operation.operationUuid,
      _clock().toUtc().millisecondsSinceEpoch,
    );
    try {
      final result = await send
          .send(operation)
          .timeout(const Duration(seconds: 20));
      if (!_isAuthorized) return false;
      if (result['result'] == 'conflict') {
        return await _programConflict(queue, send, importer, operation, result);
      }
      final revision = result['revision'];
      final cursor = result['change_seq'];
      if (result['result'] != 'applied' ||
          revision is! int ||
          revision != operation.expectedRevision + 1 ||
          cursor is! int ||
          cursor <= 0 ||
          result['processing'] != 'processed' ||
          result['replay'] is! bool) {
        // The server may have applied it, but no acknowledgement is safe
        // without the complete response.
        lastProgramFailureKind = 'invalid_server_ack';
        return false;
      }
      final acknowledged = queue.ack(
        operation.operationUuid,
        revision,
        cursor,
        ownerAccountId: accountId,
      );
      if (!acknowledged) {
        lastProgramFailureKind = 'ack_persist_failed';
        return false;
      }
      lastProgramFailureKind = null;
      onQueueChanged?.call();
      return true;
    } on PostgrestException catch (error) {
      if (!_isAuthorized) return false;
      if (error.code == '22023') {
        // Terminal: the server refuses this snapshot. Other programs go on.
        queue.markRejected(operation.operationUuid, 'server_validation');
        onQueueChanged?.call();
        lastProgramFailureKind = 'server_validation';
        return true;
      }
      lastProgramFailureKind = 'rpc_unavailable';
      return false;
    } on AuthException {
      lastProgramFailureKind = 'auth_unavailable';
      return false;
    } on ProgramFeedException {
      lastProgramFailureKind = 'invalid_rpc_response';
      return false;
    } on FormatException {
      lastProgramFailureKind = 'invalid_rpc_response';
      return false;
    } on TimeoutException {
      lastProgramFailureKind = 'rpc_timeout';
      return false;
    } catch (_) {
      lastProgramFailureKind = 'rpc_unexpected_failure';
      return false;
    }
  }

  Future<bool> _programConflict(
    ObjectBoxProgramOutbox queue,
    ProgramUploadTransport send,
    ObjectBoxProgramRestoreImporter importer,
    ProgramSyncOperation operation,
    Map<String, dynamic> result,
  ) async {
    if (operation.action == 'upsert') {
      if (result['reason'] == 'deleted') {
        // Deletion wins over this phone's unsent edit.
        final revision = result['revision'];
        final cursor = result['change_seq'];
        if (revision is! int || cursor is! int || revision < 1 || cursor < 1) {
          lastProgramFailureKind = 'invalid_server_ack';
          return false;
        }
        importer.applyTombstone(
          operation.programUuid,
          serverRevision: revision,
          changeSeq: cursor,
        );
        onQueueChanged?.call();
        lastProgramFailureKind = null;
        return true;
      }
      queue.markConflict(operation.operationUuid);
      onQueueChanged?.call();
      lastProgramFailureKind = 'revision_conflict';
      final custom = onProgramConflict;
      if (custom != null) {
        await custom(operation.programUuid);
        return _isAuthorized;
      }
      return _resolveProgramConflict(operation.programUuid);
    }
    // A delete is never turned into a conflict copy: read the cloud copy and
    // either finish (already gone) or send the delete on the newer revision.
    final lookup = await send
        .lookup(operation.programUuid)
        .timeout(const Duration(seconds: 20));
    if (!_isAuthorized) return false;
    final change = lookup.change;
    if (change == null || change.deleted) {
      queue.completeDelete(
        operation.operationUuid,
        ownerAccountId: accountId,
        serverRevision: change?.serverRevision,
        serverChangeSeq: change?.changeSeq,
      );
    } else {
      queue.rebaseDelete(
        operation.operationUuid,
        ownerAccountId: accountId,
        serverRevision: change.serverRevision,
        serverChangeSeq: change.changeSeq,
      );
    }
    onQueueChanged?.call();
    lastProgramFailureKind = null;
    return true;
  }

  /// Reads the cloud copy and keeps both versions (or lets a deletion win).
  /// Returns false when the conflict stays for the next drain.
  Future<bool> _resolveProgramConflict(String programUuid) async {
    final send = programTransport;
    final importer = programImporter;
    if (send == null || importer == null) return false;
    final lookup = await send
        .lookup(programUuid)
        .timeout(const Duration(seconds: 20));
    if (!_isAuthorized) return false;
    final change = lookup.change;
    if (change == null) {
      // The cloud has no record: forget the remembered revision and send the
      // program again from revision 0 under a new operation.
      importer.requeueWithoutCloudRecord(programUuid);
      onQueueChanged?.call();
      lastProgramFailureKind = null;
      return true;
    }
    importer.resolveEditConflict(
      programUuid,
      change,
      cursorEpoch: lookup.cursorEpoch,
    );
    onProgramsChanged?.call();
    onQueueChanged?.call();
    lastProgramFailureKind = null;
    return true;
  }

  /// A crash or an offline moment between marking `conflict` and resolving it
  /// leaves the entry; every drain finishes those first.
  Future<void> _resolveLeftoverProgramConflicts(
    ObjectBoxProgramOutbox queue,
  ) async {
    for (final uuid in queue.conflictedPrograms()) {
      if (!_isAuthorized) return;
      try {
        // One that cannot be resolved now must not hold up the others.
        final custom = onProgramConflict;
        if (custom != null) {
          await custom(uuid);
          continue;
        }
        if (!await _resolveProgramConflict(uuid)) continue;
      } catch (_) {
        if (_isAuthorized) lastProgramFailureKind = 'conflict_lookup_failed';
        continue;
      }
    }
  }

  /// Cloud changes skipped because of an unsent edit are fetched again once
  /// that upload has resolved.
  Future<void> _refetchSkippedPrograms() async {
    final send = programTransport;
    final importer = programImporter;
    if (send == null || importer == null) return;
    try {
      for (final uuid in importer.releasableSkips()) {
        if (!_isAuthorized) return;
        final lookup = await send
            .lookup(uuid)
            .timeout(const Duration(seconds: 20));
        if (!_isAuthorized) return;
        final change = lookup.change;
        if (change != null) {
          importer.applyRemote(change, cursorEpoch: lookup.cursorEpoch);
        }
        importer.clearSkip(uuid);
        onProgramsChanged?.call();
      }
    } catch (_) {
      if (_isAuthorized) {
        lastProgramRestoreFailureKind = 'refetch_failed';
      }
    }
  }

  /// An undecodable change, a newer schema or an id that collides with
  /// another workout pauses the feed durably; other failures stay transient.
  void _blockProgramFeed(
    ObjectBoxProgramRestoreImporter importer,
    ProgramRestoreCursor cursor,
    String code,
  ) {
    if (code != 'invalid_change' && code != 'newer_schema') return;
    try {
      importer.recordBlocked(
        afterSeq: cursor.nextCursor,
        requestedEpoch: cursor.epoch,
        code: code,
      );
      onProgramsChanged?.call();
    } catch (_) {
      lastProgramRestoreFailureKind = 'restore_store_failure';
    }
  }

  /// Bounded foreground pull of the program feed. The importer commits the
  /// programs and the cursor in one transaction; a failure moves nothing.
  Future<void> _pullPrograms() async {
    final pull = programRestoreTransport;
    final importer = programImporter;
    if (pull == null || importer == null || !_isAuthorized) return;
    // Once per app session: a pause caused by an older build's own change
    // coming back as a newer payload is lifted after an upgrade (ADR-0019 (c)).
    if (!_newerSchemaBlockChecked) {
      _newerSchemaBlockChecked = true;
      try {
        if (importer.clearNewerSchemaBlock()) onProgramsChanged?.call();
      } catch (_) {
        lastProgramRestoreFailureKind = 'restore_store_failure';
        return;
      }
    }
    // Once per decoder level: an older build's pause on a change this build
    // can decode is lifted, and the same position is asked for again.
    try {
      if (importer.liftDecodeBlock()) onProgramsChanged?.call();
    } catch (_) {
      lastProgramRestoreFailureKind = 'restore_store_failure';
      return;
    }
    const maxPages = 4;
    var resets = 0;
    for (var index = 0; index < maxPages && _isAuthorized; index++) {
      ProgramRestoreCursor cursor;
      try {
        cursor = importer.readCursor();
      } catch (_) {
        if (_isAuthorized) {
          lastProgramRestoreFailureKind = 'restore_store_failure';
        }
        return;
      }
      // A paused feed stays paused until the person retries.
      if (cursor.blockedCode != null) {
        lastProgramRestoreFailureKind = cursor.blockedCode;
        return;
      }
      try {
        final page = await pull
            .fetchPage(
              afterSeq: cursor.nextCursor,
              cursorEpoch: cursor.epoch,
              limit: 10,
            )
            .timeout(const Duration(seconds: 20));
        // A sign-out or dispose during the RPC cannot write to the Store.
        if (!_isAuthorized) return;
        final applied = importer.applyPage(
          page,
          afterSeq: cursor.nextCursor,
          requestedEpoch: cursor.epoch,
        );
        if (!_isAuthorized) return;
        if (applied.imported > 0 || applied.tombstones > 0) {
          onProgramsChanged?.call();
        }
        if (page.cursorReset) {
          resets++;
          if (resets > 1) {
            lastProgramRestoreFailureKind = 'repeated_cursor_reset';
            return;
          }
          if (index == maxPages - 1) _rerunRequested = true;
          continue;
        }
        if (!page.hasMore) {
          lastProgramRestoreFailureKind = null;
          return;
        }
        if (applied.alreadyApplied ||
            applied.cursor.nextCursor <= cursor.nextCursor) {
          lastProgramRestoreFailureKind = 'restore_no_progress';
          return;
        }
        if (index == maxPages - 1) _rerunRequested = true;
      } on ProgramFeedException catch (error) {
        if (!_isAuthorized) return;
        _blockProgramFeed(importer, cursor, error.code);
        lastProgramRestoreFailureKind = error.code;
        return;
      } on ProgramRestoreException catch (error) {
        if (!_isAuthorized) return;
        _blockProgramFeed(importer, cursor, error.code);
        lastProgramRestoreFailureKind = error.code;
        return;
      } on AuthException {
        if (_isAuthorized) {
          lastProgramRestoreFailureKind = 'restore_auth_unavailable';
        }
        return;
      } on TimeoutException {
        if (_isAuthorized) {
          lastProgramRestoreFailureKind = 'restore_timeout';
        }
        return;
      } on PostgrestException {
        if (_isAuthorized) {
          lastProgramRestoreFailureKind = 'restore_rpc_unavailable';
        }
        return;
      } catch (_) {
        if (_isAuthorized) {
          lastProgramRestoreFailureKind = 'restore_unavailable';
        }
        return;
      }
    }
  }

  /// Bounded foreground-only pull. The importer itself commits snapshots and
  /// the cursor atomically; no cursor is advanced on RPC/validation failures.
  /// This worker never clears a durable blockedCode or skips remote changes,
  /// except once per decoder level for a pause an older build recorded on a
  /// payload this build can decode (liftDecodeBlock).
  Future<void> _pullBatch() async {
    final pull = restoreTransport;
    final importer = restoreImporter;
    if (pull == null || importer == null || !_isAuthorized) return;
    try {
      importer.liftDecodeBlock();
    } on RestoreImportException catch (error) {
      lastRestoreFailureKind = error.code;
      return;
    } catch (_) {
      lastRestoreFailureKind = 'restore_store_failure';
      return;
    }
    // Pending uploads finish (or back off) before any remote state is read;
    // they clear on their own. Conflicted/blocked uploads never clear here,
    // so they do not defer the feed: the importer skips and records only
    // that workout's remote change and keeps the local copy. The same holds
    // for dependency_paused successors waiting behind such a predecessor.
    try {
      if (outbox.pending(limit: 1).isNotEmpty) {
        lastRestoreFailureKind = 'upload_unresolved';
        return;
      }
    } catch (_) {
      lastRestoreFailureKind = 'local_queue_failure';
      return;
    }

    var resetCount = 0;
    const maxPagesPerPass = 4;
    for (var index = 0; index < maxPagesPerPass && _isAuthorized; index++) {
      WorkoutRestoreCursor cursor;
      try {
        cursor = importer.readCursor();
      } on RestoreImportException catch (error) {
        if (_isAuthorized) lastRestoreFailureKind = error.code;
        return;
      } catch (_) {
        if (_isAuthorized) lastRestoreFailureKind = 'restore_store_failure';
        return;
      }
      if (cursor.blockedCode != null) {
        lastRestoreFailureKind = cursor.blockedCode;
        return;
      }
      try {
        final page = await pull
            .fetchPage(
              afterSeq: cursor.nextCursor,
              cursorEpoch: cursor.epoch,
              limit: 100,
            )
            .timeout(const Duration(seconds: 20));
        // A sign-out/dispose/token expiry during the RPC cannot mutate the
        // old owner's ObjectBox Store, even if a test transport ignores auth.
        if (!_isAuthorized) return;
        // A local workout may have entered the outbox while the RPC was in
        // flight. Defer the page; do not import over a transient edit.
        if (outbox.pending(limit: 1).isNotEmpty) {
          lastRestoreFailureKind = 'upload_unresolved';
          return;
        }
        final applied = importer.applyPage(
          page,
          afterSeq: cursor.nextCursor,
          requestedEpoch: cursor.epoch,
        );
        if (!_isAuthorized) return;
        if (applied.imported > 0 || applied.tombstones > 0) onRestored?.call();
        if (page.cursorReset) {
          resetCount++;
          // Server should return at most one reset per pass. If it repeatedly
          // resets a known epoch, do not burn retries or silently clear data.
          if (resetCount > 1) {
            lastRestoreFailureKind = 'repeated_cursor_reset';
            return;
          }
          if (index == maxPagesPerPass - 1) _rerunRequested = true;
          continue; // Persisted zero cursor and new epoch: fetch from zero.
        }
        if (!page.hasMore) {
          lastRestoreFailureKind = null;
          return;
        }
        if (applied.alreadyApplied ||
            applied.cursor.nextCursor <= cursor.nextCursor) {
          lastRestoreFailureKind = 'restore_no_progress';
          return;
        }
        if (index == maxPagesPerPass - 1) _rerunRequested = true;
      } on RestoreContractException catch (error) {
        if (!_isAuthorized) return;
        if (!error.request) {
          try {
            importer.recordBlocked(
              afterSeq: cursor.nextCursor,
              requestedEpoch: cursor.epoch,
              code: error.code,
            );
          } catch (_) {
            lastRestoreFailureKind = 'restore_store_failure';
            return;
          }
        }
        lastRestoreFailureKind = error.code;
        return;
      } on RestoreImportException catch (error) {
        if (_isAuthorized) lastRestoreFailureKind = error.code;
        return;
      } on AuthException {
        if (_isAuthorized) lastRestoreFailureKind = 'restore_auth_unavailable';
        return;
      } on TimeoutException {
        if (_isAuthorized) lastRestoreFailureKind = 'restore_timeout';
        return;
      } on PostgrestException {
        if (_isAuthorized) lastRestoreFailureKind = 'restore_rpc_unavailable';
        return;
      } catch (_) {
        if (_isAuthorized) lastRestoreFailureKind = 'restore_unavailable';
        return;
      }
    }
  }

  static bool _isValidUploadOperation(WorkoutSyncOperation op) {
    // PostgreSQL requires a SQL NULL payload for a delete, not an empty
    // object, absent key, or JSON string. The immutable queued 'null'
    // serializes to a real null through jsonDecode in the transport.
    if (op.action == 'delete') return op.payloadJson == 'null';
    if (op.action != 'upsert') return false;
    try {
      final decoded = jsonDecode(op.payloadJson);
      return decoded is Map<String, dynamic> &&
          decoded['schema_version'] == 1 &&
          decoded['status'] == 'completed' &&
          WorkoutOrigin.fromWire(decoded['origin']) != null &&
          decoded['workout_id'] == op.sessionUuid;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _poller?.cancel();
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      auth.removeListener(kick);
    }
  }
}

/// Keep the serialized upload/restore coordinator alive only while authenticated.
/// This widget is never mounted for locked, anonymous or guest sessions.
class AccountWorkoutUploadHost extends ConsumerWidget {
  const AccountWorkoutUploadHost({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(workoutUploadCoordinatorProvider);
    return child;
  }
}
