import 'dart:io';

import 'package:beyondrep/features/catalog/data/catalog_repository.dart';

import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../today/today_program_test_support.dart';
import '../train/training_library_harness.dart';

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-a11y-');
    store = Store(getObjectBoxModel(), directory: directory.path);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> expectAccessible(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  Future<void> open(
    WidgetTester tester,
    String location,
    Brightness brightness, {
    DateTime? now,
    CatalogState? state,
  }) => pumpLibraryScreen(
    tester,
    store: store,
    directory: directory,
    location: location,
    brightness: brightness,
    now: now,
    state: state,
  );

  for (final brightness in Brightness.values) {
    group(brightness.name, () {
      late SemanticsHandle semantics;
      setUp(
        () => semantics = TestWidgetsFlutterBinding.instance.ensureSemantics(),
      );
      tearDown(() => semantics.dispose());

      testWidgets('exercise catalogue', (tester) async {
        await open(tester, '/train/exercises', brightness);
        await expectAccessible(tester);
      });

      testWidgets('exercise detail', (tester) async {
        await open(
          tester,
          '/train/exercises/builtin.v1.synthetic-move-1',
          brightness,
        );
        await expectAccessible(tester);
      });

      testWidgets('workouts list with the filter sheet open', (tester) async {
        await open(tester, '/train/workouts', brightness);
        await expectAccessible(tester);
        await tester.tap(find.byTooltip('Filters'));
        await tester.pumpAndSettle();
        await expectAccessible(tester);
      });

      testWidgets('template detail', (tester) async {
        await open(tester, '/train/workouts/tpl.push', brightness);
        await expectAccessible(tester);
      });

      testWidgets('programs list with the filter sheet open', (tester) async {
        await open(tester, '/train/programs', brightness);
        await expectAccessible(tester);
        await tester.tap(find.byTooltip('Filters'));
        await tester.pumpAndSettle();
        await expectAccessible(tester);
      });

      testWidgets('program detail with a day expanded', (tester) async {
        await open(tester, '/train/programs/prog.three', brightness);
        await tester.tap(find.textContaining('1  Synthetic push'));
        await tester.pumpAndSettle();
        await expectAccessible(tester);
      });

      testWidgets('program page with a Next workout', (tester) async {
        final uuid = seedNextProgram(store);
        await open(
          tester,
          '/train/programs/$uuid/edit',
          brightness,
          now: DateTime(2026, 11, 26, 10),
        );
        expect(find.text('Next'), findsOneWidget);
        expect(find.text('Add workout'), findsOneWidget);
        await expectAccessible(tester);
      });

      testWidgets('retired template and program detail', (tester) async {
        await open(tester, '/train/workouts/tpl.old', brightness);
        expect(find.text('This workout is no longer available.'), findsOne);
        await expectAccessible(tester);
        await open(tester, '/train/programs/prog.old', brightness);
        expect(find.text('This program is no longer available.'), findsOne);
        await expectAccessible(tester);
      });

      group('Today program card', () {
        testWidgets('training day', (tester) async {
          await pumpTodayProgram(
            tester,
            routine: programRoutineFixture(),
            brightness: brightness,
          );
          await expectAccessible(tester);
        });

        testWidgets('Next is shown with Start', (tester) async {
          await pumpTodayProgram(
            tester,
            routine: programRoutineFixture(),
            brightness: brightness,
          );
          expect(find.text('Next: Pull day'), findsOneWidget);
          await expectAccessible(tester);
        });

        testWidgets('an empty routine asks to add a workout', (tester) async {
          await pumpTodayProgram(
            tester,
            routine: programRoutineFixture(routine: const [], next: null),
            brightness: brightness,
          );
          expect(
            find.text('Add a workout to Synthetic program'),
            findsOneWidget,
          );
          await expectAccessible(tester);
        });
      });
    });
  }

  group('semantics', () {
    late SemanticsHandle semantics;
    setUp(
      () => semantics = TestWidgetsFlutterBinding.instance.ensureSemantics(),
    );
    tearDown(() => semantics.dispose());

    testWidgets('the filter button and count are announced', (tester) async {
      await open(tester, '/train/programs', Brightness.light);
      expect(
        find.semantics.byPredicate((node) => node.tooltip == 'Filters'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hypertrophy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show results'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Filters (1)'), findsOneWidget);
      expect(find.bySemanticsLabel('Clear'), findsOneWidget);
    });
  });
}
