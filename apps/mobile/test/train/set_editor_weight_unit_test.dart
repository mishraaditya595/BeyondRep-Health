import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _planned = WorkoutSetRecord(
  uuid: 'set-b',
  exerciseUuid: 'exercise-a',
  position: 1,
  kind: WorkoutSetKind.working,
  status: WorkoutSetStatus.planned,
);

void main() {
  late List<WorkoutSetRecord> writes;
  setUp(() => writes = []);

  Future<void> pump(
    WidgetTester tester,
    WorkoutSetRecord record,
    LoadUnit preferred,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: SetEditorTile(
                key: const ValueKey('tile'),
                record: record,
                enabled: true,
                preferredUnit: preferred,
                onSave: (s, _) => writes.add(s),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> logSet(WidgetTester tester, String weight) async {
    await tester.enterText(find.byKey(const ValueKey('weight-set-b')), weight);
    await tester.enterText(find.byKey(const ValueKey('reps-set-b')), '5');
    await tester.tap(find.byTooltip('Save set 2'));
    await tester.pumpAndSettle();
  }

  testWidgets('a new set is typed in the chosen unit', (tester) async {
    await pump(tester, _planned, LoadUnit.lb);
    await logSet(tester, '135');
    expect(writes.single.inputUnit, LoadUnit.lb);
    expect(writes.single.loadGrams, 61235);
  });

  testWidgets('a set already logged in kg keeps kg', (tester) async {
    const logged = WorkoutSetRecord(
      uuid: 'set-b',
      exerciseUuid: 'exercise-a',
      position: 1,
      kind: WorkoutSetKind.working,
      status: WorkoutSetStatus.completed,
      reps: 5,
      loadGrams: 60000,
    );
    await pump(tester, logged, LoadUnit.lb);
    await tester.tap(find.byTooltip('Update set 2'));
    await tester.pumpAndSettle();
    expect(writes.single.inputUnit, LoadUnit.kg);
    expect(writes.single.loadGrams, 60000);
  });

  testWidgets('the choice loading late still applies to an empty set', (
    tester,
  ) async {
    await pump(tester, _planned, LoadUnit.kg);
    await pump(tester, _planned, LoadUnit.lb);
    await logSet(tester, '45');
    expect(writes.single.inputUnit, LoadUnit.lb);
    expect(writes.single.loadGrams, 20412);
  });

  testWidgets('a late choice never converts a weight being typed', (
    tester,
  ) async {
    await pump(tester, _planned, LoadUnit.kg);
    await tester.enterText(find.byKey(const ValueKey('weight-set-b')), '60');
    await pump(tester, _planned, LoadUnit.lb);
    await tester.enterText(find.byKey(const ValueKey('reps-set-b')), '5');
    await tester.tap(find.byTooltip('Save set 2'));
    await tester.pumpAndSettle();
    expect(writes.single.inputUnit, LoadUnit.kg);
    expect(writes.single.loadGrams, 60000);
  });
}
