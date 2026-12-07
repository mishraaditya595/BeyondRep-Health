import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _question = 'How hard was that? (optional)';

WorkoutSetRecord _set({
  double? rpe,
  WorkoutSetKind kind = WorkoutSetKind.working,
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  int position = 1,
}) => WorkoutSetRecord(
  uuid: 'set-b',
  exerciseUuid: 'exercise-a',
  position: position,
  kind: kind,
  status: status,
  reps: 8,
  loadGrams: 60000,
  rpe: rpe,
  completedAtUtc: status == WorkoutSetStatus.completed
      ? DateTime.utc(2026, 12, 7, 8)
      : null,
);

void main() {
  late List<(WorkoutSetRecord, int?)> writes;

  setUp(() => writes = []);

  Future<void> pump(
    WidgetTester tester,
    WorkoutSetRecord record, {
    bool askEffort = false,
    bool effortEditable = true,
    bool enabled = true,
    bool timed = false,
    int? number,
    double scale = 1,
    double width = 400,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: width,
                child: SetEditorTile(
                  key: const ValueKey('tile'),
                  record: record,
                  enabled: enabled,
                  askEffort: askEffort,
                  effortEditable: effortEditable,
                  timed: timed,
                  number: number,
                  onSave: (s, r) => writes.add((s, r)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('asks how hard a completed working set was', (tester) async {
    await pump(tester, _set(), askEffort: true);
    expect(find.text(_question), findsOneWidget);
    for (final word in ['Easy', 'Good', 'Hard', 'Max']) {
      expect(find.text(word), findsOneWidget);
    }
  });

  testWidgets('tapping Hard saves RPE 9 on the same set, rest null', (
    tester,
  ) async {
    await pump(tester, _set(), askEffort: true);
    await tester.tap(find.text('Hard'));
    await tester.pumpAndSettle();
    expect(writes, hasLength(1));
    final (saved, rest) = writes.single;
    expect(rest, isNull);
    expect(saved.uuid, 'set-b');
    expect(saved.rpe, 9);
    expect(saved.status, WorkoutSetStatus.completed);
    expect(saved.reps, 8);
    expect(saved.loadGrams, 60000);
    expect(saved.position, 1);
    expect(saved.completedAtUtc, DateTime.utc(2026, 12, 7, 8));
  });

  testWidgets('the chips fold into the tag once the rating arrives', (
    tester,
  ) async {
    await pump(tester, _set(), askEffort: true);
    await pump(tester, _set(rpe: 9), askEffort: false);
    expect(find.text(_question), findsNothing);
    expect(find.text('Easy'), findsNothing);
    expect(find.text('Hard · 1 left'), findsOneWidget);
  });

  testWidgets('a warm-up set is never asked', (tester) async {
    await pump(tester, _set(kind: WorkoutSetKind.warmup), askEffort: true);
    expect(find.text(_question), findsNothing);
  });

  testWidgets('a planned set is never asked', (tester) async {
    await pump(tester, _set(status: WorkoutSetStatus.planned), askEffort: true);
    expect(find.text(_question), findsNothing);
  });

  testWidgets('a set with RPE shows its tag and no question', (tester) async {
    await pump(tester, _set(rpe: 7.5));
    expect(find.text(_question), findsNothing);
    expect(find.text('Good · 2-3 left'), findsOneWidget);
  });

  testWidgets('a typed RPE 8 shows "RPE 8"', (tester) async {
    await pump(tester, _set(rpe: 8));
    expect(find.text('RPE 8'), findsOneWidget);
  });

  testWidgets('tapping the tag reopens the chips with the current selected', (
    tester,
  ) async {
    await pump(tester, _set(rpe: 9));
    await tester.tap(find.text('Hard · 1 left'));
    await tester.pumpAndSettle();
    expect(find.text(_question), findsOneWidget);
    expect(find.text('Hard · 1 left'), findsNothing);
    final chips = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .toList();
    expect(chips.where((c) => c.selected), hasLength(1));
    expect(
      tester
          .widget<ChoiceChip>(
            find.ancestor(
              of: find.text('Hard'),
              matching: find.byType(ChoiceChip),
            ),
          )
          .selected,
      isTrue,
    );
    await tester.tap(find.text('Max'));
    await tester.pumpAndSettle();
    expect(writes.single.$1.rpe, 10);
    expect(find.text(_question), findsNothing);
  });

  testWidgets('the tile never asks by default (watch mirror)', (tester) async {
    await pump(tester, _set());
    expect(find.text(_question), findsNothing);
    expect(find.text('Easy'), findsNothing);
  });

  testWidgets('screen readers get the effort labels', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, _set(), askEffort: true);
    expect(
      find.bySemanticsLabel('Set 2 effort: Hard, 1 rep left'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Set 2 effort: Easy, 4 or more reps left'),
      findsOneWidget,
    );
    await pump(tester, _set(rpe: 9));
    expect(find.bySemanticsLabel('Set 2 effort Hard, change'), findsOneWidget);
    await pump(tester, _set(rpe: 8));
    expect(find.bySemanticsLabel('Set 2 effort RPE 8, change'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('disabled tile: chips do not save', (tester) async {
    await pump(tester, _set(), askEffort: true, enabled: false);
    await tester.tap(find.text('Hard'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
  });

  testWidgets('disabled tile: the tag does not reopen the chips', (
    tester,
  ) async {
    await pump(tester, _set(rpe: 9), enabled: false);
    await tester.tap(find.text('Hard · 1 left'));
    await tester.pumpAndSettle();
    expect(find.text(_question), findsNothing);
  });

  testWidgets('chips wrap at 2x text on a 320 dp phone', (tester) async {
    await pump(tester, _set(), askEffort: true, scale: 2, width: 320);
    expect(tester.takeException(), isNull);
    expect(find.text('Max'), findsOneWidget);
  });

  testWidgets('not editable: no pills even when asked, tag is read-only', (
    tester,
  ) async {
    await pump(tester, _set(), askEffort: true, effortEditable: false);
    expect(find.text(_question), findsNothing);
    expect(find.text('Easy'), findsNothing);
    await pump(tester, _set(rpe: 9), effortEditable: false);
    expect(find.text('Hard · 1 left'), findsOneWidget);
    await tester.tap(find.text('Hard · 1 left'));
    await tester.pumpAndSettle();
    expect(find.text(_question), findsNothing);
    expect(find.text('Easy'), findsNothing);
    expect(writes, isEmpty);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Set 2 effort Hard, change'), findsNothing);
    handle.dispose();
  });

  testWidgets('a second tap on the tag area folds the pills', (tester) async {
    await pump(tester, _set(rpe: 9));
    await tester.tap(find.text('Hard · 1 left'));
    await tester.pumpAndSettle();
    expect(find.text(_question), findsOneWidget);
    await tester.tap(find.text(_question));
    await tester.pumpAndSettle();
    expect(find.text(_question), findsNothing);
    expect(find.text('Hard · 1 left'), findsOneWidget);
    expect(writes, isEmpty);
  });

  testWidgets('reopened pills close when the question moves to another set', (
    tester,
  ) async {
    await pump(tester, _set(rpe: 9));
    await tester.tap(find.text('Hard · 1 left'));
    await tester.pumpAndSettle();
    expect(find.text(_question), findsOneWidget);
    await pump(tester, _set(rpe: 9), askEffort: true);
    await pump(tester, _set(rpe: 9), askEffort: false);
    expect(find.text(_question), findsNothing);
    expect(find.text('Hard · 1 left'), findsOneWidget);
  });

  testWidgets('reopened pills close when the rating changes', (tester) async {
    await pump(tester, _set(rpe: 9));
    await tester.tap(find.text('Hard · 1 left'));
    await tester.pumpAndSettle();
    await pump(tester, _set(rpe: 10));
    expect(find.text(_question), findsNothing);
    expect(find.text('Max · 0 left'), findsOneWidget);
  });

  testWidgets('spoken labels use the visible badge number', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, _set(position: 3), askEffort: true, number: 2);
    expect(
      find.bySemanticsLabel('Set 2 effort: Hard, 1 rep left'),
      findsOneWidget,
    );
    await pump(tester, _set(position: 3, rpe: 9), number: 2);
    expect(find.bySemanticsLabel('Set 2 effort Hard, change'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('timed set: words only, no reps wording', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, _set(), askEffort: true, timed: true);
    expect(find.text('Hard'), findsOneWidget);
    expect(find.textContaining('left'), findsNothing);
    expect(find.bySemanticsLabel('Set 2 effort: Hard'), findsOneWidget);
    await pump(tester, _set(rpe: 9), timed: true);
    expect(find.text('Hard'), findsOneWidget);
    expect(find.text('Hard · 1 left'), findsNothing);
    expect(find.bySemanticsLabel('Set 2 effort Hard, change'), findsOneWidget);
    await pump(tester, _set(rpe: 8), timed: true);
    expect(find.text('RPE 8'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('saving normalises an unknown kind and unit', (tester) async {
    await pump(
      tester,
      WorkoutSetRecord(
        uuid: 'set-b',
        exerciseUuid: 'exercise-a',
        position: 1,
        kind: WorkoutSetKind.unknown,
        status: WorkoutSetStatus.completed,
        reps: 8,
        loadGrams: 60000,
        inputUnit: LoadUnit.unknown,
        completedAtUtc: DateTime.utc(2026, 12, 7, 8),
      ),
      askEffort: true,
    );
    await tester.tap(find.text('Hard'));
    await tester.pumpAndSettle();
    final saved = writes.single.$1;
    expect(saved.kind, WorkoutSetKind.working);
    expect(saved.inputUnit, LoadUnit.kg);
    expect(saved.validate, returnsNormally);
  });
}
