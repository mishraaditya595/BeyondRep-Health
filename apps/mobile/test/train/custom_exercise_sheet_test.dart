import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/features/catalog/domain/exercise_choices.dart';
import 'package:beyondrep/features/train/custom_exercise_sheet.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Saved {
  _Saved(this.name, this.primary, this.secondary, this.equipment, this.mode);
  final String name;
  final List<String> primary;
  final List<String> secondary;
  final String equipment;
  final String mode;
}

const trackingLabels = [
  'Reps and weight',
  'Time',
  'Weight and time',
  'Distance',
];

void main() {
  final saved = <_Saved>[];
  Object? failWith;

  setUp(() {
    saved.clear();
    failWith = null;
  });

  Future<void> open(
    WidgetTester tester, {
    ExerciseRecord? existing,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size size = const Size(400, 900),
    double keyboard = 0,
    Set<String>? modes,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showNsInputSheet<void>(
                context,
                builder: (sheetContext) => CustomExerciseSheet(
                  existing: existing,
                  modes: modes ?? loggableModesFor(8),
                  onSave: (name, primary, secondary, equipment, mode) {
                    if (failWith != null) throw failWith!;
                    saved.add(
                      _Saved(name, primary, secondary, equipment, mode),
                    );
                  },
                ),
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

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is NsMultiSelectField && w.label == label,
  );

  Future<Finder> reveal(WidgetTester tester, String row) async {
    final tile = find.widgetWithText(CheckboxListTile, row);
    await tester.scrollUntilVisible(
      tile,
      80,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    return tile;
  }

  Future<void> pick(
    WidgetTester tester,
    String fieldLabel,
    List<String> rows,
  ) async {
    await tester.tap(field(fieldLabel));
    await tester.pumpAndSettle();
    for (final row in rows) {
      await tester.tap(await reveal(tester, row));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
  }

  Future<void> pickDropdown(
    WidgetTester tester,
    String field,
    String label,
  ) async {
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is NsDropdown<String> && w.label == field,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> pickEquipment(WidgetTester tester, String label) async {
    await pickDropdown(tester, 'Equipment', label);
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
  }

  const stored = ExerciseRecord(
    uuid: 'custom-1',
    name: 'Synthetic press',
    muscleGroup: 'Chest',
    equipment: 'Dumbbell',
    movementCategory: '',
    inputMode: 'reps_load',
    isBuiltIn: false,
    updatedAtMs: 5,
    primaryMuscles: ['chest'],
    secondaryMuscles: ['triceps', 'shoulders'],
  );

  testWidgets('shows the name, muscle and equipment fields', (tester) async {
    await open(tester);
    expect(find.text('Exercise name *'), findsOneWidget);
    expect(field('Primary muscles *'), findsOneWidget);
    expect(field('Secondary muscles'), findsOneWidget);
    expect(find.text('Equipment'), findsOneWidget);
    expect(find.text('Muscle group'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets(
    'offers neck, hip flexors and adductors, saved in display order',
    (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField), 'Synthetic carry');
      await pick(tester, 'Primary muscles *', [
        'Neck',
        'Hip flexors',
        'Adductors',
      ]);
      await tapSave(tester);
      expect(saved.single.primary, ['neck', 'hipFlexors', 'adductors']);
    },
  );

  testWidgets('Save without a primary muscle shows the error and no save', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Synthetic curl');
    await tapSave(tester);
    expect(find.text('Pick at least one primary muscle'), findsOneWidget);
    expect(saved, isEmpty);
    expect(find.byType(NsInputSheet), findsOneWidget);
  });

  testWidgets('picked primaries are disabled in the secondary list', (
    tester,
  ) async {
    await open(tester);
    await pick(tester, 'Primary muscles *', ['Quads', 'Glutes']);
    await tester.tap(field('Secondary muscles'));
    await tester.pumpAndSettle();
    Future<ValueChanged<bool?>?> tileOf(String label) async =>
        tester.widget<CheckboxListTile>(await reveal(tester, label)).onChanged;
    expect(await tileOf('Quads'), isNull);
    expect(await tileOf('Glutes'), isNull);
    expect(await tileOf('Calves'), isNotNull);
  });

  testWidgets('choosing a primary removes it from the secondary list', (
    tester,
  ) async {
    await open(tester);
    await pick(tester, 'Primary muscles *', ['Chest']);
    await pick(tester, 'Secondary muscles', ['Shoulders', 'Triceps']);
    await pick(tester, 'Primary muscles *', ['Triceps']);
    await tester.enterText(find.byType(TextField), 'Synthetic dip');
    await tapSave(tester);
    expect(saved.single.primary, ['chest', 'triceps']);
    expect(saved.single.secondary, ['shoulders']);
  });

  testWidgets('equipment lists None first and then the catalogue labels', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is NsDropdown<String> && w.label == 'Equipment',
      ),
    );
    await tester.pumpAndSettle();
    final labels = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(DropdownMenuItem<String>),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        // The Tracking field's items are in the tree too.
        .where((t) => !trackingLabels.contains(t))
        .toList();
    expect(labels.first, 'None');
    expect(labels, containsAllInOrder(['Barbell', 'Dumbbell', 'Pull-up bar']));
    expect(labels.toSet(), {'None', ...equipmentLabelOptions});
  });

  testWidgets('Save passes the lists and the equipment label on', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), '  Synthetic squat ');
    await pick(tester, 'Primary muscles *', ['Glutes', 'Quads']);
    await pick(tester, 'Secondary muscles', ['Lower back']);
    await pickEquipment(tester, 'Barbell');
    await tapSave(tester);
    final s = saved.single;
    expect(s.name, '  Synthetic squat '); // The repository trims.
    expect(s.primary, ['glutes', 'quads']);
    expect(s.secondary, ['lowerBack']);
    expect(s.equipment, 'Barbell');
    expect(find.byType(NsInputSheet), findsNothing);
  });

  testWidgets('Tracking defaults to reps and weight', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Synthetic press');
    await pick(tester, 'Primary muscles *', ['Chest']);
    await tapSave(tester);
    expect(saved.single.mode, 'reps_load');
  });

  testWidgets('Tracking offers the four ways to log', (tester) async {
    await open(tester);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is NsDropdown<String> && w.label == 'Tracking',
      ),
    );
    await tester.pumpAndSettle();
    for (final label in trackingLabels) {
      expect(find.text(label), findsWidgets, reason: label);
    }
  });

  testWidgets('before release 8 Tracking offers only reps and time', (
    tester,
  ) async {
    await open(tester, modes: loggableModesFor(7));
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is NsDropdown<String> && w.label == 'Tracking',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Reps and weight'), findsWidgets);
    expect(find.text('Time'), findsWidgets);
    expect(find.text('Weight and time'), findsNothing);
    expect(find.text('Distance'), findsNothing);
  });

  for (final (label, mode) in [
    ('Weight and time', 'duration_load'),
    ('Distance', 'distance_load'),
  ]) {
    testWidgets('choosing $label saves the $mode mode', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField), 'Synthetic carry');
      await pick(tester, 'Primary muscles *', ['Forearms']);
      await pickDropdown(tester, 'Tracking', label);
      await tapSave(tester);
      expect(saved.single.mode, mode);
    });
  }

  testWidgets('choosing Time saves the duration mode', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Dynamic stretching');
    await pick(tester, 'Primary muscles *', ['Abs']);
    await pickDropdown(tester, 'Tracking', 'Time');
    await tapSave(tester);
    expect(saved.single.mode, 'duration');
  });

  testWidgets('editing an exercise does not offer Tracking', (tester) async {
    await open(tester, existing: stored);
    expect(find.text('Tracking'), findsNothing);
  });

  testWidgets('None equipment saves an empty string', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Synthetic plank');
    await pick(tester, 'Primary muscles *', ['Abs']);
    await tapSave(tester);
    expect(saved.single.equipment, '');
  });

  testWidgets('a failed save keeps the sheet and shows the error', (
    tester,
  ) async {
    failWith = StateError('duplicate');
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Synthetic curl');
    await pick(tester, 'Primary muscles *', ['Biceps']);
    await tapSave(tester);
    expect(find.byType(NsInputSheet), findsOneWidget);
    expect(
      find.text("Couldn't save. Check the name, duplicates or an older edit."),
      findsOneWidget,
    );
  });

  testWidgets('editing preselects the stored name, muscles and equipment', (
    tester,
  ) async {
    await open(tester, existing: stored);
    expect(find.text('Synthetic press'), findsOneWidget);
    expect(find.text('Chest'), findsOneWidget);
    expect(find.text('Shoulders, Triceps'), findsOneWidget);
    expect(find.text('Dumbbell'), findsOneWidget);
    await tapSave(tester);
    final s = saved.single;
    expect(s.primary, ['chest']);
    expect(s.secondary, ['shoulders', 'triceps']);
    expect(s.equipment, 'Dumbbell');
  });

  testWidgets('an old free-text exercise opens empty and needs a primary', (
    tester,
  ) async {
    const old = ExerciseRecord(
      uuid: 'custom-old',
      name: 'Smith thing',
      muscleGroup: 'legs day',
      equipment: 'Smith',
      movementCategory: '',
      inputMode: 'reps_load',
      isBuiltIn: false,
      updatedAtMs: 1,
    );
    await open(tester, existing: old);
    expect(tester.takeException(), isNull);
    expect(find.text('Smith thing'), findsOneWidget);
    expect(find.text('Smith'), findsNothing);
    expect(find.text('None'), findsOneWidget);
    await tapSave(tester);
    expect(find.text('Pick at least one primary muscle'), findsOneWidget);
    expect(saved, isEmpty);
    await pick(tester, 'Primary muscles *', ['Quads']);
    await tapSave(tester);
    expect(saved.single.primary, ['quads']);
    expect(saved.single.equipment, '');
  });

  testWidgets('an old exercise whose text equals a known label keeps it', (
    tester,
  ) async {
    const old = ExerciseRecord(
      uuid: 'custom-old',
      name: 'Old cable',
      muscleGroup: 'back',
      equipment: 'Cable',
      movementCategory: '',
      inputMode: 'reps_load',
      isBuiltIn: false,
      updatedAtMs: 1,
    );
    await open(tester, existing: old);
    expect(find.text('Cable'), findsOneWidget);
  });

  testWidgets('a stored exercise with more than 3 muscles asks for up to 3', (
    tester,
  ) async {
    // A restored program can carry a custom exercise with longer lists.
    const restored = ExerciseRecord(
      uuid: 'custom-restored',
      name: 'Synthetic complex',
      muscleGroup: 'Legs',
      equipment: '',
      movementCategory: '',
      inputMode: 'reps_load',
      isBuiltIn: false,
      updatedAtMs: 1,
      primaryMuscles: ['quads', 'glutes', 'hamstrings', 'calves'],
      secondaryMuscles: ['abs', 'obliques', 'lowerBack', 'traps'],
    );
    await open(tester, existing: restored);
    await tapSave(tester);
    expect(saved, isEmpty);
    expect(find.text('Up to 3'), findsNWidgets(2));
    await pick(tester, 'Primary muscles *', ['Calves']);
    await pick(tester, 'Secondary muscles', ['Traps']);
    expect(find.text('Up to 3'), findsNothing);
    await tapSave(tester);
    expect(saved.single.primary, ['glutes', 'quads', 'hamstrings']);
    expect(saved.single.secondary, ['lowerBack', 'abs', 'obliques']);
  });

  testWidgets('old equipment text matches a label in any case', (tester) async {
    const old = ExerciseRecord(
      uuid: 'custom-old',
      name: 'Old cable',
      muscleGroup: 'back',
      equipment: ' cable ',
      movementCategory: '',
      inputMode: 'reps_load',
      isBuiltIn: false,
      updatedAtMs: 1,
    );
    await open(tester, existing: old);
    expect(find.text('Cable'), findsOneWidget);
    await pick(tester, 'Primary muscles *', ['Lats']);
    await tapSave(tester);
    expect(saved.single.equipment, 'Cable');
  });

  testWidgets('muscles are listed and returned in body-area order', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(field('Primary muscles *'));
    await tester.pumpAndSettle();
    final rows = tester
        .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
        .map((t) => (t.title! as Text).data)
        .toList();
    expect(rows.take(5), ['Chest', 'Shoulders', 'Traps', 'Neck', 'Lats']);
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Synthetic pull');
    // The old vocabulary order would return biceps first.
    await pick(tester, 'Primary muscles *', ['Lats', 'Biceps']);
    await tapSave(tester);
    expect(saved.single.primary, ['lats', 'biceps']);
  });

  testWidgets('Save stays reachable at text scale 2.0 with the keyboard up', (
    tester,
  ) async {
    await open(tester, textScale: 2, size: const Size(360, 640), keyboard: 300);
    await tester.enterText(find.byType(TextField), 'Synthetic row');
    await tester.scrollUntilVisible(
      find.widgetWithText(FilledButton, 'Save'),
      80,
      scrollable: find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders in dark with a filled form', (tester) async {
    await open(tester, existing: stored, brightness: Brightness.dark);
    expect(tester.takeException(), isNull);
    expect(find.text('Synthetic press'), findsOneWidget);
  });
}
