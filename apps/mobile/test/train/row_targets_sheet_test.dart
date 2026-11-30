import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/train/row_targets_sheet.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:flutter/material.dart';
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
  RowTargets? result;

  Future<void> open(
    WidgetTester tester,
    PlanExerciseRecord row, {
    bool timed = false,
  }) async {
    result = null;
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => result = await showRowTargetsSheet(
                context,
                exerciseName: 'Move',
                row: row,
                timed: timed,
              ),
              child: const Text('open'),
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

  Future<void> apply(WidgetTester tester) async {
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
  }

  testWidgets('a row without rest keeps no rest unless it is changed', (
    tester,
  ) async {
    await open(tester, _row());
    await apply(tester);
    expect(result!.restSeconds, isNull);
  });

  testWidgets('changing rest on a row without rest sets it', (tester) async {
    await open(tester, _row());
    await tap(tester, 'Increase Rest');
    await apply(tester);
    expect(result!.restSeconds, 105);
  });

  testWidgets('values at the stored maximum are not clamped', (tester) async {
    await open(tester, _row(sets: 30, min: 900, max: 1000, rest: 3600));
    await tap(tester, 'Decrease Most reps');
    await tap(tester, 'Decrease Rest');
    await apply(tester);
    expect(result!.sets, 30);
    expect(result!.repsMax, 999);
    expect(result!.restSeconds, 3585);
  });

  testWidgets('timed rows go up to the stored maximum of an hour', (
    tester,
  ) async {
    await open(
      tester,
      _row(min: null, max: null, seconds: 3600, rest: 0),
      timed: true,
    );
    await tap(tester, 'Decrease Seconds');
    await apply(tester);
    expect(result!.durationSeconds, 3595);
    expect(result!.restSeconds, 0);
  });
}
