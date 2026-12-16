import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/core/units/weight_unit_setting.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/design/section.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/account/account_sync_page.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/programs/data/program_sync_entities.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:beyondrep/features/sync/workout_conflict_resolution.dart';
import 'package:beyondrep/features/sync/workout_upload_coordinator.dart';
import 'package:beyondrep/features/train/rest_alerts/rest_alert_channel.dart';
import 'package:beyondrep/features/train/rest_alerts/rest_vibration_setting.dart';
import 'package:beyondrep/features/watch/application/watch_status_provider.dart';
import 'package:beyondrep/features/watch/domain/watch_status.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';

import '../support/fake_account_auth.dart';

class _SeededWatch extends WatchLinkStateNotifier {
  _SeededWatch(this.initial);
  final WatchLinkState initial;
  @override
  WatchLinkState build() => initial;
}

class _FakeRestAlerts extends RestAlertChannel {
  _FakeRestAlerts({required this.allowed});
  final bool allowed;
  int openedSettings = 0;
  @override
  Future<bool> exactAlarmsAllowed() async => allowed;
  @override
  Future<void> openExactAlarmSettings() async => openedSettings++;
}

class _RecordingUnit extends WeightUnitSetting {
  final calls = <LoadUnit>[];
  @override
  LoadUnit build() => LoadUnit.kg;
  @override
  Future<void> choose(LoadUnit unit) async {
    calls.add(unit);
    state = unit;
  }
}

class _RecordingVibration extends RestVibrationSetting {
  final calls = <bool>[];
  var openedSettings = 0;
  @override
  bool build() => true;
  @override
  Future<void> openExactAlarmSettings() async => openedSettings++;
  @override
  Future<void> setEnabled(bool enabled) async {
    calls.add(enabled);
    state = enabled;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpPage(
    WidgetTester tester,
    WatchLinkState? watch, {
    int programChanges = 0,
    int programRejected = 0,
    bool programUnknown = false,
    String? restoreBlocked,
    bool realRestoreBlock = false,
    List<Override> extra = const [],
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final auth = controller(api, FakeBoundAccountStore()..saved = accountA);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutSyncFlagsProvider.overrideWithValue(const {}),
          blockedWorkoutCountProvider.overrideWithValue(0),
          workoutRestoreBlockedCodeProvider.overrideWithValue(null),
          programBackupStatusProvider.overrideWithValue(
            ProgramBackupStatus(
              pending: programChanges,
              rejected: programRejected,
              unknown: programUnknown,
            ),
          ),
          if (!realRestoreBlock)
            programRestoreBlockedCodeProvider.overrideWithValue(restoreBlocked),
          ...extra,
          if (watch != null)
            watchLinkStateProvider.overrideWith(() => _SeededWatch(watch)),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: AccountSyncPage()),
        ),
      ),
    );
  }

  testWidgets('Account uses the kit back button and section headings', (
    tester,
  ) async {
    await pumpPage(tester, null);
    expect(find.byType(NsBackButton), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(NsBackButton),
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is BackButton && w.style?.fixedSize == null,
      ),
      findsNothing,
    );
    for (final label in [
      'Backup and privacy',
      'Workout backup status',
      'Your data',
    ]) {
      await tester.scrollUntilVisible(
        find.text(label),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(SectionHeading),
        ),
        findsOneWidget,
        reason: label,
      );
    }
  });

  testWidgets('back with nothing to pop goes to /today', (tester) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final auth = controller(api, FakeBoundAccountStore()..saved = accountA);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    final router = GoRouter(
      initialLocation: '/account',
      routes: [
        GoRoute(path: '/account', builder: (_, _) => const AccountSyncPage()),
        GoRoute(
          path: '/today',
          builder: (_, _) => const Scaffold(body: Text('Today page')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutSyncFlagsProvider.overrideWithValue(const {}),
          blockedWorkoutCountProvider.overrideWithValue(0),
          workoutRestoreBlockedCodeProvider.overrideWithValue(null),
          programBackupStatusProvider.overrideWithValue(
            const ProgramBackupStatus(pending: 0, rejected: 0, unknown: false),
          ),
          programRestoreBlockedCodeProvider.overrideWithValue(null),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Today page'), findsOneWidget);
  });

  testWidgets('a failed deletion code still shows under the deletion block', (
    tester,
  ) async {
    final api = FakeAuthApi()
      ..sessionId = accountA
      ..failDeletionRequest = true;
    final auth = controller(api, FakeBoundAccountStore()..saved = accountA);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutSyncFlagsProvider.overrideWithValue(const {}),
          blockedWorkoutCountProvider.overrideWithValue(0),
          workoutRestoreBlockedCodeProvider.overrideWithValue(null),
          programBackupStatusProvider.overrideWithValue(
            const ProgramBackupStatus(pending: 0, rejected: 0, unknown: false),
          ),
          programRestoreBlockedCodeProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const AccountSyncPage(),
        ),
      ),
    );
    await tester.tap(find.text('Permanently delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send deletion code'));
    await tester.pumpAndSettle();
    expect(
      auth.error,
      "Couldn't send deletion code. Check your connection and retry.",
    );
    expect(
      find.descendant(
        of: find.byType(ListView),
        matching: find.text(auth.error!),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Programs row says everything is backed up', (tester) async {
    await pumpPage(tester, null);
    await tester.scrollUntilVisible(
      find.text('All programs backed up'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('All programs backed up'), findsOneWidget);
  });

  testWidgets('Programs row counts changes waiting to back up', (tester) async {
    await pumpPage(tester, null, programChanges: 3);
    await tester.scrollUntilVisible(
      find.text('3 program changes waiting to back up'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('All programs backed up'), findsNothing);
  });

  testWidgets('programs the server refused are listed apart, never as all '
      'backed up', (tester) async {
    await pumpPage(tester, null, programRejected: 2);
    await tester.scrollUntilVisible(
      find.text("2 programs couldn't be backed up"),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('All programs backed up'), findsNothing);
  });

  testWidgets('one refused program reads in the singular', (tester) async {
    await pumpPage(tester, null, programRejected: 1, programChanges: 2);
    await tester.scrollUntilVisible(
      find.text("1 program couldn't be backed up"),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('2 program changes waiting to back up'), findsOneWidget);
  });

  testWidgets('a store error says so instead of all backed up', (tester) async {
    await pumpPage(tester, null, programUnknown: true);
    await tester.scrollUntilVisible(
      find.text("Couldn't check program backup."),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('All programs backed up'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('Account fits 2x text at 320x640, ${brightness.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpPage(
        tester,
        null,
        programChanges: 2,
        programRejected: 1,
        brightness: brightness,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 14; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a paused program restore says so', (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPage(tester, null, restoreBlocked: 'invalid_change');
    expect(find.text('Program restore is paused.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(
      find.text('Update BeyondRep to restore your programs.'),
      findsNothing,
    );
  });

  testWidgets('a program feed from a newer app asks for an update', (
    tester,
  ) async {
    await pumpPage(tester, null, restoreBlocked: 'newer_schema');
    await tester.scrollUntilVisible(
      find.text('Update BeyondRep to restore your programs.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Program restore is paused.'), findsOneWidget);
  });

  testWidgets('Retry clears the block and asks for a sync', (tester) async {
    final dir = Directory.systemTemp.createTempSync('beyondrep-prog-retry-');
    final store = Store(getObjectBoxModel(), directory: dir.path);
    addTearDown(() {
      store.close();
      dir.deleteSync(recursive: true);
    });
    store.box<ProgramRestoreCursorEntity>().put(
      ProgramRestoreCursorEntity(
        ownerAccountId: accountA,
        cursorEpoch: null,
        nextCursor: 4,
        blockedCode: 'invalid_change',
        blockedAtMs: 1,
      ),
    );
    var kicks = 0;
    await pumpPage(
      tester,
      null,
      realRestoreBlock: true,
      extra: [
        objectBoxStoreProvider.overrideWithValue(store),
        workoutUploadKickProvider.overrideWithValue(() => kicks++),
      ],
    );
    await tester.scrollUntilVisible(
      find.text('Try again'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    final row = store.box<ProgramRestoreCursorEntity>().getAll().single;
    expect(row.blockedCode, isNull);
    expect(row.nextCursor, 4);
    expect(kicks, 1);
    expect(find.text('Program restore is paused.'), findsNothing);
  });

  testWidgets('one change reads in the singular', (tester) async {
    await pumpPage(tester, null, programChanges: 1);
    await tester.scrollUntilVisible(
      find.text('1 program change waiting to back up'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  });

  testWidgets('export and deletion copy say programs are in the cloud', (
    tester,
  ) async {
    await pumpPage(tester, null);
    await tester.scrollUntilVisible(
      find.textContaining('Exports include completed phone workouts and '),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('workouts and backed-up programs currently in'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.textContaining('cloud history, including backed-up programs'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('cloud history, including backed-up programs'),
      findsOneWidget,
    );
    expect(find.textContaining('programs and preferences stay'), findsNothing);
    expect(find.textContaining('Only completed BeyondRep phone'), findsNothing);
  });

  testWidgets('no Apple Watch section without a paired watch', (tester) async {
    await pumpPage(tester, null);
    expect(find.text('Cloud session ready'), findsOneWidget);
    expect(find.text('Apple Watch'), findsNothing);
    expect(find.text('BeyondRep on watch'), findsNothing);
  });

  testWidgets('the Apple Watch section sits above cloud backup', (
    tester,
  ) async {
    await pumpPage(
      tester,
      const WatchLinkState(
        status: WatchWaiting(),
        device: WatchDeviceStatus(
          supported: true,
          paired: true,
          installed: true,
          reachable: true,
        ),
      ),
    );
    expect(find.text('Waiting for the watch'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Cloud session ready'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.getTopLeft(find.text('Apple Watch')).dy,
      lessThan(tester.getTopLeft(find.text('Cloud session ready')).dy),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'shows account-local counts, paused cursor and does not claim synced',
    (tester) async {
      final api = FakeAuthApi()..sessionId = accountA;
      final auth = controller(api, FakeBoundAccountStore()..saved = accountA);
      addTearDown(auth.dispose);
      addTearDown(api.dispose);
      await auth.restore();

      var kicks = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountAuthControllerProvider.overrideWithValue(auth),
            workoutUploadKickProvider.overrideWithValue(() => kicks++),
            workoutSyncFlagsProvider.overrideWithValue(const {
              'w1': WorkoutSyncFlag.notSynced,
              'w2': WorkoutSyncFlag.needsReview,
              'w3': WorkoutSyncFlag.localOnly,
            }),
            blockedWorkoutCountProvider.overrideWithValue(2),
            workoutRestoreBlockedCodeProvider.overrideWithValue('invalid_page'),
          ],
          child: MaterialApp(
            theme: BeyondRepTheme.build(Brightness.light),
            home: const Scaffold(body: AccountSyncPage()),
          ),
        ),
      );
      expect(find.text('Cloud session ready'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('1 need review'), 160);
      expect(find.text('1 queued for backup'), findsOneWidget);
      expect(find.text('1 need review'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('1 local-only workout'), 160);
      expect(find.text('1 local-only workout'), findsOneWidget);
      // ListView lazily builds items below the initial viewport.
      await tester.scrollUntilVisible(
        find.textContaining('2 blocked upload operations'),
        160,
      );
      expect(
        find.text(
          '2 blocked upload operations require review '
          '(operations may share a workout).',
        ),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('Cloud restore paused'), 160);
      expect(find.text('Cloud restore paused'), findsOneWidget);
      // An older build is the likeliest reason a cloud change cannot be read,
      // so the card says so and points at the retry in Workout review.
      expect(find.textContaining('Update BeyondRep'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Sync now'), -180);
      await tester.tap(find.text('Sync now'));
      await tester.pump();
      expect(kicks, 1);
      expect(find.textContaining('Sync requested'), findsOneWidget);
    },
  );

  testWidgets('expired session disables sync and preserves local counts', (
    tester,
  ) async {
    final api = FakeAuthApi()
      ..sessionId = accountA
      ..expired = true;
    final auth = controller(api, FakeBoundAccountStore()..saved = accountA);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    var kicks = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutUploadKickProvider.overrideWithValue(() => kicks++),
          workoutSyncFlagsProvider.overrideWithValue(const {
            'w1': WorkoutSyncFlag.notSynced,
          }),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const Scaffold(body: AccountSyncPage()),
        ),
      ),
    );
    expect(find.text('Cloud backup paused'), findsOneWidget);
    expect(find.text('1 queued for backup'), findsOneWidget);
    final sync = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Sync now'),
    );
    expect(sync.onPressed, isNull);
    expect(kicks, 0);
  });

  testWidgets('sign out warns about pending work and keeps local partition', (
    tester,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final binding = FakeBoundAccountStore()..saved = accountA;
    final auth = controller(api, binding);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutSyncFlagsProvider.overrideWithValue(const {
            'w1': WorkoutSyncFlag.notSynced,
          }),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const Scaffold(body: AccountSyncPage()),
        ),
      ),
    );
    await tester.scrollUntilVisible(find.text('Sign out of this device'), 220);
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'Sign out of this device'),
    );
    await tester.drag(find.byType(ListView).last, const Offset(0, -160));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out of this device'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Some completed workouts still need backup'),
      findsOneWidget,
    );
    expect(binding.saved, accountA);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(auth.userId, accountA);
    expect(api.signedOut, false);

    await tester.scrollUntilVisible(find.text('Sign out of this device'), 220);
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'Sign out of this device'),
    );
    await tester.drag(find.byType(ListView).last, const Offset(0, -160));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out of this device'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out', skipOffstage: false).last);
    await tester.pumpAndSettle();
    expect(auth.userId, isNull);
    expect(binding.saved, isNull);
    expect(
      find.text('Signed out. Sign in to review account status.'),
      findsOneWidget,
    );
  });

  testWidgets('clean account explains uncertainty and disables review', (
    tester,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final binding = FakeBoundAccountStore()..saved = accountA;
    final auth = controller(api, binding);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutSyncFlagsProvider.overrideWithValue(const {}),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const AccountSyncPage(),
        ),
      ),
    );
    // Check the button before scrolling deeper into the now-longer export
    // section; slivers can recycle offscreen widgets after that scroll.
    await tester.scrollUntilVisible(find.text('Review sync issues'), 80);
    final review = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Review sync issues'),
    );
    expect(review.onPressed, isNull);
    await tester.scrollUntilVisible(
      find.textContaining('No unresolved sync issue is recorded'),
      -80,
    );
    expect(
      find.textContaining('does not verify that every workout is in the cloud'),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(find.text('Sign out of this device'), 160);
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'Sign out of this device'),
    );
    await tester.drag(find.byType(ListView).last, const Offset(0, -160));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out of this device'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Some completed workouts still need backup'),
      findsNothing,
    );
    expect(
      find.textContaining('All workouts, unfinished sessions'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(auth.userId, accountA);
    expect(binding.saved, accountA);
  });

  testWidgets('data scope explains health readings are never backed up', (
    tester,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final auth = controller(api, FakeBoundAccountStore()..saved = accountA);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutSyncFlagsProvider.overrideWithValue(const {}),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const AccountSyncPage(),
        ),
      ),
    );
    final scope = find.textContaining('Completed phone workouts');
    await tester.scrollUntilVisible(scope, 160);
    final copy = tester.widget<Text>(scope).data!;
    expect(copy, isNot(contains('not integrated')));
    expect(
      copy,
      contains(
        'Readings from Apple Health or Health Connect are read on this '
        'device when shown and are never saved or backed up by BeyondRep.',
      ),
    );
  });

  testWidgets('secure binding clear failure keeps account and shows message', (
    tester,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final binding = FakeBoundAccountStore()
      ..saved = accountA
      ..failClear = true;
    final auth = controller(api, binding);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [accountAuthControllerProvider.overrideWithValue(auth)],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const AccountSyncPage(),
        ),
      ),
    );
    await tester.scrollUntilVisible(find.text('Sign out of this device'), 220);
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'Sign out of this device'),
    );
    await tester.drag(find.byType(ListView).last, const Offset(0, -160));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out of this device'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pump();
    expect(auth.userId, accountA);
    expect(binding.saved, accountA);
    expect(api.signedOut, false);
    expect(find.textContaining("Couldn't finish signing out"), findsOneWidget);
  });

  testWidgets('sign out is disabled while the secure clear is in flight', (
    tester,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final hold = Completer<void>();
    final binding = FakeBoundAccountStore()
      ..saved = accountA
      ..holdClear = hold;
    final auth = controller(api, binding);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [accountAuthControllerProvider.overrideWithValue(auth)],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const AccountSyncPage(),
        ),
      ),
    );
    await tester.scrollUntilVisible(find.text('Sign out of this device'), 220);
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'Sign out of this device'),
    );
    await tester.drag(find.byType(ListView).last, const Offset(0, -160));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out of this device'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Sign out of this device'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pump();
    expect(auth.busy, true);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Sign out of this device'),
          )
          .onPressed,
      isNull,
    );
    hold.complete();
    await tester.pumpAndSettle();
    expect(auth.userId, isNull);
  });

  testWidgets('review action navigates to the existing recovery route', (
    tester,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final auth = controller(api, FakeBoundAccountStore()..saved = accountA);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    final router = GoRouter(
      initialLocation: '/today/account',
      routes: [
        GoRoute(
          path: '/today/account',
          builder: (_, _) => const AccountSyncPage(),
        ),
        GoRoute(
          path: '/today/sync/review',
          builder: (_, _) =>
              const Scaffold(body: Text('Recovery route reached')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutSyncFlagsProvider.overrideWithValue(const {
            'w1': WorkoutSyncFlag.needsReview,
          }),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.scrollUntilVisible(find.text('Review sync issues'), 180);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Review sync issues'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.ensureVisible(find.text('Review sync issues'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review sync issues'));
    await tester.pumpAndSettle();
    expect(find.text('Recovery route reached'), findsOneWidget);
  });

  testWidgets('refresh action re-reads modified device state', (tester) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final auth = controller(api, FakeBoundAccountStore()..saved = accountA);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    Map<String, WorkoutSyncFlag> flags = {'w1': WorkoutSyncFlag.notSynced};
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutSyncFlagsProvider.overrideWith((ref) => flags),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const AccountSyncPage(),
        ),
      ),
    );
    expect(find.text('1 queued for backup'), findsOneWidget);
    flags = {};
    expect(find.text('1 queued for backup'), findsOneWidget);
    await tester.tap(find.text('Refresh status'));
    await tester.pump();
    expect(find.text('0 queued for backup'), findsOneWidget);
    expect(find.text('Status re-read from this device.'), findsOneWidget);
  });

  testWidgets('unsigned page never touches a native store', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: AccountSyncPage())),
      ),
    );
    expect(find.text('Sign in to view account status.'), findsOneWidget);
  });

  group('rest timer vibration', () {
    const hint = 'Allow "Alarms & reminders" so the buzz isn\'t late.';

    testWidgets('switch shows copy and toggling saves the choice', (
      tester,
    ) async {
      final setting = _RecordingVibration();
      await pumpPage(
        tester,
        null,
        extra: [
          restVibrationEnabledProvider.overrideWith(() => setting),
          restAlertChannelProvider.overrideWithValue(
            _FakeRestAlerts(allowed: true),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text('Rest timer vibration'), findsOneWidget);
      expect(
        find.text('Buzz 10 s before rest ends and when it ends.'),
        findsOneWidget,
      );
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(setting.calls, [false]);
      expect(find.text(hint), findsNothing);
    });

    testWidgets('Android without exact alarms shows hint and Allow', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final setting = _RecordingVibration();
      await pumpPage(
        tester,
        null,
        extra: [
          restVibrationEnabledProvider.overrideWith(() => setting),
          restAlertChannelProvider.overrideWithValue(
            _FakeRestAlerts(allowed: false),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text(hint), findsOneWidget);
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(setting.openedSettings, 1);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Android hint is hidden while the switch is off', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final setting = _RecordingVibration();
      await pumpPage(
        tester,
        null,
        extra: [
          restVibrationEnabledProvider.overrideWith(() => setting),
          restAlertChannelProvider.overrideWithValue(
            _FakeRestAlerts(allowed: false),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text(hint), findsOneWidget);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(find.text(hint), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iOS shows no hint', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pumpPage(
        tester,
        null,
        extra: [
          restAlertChannelProvider.overrideWithValue(
            _FakeRestAlerts(allowed: false),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text('Rest timer vibration'), findsOneWidget);
      expect(find.text(hint), findsNothing);
      expect(find.text('Allow'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  testWidgets('Weight unit dropdown saves pounds', (tester) async {
    final setting = _RecordingUnit();
    await pumpPage(
      tester,
      null,
      extra: [weightUnitProvider.overrideWith(() => setting)],
    );
    await tester.pumpAndSettle();
    expect(find.text('Weight unit'), findsOneWidget);
    expect(find.text('Kilograms (kg)'), findsOneWidget);
    await tester.tap(find.byType(NsDropdown<LoadUnit>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pounds (lb)').last);
    await tester.pumpAndSettle();
    expect(setting.calls, [LoadUnit.lb]);
    expect(find.text('Pounds (lb)'), findsOneWidget);
  });
}
