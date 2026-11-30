import 'dart:io';

import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/domain/catalog_programs.dart';
import 'package:beyondrep/features/catalog/domain/catalog_templates.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/train/active_workout_state.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../train/program_test_support.dart';

/// Finishing or discarding through the real active workout page refreshes the
/// cached routine (and so its Next workout) without anything watching the
/// workout provider.
void main() {
  late Directory directory;
  late Store store;
  late ProviderContainer container;
  final now = DateTime(2026, 11, 25, 10);

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-week-page-');
    store = Store(getObjectBoxModel(), directory: directory.path);
    container = ProviderContainer(
      overrides: [
        objectBoxStoreProvider.overrideWithValue(store),
        localNowProvider.overrideWith((ref) => now),
        workoutClockProvider.overrideWithValue(() => now),
      ],
    );
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  TrainingProgramRecord seed() {
    final snapshot = programsSnapshot();
    final program = browsablePrograms(snapshot)
        .firstWhere((p) => p.id == 'prog.three');
    final ids = program.workouts.toSet();
    return ObjectBoxProgramRepository(store).importProgram(
      requestUuid: 'req',
      program: program,
      templateRows: {
        for (final id in ids)
          id: templateRowInputs(programTemplate(snapshot, id)!, snapshot),
      },
      templateNames: {
        for (final id in ids) id: programTemplate(snapshot, id)!.name,
      },
      release: 4,
      makeActive: true,
      localToday: now,
    );
  }

  Future<void> run(
    WidgetTester tester, {
    required String tapFirst,
    required String confirm,
    required int expectedNextIndex,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final program = seed();
    final plans = ObjectBoxProgramRepository(store).programPlans(program.uuid);
    container
        .read(workoutActionsProvider)
        .startProgramWorkout(
          programUuid: program.uuid,
          planUuid: plans.first.uuid,
        );
    // Cached while the workout runs, like Today or Train would.
    final sub = container.listen(programRoutineProvider, (_, _) {});
    expect(sub.read()!.nextPlanUuid, plans.first.uuid);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const ActiveWorkoutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (tapFirst == 'Discard workout') {
      await tester.tap(find.byKey(const Key('logger-more')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(tapFirst));
    await tester.pumpAndSettle();
    await tester.tap(find.text(confirm));
    await tester.pumpAndSettle();
    expect(sub.read()!.nextPlanUuid, plans[expectedNextIndex].uuid);

    sub.close();
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  }

  testWidgets('finishing moves Next to the following workout', (tester) async {
    await run(
      tester,
      tapFirst: 'Finish',
      confirm: 'Finish workout',
      expectedNextIndex: 1,
    );
  });

  testWidgets('discarding leaves the same workout as Next', (tester) async {
    await run(
      tester,
      tapFirst: 'Discard workout',
      confirm: 'Discard workout',
      expectedNextIndex: 0,
    );
  });
}
