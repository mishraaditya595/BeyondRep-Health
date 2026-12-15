import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/beyondrep_app.dart';
import '../../../core/clock.dart';
import '../../../core/units/weight_unit_setting.dart';
import '../../account/account_auth_controller.dart';
import '../../account/account_auth_provider.dart';
import '../../health/application/health_overview.dart';
import '../../progress/muscle_recovery.dart';
import '../../progress/workout_history_state.dart';
import '../../programs/application/program_providers.dart';
import '../../train/active_workout_state.dart';
import '../../train/train_library_state.dart';
import '../../watch/application/live_watch_workout.dart';
import '../../watch/domain/watch_account_key.dart';
import '../../workouts/domain/workout_models.dart';
import '../data/widget_store.dart';
import 'widget_destination.dart';
import 'widget_snapshot_builder.dart';

const _debounce = Duration(seconds: 2);

/// The account key this process published for last. A start for another
/// account clears the store first, so a widget never shows the earlier
/// account's snapshot while the new one is built.
String? _lastKeySeen;

@visibleForTesting
void resetWidgetPublisherForTest() => _lastKeySeen = null;

/// Keeps the on-device widget snapshot (ADR-0024) current for the signed-in
/// account. Lives exactly as long as the signed-in scope: disposing it
/// (sign-out, account switch) clears the store. Identical content is never
/// written twice, and nothing is written while an input is still loading.
class WidgetPublisher {
  WidgetPublisher(this._ref)
    : _auth = _ref.read(accountAuthControllerProvider),
      _store = _ref.read(widgetStoreProvider),
      _clock = _ref.read(wallClockProvider) {
    _user = _auth?.userId;
    final key = _user == null ? null : watchAccountKey(_user);
    if (key != null) {
      if (_lastKeySeen != null && _lastKeySeen != key) {
        unawaited(_clear());
      }
      _lastKeySeen = key;
    }
    _auth?.addListener(_onAuthChanged);
    _lifecycle = AppLifecycleListener(onResume: _schedule);
    _ref.listen(completedWorkoutHistoryProvider, (_, _) => _schedule());
    _ref.listen(trainLibraryProvider, (_, _) => _schedule());
    _ref.listen(programRoutineProvider, (_, _) => _schedule());
    _ref.listen(activeWorkoutProvider, (_, _) => _schedule());
    _ref.listen(liveWatchWorkoutProvider, (_, _) => _schedule());
    _ref.listen(muscleRecoveryProvider, (_, _) => _schedule());
    _ref.listen(healthOverviewProvider, (_, _) => _schedule());
    _ref.listen(localNowProvider, (_, _) => _schedule());
    _ref.listen(weightUnitProvider, (_, _) => _schedule());
    _schedule();
  }

  final Ref _ref;
  final AccountAuthController? _auth;
  final WidgetStore _store;
  final DateTime Function() _clock;
  late final AppLifecycleListener _lifecycle;
  late final String? _user;
  Timer? _timer;
  bool _disposed = false;
  bool _busy = false;
  bool _again = false;

  /// The content the store last accepted, without the generation time.
  String? _lastContent;

  void _onAuthChanged() {
    // The signed-in scope is about to end; nothing is built for a user the
    // providers may no longer hold data for.
    if (_auth?.userId != _user) _timer?.cancel();
  }

  void _schedule() {
    if (_disposed || _user == null) return;
    _timer?.cancel();
    _timer = Timer(_debounce, () => unawaited(_run()));
  }

  Future<void> _clear() async {
    try {
      await _store.clear();
    } catch (error) {
      debugPrint('widget clear failed: ${error.runtimeType}');
    }
  }

  Future<void> _run() async {
    if (_disposed) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      final built = _build();
      if (built == null || built.content == _lastContent) return;
      await _store.publish(built.json);
      if (!_disposed) _lastContent = built.content;
    } catch (error) {
      // Never log values; the type only.
      debugPrint('widget publish failed: ${error.runtimeType}');
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        _schedule();
      }
    }
  }

  /// The encoded snapshot and its content without the generation time (the
  /// part that decides whether anything changed), or null while an input is
  /// loading or failed (the earlier file stays).
  ({String json, String content})? _build() {
    final user = _auth?.userId;
    if (user == null || user != _user) return null;
    final history = _ref.read(completedWorkoutHistoryProvider);
    if (history.isLoading || history.hasError || !history.hasValue) {
      return null;
    }
    final health = _ref.read(healthOverviewProvider);
    if (health.isLoading) return null;

    // One clock reading feeds both times, so the expiry is always after the
    // generation time. localNowProvider is only a trigger.
    final now = _clock();
    final localNow = now.toLocal();
    // Another account's overview is never published.
    final loaded = health.value;
    final overview = loaded?.ownerId == user ? loaded : null;
    final snapshot = buildWidgetSnapshot(
      accountKey: watchAccountKey(user),
      localNow: localNow,
      nowUtc: now.toUtc(),
      uses24h: PlatformDispatcher.instance.alwaysUse24HourFormat,
      history: history.requireValue,
      routine: _ref.read(programRoutineProvider),
      exercises: _ref.read(trainLibraryProvider).value?.exercises ?? const [],
      active: _active(),
      recovery: _ref.read(muscleRecoveryProvider),
      overview: overview,
      healthStale:
          overview != null &&
          (hasStaleEnergy(overview, localNow) ||
              hasStaleReadiness(overview, localNow)),
      loadUnit: _ref.read(weightUnitProvider),
    );
    final json = snapshot.encode();
    final content = Map<String, Object?>.of(snapshot.toJson())
      ..remove('generated_at_utc');
    return (json: json, content: jsonEncode(content));
  }

  WidgetActiveInput? _active() {
    final phone = _ref.read(activeWorkoutProvider).value?.session;
    if (phone != null) {
      return WidgetActiveInput(
        source: 'phone',
        kind: phone.activity == null ? 'strength' : 'activity',
        title: phone.name,
        startedAtUtc: phone.startedAtUtc.toUtc(),
        paused: phone.status == WorkoutStatus.paused,
      );
    }
    final live = _ref.read(liveWatchWorkoutProvider);
    final watch = live.isLive ? live.workout : null;
    if (watch == null) return null;
    return WidgetActiveInput(
      source: 'watch',
      kind: watch.activity == null ? 'strength' : 'activity',
      title: watch.name,
      startedAtUtc: watch.startedAt.toUtc(),
      paused: watch.isPaused,
    );
  }

  /// The signed-in scope ended: stop, and take the snapshot off the device.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _auth?.removeListener(_onAuthChanged);
    _lifecycle.dispose();
    unawaited(_clear());
  }
}

final widgetPublisherProvider = Provider<WidgetPublisher>((ref) {
  final publisher = WidgetPublisher(ref);
  ref.onDispose(publisher.dispose);
  return publisher;
});

/// Keeps [widgetPublisherProvider] alive for the signed-in scope.
class WidgetSnapshotHost extends ConsumerWidget {
  const WidgetSnapshotHost({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(widgetPublisherProvider);
    return child;
  }
}

/// Opens the screen a tapped widget asked for. The link text goes to
/// [widgetRouteFor] exactly as the store delivered it. It sits above the
/// app's `MaterialApp.router`, so it navigates with [routerProvider]'s router
/// instead of `GoRouter.of(context)`.
class WidgetLinkHost extends ConsumerStatefulWidget {
  const WidgetLinkHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<WidgetLinkHost> createState() => _WidgetLinkHostState();
}

class _WidgetLinkHostState extends ConsumerState<WidgetLinkHost> {
  StreamSubscription<String>? _links;

  @override
  void initState() {
    super.initState();
    final store = ref.read(widgetStoreProvider);
    _links = store.links.listen(_open);
    unawaited(_openLaunchLink(store));
  }

  Future<void> _openLaunchLink(WidgetStore store) async {
    final link = await store.takeLaunchLink();
    if (link != null) _open(link);
  }

  void _open(String link) {
    if (!mounted) return;
    final route = widgetRouteFor(
      link,
      nextPlanUuid: ref.read(programRoutineProvider)?.nextPlanUuid,
      hasPhoneSession: ref.read(activeWorkoutProvider).value != null,
      hasWatchSession: ref.read(liveWatchWorkoutProvider).isLive,
    );
    ref.read(routerProvider).go(route);
  }

  @override
  void dispose() {
    unawaited(_links?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
