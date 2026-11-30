import 'dart:convert';
import 'dart:io';

import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/ids/uuid_factory.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/watch/application/phone_live_session.dart';
import 'package:beyondrep/features/watch/application/watch_sync_controller.dart';
import 'package:beyondrep/features/watch/application/watch_status_provider.dart';
import 'package:beyondrep/features/watch/data/watch_live_link.dart';
import 'package:beyondrep/features/watch/domain/watch_account_key.dart';
import 'package:beyondrep/features/watch/domain/watch_message.dart';
import 'package:beyondrep/features/watch/domain/watch_status.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/workouts/data/objectbox_live_workout_engine.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_repository.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_account_auth.dart';
import '../train/swap_test_support.dart';
import 'fake_watch_live_link.dart';

const _sessionId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

class _Ids implements UuidFactory {
  int n = 0;
  @override
  String newId() =>
      '77777777-3333-4333-8333-${(n++).toString().padLeft(12, '0')}';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late Store store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('beyondrep-live-swap-');
    store = Store(getObjectBoxModel(), directory: dir.path);
  });
  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  /// Runs [body] with a phone-owned program workout of two exercises that a
  /// linked watch follows.
  Future<void> withRig(
    WidgetTester tester,
    Future<void> Function(
      ProviderContainer container,
      FakeWatchLiveLink link,
      WorkoutSessionRecord started,
      DateTime t0,
      void Function() refresh,
    )
    body,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final bound = FakeBoundAccountStore()..saved = accountA;
    final auth = controller(api, bound);
    final link = FakeWatchLiveLink();
    final t0 = DateTime.now().toUtc();
    final container = ProviderContainer(
      overrides: [
        accountAuthControllerProvider.overrideWithValue(auth),
        objectBoxStoreProvider.overrideWithValue(store),
        watchLiveLinkProvider.overrideWithValue(link),
        watchMessageIdsProvider.overrideWithValue(_Ids()),
        wallClockProvider.overrideWithValue(() => t0),
      ],
    );
    addTearDown(() async {
      auth.dispose();
      await api.dispose();
      await link.dispose();
    });
    container
        .read(watchLinkStateProvider.notifier)
        .update(
          const WatchLinkState(
            device: WatchDeviceStatus(
              supported: true,
              paired: true,
              installed: true,
              reachable: true,
            ),
          ),
        );
    await auth.restore();
    container.read(phoneLiveSessionProvider);

    final planUuid = importSwapProgram(ObjectBoxProgramRepository(store), [
      'builtin.v1.synthetic-press',
      'builtin.v1.synthetic-row',
    ]);
    final started = ObjectBoxLiveWorkoutEngine(store).startWorkout(
      sessionUuid: _sessionId,
      planUuid: planUuid,
      startedAtUtc: t0,
      originalOffsetMinutes: 0,
    );
    void refresh() {
      container.invalidate(activeWorkoutProvider);
      container.read(activeWorkoutProvider);
    }

    refresh();
    await tester.pump();

    await body(container, link, started, t0, refresh);
    container.dispose();
  }

  testWidgets('a swap moves planned sets, rejects the removed exercise and '
      'rebuilds the state in position order', (tester) async {
    await withRig(tester, (container, link, started, t0, refresh) async {
      final repo = ObjectBoxWorkoutRepository(store);
      var n = 0;
      String command(
        String name, {
        Map<String, Object?>? set,
        String? exerciseId,
      }) => jsonEncode(
        SessionCommand(
          messageId: '55555555-3333-4333-8333-00000000000$n',
          sentAtUtc: t0.toIso8601String(),
          accountKey: watchAccountKey(accountA),
          sessionId: _sessionId,
          commandId: '88888888-4444-4444-8444-00000000000${n++}',
          command: name,
          set: set,
          exerciseId: exerciseId,
        ).toJson(),
      );
      SessionState lastState() => WatchMessage.fromJson(
        jsonDecode(link.states.last) as Map<String, Object?>,
      ) as SessionState;

      final first = started.exercises.first;
      final movedSet = started.sets.firstWhere(
        (s) => s.exerciseUuid == first.uuid,
      );
      container
          .read(workoutActionsProvider)
          .swapExercise(
            started,
            first,
            swapChoice('builtin.v1.synthetic-fly'),
            4,
          );
      refresh();
      await tester.pump();

      final after = repo.getSession(_sessionId)!;
      final replacement = after.exercises.firstWhere(
        (e) => e.definitionUuid == 'builtin.v1.synthetic-fly',
      );
      expect(replacement.position, first.position);
      expect(
        after.sets.firstWhere((s) => s.uuid == movedSet.uuid).exerciseUuid,
        replacement.uuid,
        reason: 'a moved planned set keeps its uuid',
      );
      expect(
        lastState().exercises.cast<Map<String, Object?>>().map(
          (e) => e['exercise_id'],
        ),
        [
          for (final e
              in after.exercises
                ..sort((a, b) => a.position.compareTo(b.position)))
            e.uuid,
        ],
      );
      expect(
        (lastState().exercises.first! as Map)['exercise_id'],
        replacement.uuid,
      );

      link.receive(
        command(
          'log_set',
          set: {
            'set_id': movedSet.uuid,
            'exercise_id': first.uuid,
            'position': movedSet.position,
            'kind': 'working',
            'input_unit': 'kg',
            'reps': 8,
            'load_grams': 60000,
          },
        ),
      );
      expect(
        repo
            .getSession(_sessionId)!
            .sets
            .firstWhere((s) => s.uuid == movedSet.uuid)
            .status,
        WorkoutSetStatus.completed,
      );
      expect(lastState().rejectedCommands, isEmpty);

      // The removed exercise and a set that does not exist are stale.
      link.receive(command('add_set', exerciseId: first.uuid));
      link.receive(
        command(
          'log_set',
          set: {
            'set_id': 'dddddddd-dddd-4ddd-8ddd-ddddddddddff',
            'exercise_id': first.uuid,
            'position': 9,
            'kind': 'working',
            'input_unit': 'kg',
            'reps': 8,
          },
        ),
      );
      expect(lastState().rejectedCommands.map((r) => r.reason), [
        'unknown_set',
        'unknown_set',
      ]);
    });
  });

  testWidgets('a swap after a logged set inserts the exercise after it and '
      'the state keeps position order', (tester) async {
    await withRig(tester, (container, link, started, t0, refresh) async {
      final repo = ObjectBoxWorkoutRepository(store);
      final first = started.exercises.first;
      final second = started.exercises.last;
      final done = started.sets.firstWhere((s) => s.exerciseUuid == first.uuid);
      repo.saveSet(
        sessionUuid: _sessionId,
        expectedRevision: started.revision,
        set: WorkoutSetRecord(
          uuid: done.uuid,
          exerciseUuid: done.exerciseUuid,
          position: done.position,
          kind: done.kind,
          status: WorkoutSetStatus.completed,
          reps: 8,
          loadGrams: 60000,
          completedAtUtc: t0,
        ),
      );
      final logged = repo.getSession(_sessionId)!;
      container
          .read(workoutActionsProvider)
          .swapExercise(
            logged,
            logged.exercises.firstWhere((e) => e.uuid == first.uuid),
            swapChoice('builtin.v1.synthetic-fly'),
            4,
          );
      refresh();
      await tester.pump();

      final after = repo.getSession(_sessionId)!;
      final inserted = after.exercises.firstWhere(
        (e) => e.definitionUuid == 'builtin.v1.synthetic-fly',
      );
      expect(after.exercises.map((e) => e.uuid).toSet(), {
        first.uuid,
        inserted.uuid,
        second.uuid,
      });
      expect(inserted.position, first.position + 1);
      expect(
        after.exercises.firstWhere((e) => e.uuid == second.uuid).position,
        second.position + 1,
      );
      final state = WatchMessage.fromJson(
        jsonDecode(link.states.last) as Map<String, Object?>,
      ) as SessionState;
      expect(
        state.exercises.cast<Map<String, Object?>>().map(
          (e) => e['exercise_id'],
        ),
        [first.uuid, inserted.uuid, second.uuid],
      );
    });
  });
}
