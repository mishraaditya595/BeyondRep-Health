import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/clock.dart';
import '../../../core/ids/uuid_factory.dart';
import '../../account/account_auth_controller.dart';
import '../../account/account_auth_provider.dart';
import '../../progress/activity_route_state.dart';
import '../../progress/workout_history_state.dart';
import '../../workouts/data/activity_route_store.dart';
import '../../workouts/data/workout_entities.dart';
import '../../workouts/domain/activity.dart';
import '../data/objectbox_watch_workout_importer.dart';
import '../data/watch_link.dart';
import '../domain/watch_account_key.dart';

/// Closed metadata protocol. No route points in control messages.
class RouteWire {
  RouteWire._(this.fields);
  final Map<String, Object?> fields;

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  static final _hex = RegExp(r'^[0-9a-f]{64}$');
  static const _base = {
    'v',
    'type',
    'account_key',
    'epoch',
    'transfer_id',
    'workout_id',
  };
  static const _detail = {
    'origin',
    'kind',
    'start_ms',
    'end_ms',
    'sha256',
    'size',
  };

  factory RouteWire.parse(String json) {
    if (utf8.encode(json).length > 2048) {
      throw const FormatException('Invalid route metadata');
    }
    final raw = jsonDecode(json);
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('Invalid route metadata');
    }
    final map = Map<String, Object?>.of(raw);
    bool uuid(Object? value) => value is String && _uuid.hasMatch(value);
    bool hex(Object? value) => value is String && _hex.hasMatch(value);
    bool keys(Set<String> expected) =>
        map.length == expected.length && map.keys.every(expected.contains);
    Never invalid() => throw const FormatException('Invalid route metadata');
    if (map['v'] is! int ||
        map['v'] != 1 ||
        !hex(map['account_key']) ||
        !uuid(map['epoch']) ||
        !uuid(map['transfer_id']) ||
        !uuid(map['workout_id'])) {
      invalid();
    }
    final type = map['type'];
    if (type == 'hello') {
      if (!keys({..._base, 'enabled', 'sent_at_ms'}) ||
          map['enabled'] is! bool ||
          map['sent_at_ms'] is! int ||
          (map['sent_at_ms']! as int) < 0 ||
          (map['sent_at_ms']! as int) > 9007199254740991) {
        invalid();
      }
    } else if (type == 'delete' || type == 'deleted') {
      if (!keys(_base)) invalid();
    } else {
      if (!const {'manifest', 'request', 'file', 'receipt'}.contains(type) ||
          !keys({..._base, ..._detail}) ||
          !const {
            'northstar_phone',
            'beyondrep_watch',
          }.contains(map['origin']) ||
          !const {'walk', 'run', 'cycle', 'hike'}.contains(map['kind'])) {
        invalid();
      }
      final start = map['start_ms'];
      final end = map['end_ms'];
      if (start is! int ||
          end is! int ||
          start < 0 ||
          end < start ||
          end > 9007199254740991 ||
          (end - start) ~/ 100 > ActivityRoutePacket.maxElapsedDeciseconds) {
        invalid();
      }
      if (type != 'manifest' || map['sha256'] != null || map['size'] != null) {
        final size = map['size'];
        if (!hex(map['sha256']) ||
            size is! int ||
            size < 36 ||
            size > ActivityRoutePacket.maxBytes) {
          invalid();
        }
      }
    }
    return RouteWire._(Map.unmodifiable(map));
  }

  String get type => fields['type']! as String;
  String get account => fields['account_key']! as String;
  String get epoch => fields['epoch']! as String;
  String get transferId => fields['transfer_id']! as String;
  String get workoutId => fields['workout_id']! as String;
  String? get digest => fields['sha256'] as String?;
  int? get size => fields['size'] as int?;

  bool sameWorkout(RouteWire other) => const {
    'account_key',
    'epoch',
    'transfer_id',
    'workout_id',
    'origin',
    'kind',
    'start_ms',
    'end_ms',
  }.every((key) => fields[key] == other.fields[key]);

  RouteWire reply(String type, {Uint8List? packet}) => RouteWire.parse(
    jsonEncode({
      ...fields,
      'type': type,
      if (packet != null) ...{
        'sha256': ActivityRoutePacket.digest(packet),
        'size': packet.length,
      },
    }),
  );

  String encode() => jsonEncode(fields);
}

/// Paired route transfer for the signed-in account: on by default, saved
/// per account on this phone (a marker in the account's protected native
/// folder, erased with the account). Null while the saved value loads;
/// nothing is exchanged until it is known. Independent of workout recording,
/// Health permissions, summary sync and existing route history.
class RouteTransferSetting extends Notifier<bool?> {
  @override
  bool? build() {
    final owner = ref.read(accountAuthControllerProvider)?.userId;
    if (owner == null) return false;
    final key = watchAccountKey(owner);
    unawaited(
      ref
          .read(watchRouteTransportProvider)
          .call<bool>('transferPreference', key)
          .then((saved) {
            // A missing or failing store fails closed: off, nothing sent.
            if (ref.mounted && state == null) state = saved ?? false;
          }),
    );
    return null;
  }

  /// The person's choice, saved for this account. The state changes only
  /// once it is saved, so the switch never shows a value that was lost.
  Future<bool> setEnabled(bool enabled) async {
    final owner = ref.read(accountAuthControllerProvider)?.userId;
    if (owner == null) return false;
    final saved = await ref.read(watchRouteTransportProvider).call<bool>(
      'setTransferPreference',
      {'account_key': watchAccountKey(owner), 'enabled': enabled},
    );
    if (saved != true || !ref.mounted) return false;
    state = enabled;
    return true;
  }

  /// Stops exchange for this session (sign-out) without changing the saved
  /// choice.
  void suspend() => state = false;
}

final routeTransferEnabledProvider =
    NotifierProvider<RouteTransferSetting, bool?>(RouteTransferSetting.new);

const _channel = MethodChannel('beyondrep/watch_routes');
const _zero = '00000000-0000-4000-8000-000000000000';

/// Separate transport and durable native receipt markers. The native bridge
/// restricts traffic to the active paired Apple Watch and current epoch.
class WatchRouteTransport {
  const WatchRouteTransport([this.channel = _channel]);
  final MethodChannel channel;

  Future<T?> call<T>(String method, [Object? arguments]) async {
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> control(RouteWire wire) async =>
      await call<bool>('control', wire.encode()) == true;

  Future<bool> file(RouteWire wire, Uint8List bytes) async =>
      await call<bool>('file', {'metadata': wire.encode(), 'packet': bytes}) ==
      true;
}

final watchRouteTransportProvider = Provider<WatchRouteTransport>(
  (ref) => const WatchRouteTransport(),
);

/// The phone offers only workouts already present in its bound local store.
/// It rotates bounded pages of manifests (including durable workout
/// tombstones). A missing route requests the surviving peer copy; an equal
/// digest is a receipt; a different digest is never overwritten.
class WatchRouteSync {
  /// How long a staged route waits for its workout summary before it is
  /// dropped: the watch keeps its own copy and offers it again later.
  static const _summaryWaitMs = 7 * 86400000;

  WatchRouteSync(this.ref)
    : auth = ref.read(accountAuthControllerProvider),
      owner = ref.read(accountAuthControllerProvider)?.userId,
      transport = ref.read(watchRouteTransportProvider),
      link = ref.read(watchLinkProvider),
      routes = ref.read(activityRouteStoreProvider),
      clock = ref.read(wallClockProvider),
      factory = ref.read(watchWorkoutImporterProvider) {
    if (owner == null) return;
    auth?.addListener(_accountChanged);
    auth?.prepareLocalSignOut = prepareSignOut;
    transport.channel.setMethodCallHandler(_receive);
    ref.listen(routeTransferEnabledProvider, (_, _) => _reset());
    ref.listen(completedWorkoutHistoryProvider, (_, _) => _schedule());
    _peer = link.watchStateChanges.listen((_) => _reset());
    _reach = link.watchReachabilityChanges.listen((_) => _schedule());
    _lifecycle = AppLifecycleListener(onResume: _schedule);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _schedule());
    _schedule();
  }

  final Ref ref;
  final AccountAuthController? auth;
  final String? owner;
  final WatchRouteTransport transport;
  final WatchLink link;
  final ObjectBoxActivityRouteStore routes;
  final DateTime Function() clock;
  final ObjectBoxWatchWorkoutImporter Function(String, String? Function())
  factory;
  final _ids = SecureUuidFactory();
  final _pending = <String, RouteWire>{};
  final _receipts = <String>{};
  final _deletions = <String, RouteWire>{};
  final _confirmedDeletes = <String>{};
  String _epoch = SecureUuidFactory().newId();
  Timer? _timer;
  Timer? _scheduled;
  AppLifecycleListener? _lifecycle;
  StreamSubscription<void>? _peer;
  StreamSubscription<void>? _reach;
  bool _closed = false;
  bool _running = false;
  bool _configured = false;
  bool _receiptLoaded = false;
  bool _locking = false;
  int _cursor = 0;
  int _lastHelloMs = 0;
  String? _backgroundEpoch;
  final _backgroundAttempts = <String, DateTime>{};
  final _backgroundAcknowledged = <String>{};

  int _nextHelloMs() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _lastHelloMs = now > _lastHelloMs ? now : _lastHelloMs + 1;
    return _lastHelloMs;
  }

  String? get _user => auth?.userId;
  bool get _current => !_closed && owner != null && _user == owner;
  String get _key => watchAccountKey(owner!);
  bool get _enabled =>
      _current && !_locking && ref.read(routeTransferEnabledProvider) == true;

  /// The saved choice is still loading: wait, so an account that turned
  /// transfer off never announces itself as on.
  bool get _loading => ref.read(routeTransferEnabledProvider) == null;

  Map<String, Object?> _base(String type, String id, String transfer) => {
    'v': 1,
    'type': type,
    'account_key': _key,
    'epoch': _epoch,
    'transfer_id': transfer,
    'workout_id': id,
  };

  void _reset() {
    if (!_current || _locking) return;
    final old = _epoch;
    _pending.clear();
    _deletions.clear();
    _confirmedDeletes.clear();
    _configured = false;
    _epoch = _ids.newId();
    unawaited(
      transport.call<void>('stop', {'account_key': _key, 'epoch': old}),
    );
    _cursor = 0;
    _schedule();
  }

  void _schedule() {
    if (!_current || _locking) return;
    _scheduled?.cancel();
    _scheduled = Timer(const Duration(milliseconds: 200), () {
      unawaited(_pump());
    });
  }

  RouteWire _manifest(WorkoutSessionEntity session, Uint8List? packet) =>
      RouteWire.parse(
        jsonEncode({
          ..._base('manifest', session.uuid, _ids.newId()),
          'origin': session.origin,
          'kind': session.activityKind,
          'start_ms': session.startedAtMs,
          'end_ms': session.completedAtMs,
          'sha256': packet == null ? null : ActivityRoutePacket.digest(packet),
          'size': packet?.length,
        }),
      );

  Future<void> _pump() async {
    if (!_current || _running || _locking || _loading) return;
    _running = true;
    final epoch = _epoch;
    try {
      final enabled = _enabled;
      _configured =
          await transport.call<bool>('configure', {
            'account_key': _key,
            'epoch': epoch,
            'enabled': enabled,
          }) ==
          true;
      if (!_current || epoch != _epoch || !_configured || _locking) return;
      if (!_receiptLoaded) {
        final ids = await transport.call<List<Object?>>('receiptIds');
        if (!_current || epoch != _epoch || ids == null || _locking) return;
        _receipts.addAll(
          ids.whereType<String>().where(RouteWire._uuid.hasMatch),
        );
        final cleanup = await transport.call<bool>('pendingCleanup', _key);
        if (!_current || epoch != _epoch || cleanup == null || _locking) return;
        if (cleanup) {
          await _purgeReceipts();
          if (!_current || epoch != _epoch || _locking) return;
          if (await transport.call<bool>('finishCleanup', _key) != true) return;
        }
        _receiptLoaded = true;
      }
      final device = await link.status();
      if (_current &&
          epoch == _epoch &&
          device.supported &&
          device.paired &&
          device.installed) {
        await _pumpBackground(enabled, epoch);
        // The durable channel already reconciles missing copies. Avoid a
        // second live offer loop (and charging-policy bypass) on this peer.
        if (_backgroundEpoch != null) return;
      }
      if (!_current ||
          epoch != _epoch ||
          !device.supported ||
          !device.paired ||
          !device.installed ||
          !device.reachable) {
        return;
      }
      final hello = RouteWire.parse(
        jsonEncode({
          ..._base('hello', _zero, _ids.newId()),
          'enabled': enabled,
          'sent_at_ms': _nextHelloMs(),
        }),
      );
      if (!await transport.control(hello) || !_current || epoch != _epoch) {
        return;
      }
      final entries = routes.routeManifest();
      if (entries.isEmpty) return;
      // Even with route exchange off, propagate known workout deletions.
      final eligible = enabled
          ? entries
          : entries.where((s) => s.deletedAtMs != null).toList();
      if (eligible.isEmpty) return;
      final count = eligible.length < 12 ? eligible.length : 12;
      for (var i = 0; i < count; i++) {
        if (!_current || epoch != _epoch || enabled != _enabled) return;
        final session = eligible[(_cursor + i) % eligible.length];
        if (session.deletedAtMs != null) {
          if (_confirmedDeletes.contains(session.uuid)) continue;
          final deletion = RouteWire.parse(
            jsonEncode(_base('delete', session.uuid, _ids.newId())),
          );
          if (_deletions.length >= 128) {
            _deletions.remove(_deletions.keys.first);
          }
          _deletions[deletion.transferId] = deletion;
          await transport.control(deletion);
          continue;
        }
        final packet = routes.completedPacket(session);
        RouteWire wire;
        try {
          wire = _manifest(session, packet);
        } on FormatException {
          continue;
        }
        if (_pending.length >= 128) _pending.remove(_pending.keys.first);
        _pending[wire.transferId] = wire;
        await transport.control(wire);
      }
      _cursor = (_cursor + count) % eligible.length;
    } on Object {
      // Retry on a later peer change or heartbeat. No private data in logs.
    } finally {
      _running = false;
    }
  }

  // Background grants survive process restarts. A current paired native
  // grant authorizes staging, not import: the signed-in ObjectBox partition
  // and exact completed summary are checked again before any receipt.
  Future<void> _pumpBackground(bool enabled, String liveEpoch) async {
    final grant = await transport.call<String>('backgroundConfigure', {
      'account_key': _key,
      'enabled': enabled,
    });
    bool current() => _current && !_locking && liveEpoch == _epoch;
    if (!current()) return;
    if (grant == null || !RouteWire._uuid.hasMatch(grant)) {
      _backgroundEpoch = null;
      return;
    }
    if (_backgroundEpoch != grant) {
      _backgroundEpoch = grant;
      _backgroundAttempts.clear();
      _backgroundAcknowledged.clear();
    }
    final acknowledged = await transport.call<List<Object?>>(
      'backgroundAckIds',
      _key,
    );
    if (!current() || acknowledged == null) return;
    _backgroundAcknowledged.addAll(acknowledged.whereType<String>());
    await _drainBackground(grant, liveEpoch);
    if (!current()) return;
    final charging = await transport.call<bool>('backgroundCharging') == true;
    if (!current()) return;
    final now = DateTime.now();
    final all = routes.routeManifest();
    final eligible = enabled
        ? all
        : all.where((s) => s.deletedAtMs != null).toList();
    var sent = 0;
    for (final session in eligible) {
      if (!current() || enabled != _enabled || sent >= 4) break;
      final id = session.uuid;
      final deleted = session.deletedAtMs != null;
      if (deleted && _confirmedDeletes.contains(id)) continue;
      if (!deleted && _backgroundAcknowledged.contains(id)) continue;
      final previous = _backgroundAttempts[id];
      if (previous != null &&
          now.difference(previous) < const Duration(minutes: 5)) {
        continue;
      }
      final completedAt = session.completedAtMs;
      if (!deleted &&
          !charging &&
          (completedAt == null ||
              now.millisecondsSinceEpoch - completedAt > 86400000)) {
        continue;
      }
      final packet = deleted ? null : routes.completedPacket(session);
      RouteWire wire;
      try {
        wire = deleted
            ? RouteWire.parse(
                jsonEncode({
                  ..._base('delete', id, _ids.newId()),
                  'epoch': grant,
                }),
              )
            : RouteWire.parse(
                jsonEncode({
                  ..._manifest(session, packet).fields,
                  'epoch': grant,
                  'type': packet == null ? 'manifest' : 'file',
                }),
              );
      } on FormatException {
        continue;
      }
      final queued = packet == null
          ? await transport.call<bool>('backgroundControl', wire.encode())
          : await transport.call<bool>('backgroundFile', {
              'metadata': wire.encode(),
              'packet': packet,
            });
      if (!current()) return;
      if (queued == true) {
        _backgroundAttempts[id] = now;
        sent++;
      }
    }
  }

  Future<void> _drainBackground(String grant, String liveEpoch) async {
    bool current() =>
        _current &&
        !_locking &&
        liveEpoch == _epoch &&
        grant == _backgroundEpoch;
    final ids = await transport.call<List<Object?>>('backgroundInbox', _key);
    if (!current() || ids == null) return;
    for (final id in ids.whereType<String>().take(16)) {
      if (!current()) return;
      final args = {'account_key': _key, 'id': id, 'epoch': grant};
      final entry = await transport.call<Map<Object?, Object?>>(
        'backgroundRead',
        args,
      );
      if (!current()) return;
      if (entry == null) continue;
      bool consume = false;
      try {
        final wire = RouteWire.parse(entry['metadata'] as String);
        if (wire.account != _key ||
            wire.epoch != grant ||
            wire.transferId != id) {
          consume = true;
        } else {
          final session = routes
              .routeManifest()
              .where((s) => s.uuid == wire.workoutId)
              .firstOrNull;
          if (wire.type == 'deleted') {
            if (session?.deletedAtMs != null) {
              _confirmedDeletes.add(wire.workoutId);
              _receipts.remove(wire.workoutId);
              await transport.call<bool>('forgetReceipt', {
                'account_key': _key,
                'id': wire.workoutId,
              });
            }
            consume = true;
          } else if (!_enabled) {
            consume = true;
          } else if (session == null) {
            // File may arrive before the existing completed-workout message.
            // Leave it staged; history change/relaunch retries the import,
            // for up to 7 days after the workout ended.
            final endMs = wire.fields['end_ms'];
            if (endMs is! int ||
                clock().millisecondsSinceEpoch - endMs <= _summaryWaitMs) {
              continue;
            }
            consume = true;
          } else if (session.deletedAtMs != null ||
              session.origin != wire.fields['origin'] ||
              session.activityKind != wire.fields['kind'] ||
              session.startedAtMs != wire.fields['start_ms'] ||
              session.completedAtMs != wire.fields['end_ms']) {
            consume = true;
          } else if (wire.type == 'file') {
            final packet = entry['packet'];
            if (packet is! Uint8List || packet.length != wire.size) {
              consume = true;
            } else {
              final result = factory(owner!, () => _user).importCompletedRoute(
                workoutUuid: wire.workoutId,
                startedAtMs: session.startedAtMs,
                completedAtMs: session.completedAtMs!,
                packet: packet,
                sha256Hex: wire.digest!,
              );
              if (result == CompletedRouteImport.stored ||
                  result == CompletedRouteImport.duplicate) {
                await _markReceipt(wire.workoutId);
                if (!current()) return;
                if (_receipts.contains(wire.workoutId)) {
                  consume =
                      await transport.call<bool>(
                        'backgroundControl',
                        wire.reply('receipt').encode(),
                      ) ==
                      true;
                  if (!current()) return;
                  if (consume) {
                    await _markBackgroundAcknowledged(wire, grant);
                  }
                  if (current() && result == CompletedRouteImport.stored) {
                    final kind = ActivityKind.fromWire(session.activityKind);
                    if (kind != null) {
                      ref.invalidate(
                        activityRouteProvider((
                          sessionUuid: wire.workoutId,
                          kind: kind,
                        )),
                      );
                    }
                    ref.invalidate(completedWorkoutHistoryProvider);
                  }
                }
              } else if (result == CompletedRouteImport.rejected) {
                consume = true;
              }
            }
          } else if (wire.type == 'receipt') {
            final packet = routes.completedPacket(session);
            if (packet == null ||
                wire.digest != ActivityRoutePacket.digest(packet) ||
                wire.size != packet.length) {
              consume = true;
            } else {
              await _markReceipt(wire.workoutId);
              if (!current()) return;
              if (_receipts.contains(wire.workoutId)) {
                consume = await _markBackgroundAcknowledged(wire, grant);
              }
            }
          } else {
            consume = true;
          }
        }
      } on FormatException {
        consume = true;
      } on TypeError {
        consume = true;
      }
      if (!current()) return;
      if (consume) {
        await transport.call<bool>('backgroundFinish', args);
      }
    }
  }

  Future<bool> _markBackgroundAcknowledged(RouteWire wire, String grant) async {
    if (!_current || _locking || grant != _backgroundEpoch) return false;
    final saved = await transport.call<bool>('backgroundMarkAck', {
      'account_key': _key,
      'epoch': grant,
      'id': wire.workoutId,
    });
    if (saved == true && _current && grant == _backgroundEpoch) {
      _backgroundAcknowledged.add(wire.workoutId);
      return true;
    }
    return false;
  }

  Future<void> _purgeReceipts() async {
    for (final id in _receipts.toList()) {
      if (!_current) throw StateError('account_changed');
      routes.purgeRoute(id);
      if (await transport.call<bool>('forgetReceipt', {
            'id': id,
            'account_key': _key,
          }) !=
          true) {
        throw StateError('route_cleanup_failed');
      }
      _receipts.remove(id);
    }
  }

  /// Explicit sign-out must finish the durable cleanup before the auth
  /// binding is removed and ObjectBox closes. Failure leaves the account
  /// unlocked with transfer stopped, so the user can retry.
  Future<void> prepareSignOut() async {
    if (!_current) return;
    _locking = true;
    _scheduled?.cancel();
    _pending.clear();
    final old = _epoch;
    _epoch = _ids.newId();
    try {
      await transport.call<void>('stop', {'account_key': _key, 'epoch': old});
      // Native revocation blocks arrivals even when Flutter is suspended.
      if (await transport.call<bool>('backgroundRevoke', _key) == false) {
        throw StateError('route_cleanup_failed');
      }
      if (await transport.call<bool>('configure', {
            'account_key': _key,
            'epoch': _epoch,
            'enabled': false,
          }) !=
          true) {
        throw StateError('route_cleanup_failed');
      }
      await transport.control(
        RouteWire.parse(
          jsonEncode({
            ..._base('hello', _zero, _ids.newId()),
            'enabled': false,
            'sent_at_ms': _nextHelloMs(),
          }),
        ),
      );
      if (await transport.call<bool>('beginCleanup', _key) != true) {
        throw StateError('route_cleanup_failed');
      }
      final ids = await transport.call<List<Object?>>('receiptIds');
      if (ids == null || !_current) throw StateError('route_cleanup_failed');
      _receipts.addAll(ids.whereType<String>().where(RouteWire._uuid.hasMatch));
      await _purgeReceipts();
      if (await transport.call<bool>('finishCleanup', _key) != true) {
        throw StateError('route_cleanup_failed');
      }
    } finally {
      _configured = false;
      _receiptLoaded = false;
      if (_current) {
        ref.read(routeTransferEnabledProvider.notifier).suspend();
      }
      _locking = false;
      if (_current) _schedule();
    }
  }

  Future<void> _markReceipt(String id) async {
    if (!_current) return;
    final epoch = _epoch;
    if (await transport.call<bool>('markReceipt', {
              'id': id,
              'account_key': _key,
              'epoch': epoch,
            }) ==
            true &&
        _current &&
        epoch == _epoch) {
      _receipts.add(id);
    }
  }

  Future<Object?> _receive(MethodCall call) async {
    if (!_current) return null;
    if (call.method == 'peerChanged') {
      _reset();
      return null;
    }
    if (call.method == 'backgroundPending') {
      _schedule();
      return null;
    }
    if (!_configured || !_receiptLoaded || _locking) return null;
    try {
      final args = call.arguments;
      final json = call.method == 'control'
          ? args as String
          : call.method == 'file' && args is Map
          ? args['metadata'] as String
          : null;
      if (json == null) return null;
      final wire = RouteWire.parse(json);
      if (wire.account != _key || wire.epoch != _epoch) return null;
      if (call.method == 'control' && wire.type == 'deleted') {
        final deletion = _deletions[wire.transferId];
        if (deletion != null && deletion.sameWorkout(wire)) {
          _confirmedDeletes.add(wire.workoutId);
          _deletions.remove(wire.transferId);
          _receipts.remove(wire.workoutId);
          await transport.call<bool>('forgetReceipt', {
            'account_key': _key,
            'id': wire.workoutId,
          });
        }
        return null;
      }
      if (!_enabled) return null;
      final expected = _pending[wire.transferId];
      if (expected == null || !wire.sameWorkout(expected)) return null;
      // Re-read the bound session/tombstone, never trust a stale manifest.
      final session = routes
          .routeManifest()
          .where((s) => s.uuid == wire.workoutId)
          .firstOrNull;
      if (session == null ||
          session.deletedAtMs != null ||
          session.origin != wire.fields['origin'] ||
          session.activityKind != wire.fields['kind'] ||
          session.startedAtMs != wire.fields['start_ms'] ||
          session.completedAtMs != wire.fields['end_ms']) {
        return null;
      }
      final epoch = _epoch;
      if (call.method == 'control' && wire.type == 'request') {
        final packet = routes.completedPacket(session);
        if (packet != null &&
            expected.digest == wire.digest &&
            expected.size == wire.size &&
            wire.digest == ActivityRoutePacket.digest(packet) &&
            wire.size == packet.length) {
          await transport.file(wire.reply('file'), packet);
        }
      } else if (call.method == 'control' && wire.type == 'receipt') {
        final packet = routes.completedPacket(session);
        if (packet != null &&
            wire.digest == ActivityRoutePacket.digest(packet) &&
            wire.size == packet.length) {
          await _markReceipt(wire.workoutId);
        }
      } else if (call.method == 'file' &&
          wire.type == 'file' &&
          expected.digest == null &&
          args is Map &&
          args['packet'] is Uint8List) {
        final bytes = args['packet'] as Uint8List;
        if (wire.size != bytes.length) return null;
        final result = factory(owner!, () => _user).importCompletedRoute(
          workoutUuid: wire.workoutId,
          startedAtMs: session.startedAtMs,
          completedAtMs: session.completedAtMs!,
          packet: bytes,
          sha256Hex: wire.digest!,
        );
        if (result == CompletedRouteImport.stored ||
            result == CompletedRouteImport.duplicate) {
          await _markReceipt(wire.workoutId);
          if (_current &&
              epoch == _epoch &&
              _receipts.contains(wire.workoutId)) {
            await transport.control(wire.reply('receipt'));
            if (_current && result == CompletedRouteImport.stored) {
              final kind = ActivityKind.fromWire(session.activityKind);
              if (kind != null) {
                ref.invalidate(
                  activityRouteProvider((
                    sessionUuid: wire.workoutId,
                    kind: kind,
                  )),
                );
              }
              ref.invalidate(completedWorkoutHistoryProvider);
            }
          }
        }
      }
    } on Object {
      // No receipt for invalid, stale, unbound or failed imports.
    }
    return null;
  }

  void _accountChanged() {
    if (_user != owner) dispose();
  }

  void dispose() {
    if (_closed) return;
    // The account store is still open while its auth listener runs. Purge
    // acknowledged copies only. Unsent routes stay in the locked partition.
    if (owner != null && _user != owner) {
      // A forced identity switch cannot await a cleanup. Record intent
      // for the original partition; its next open retries any markers.
      unawaited(transport.call<bool>('backgroundRevoke', _key));
      unawaited(transport.call<bool>('beginCleanup', _key));
      for (final id in _receipts) {
        try {
          routes.purgeRoute(id);
          unawaited(
            transport.call<bool>('forgetReceipt', {
              'id': id,
              'account_key': _key,
            }),
          );
        } on Object {
          // A failed purge retains the marker, never erases an unsent copy.
        }
      }
    }
    _closed = true;
    _timer?.cancel();
    _scheduled?.cancel();
    _lifecycle?.dispose();
    auth?.removeListener(_accountChanged);
    if (auth?.prepareLocalSignOut == prepareSignOut) {
      auth?.prepareLocalSignOut = null;
    }
    unawaited(_peer?.cancel());
    unawaited(_reach?.cancel());
    _pending.clear();
    transport.channel.setMethodCallHandler(null);
    unawaited(
      transport.call<void>('stop', {
        'account_key': owner == null ? null : _key,
        'epoch': _epoch,
      }),
    );
  }
}

WatchRouteSync? createWatchRouteSync(Ref ref) {
  if (defaultTargetPlatform != TargetPlatform.iOS) return null;
  final controller = WatchRouteSync(ref);
  ref.onDispose(controller.dispose);
  return controller;
}

final watchRouteSyncProvider = Provider<WatchRouteSync?>(createWatchRouteSync);

class WatchRouteSyncHost extends ConsumerWidget {
  const WatchRouteSyncHost({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(watchRouteSyncProvider);
    return child;
  }
}

/// The account deletion flow erases ObjectBox separately, and must also
/// erase protected native transfer staging and receipt markers.
Future<void> erasePairedRouteAccount(String owner) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return;
  final erased = await const WatchRouteTransport().call<bool>(
    'eraseAccount',
    watchAccountKey(owner),
  );
  if (erased != true) throw StateError('route_cleanup_failed');
}
