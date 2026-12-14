import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/train/exercise_sheet.dart';
import 'package:beyondrep/features/train/row_targets_sheet.dart';
import 'package:beyondrep/features/workouts/domain/exercise_measure.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

PlanExerciseRecord _row({
  int sets = 3,
  int? min = 8,
  int? max = 12,
  int? seconds,
  int? rest,
}) => PlanExerciseRecord(
  uuid: '44444444-4444-4444-8444-444444444444',
  exerciseUuid: 'builtin.v1.synthetic-move-1',
  position: 0,
  targetSets: sets,
  targetRepsMin: min,
  targetRepsMax: max,
  targetDurationSeconds: seconds,
  restSeconds: rest,
);

void main() {
  ExerciseSheetResult? result;

  RowTargets targets() => (result! as ExerciseEdited).targets;

  Future<void> open(
    WidgetTester tester,
    PlanExerciseRecord row, {
    ExerciseMeasure measure = ExerciseMeasure.reps,
    bool canSwap = true,
    double textScale = 1,
    Size size = const Size(390, 1600),
  }) async {
    result = null;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          theme: BeyondRepTheme.build(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => result = await showExerciseSheet(
                  context,
                  exerciseName: 'Move',
                  row: row,
                  measure: measure,
                  canSwap: canSwap,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String tip) async {
    await tester.tap(find.byTooltip(tip));
    await tester.pumpAndSettle();
  }

  Future<void> done(WidgetTester tester) async {
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  }

  testWidgets('a row without rest keeps no rest unless it is changed', (
    tester,
  ) async {
    await open(tester, _row());
    await done(tester);
    expect(targets().restSeconds, isNull);
  });

  testWidgets('changing rest on a row without rest sets it', (tester) async {
    await open(tester, _row());
    await tap(tester, 'Increase Rest');
    await done(tester);
    expect(targets().restSeconds, 105);
  });

  testWidgets('values at the stored maximum are not clamped', (tester) async {
    await open(tester, _row(sets: 30, min: 900, max: 1000, rest: 3600));
    await tap(tester, 'Decrease Most reps');
    await tap(tester, 'Decrease Rest');
    await done(tester);
    expect(targets().sets, 30);
    expect(targets().repsMax, 999);
    expect(targets().restSeconds, 3585);
  });

  testWidgets('timed rows go up to the stored maximum of an hour', (
    tester,
  ) async {
    await open(
      tester,
      _row(min: null, max: null, seconds: 3600, rest: 0),
      measure: ExerciseMeasure.seconds,
    );
    await tap(tester, 'Decrease Seconds');
    await done(tester);
    expect(targets().durationSeconds, 3595);
    expect(targets().restSeconds, 0);
  });

  testWidgets('a distance row asks for sets and rest only', (tester) async {
    await open(
      tester,
      _row(min: null, max: null, rest: 90),
      measure: ExerciseMeasure.metres,
    );
    expect(find.text('Sets'), findsOneWidget);
    expect(find.text('Rest'), findsOneWidget);
    expect(find.text('Fewest reps'), findsNothing);
    expect(find.text('Most reps'), findsNothing);
    expect(find.text('Seconds'), findsNothing);
    await tap(tester, 'Increase Sets');
    await done(tester);
    expect(targets().sets, 4);
    expect(targets().repsMin, isNull);
    expect(targets().repsMax, isNull);
    expect(targets().durationSeconds, isNull);
    expect(targets().restSeconds, 90);
  });

  testWidgets('Done returns edited targets and the trimmed note', (
    tester,
  ) async {
    await open(tester, _row());
    await tap(tester, 'Increase Sets');
    await tester.enterText(
      find.widgetWithText(TextField, 'Note'),
      ' Slow eccentric ',
    );
    await done(tester);
    final edited = result! as ExerciseEdited;
    expect(edited.targets.sets, 4);
    expect(edited.note, 'Slow eccentric');
  });

  testWidgets('Swap and Remove close the sheet with that request', (
    tester,
  ) async {
    await open(tester, _row());
    await tester.tap(find.text('Swap'));
    await tester.pumpAndSettle();
    expect(result, isA<ExerciseSwapRequested>());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(result, isA<ExerciseRemoveRequested>());
  });

  testWidgets('Swap is hidden when the exercise cannot be swapped', (
    tester,
  ) async {
    await open(tester, _row(), canSwap: false);
    expect(find.text('Swap'), findsNothing);
    expect(find.text('Remove'), findsOneWidget);
  });

  testWidgets('dismissing without changes returns null', (tester) async {
    await open(tester, _row());
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsNothing);
    expect(result, isNull);
  });

  testWidgets('dismissing after a change keeps it', (tester) async {
    await open(tester, _row());
    await tap(tester, 'Increase Sets');
    await tester.enterText(find.widgetWithText(TextField, 'Note'), ' Slow ');
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsNothing);
    final edited = result! as ExerciseEdited;
    expect(edited.targets.sets, 4);
    expect(edited.note, 'Slow');
  });

  testWidgets('fits at 2x text on a 390 wide screen', (tester) async {
    await open(tester, _row(), textScale: 2, size: const Size(390, 800));
    await tester.scrollUntilVisible(
      find.text('Done'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    await done(tester);
    expect(result, isA<ExerciseEdited>());
  });
}
