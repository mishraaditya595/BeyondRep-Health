import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSetRecord _set({
  List<SetDrop> drops = const [],
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
}) => WorkoutSetRecord(
  uuid: 'set-b',
  exerciseUuid: 'exercise-a',
  position: 1,
  kind: kind,
  status: status,
  reps: 6,
  loadGrams: 60000,
  completedAtUtc: status == WorkoutSetStatus.completed
      ? DateTime.utc(2026, 12, 10, 8)
      : null,
  drops: drops,
);

const _drop = SetDrop(loadGrams: 50000, reps: 4);

void main() {
  late List<(WorkoutSetRecord, int?)> writes;
  setUp(() => writes = []);

  Future<void> pump(
    WidgetTester tester,
    WorkoutSetRecord record, {
    WorkoutSetRecord? previous,
    bool timed = false,
  }) async {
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
                timed: timed,
                previous: previous,
                onSave: (s, r) => writes.add((s, r)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openOptions(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Set 2 options'));
    await tester.pumpAndSettle();
  }

  testWidgets('a saved drop shows as a drop line inside the set', (
    tester,
  ) async {
    await pump(tester, _set(drops: const [_drop]));
    expect(find.text('Drop'), findsOneWidget);
    expect(
      tester
          .widget<NsTextField>(
            find.byKey(const ValueKey('drop-weight-set-b-0')),
          )
          .controller!
          .text,
      '50.0',
    );
    expect(
      tester
          .widget<NsTextField>(find.byKey(const ValueKey('drop-reps-set-b-0')))
          .controller!
          .text,
      '4',
    );
  });

  testWidgets('Add a drop prefills 80% of the load and saving keeps one set', (
    tester,
  ) async {
    await pump(tester, _set(status: WorkoutSetStatus.planned));
    expect(find.text('Drop'), findsNothing);
    await openOptions(tester);
    await tester.scrollUntilVisible(
      find.text('Add a drop'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Add a drop'));
    await tester.pumpAndSettle();
    // The sheet closes and the new drop line has 60 kg x 80% = 47.5.
    expect(
      tester
          .widget<NsTextField>(
            find.byKey(const ValueKey('drop-weight-set-b-0')),
          )
          .controller!
          .text,
      '47.5',
    );
    await tester.enterText(
      find.byKey(const ValueKey('drop-reps-set-b-0')),
      '4',
    );
    await tester.enterText(find.byKey(const ValueKey('reps-set-b')), '6');
    await tester.tap(find.byTooltip('Save set 2'));
    await tester.pumpAndSettle();
    expect(writes, hasLength(1));
    final (saved, rest) = writes.single;
    expect(saved.drops, const [SetDrop(loadGrams: 47500, reps: 4)]);
    expect(saved.status, WorkoutSetStatus.completed);
    expect(rest, 90, reason: 'one rest timer for the whole set');
  });

  testWidgets('a drop without reps is not saved and says so', (tester) async {
    await pump(tester, _set(drops: const [_drop]));
    await tester.enterText(find.byKey(const ValueKey('drop-reps-set-b-0')), '');
    await tester.tap(find.byTooltip('Update set 2'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(find.textContaining('drop'), findsWidgets);
  });

  testWidgets('removing a drop line drops it from the saved set', (
    tester,
  ) async {
    await pump(tester, _set(drops: const [_drop]));
    await tester.tap(find.byTooltip('Remove drop 1'));
    await tester.pumpAndSettle();
    expect(find.text('Drop'), findsNothing);
    // A saved set saves the removal by itself: there is no second tick.
    expect(writes.single.$1.drops, isEmpty);
    expect(writes.single.$2, isNull);
  });

  testWidgets('a drop typed on a saved set saves itself, without a rest', (
    tester,
  ) async {
    await pump(tester, _set());
    await tester.tap(find.text('Add drop'));
    await tester.pumpAndSettle();
    // A new line has no reps yet: nothing is written and no error shows.
    expect(writes, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('drop-reps-set-b-0')),
      '4',
    );
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(writes.single.$1.drops, [const SetDrop(loadGrams: 47500, reps: 4)]);
    expect(writes.single.$2, isNull);
    expect(
      find.text('Give each drop a weight and reps, or remove it.'),
      findsNothing,
    );
  });

  testWidgets('a drop on a set not yet ticked waits for the tick', (
    tester,
  ) async {
    await pump(tester, _set(status: WorkoutSetStatus.planned));
    await tester.tap(find.text('Add drop'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('drop-reps-set-b-0')),
      '4',
    );
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
  });

  testWidgets('no more than five drop lines can be added', (tester) async {
    await pump(tester, _set(drops: List.filled(5, _drop)));
    expect(find.text('Drop'), findsNWidgets(5));
    await openOptions(tester);
    expect(find.text('Add a drop'), findsNothing);
  });

  testWidgets('warm-up and timed sets do not offer drops', (tester) async {
    await pump(tester, _set(kind: WorkoutSetKind.warmup));
    await openOptions(tester);
    expect(find.text('Add a drop'), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await pump(tester, _set(), timed: true);
    await openOptions(tester);
    expect(find.text('Add a drop'), findsNothing);
  });

  testWidgets('the Previous cell shows the drops of the last session', (
    tester,
  ) async {
    await pump(
      tester,
      _set(status: WorkoutSetStatus.planned),
      previous: _set(drops: const [_drop]),
    );
    expect(find.text('↓ 50 × 4'), findsOneWidget);
  });

  testWidgets('changing the type to warm-up clears the drops', (tester) async {
    await pump(tester, _set(drops: const [_drop]));
    await openOptions(tester);
    await tester.tap(find.text('Working'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warm-up').last);
    await tester.pumpAndSettle();
    expect(writes.single.$1.kind, WorkoutSetKind.warmup);
    expect(writes.single.$1.drops, isEmpty);
  });

  testWidgets('changing the load unit converts the drop weights too', (
    tester,
  ) async {
    await pump(tester, _set(drops: const [_drop]));
    await openOptions(tester);
    await tester.tap(find.text('Kilograms (kg)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pounds (lb)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Update set 2'));
    await tester.pumpAndSettle();
    final saved = writes.single.$1;
    expect(saved.inputUnit, LoadUnit.lb);
    expect(saved.loadGrams, 60000);
    expect(saved.drops.single.loadGrams, 50000);
  });

  testWidgets('no new drop is offered once a later set is done', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: SetEditorTile(
                record: _set(drops: const [_drop]),
                enabled: true,
                laterSetDone: true,
                onSave: (s, r) => writes.add((s, r)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add drop'), findsNothing);
    // The drop it already has stays visible.
    expect(find.text('Drop'), findsOneWidget);
  });

  testWidgets('allowDrops false hides every drop control', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: SetEditorTile(
                record: _set(),
                enabled: true,
                allowDrops: false,
                onSave: (s, r) => writes.add((s, r)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add drop'), findsNothing);
    await openOptions(tester);
    expect(find.text('Add a drop'), findsNothing);
  });
}
