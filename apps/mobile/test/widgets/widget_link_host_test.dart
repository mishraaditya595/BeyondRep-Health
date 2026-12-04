import 'dart:async';

import 'package:beyondrep/app/beyondrep_app.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/watch/application/live_watch_workout.dart';
import 'package:beyondrep/features/widgets/application/widget_publisher.dart';
import 'package:beyondrep/features/widgets/data/widget_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _LinkStore implements WidgetStore {
  _LinkStore(this.launch);
  final String? launch;
  int launchTakes = 0;
  final controller = StreamController<String>.broadcast();

  @override
  Future<void> publish(String json) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<String?> takeLaunchLink() async {
    launchTakes++;
    return launch;
  }

  @override
  Stream<String> get links => controller.stream;
}

class _LiveWatch extends LiveWatchWorkoutController {
  @override
  LiveWatchState build() => const LiveWatchState();
}

GoRouter _router(String initial) => GoRouter(
  initialLocation: initial,
  routes: [
    for (final path in [
      '/today',
      '/train',
      '/health/sleep',
      '/health/readiness',
    ])
      GoRoute(path: path, builder: (_, _) => Text(path)),
  ],
);

Future<GoRouter> _pump(
  WidgetTester tester,
  _LinkStore store, {
  String initial = '/train',
}) async {
  final router = _router(initial);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        widgetStoreProvider.overrideWithValue(store),
        routerProvider.overrideWithValue(router),
        programRoutineProvider.overrideWithValue(null),
        activeWorkoutProvider.overrideWithValue(
          const AsyncData<ActiveWorkoutView?>(null),
        ),
        liveWatchWorkoutProvider.overrideWith(_LiveWatch.new),
      ],
      child: WidgetLinkHost(child: MaterialApp.router(routerConfig: router)),
    ),
  );
  await tester.pump();
  await tester.pump();
  return router;
}

String _location(GoRouter router) =>
    router.routeInformationProvider.value.uri.path;

void main() {
  testWidgets('launch link opens health sleep', (tester) async {
    final store = _LinkStore('beyondrep://open/health/sleep');
    final router = await _pump(tester, store);
    expect(_location(router), '/health/sleep');
    expect(store.launchTakes, 1);
  });

  testWidgets('running link to unknown destination opens today', (
    tester,
  ) async {
    final store = _LinkStore(null);
    final router = await _pump(tester, store);
    expect(_location(router), '/train');
    store.controller.add('beyondrep://open/does-not-exist');
    await tester.pump();
    await tester.pump();
    expect(_location(router), '/today');
  });

  testWidgets('a running link opens its destination', (tester) async {
    final store = _LinkStore(null);
    final router = await _pump(tester, store, initial: '/today');
    store.controller.add('beyondrep://open/health/energy');
    await tester.pump();
    expect(_location(router), '/health/readiness');
  });

  testWidgets('the launch link is read once across rebuilds', (tester) async {
    final store = _LinkStore('beyondrep://open/train');
    await _pump(tester, store, initial: '/today');
    await tester.pump();
    expect(store.launchTakes, 1);
  });
}
