import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/train/active_workout_page.dart';
import 'package:beyondrep/features/workouts/domain/exercise_measure.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sets of carries, sleds and loaded holds in the set editor
/// (docs/superpowers/specs/2026-12-14-carry-sled-sprint-logging-design.md).

WorkoutSetRecord _set({
  WorkoutSetStatus status = WorkoutSetStatus.completed,
  WorkoutSetKind kind = WorkoutSetKind.working,
  int? metres,
  int? seconds,
  int? loadGrams,
  LoadUnit unit = LoadUnit.kg,
  double? rpe,
}) => WorkoutSetRecord(
  uuid: 'set-b',
  exerciseUuid: 'exercise-a',
  position: 1,
  kind: kind,
  status: status,
  distanceMeters: metres,
  durationSeconds: seconds,
  loadGrams: loadGrams,
  inputUnit: unit,
  rpe: rpe,
  completedAtUtc: status == WorkoutSetStatus.completed
      ? DateTime.utc(2026, 12, 14, 8)
      : null,
);

var _now = DateTime.utc(2026, 12, 14, 9);

void main() {
  late List<(WorkoutSetRecord, int?)> writes;

  setUp(() {
    writes = [];
    _now = DateTime.utc(2026, 12, 14, 9);
  });

  Future<void> pump(
    WidgetTester tester,
    WorkoutSetRecord record, {
    required ExerciseMeasure measure,
    bool showsLoad = true,
    bool askEffort = false,
    WorkoutSetRecord? previous,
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
                  enabled: true,
                  measure: measure,
                  showsLoad: showsLoad,
                  askEffort: askEffort,
                  effortEditable: true,
                  previous: previous,
                  now: () => _now,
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

  String text(WidgetTester tester, String key) =>
      tester.widget<NsTextField>(find.byKey(ValueKey(key))).controller!.text;

  Future<void> record(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Save set 2'));
    await tester.pumpAndSettle();
  }

  Future<void> makeWarmUp(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Set 2 options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Working'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warm-up').last);
    await tester.pumpAndSettle();
  }

  group('distance', () {
    final planned = _set(status: WorkoutSetStatus.planned);

    testWidgets('shows a weight and a metres field, no reps or timer', (
      tester,
    ) async {
      await pump(tester, planned, measure: ExerciseMeasure.metres);
      expect(find.byKey(const ValueKey('weight-set-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('metres-set-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('reps-set-b')), findsNothing);
      expect(find.byKey(const ValueKey('seconds-set-b')), findsNothing);
      expect(find.byTooltip('Start timer for set 2'), findsNothing);
    });

    testWidgets('records 60 kg for 20 m as metres and load, no reps', (
      tester,
    ) async {
      await pump(tester, planned, measure: ExerciseMeasure.metres);
      await tester.enterText(find.byKey(const ValueKey('metres-set-b')), '20');
      await tester.enterText(find.byKey(const ValueKey('weight-set-b')), '60');
      await record(tester);
      final saved = writes.single.$1;
      expect(saved.distanceMeters, 20);
      expect(saved.loadGrams, 60000);
      expect(saved.reps, isNull);
      expect(saved.durationSeconds, isNull);
      expect(saved.status, WorkoutSetStatus.completed);
    });

    testWidgets('the load is optional', (tester) async {
      await pump(tester, planned, measure: ExerciseMeasure.metres);
      await tester.enterText(find.byKey(const ValueKey('metres-set-b')), '40');
      await record(tester);
      expect(writes.single.$1.distanceMeters, 40);
      expect(writes.single.$1.loadGrams, isNull);
    });

    for (final (typed, message) in [
      ('', 'Enter the metres.'),
      ('abc', 'Metres must be a whole number.'),
      ('2.5', 'Metres must be a whole number.'),
      ('-5', 'Metres must be a whole number.'),
      ('0', 'Check that the values are in the valid range.'),
      ('100001', 'Check that the values are in the valid range.'),
    ]) {
      testWidgets('"$typed" metres shows "$message" and saves nothing', (
        tester,
      ) async {
        await pump(tester, planned, measure: ExerciseMeasure.metres);
        await tester.enterText(
          find.byKey(const ValueKey('metres-set-b')),
          typed,
        );
        await record(tester);
        expect(find.text(message), findsOneWidget);
        expect(writes, isEmpty);
      });
    }

    testWidgets('a bad weight is refused', (tester) async {
      await pump(tester, planned, measure: ExerciseMeasure.metres);
      await tester.enterText(find.byKey(const ValueKey('metres-set-b')), '20');
      await tester.enterText(find.byKey(const ValueKey('weight-set-b')), 'x');
      await record(tester);
      expect(find.text('Weight must be a valid number.'), findsOneWidget);
      expect(writes, isEmpty);
    });

    testWidgets('offers no drops', (tester) async {
      await pump(tester, _set(metres: 20), measure: ExerciseMeasure.metres);
      expect(find.text('Add drop'), findsNothing);
      await tester.tap(find.byTooltip('Set 2 options'));
      await tester.pumpAndSettle();
      expect(find.text('Add a drop'), findsNothing);
    });

    testWidgets('choosing an effort keeps the metres and the load', (
      tester,
    ) async {
      await pump(
        tester,
        _set(metres: 20, loadGrams: 60000),
        measure: ExerciseMeasure.metres,
        askEffort: true,
      );
      // Rep-in-reserve hints mean nothing for a carry.
      expect(find.text('1 left'), findsNothing);
      await tester.tap(find.text('Hard'));
      await tester.pumpAndSettle();
      final saved = writes.single.$1;
      expect(saved.rpe, 9);
      expect(saved.distanceMeters, 20);
      expect(saved.loadGrams, 60000);
    });

    testWidgets('making it a warm-up keeps the metres and the load', (
      tester,
    ) async {
      await pump(
        tester,
        _set(metres: 20, loadGrams: 60000),
        measure: ExerciseMeasure.metres,
      );
      await makeWarmUp(tester);
      final saved = writes.single.$1;
      expect(saved.kind, WorkoutSetKind.warmup);
      expect(saved.distanceMeters, 20);
      expect(saved.loadGrams, 60000);
    });

    testWidgets('a committed change of metres refreshes the field', (
      tester,
    ) async {
      await pump(tester, _set(metres: 20), measure: ExerciseMeasure.metres);
      expect(text(tester, 'metres-set-b'), '20');
      await pump(tester, _set(metres: 25), measure: ExerciseMeasure.metres);
      expect(text(tester, 'metres-set-b'), '25');
    });

    testWidgets('Use previous 60kg · 20 m fills metres and weight', (
      tester,
    ) async {
      await pump(
        tester,
        planned,
        measure: ExerciseMeasure.metres,
        previous: _set(metres: 20, loadGrams: 60000),
      );
      expect(find.text('60 · 20 m'), findsOneWidget);
      await tester.tap(find.byTooltip('Use previous 60kg · 20 m'));
      await tester.pump();
      expect(text(tester, 'metres-set-b'), '20');
      expect(text(tester, 'weight-set-b'), '60.0');
    });

    testWidgets('Use previous 20 m without a load', (tester) async {
      await pump(
        tester,
        planned,
        measure: ExerciseMeasure.metres,
        previous: _set(metres: 20),
      );
      await tester.tap(find.byTooltip('Use previous 20 m'));
      await tester.pump();
      expect(text(tester, 'metres-set-b'), '20');
      expect(text(tester, 'weight-set-b'), isEmpty);
    });

    testWidgets('fits at 2x text on a 320 dp phone', (tester) async {
      await pump(
        tester,
        _set(metres: 20, loadGrams: 60000),
        measure: ExerciseMeasure.metres,
        askEffort: true,
        previous: _set(metres: 1500, loadGrams: 102500),
        scale: 2,
        width: 320,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('loaded time', () {
    final planned = _set(status: WorkoutSetStatus.planned);

    testWidgets('shows weight and seconds with a timer under the row', (
      tester,
    ) async {
      await pump(tester, planned, measure: ExerciseMeasure.seconds);
      expect(find.byKey(const ValueKey('weight-set-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('seconds-set-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('reps-set-b')), findsNothing);
      expect(find.text('Start timer'), findsOneWidget);
      expect(find.byTooltip('Start timer for set 2'), findsOneWidget);
    });

    testWidgets('the timer fills the seconds; recording keeps the load', (
      tester,
    ) async {
      await pump(tester, planned, measure: ExerciseMeasure.seconds);
      await tester.enterText(find.byKey(const ValueKey('weight-set-b')), '20');
      await tester.tap(find.text('Start timer'));
      await tester.pump();
      _now = _now.add(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Stop timer'), findsOneWidget);
      await tester.tap(find.text('Stop timer'));
      await tester.pump();
      expect(text(tester, 'seconds-set-b'), '3');
      await record(tester);
      final saved = writes.single.$1;
      expect(saved.durationSeconds, 3);
      expect(saved.loadGrams, 20000);
      expect(saved.reps, isNull);
    });

    testWidgets('the load is optional', (tester) async {
      await pump(tester, planned, measure: ExerciseMeasure.seconds);
      await tester.enterText(find.byKey(const ValueKey('seconds-set-b')), '45');
      await record(tester);
      expect(writes.single.$1.durationSeconds, 45);
      expect(writes.single.$1.loadGrams, isNull);
    });

    testWidgets('a bad weight is refused', (tester) async {
      await pump(tester, planned, measure: ExerciseMeasure.seconds);
      await tester.enterText(find.byKey(const ValueKey('seconds-set-b')), '45');
      await tester.enterText(find.byKey(const ValueKey('weight-set-b')), '-1');
      await record(tester);
      expect(find.text('Weight must be a valid number.'), findsOneWidget);
      expect(writes, isEmpty);
    });

    testWidgets('a recorded set shows no timer', (tester) async {
      await pump(tester, _set(seconds: 45), measure: ExerciseMeasure.seconds);
      expect(find.text('Start timer'), findsNothing);
    });

    testWidgets('effort and warm-up keep the seconds and the load', (
      tester,
    ) async {
      await pump(
        tester,
        _set(seconds: 45, loadGrams: 20000),
        measure: ExerciseMeasure.seconds,
        askEffort: true,
      );
      await tester.tap(find.text('Good'));
      await tester.pumpAndSettle();
      expect(writes.last.$1.durationSeconds, 45);
      expect(writes.last.$1.loadGrams, 20000);
      await makeWarmUp(tester);
      expect(writes.last.$1.kind, WorkoutSetKind.warmup);
      expect(writes.last.$1.durationSeconds, 45);
      expect(writes.last.$1.loadGrams, 20000);
    });

    testWidgets('Use previous 20kg · 45 s fills seconds and weight', (
      tester,
    ) async {
      await pump(
        tester,
        planned,
        measure: ExerciseMeasure.seconds,
        previous: _set(seconds: 45, loadGrams: 20000),
      );
      expect(find.text('20 · 45 s'), findsOneWidget);
      await tester.tap(find.byTooltip('Use previous 20kg · 45 s'));
      await tester.pump();
      expect(text(tester, 'seconds-set-b'), '45');
      expect(text(tester, 'weight-set-b'), '20.0');
    });

    testWidgets('fits at 2x text on a 320 dp phone', (tester) async {
      await pump(
        tester,
        planned,
        measure: ExerciseMeasure.seconds,
        previous: _set(seconds: 45, loadGrams: 20000),
        scale: 2,
        width: 320,
      );
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a plain timed set still has its timer button and no load', (
    tester,
  ) async {
    await pump(
      tester,
      _set(status: WorkoutSetStatus.planned),
      measure: ExerciseMeasure.seconds,
      showsLoad: false,
    );
    expect(find.byKey(const ValueKey('weight-set-b')), findsNothing);
    expect(find.byTooltip('Start timer for set 2'), findsOneWidget);
    expect(find.text('Start timer'), findsNothing);
  });
}
