import 'dart:io';

import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/features/workouts/domain/live_workout_engine.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'training_library_harness.dart';

/// Stage 5 pages at the narrowest phone (320 dp) with 2x text: nothing may
/// overflow, in light and dark. Logger, live activity, watch mirror, Account
/// and conflict review have the same checks beside their own harnesses.
const _narrow = Size(320, 640);

ActiveWorkoutView _open() => ActiveWorkoutView(
  WorkoutSessionRecord(
    uuid: 'open',
    name: 'Morning lift',
    status: WorkoutStatus.paused,
    startedAtUtc: DateTime.utc(2026, 11, 25, 7),
    originalOffsetMinutes: 0,
    revision: 2,
  ),
  const WorkoutRecoveryCheckpoint(sessionUuid: 'open', checkpointRevision: 1),
);

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-narrow-');
    store = Store(getObjectBoxModel(), directory: directory.path);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> scrollThrough(WidgetTester tester) async {
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isEmpty) return;
    final list = scrollables.first;
    for (var i = 0; i < 12; i++) {
      await tester.drag(list, const Offset(0, -400));
      await tester.pump();
    }
  }

  for (final brightness in Brightness.values) {
    Future<void> check(
      WidgetTester tester,
      String location, {
      String Function(Store)? seed,
      List<Override> overrides = const [],
      Size size = _narrow,
      Future<void> Function()? whenShown,
    }) async {
      final path = seed?.call(store);
      await pumpLibraryScreen(
        tester,
        store: store,
        directory: directory,
        location: path == null ? location : location.replaceAll('{id}', path),
        size: size,
        brightness: brightness,
        textScale: 2,
        overrides: overrides,
      );
      expect(tester.takeException(), isNull);
      await whenShown?.call();
      await scrollThrough(tester);
      expect(tester.takeException(), isNull);
    }

    group('2x text at 320 dp, $brightness', () {
      testWidgets('Train with a program', (tester) async {
        await check(tester, '/train', seed: (s) => seedNextProgram(s));
        expect(find.text('Next'), findsWidgets);
      });

      testWidgets('Train with no program', (tester) async {
        await check(tester, '/train');
        expect(find.text('Start with a program'), findsOneWidget);
      });

      testWidgets('Train with a workout open', (tester) async {
        await check(
          tester,
          '/train',
          seed: (s) => seedLibraryProgram(s, 'prog.three'),
          overrides: [
            activeWorkoutProvider.overrideWith(
              (ref) => AsyncData<ActiveWorkoutView?>(_open()),
            ),
          ],
          whenShown: () async {
            await tester.scrollUntilVisible(
              find.text('Morning lift'),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text('Morning lift'), findsWidgets);
          },
        );
      });

      testWidgets('program builder with the Next tag and chevron', (
        tester,
      ) async {
        await check(
          tester,
          '/train/programs/{id}/edit',
          seed: (s) => seedNextProgram(s),
        );
        expect(find.text('Next'), findsWidgets);
      });

      testWidgets('exercise library', (tester) async {
        await check(tester, '/train/exercises');
      });

      testWidgets('exercise detail', (tester) async {
        await check(tester, '/train/exercises/builtin.v1.synthetic-move-1');
      });
    });
  }

  testWidgets('wide Train at 2x has two card columns without overflow', (
    tester,
  ) async {
    seedLibraryProgram(store, 'prog.three');
    await pumpLibraryScreen(
      tester,
      store: store,
      directory: directory,
      location: '/train',
      size: const Size(1200, 900),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    Offset cardTop(String name) => tester.getTopLeft(
      find.ancestor(of: find.text(name), matching: find.byType(Card)).first,
    );
    final first = cardTop('Synthetic push');
    final second = cardTop('Synthetic pull');
    expect(second.dy, closeTo(first.dy, 2));
    expect(second.dx, greaterThan(first.dx));
  });
}
