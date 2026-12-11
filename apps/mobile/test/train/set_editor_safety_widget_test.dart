import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';

const planned = WorkoutSetRecord(
  uuid: 'set-a',
  exerciseUuid: 'exercise-a',
  position: 0,
  kind: WorkoutSetKind.working,
  status: WorkoutSetStatus.planned,
);

WorkoutSetRecord completed({
  int grams = 101250,
  LoadUnit inputUnit = LoadUnit.kg,
}) => WorkoutSetRecord(
  uuid: 'set-a',
  exerciseUuid: 'exercise-a',
  position: 0,
  kind: WorkoutSetKind.working,
  status: WorkoutSetStatus.completed,
  reps: 8,
  loadGrams: grams,
  inputUnit: inputUnit,
  rpe: 8,
  completedAtUtc: DateTime.utc(2026, 10, 24, 8),
);

void main() {
  late WorkoutSetRecord current;
  late List<(WorkoutSetRecord, int?)> writes;
  late StateSetter redraw;

  Future<void> render(WidgetTester tester, {bool requiresLoad = true}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) {
                redraw = setState;
                return SetEditorTile(
                  key: ValueKey(current.uuid),
                  record: current,
                  enabled: true,
                  onSave: (value, rest) => writes.add((value, rest)),
                  requiresLoad: requiresLoad,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    current = planned;
    writes = [];
  });

  testWidgets('uncommitted fields survive unrelated parent rebuild', (
    tester,
  ) async {
    await render(tester);
    await tester.enterText(find.byKey(const ValueKey('reps-set-a')), '9');
    await tester.enterText(find.byKey(const ValueKey('weight-set-a')), '75.75');
    // Mimic an independent set saving: parent rerenders, but this saved
    // record has not changed. Its unsaved draft must not be reset.
    redraw(
      () => current = const WorkoutSetRecord(
        uuid: 'set-a',
        exerciseUuid: 'exercise-a',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.planned,
      ),
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('reps-set-a')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '9',
    );
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('weight-set-a')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '75.75',
    );

    // An actual persisted change for THIS row must update its editor.
    redraw(() => current = completed());
    await tester.pump();
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('reps-set-a')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '8',
    );
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('weight-set-a')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '101.25',
    );
  });

  testWidgets('saving only the set type keeps unsaved reps and load', (
    tester,
  ) async {
    await render(tester);
    await tester.enterText(find.byKey(const ValueKey('reps-set-a')), '9');
    await tester.enterText(find.byKey(const ValueKey('weight-set-a')), '75.5');
    // The page re-renders from the saved record after the type is committed.
    redraw(
      () => current = const WorkoutSetRecord(
        uuid: 'set-a',
        exerciseUuid: 'exercise-a',
        position: 0,
        kind: WorkoutSetKind.warmup,
        status: WorkoutSetStatus.planned,
      ),
    );
    await tester.pump();
    String text(String key) => tester
        .widget<TextField>(
          find.descendant(
            of: find.byKey(ValueKey('$key-set-a')),
            matching: find.byType(TextField),
          ),
        )
        .controller!
        .text;
    expect(text('reps'), '9');
    expect(text('weight'), '75.5');
    expect(find.text('W'), findsOneWidget);
  });

  testWidgets('updating saved 101.25 kg does not silently round grams', (
    tester,
  ) async {
    current = completed();
    await render(tester);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('weight-set-a')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '101.25',
    );
    await tester.tap(find.byTooltip('Update set 1'));
    await tester.pump();
    expect(writes, hasLength(1));
    expect(writes.single.$1.loadGrams, 101250);
  });

  testWidgets('weighted set cannot be recorded without a load', (tester) async {
    await render(tester);
    await tester.enterText(find.byKey(const ValueKey('reps-set-a')), '8');
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pump();
    expect(writes, isEmpty);
    expect(find.text('Enter a weight greater than zero.'), findsOneWidget);
  });

  testWidgets('weighted set rejects a zero load', (tester) async {
    await render(tester);
    await tester.enterText(find.byKey(const ValueKey('reps-set-a')), '8');
    await tester.enterText(find.byKey(const ValueKey('weight-set-a')), '0');
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pump();
    expect(writes, isEmpty);
    expect(find.text('Enter a weight greater than zero.'), findsOneWidget);
  });

  testWidgets('bodyweight set can be recorded without added load', (
    tester,
  ) async {
    await render(tester, requiresLoad: false);
    await tester.enterText(find.byKey(const ValueKey('reps-set-a')), '12');
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pump();
    expect(writes, hasLength(1));
    expect(writes.single.$1.reps, 12);
    expect(writes.single.$1.loadGrams, isNull);
  });

  testWidgets('weighted set records an explicitly entered positive load', (
    tester,
  ) async {
    await render(tester);
    await tester.enterText(find.byKey(const ValueKey('reps-set-a')), '8');
    await tester.enterText(find.byKey(const ValueKey('weight-set-a')), '60');
    await tester.tap(find.byTooltip('Save set 1'));
    await tester.pump();
    expect(writes, hasLength(1));
    expect(writes.single.$1.loadGrams, 60000);
  });

  testWidgets('completed set cannot be skipped without confirmation', (
    tester,
  ) async {
    current = completed();
    await render(tester);
    await tester.tap(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    expect(find.text('Skip set'), findsNothing);
    expect(writes, isEmpty);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    redraw(() => current = planned);
    await tester.pump();
    await tester.tap(find.byTooltip('Set 1 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip set'));
    await tester.pumpAndSettle();
    expect(writes, hasLength(1));
    expect(writes.single.$1.status, WorkoutSetStatus.skipped);
  });

  testWidgets('updating completed set does not restart rest countdown', (
    tester,
  ) async {
    current = completed();
    await render(tester);
    await tester.tap(find.byTooltip('Update set 1'));
    expect(writes.single.$2, isNull);
    writes.clear();
    redraw(() => current = planned);
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('reps-set-a')), '8');
    await tester.enterText(find.byKey(const ValueKey('weight-set-a')), '60');
    await tester.tap(find.byTooltip('Save set 1'));
    expect(writes, hasLength(1));
    expect(writes.single.$2, 90);
  });
  testWidgets('225 lb displays cleanly and round-trips the saved grams', (
    tester,
  ) async {
    current = completed(grams: 102058, inputUnit: LoadUnit.lb);
    await render(tester);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('weight-set-a')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '225.0',
    );
    await tester.tap(find.byTooltip('Update set 1'));
    await tester.pump();
    expect(writes, hasLength(1));
    expect(writes.single.$1.inputUnit, LoadUnit.lb);
    expect(writes.single.$1.loadGrams, 102058);
  });

  group('set options and remove', () {
    Future<void> pumpTile(
      WidgetTester tester, {
      Future<bool> Function()? onRemove,
      bool enabled = true,
      WorkoutSetRecord? previous,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SetEditorTile(
                record: planned,
                enabled: enabled,
                previous: previous,
                onSave: (_, _) {},
                onRemove: onRemove,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('remove lives in the options sheet and calls back once', (
      tester,
    ) async {
      var removed = 0;
      await pumpTile(
        tester,
        onRemove: () async {
          removed++;
          return true;
        },
      );
      await tester.tap(find.byTooltip('Set 1 options'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Remove set'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove set'));
      await tester.pumpAndSettle();
      expect(removed, 1);
    });

    testWidgets('no remove option without a handler', (tester) async {
      await pumpTile(tester);
      await tester.tap(find.byTooltip('Set 1 options'));
      await tester.pumpAndSettle();
      expect(find.text('Remove set'), findsNothing);
    });

    testWidgets('options are unavailable while the workout is paused', (
      tester,
    ) async {
      await pumpTile(tester, onRemove: () async => true, enabled: false);
      await tester.tap(find.byTooltip('Set 1 options'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Remove set'), findsNothing);
    });

    testWidgets('previous values are only copied when tapped', (tester) async {
      final previous = completed(grams: 60000);
      await pumpTile(tester, previous: previous);
      TextField field(String key) => tester.widget<TextField>(
        find.descendant(
          of: find.byKey(ValueKey('$key-set-a')),
          matching: find.byType(TextField),
        ),
      );
      expect(field('reps').controller!.text, isEmpty);
      expect(field('weight').controller!.text, isEmpty);
      await tester.tap(find.byTooltip('Use previous 60kg × 8'));
      await tester.pump();
      expect(field('reps').controller!.text, '8');
      expect(field('weight').controller!.text, '60.0');
    });

    group('previous column on a phone-width card', () {
      // The tile is about 330 points wide inside a card on a 402-point iPhone,
      // which leaves about 50 points for Previous.
      Future<RenderParagraph> pumpPrevious(
        WidgetTester tester,
        WorkoutSetRecord previous, {
        double textScale = 1,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: BeyondRepTheme.build(Brightness.dark),
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 330,
                    child: SingleChildScrollView(
                      child: SetEditorTile(
                        record: planned,
                        enabled: true,
                        previous: previous,
                        onSave: (_, _) {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final text = find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is Tooltip && (w.message ?? '').startsWith('Use previous'),
          ),
          matching: find.byType(Text),
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        // Whatever the text size, it is drawn inside its own cell.
        final cell = tester.getRect(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) =>
                  w is Tooltip && (w.message ?? '').startsWith('Use previous'),
            ),
            matching: find.byType(InkWell),
          ),
        );
        final drawn = tester.getRect(text);
        expect(drawn.left, greaterThanOrEqualTo(cell.left - 0.5));
        expect(drawn.right, lessThanOrEqualTo(cell.right + 0.5));
        return paragraph;
      }

      WorkoutSetRecord done(
        int grams,
        int reps, {
        LoadUnit unit = LoadUnit.kg,
      }) => WorkoutSetRecord(
        uuid: 'set-p',
        exerciseUuid: 'exercise-a',
        position: 0,
        kind: WorkoutSetKind.working,
        status: WorkoutSetStatus.completed,
        reps: reps,
        loadGrams: grams,
        inputUnit: unit,
        completedAtUtc: DateTime.utc(2026, 10, 24, 8),
      );

      testWidgets('a previous value in another unit keeps its unit', (
        tester,
      ) async {
        final paragraph = await pumpPrevious(
          tester,
          done(45359, 12, unit: LoadUnit.lb),
        );
        expect(paragraph.text.toPlainText(), '100lb × 12');
      });

      testWidgets('45 kg × 12 is shown whole', (tester) async {
        final paragraph = await pumpPrevious(tester, done(45000, 12));
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(paragraph.text.toPlainText(), '45 × 12');
      });

      testWidgets('a long previous value wraps instead of being cut', (
        tester,
      ) async {
        final paragraph = await pumpPrevious(
          tester,
          done(102500, 12),
          textScale: 1.3,
        );
        expect(paragraph.didExceedMaxLines, isFalse);
      });

      testWidgets('the tooltip still names the unit', (tester) async {
        await pumpPrevious(tester, done(45000, 12));
        expect(find.byTooltip('Use previous 45kg × 12'), findsOneWidget);
      });
    });

    testWidgets('row lays out badge, load, reps and check on one line', (
      tester,
    ) async {
      await pumpTile(tester);
      final tile = tester.getRect(find.byType(SetEditorTile));
      final badge = tester.getRect(find.byTooltip('Set 1 options'));
      final check = tester.getRect(find.byTooltip('Save set 1'));
      expect(badge.left, lessThan(tile.left + 20));
      expect(check.right, greaterThan(tile.right - 20));
      expect((badge.center.dy - check.center.dy).abs(), lessThan(2));
    });

    testWidgets('swiping the row left removes the set', (tester) async {
      var removed = 0;
      await pumpTile(
        tester,
        onRemove: () async {
          removed++;
          return false; // the page re-renders the list; the row never lingers
        },
      );
      await tester.drag(find.byType(SetEditorTile), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(removed, 1);
    });

    testWidgets('a short swipe does nothing', (tester) async {
      var removed = 0;
      await pumpTile(
        tester,
        onRemove: () async {
          removed++;
          return false;
        },
      );
      await tester.drag(find.byType(SetEditorTile), const Offset(-40, 0));
      await tester.pumpAndSettle();
      expect(removed, 0);
    });

    testWidgets('no swipe while paused or without a handler', (tester) async {
      var removed = 0;
      await pumpTile(
        tester,
        enabled: false,
        onRemove: () async {
          removed++;
          return false;
        },
      );
      await tester.drag(find.byType(SetEditorTile), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(removed, 0);
      await pumpTile(tester);
      await tester.drag(find.byType(SetEditorTile), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.byType(SetEditorTile), findsOneWidget);
    });

    testWidgets('choosing a set type saves it immediately, not as a draft', (
      tester,
    ) async {
      final writes = <(WorkoutSetRecord, int?)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SetEditorTile(
                record: planned,
                enabled: true,
                onSave: (set, rest) => writes.add((set, rest)),
              ),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).last, '9');
      await tester.tap(find.byTooltip('Set 1 options'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<WorkoutSetKind>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Warm-up').last);
      await tester.pumpAndSettle();
      expect(writes, hasLength(1));
      expect(writes.single.$1.kind, WorkoutSetKind.warmup);
      // Only the structural change is written: typed-but-unsaved reps are not.
      expect(writes.single.$1.status, WorkoutSetStatus.planned);
      expect(writes.single.$1.reps, isNull);
      expect(writes.single.$2, isNull);
    });
  });
}
