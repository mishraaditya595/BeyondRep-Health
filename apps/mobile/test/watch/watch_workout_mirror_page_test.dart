import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/features/train/active_workout_page.dart'
    show AddSetButton;
import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/features/account/account_auth_controller.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/watch/application/live_watch_workout.dart';
import 'package:beyondrep/features/watch/application/watch_sync_controller.dart';
import 'package:beyondrep/features/watch/data/watch_live_link.dart';
import 'package:beyondrep/features/watch/domain/watch_account_key.dart';
import 'package:beyondrep/features/watch/domain/watch_message.dart';
import 'package:beyondrep/features/watch/widgets/live_watch_auto_open.dart';
import 'package:beyondrep/features/watch/widgets/live_watch_workout_card.dart';
import 'package:beyondrep/features/watch/widgets/watch_workout_mirror_page.dart';
import 'package:beyondrep/features/train/train_library_state.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/core/units/weight_unit_setting.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fake_account_auth.dart';
import 'fake_watch_live_link.dart';

class _Ids implements UuidFactory {
  int n = 0;
  @override
  String newId() =>
      '77777777-3333-4333-8333-${(n++).toString().padLeft(12, '0')}';
}

const _session = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const _set1 = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const _set2 = 'dddddddd-dddd-4ddd-8ddd-ddddddddddd2';
final _t0 = DateTime.utc(2026, 11, 24, 8);

/// A `session_state` built from the shared fixture, so it stays valid.
String _state({
  int at = 0,
  String status = 'active',
  String session = _session,
  List<String> applied = const [],
  String? endReason,
  int? restSeconds,
}) {
  final json = jsonDecode(
    File('../../contracts/watch_link/v1/fixtures/valid/session_state.json')
        .readAsStringSync(),
  ) as Map<String, Object?>;
  json['account_key'] = watchAccountKey(accountA);
  json['message_id'] =
      '99999999-3333-4333-8333-${at.toString().padLeft(12, '0')}';
  json['sent_at_utc'] = _t0.add(Duration(seconds: at)).toIso8601String();
  final body = json['body']! as Map<String, Object?>;
  body['session_id'] = session;
  body['status'] = status;
  body['started_at_utc'] = _t0.toIso8601String();
  body.remove('rest_deadline_utc');
  if (status == 'ended') {
    body.remove('current_set_id');
    body['end_reason'] = endReason ?? 'completed';
  }
  if (applied.isNotEmpty) body['applied_command_ids'] = applied;
  if (restSeconds != null) {
    for (final e in body['exercises']! as List) {
      for (final set in (e! as Map)['sets']! as List) {
        if ((set! as Map)['set_id'] == _set2) set['rest_seconds'] = restSeconds;
      }
    }
  }
  return jsonEncode(json);
}

const _stretch = 'ffffffff-ffff-4fff-8fff-ffffffffffff';
const _stretch1 = 'dddddddd-dddd-4ddd-8ddd-ddddddddddd3';
const _stretch2 = 'dddddddd-dddd-4ddd-8ddd-ddddddddddd4';

/// [_state] with a second, timed exercise whose sets are all warm-ups, as
/// the plan snapshot sends a stretch.
String _stretchState({String exerciseId = _stretch}) {
  final json = jsonDecode(_state()) as Map<String, Object?>;
  final body = json['body']! as Map<String, Object?>;
  (body['exercises']! as List).add({
    'exercise_id': exerciseId,
    'name': 'Hamstring stretch',
    'kind': 'duration',
    'sets': [
      {
        'set_id': _stretch1,
        'position': 0,
        'kind': 'warmup',
        'status': 'completed',
        'duration_seconds': 45,
      },
      {
        'set_id': _stretch2,
        'position': 1,
        'kind': 'warmup',
        'status': 'planned',
      },
    ],
  });
  return jsonEncode(json);
}

String _activityState({int at = 0, String status = 'active'}) {
  final json = jsonDecode(
    File(
      '../../contracts/watch_link/v1/fixtures/valid/'
      'session_state_activity.json',
    ).readAsStringSync(),
  ) as Map<String, Object?>;
  json['account_key'] = watchAccountKey(accountA);
  json['message_id'] =
      '99999999-3333-4333-8333-${(at + 500).toString().padLeft(12, '0')}';
  json['sent_at_utc'] = _t0.add(Duration(seconds: at)).toIso8601String();
  final body = json['body']! as Map<String, Object?>;
  body['session_id'] = _session;
  body['status'] = status;
  body['owner'] = 'watch';
  body['started_at_utc'] = _t0.toIso8601String();
  return jsonEncode(json);
}

class _Pounds extends WeightUnitSetting {
  @override
  LoadUnit build() => LoadUnit.lb;
}

class _Harness {
  _Harness(
    this.tester, {
    List<ExerciseRecord>? definitions,
    bool pounds = false,
  }) {
    api = FakeAuthApi()..sessionId = accountA;
    bound = FakeBoundAccountStore()..saved = accountA;
    auth = controller(api, bound);
    link = FakeWatchLiveLink();
    container = ProviderContainer(
      overrides: [
        accountAuthControllerProvider.overrideWithValue(auth),
        watchLiveLinkProvider.overrideWithValue(link),
        watchMessageIdsProvider.overrideWithValue(_Ids()),
        wallClockProvider.overrideWithValue(() => _t0.add(elapsed)),
        if (pounds) weightUnitProvider.overrideWith(_Pounds.new),
        if (definitions != null)
          trainLibraryProvider.overrideWith(
            (ref) async =>
                WorkoutLibrarySnapshot(exercises: definitions, plans: const []),
          ),
      ],
    );
    addTearDown(() async {
      await close();
      await api.dispose();
      await link.dispose();
    });
  }

  bool _closed = false;

  /// The controller's 1 s timer must be gone before a test body ends.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    auth.dispose();
  }

  final WidgetTester tester;
  late final FakeAuthApi api;
  late final FakeBoundAccountStore bound;
  late final AccountAuthController auth;
  late final FakeWatchLiveLink link;
  late final ProviderContainer container;
  Duration elapsed = Duration.zero;
  late GoRouter router;

  Future<void> pump({
    String initial = '/train/watch-workout',
    double width = 400,
    double textScale = 1,
    Brightness brightness = Brightness.light,
    Widget? home,
  }) async {
    await auth.restore();
    container.read(liveWatchWorkoutProvider);
    router = GoRouter(
      initialLocation: initial,
      routes: [
        ShellRoute(
          builder: (_, state, child) =>
              LiveWatchAutoOpen(location: state.uri.path, child: child),
          routes: [
            GoRoute(
              path: '/train',
              builder: (_, _) => Scaffold(
                body: Column(
                  children: [
                    const Text('Train home'),
                    const LiveWatchWorkoutCard(),
                    home ?? const SizedBox(),
                  ],
                ),
              ),
            ),
            GoRoute(
              path: '/today',
              builder: (_, _) => Scaffold(
                body: Column(
                  children: [
                    const Text('Today home'),
                    Builder(
                      builder: (context) => TextButton(
                        onPressed: () => context.push(liveWatchWorkoutRoute),
                        child: const Text('Open watch workout'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            GoRoute(
              path: liveWatchWorkoutRoute,
              builder: (_, _) => const WatchWorkoutMirrorPage(),
            ),
          ],
        ),
      ],
    );
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: BeyondRepTheme.build(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> receive(String json) async {
    link.receive(json);
    await tester.pump();
  }

  List<SessionCommand> get commands => [
    for (final json in link.sent)
      WatchMessage.fromJson(jsonDecode(json) as Map<String, Object?>)
          as SessionCommand,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shows the workout, completed values and the current set', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    expect(find.text('Synthetic push day'), findsOneWidget);
    expect(find.text('Watch'), findsWidgets);
    expect(find.text('Synthetic press'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-current-set')), findsOneWidget);
    expect(find.byKey(const ValueKey('live-set-$_set2')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('live-set-$_set2')),
        matching: find.byKey(const ValueKey('live-current-set')),
      ),
      findsOneWidget,
    );
    final load = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const ValueKey('weight-$_set1')),
        matching: find.byType(EditableText),
      ),
    );
    expect(load.controller.text, '60.0');
    await h.close();
  });

  testWidgets('the mirror never asks effort and its tag does not reopen', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    const question = 'How hard was that? (optional)';
    expect(find.text(question), findsNothing);
    expect(find.text('RPE 8'), findsOneWidget);
    await tester.tap(find.text('RPE 8'));
    await tester.pumpAndSettle();
    expect(find.text(question), findsNothing);
    expect(find.text('Easy'), findsNothing);
    expect(h.commands, isEmpty);
    await h.close();
  });

  testWidgets('logging a set shows Saving until the watch applied it', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    await tester.enterText(find.byKey(const ValueKey('weight-$_set2')), '62.5');
    await tester.enterText(find.byKey(const ValueKey('reps-$_set2')), '7');
    await tester.tap(find.byTooltip('Save set 2'));
    await tester.pump();
    expect(find.text('Saving…'), findsOneWidget);
    final sent = h.commands.single;
    expect(sent.command, 'log_set');
    expect(sent.set?['set_id'], _set2);
    await h.receive(_state(at: 2, applied: [sent.commandId]));
    expect(find.text('Saving…'), findsNothing);
    await h.close();
  });

  testWidgets('in pounds an empty set is logged in lb', (tester) async {
    final h = _Harness(tester, pounds: true);
    await h.pump();
    await h.receive(_state());
    await tester.enterText(find.byKey(const ValueKey('weight-$_set2')), '135');
    await tester.enterText(find.byKey(const ValueKey('reps-$_set2')), '5');
    await tester.tap(find.byTooltip('Save set 2'));
    await tester.pump();
    expect(h.commands.single.set?['input_unit'], 'lb');
    await h.close();
  });

  testWidgets('out of reach: banner shown and controls are off', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    h.link.disconnect();
    await tester.pump();
    expect(find.text('Watch out of reach'), findsOneWidget);
    final finish = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Finish'),
    );
    expect(finish.onPressed, isNull);
    await tester.tap(find.byTooltip('Save set 2'), warnIfMissed: false);
    await tester.pump();
    expect(h.link.sent, isEmpty);
    await h.close();
  });

  testWidgets('discard asks first and sends nothing when kept', (tester) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    await tester.tap(find.byTooltip('Discard workout'));
    await tester.pumpAndSettle();
    expect(find.text('Discard workout?'), findsOneWidget);
    await tester.tap(find.text('Keep training'));
    await tester.pumpAndSettle();
    expect(h.link.sent, isEmpty);
    await tester.tap(find.byTooltip('Discard workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard workout'));
    await tester.pumpAndSettle();
    expect(h.commands.single.command, 'discard');
    await h.close();
  });

  testWidgets('finish sends the command, then ended returns to Train', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    await tester.tap(find.widgetWithText(FilledButton, 'Finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish workout'));
    await tester.pumpAndSettle();
    expect(h.commands.single.command, 'finish');
    await h.receive(_state(at: 3, status: 'ended'));
    await tester.pumpAndSettle();
    expect(find.text('Train home'), findsOneWidget);
    expect(find.text('Saved on your watch'), findsOneWidget);
    await h.close();
  });

  testWidgets('the rest button uses the planned rest of the set, else 90 s', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    expect(find.text('Start 90 s rest'), findsOneWidget);
    await tester.tap(find.text('Start 90 s rest'));
    await tester.pump();
    expect(h.commands.last.command, 'start_rest');
    expect(h.commands.last.restSeconds, 90);
    await h.receive(_state(at: 2, restSeconds: 120));
    expect(find.text('Start 120 s rest'), findsOneWidget);
    await tester.tap(find.text('Start 120 s rest'));
    await tester.pump();
    expect(h.commands.last.restSeconds, 120);
    await h.close();
  });

  testWidgets('ended returns to the page the person came from', (tester) async {
    final h = _Harness(tester);
    await h.pump(initial: '/today');
    await tester.tap(find.text('Open watch workout'));
    await tester.pumpAndSettle();
    await h.receive(_state());
    expect(find.text('Watch workout'), findsOneWidget);
    await h.receive(_state(at: 3, status: 'ended'));
    await tester.pumpAndSettle();
    expect(find.text('Today home'), findsOneWidget);
    expect(find.text('Train home'), findsNothing);
    expect(find.text('Saved on your watch'), findsOneWidget);
    await h.close();
  });

  testWidgets('a fresh workout opens the page once per session', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump(initial: '/train');
    expect(find.text('Train home'), findsOneWidget);
    await h.receive(_state());
    await tester.pumpAndSettle();
    expect(find.text('Watch workout'), findsOneWidget);
    h.router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Train home'), findsOneWidget);
    await h.receive(_state(at: 4));
    await tester.pumpAndSettle();
    expect(find.text('Watch workout'), findsNothing);
    // The Train card still offers it.
    expect(find.text('Workout on your watch'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Watch workout'), findsOneWidget);
    await h.close();
  });

  testWidgets(
    'a second workout in the same foreground does not open the page, coming back to the foreground does',
    (tester) async {
      final h = _Harness(tester);
      await h.pump(initial: '/train');
      await h.receive(_state());
      await tester.pumpAndSettle();
      expect(find.text('Watch workout'), findsOneWidget);
      h.router.pop();
      await tester.pumpAndSettle();
      const other = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
      await h.receive(_state(at: 5, session: other));
      await tester.pumpAndSettle();
      expect(find.text('Watch workout'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Watch workout'), findsOneWidget);
      await h.close();
    },
  );

  testWidgets('the first fresh state after coming back opens the page', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump(initial: '/train');
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    await h.receive(_state());
    await tester.pumpAndSettle();
    expect(find.text('Watch workout'), findsOneWidget);
    await h.close();
  });

  testWidgets('never opens over a dialog, opens on the next state after it', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump(
      initial: '/train',
      home: Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () => showNsConfirm(
            context,
            title: 'Test dialog',
            message: 'Synthetic',
            cancelLabel: 'No',
            confirmLabel: 'Yes',
          ),
          child: const Text('Ask'),
        ),
      ),
    );
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    await h.receive(_state());
    await tester.pumpAndSettle();
    expect(find.text('Test dialog'), findsOneWidget);
    expect(find.text('Watch workout'), findsNothing);
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    await h.receive(_state(at: 3));
    await tester.pumpAndSettle();
    expect(find.text('Watch workout'), findsOneWidget);
    await h.close();
  });

  testWidgets('an account switch forgets which sessions were opened', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump(initial: '/train');
    await h.receive(_state());
    await tester.pumpAndSettle();
    expect(h.container.read(liveWatchOpenedSessionsProvider), {_session});
    await h.auth.signOut();
    h.api.verifiedId = accountB;
    await tester.pump();
    expect(h.container.read(liveWatchOpenedSessionsProvider), isEmpty);
    await h.close();
  });

  testWidgets('a start button opens the mirror while the watch is live', (
    tester,
  ) async {
    final h = _Harness(tester);
    var started = false;
    await h.pump(
      initial: '/train',
      home: Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () {
            if (openLiveWatchWorkoutInstead(context, ref)) return;
            started = true;
          },
          child: const Text('Start test'),
        ),
      ),
    );
    await tester.tap(find.text('Start test'));
    await tester.pump();
    expect(started, isTrue);
    await h.receive(_state());
    await tester.pumpAndSettle();
    h.router.pop();
    await tester.pumpAndSettle();
    started = false;
    await tester.tap(find.text('Start test'));
    await tester.pumpAndSettle();
    expect(started, isFalse);
    expect(find.text('Watch workout'), findsOneWidget);
    await h.close();
  });

  testWidgets('tablet width uses two columns without overflow', (tester) async {
    final h = _Harness(tester);
    await h.pump(width: 1000);
    await h.receive(_state());
    expect(tester.takeException(), isNull);
    expect(find.text('Synthetic press'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Finish'), findsOneWidget);
    await h.close();
  });

  testWidgets('200 percent text has no overflow', (tester) async {
    final h = _Harness(tester);
    await h.pump(textScale: 2);
    await h.receive(_state());
    expect(tester.takeException(), isNull);
    await h.close();
  });

  for (final brightness in Brightness.values) {
    testWidgets('the mirror fits 2x text at 320x640 with rest, $brightness', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.pump(width: 320, textScale: 2, brightness: brightness);
      tester.view.physicalSize = const Size(320, 640);
      await h.receive(_state());
      await h.receive(_state(at: 1));
      await tester.tap(find.text('Start 90 s rest'));
      await tester.pump();
      await h.receive(
        _state(at: 2).replaceFirst(
          '"body":{',
          '"body":{"rest_deadline_utc":"${_t0.add(const Duration(seconds: 92)).toIso8601String()}",',
        ),
      );
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
      await h.close();
    });
  }

  testWidgets('Add set matches the phone logger', (tester) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    expect(find.byType(AddSetButton), findsOneWidget);
    expect(find.byType(FilledButton), findsWidgets);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is FilledButton &&
            w.child is Row &&
            w.onPressed != null &&
            (w.child! as Row).children.any(
              (c) => c is Text && c.data == 'Add set',
            ),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(AddSetButton),
        matching: find.byType(OutlinedButton),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byType(AddSetButton));
    await tester.pump();
    expect(h.commands.where((c) => c.command == 'add_set'), hasLength(1));
    await h.close();
  });

  testWidgets('the current set is tagged, not bordered', (tester) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    expect(find.text('On your watch'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('live-current-set')),
        matching: find.byType(NsTag),
      ),
      findsOneWidget,
    );
    final borders = find.descendant(
      of: find.byKey(const ValueKey('live-current-set')),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).border != null,
      ),
    );
    expect(borders, findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('Current set on your watch')),
      findsOneWidget,
    );
    await h.close();
  });

  testWidgets('the watch tag adds nothing to the current set label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    expect(find.text('On your watch'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('On your watch')), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('Current set on your watch')),
      findsOneWidget,
    );
    await h.close();
    handle.dispose();
  });

  testWidgets('elapsed and rest each read as one phrase', (tester) async {
    final handle = tester.ensureSemantics();
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    expect(
      find.bySemanticsLabel(RegExp(r'^Elapsed\s+\d\d:\d\d$')),
      findsOneWidget,
    );
    await h.receive(_state(at: 1));
    await tester.tap(find.text('Start 90 s rest'));
    await tester.pump();
    await h.receive(
      _state(at: 2).replaceFirst(
        '"body":{',
        '"body":{"rest_deadline_utc":"${_t0.add(const Duration(seconds: 92)).toIso8601String()}",',
      ),
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Rest\s+\d\d:\d\d$')),
      findsOneWidget,
    );
    await h.close();
    handle.dispose();
  });

  for (final brightness in Brightness.values) {
    testWidgets('rest and elapsed use the time colour in $brightness', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.pump(brightness: brightness);
      await h.receive(_state());
      final time = BeyondRepTheme.build(brightness).metricColor(NsMetric.time);
      final values = tester
          .widgetList<NsMetricValue>(find.byType(NsMetricValue))
          .toList();
      expect(values, hasLength(1));
      expect(values.single.metric, NsMetric.time);
      expect(values.single.size, NsMetricSize.small);
      expect(find.text('Elapsed'), findsOneWidget);
      expect(find.text('No rest running'), findsOneWidget);
      await h.receive(_state(at: 1));
      await tester.tap(find.text('Start 90 s rest'));
      await tester.pump();
      await h.receive(
        _state(at: 2).replaceFirst(
          '"body":{',
          '"body":{"rest_deadline_utc":"${_t0.add(const Duration(seconds: 92)).toIso8601String()}",',
        ),
      );
      expect(find.text('Rest'), findsOneWidget);
      final rich = tester.widgetList<RichText>(
        find.descendant(
          of: find.byType(NsMetricValue),
          matching: find.byType(RichText),
        ),
      );
      expect(rich, hasLength(2));
      for (final r in rich) {
        expect(r.text.toPlainText(), isNotEmpty);
        final colours = <Color?>[];
        r.text.visitChildren((span) {
          if (span is TextSpan && (span.text ?? '').isNotEmpty) {
            colours.add(span.style?.color);
          }
          return true;
        });
        expect(colours, isNotEmpty);
        expect(colours.every((c) => c == time), isTrue);
      }
      await h.close();
    });
  }

  testWidgets('activity metrics read as a label with their value', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_activityState());
    // One screen-reader stop per metric, the unit spoken as a word, and the
    // metric colours the design system gives these values.
    for (final label in ['Distance', 'Moving time', 'Pace']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.byType(NsMetricValue), findsWidgets);
    expect(find.textContaining('Distance:'), findsNothing);
    // The unit is drawn short and spoken as a word.
    expect(
      find.bySemanticsLabel(RegExp('Pace .* per kilometre')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Distance .* kilometres')),
      findsOneWidget,
    );
    expect(find.text('Outdoor activity'), findsOneWidget);
    await h.close();
  });

  testWidgets('a failed command fits 2x text on a 320 dp phone', (
    tester,
  ) async {
    final h = _Harness(tester);
    await h.pump(width: 320, textScale: 2);
    tester.view.physicalSize = const Size(320, 640);
    await h.receive(_state());
    await tester.scrollUntilVisible(
      find.text('Start 90 s rest'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Start 90 s rest'));
    await tester.pump();
    for (var s = 5; s <= 40; s += 5) {
      h.elapsed = Duration(seconds: s);
      await tester.pump(const Duration(seconds: 5));
      await h.receive(_state(at: s));
    }
    await tester.scrollUntilVisible(
      find.text('Not saved on your watch'),
      -160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Not saved on your watch'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await h.close();
  });

  testWidgets('a failed command offers Try again', (tester) async {
    final h = _Harness(tester);
    await h.pump();
    await h.receive(_state());
    await tester.tap(find.text('Start 90 s rest'));
    await tester.pump();
    for (var s = 5; s <= 40; s += 5) {
      h.elapsed = Duration(seconds: s);
      await tester.pump(const Duration(seconds: 5));
      await h.receive(_state(at: s));
    }
    expect(find.text('Not saved on your watch'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    await h.close();
  });

  group('a stretch', () {
    String badge(WidgetTester tester, String setId) => tester
        .widget<Text>(
          find
              .descendant(
                of: find.descendant(
                  of: find.byKey(ValueKey('live-set-$setId')),
                  matching: find.byType(Tooltip),
                ),
                matching: find.byType(Text),
              )
              .first,
        )
        .data!;

    Future<void> expectStretchOptions(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('live-set-$_stretch1')),
          matching: find.byTooltip('Set 1 options'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Set 1 options'), findsWidgets);
      expect(find.text('Set type'), findsNothing);
      expect(find.text('Load unit'), findsNothing);
      expect(find.text('Effort (RPE, optional)'), findsNothing);
    }

    testWidgets('without a definition: numbered sets and no lift options', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.pump();
      await h.receive(_stretchState());
      expect(badge(tester, _stretch1), '1');
      expect(badge(tester, _stretch2), '2');
      expect(find.text('W'), findsNothing);
      await expectStretchOptions(tester);
      await h.close();
    });

    testWidgets('by its definition: numbered sets and no lift options', (
      tester,
    ) async {
      final h = _Harness(
        tester,
        definitions: const [
          ExerciseRecord(
            uuid: 'builtin.v1.hamstring-stretch',
            name: 'Hamstring stretch',
            muscleGroup: 'Legs',
            equipment: 'Bodyweight',
            movementCategory: 'Mobility',
            inputMode: 'duration',
            isBuiltIn: true,
            updatedAtMs: 0,
          ),
        ],
      );
      await h.pump();
      await h.container.read(trainLibraryProvider.future);
      await h.receive(
        _stretchState(exerciseId: 'builtin.v1.hamstring-stretch'),
      );
      expect(badge(tester, _stretch1), '1');
      expect(badge(tester, _stretch2), '2');
      await expectStretchOptions(tester);
      await h.close();
    });

    testWidgets('a training definition keeps lift warm-ups', (tester) async {
      final h = _Harness(
        tester,
        definitions: const [
          ExerciseRecord(
            uuid: 'builtin.v1.plank',
            name: 'Plank',
            muscleGroup: 'Core',
            equipment: 'Bodyweight',
            movementCategory: 'Core',
            inputMode: 'duration',
            isBuiltIn: true,
            updatedAtMs: 0,
            primaryMuscles: ['abs'],
          ),
        ],
      );
      await h.pump();
      await h.container.read(trainLibraryProvider.future);
      await h.receive(_stretchState(exerciseId: 'builtin.v1.plank'));
      expect(badge(tester, _stretch1), 'W');
      expect(badge(tester, _stretch2), 'W');
      await h.close();
    });
  });
}
