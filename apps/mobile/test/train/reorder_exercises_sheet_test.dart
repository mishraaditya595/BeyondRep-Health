import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/train/reorder_exercises_sheet.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Synthetic data only.
const _exercises = [
  WorkoutExerciseRecord(
    uuid: 'a',
    sessionUuid: 's',
    nameSnapshot: 'Synthetic press',
    equipmentSnapshot: 'Barbell',
    position: 0,
  ),
  WorkoutExerciseRecord(
    uuid: 'b',
    sessionUuid: 's',
    nameSnapshot: 'Synthetic row',
    equipmentSnapshot: 'Cable',
    position: 1,
  ),
  WorkoutExerciseRecord(
    uuid: 'c',
    sessionUuid: 's',
    nameSnapshot: 'Synthetic squat',
    position: 2,
  ),
];

void main() {
  late List<String>? result;
  late bool closed;

  Future<void> open(WidgetTester tester) async {
    result = null;
    closed = false;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showReorderExercisesSheet(context, _exercises);
                  closed = true;
                },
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

  List<String> shownOrder(WidgetTester tester) {
    final rows = [
      for (final e in _exercises)
        (e.uuid, tester.getTopLeft(find.text(e.nameSnapshot)).dy),
    ]..sort((x, y) => x.$2.compareTo(y.$2));
    return [for (final r in rows) r.$1];
  }

  Future<void> dragUp(WidgetTester tester, TestGesture gesture) async {
    for (var i = 0; i < 16; i++) {
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('shows a numbered list with the hint, names and equipment', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Reorder exercises'), findsOneWidget);
    expect(find.text('Hold and drag to move an exercise.'), findsOneWidget);
    for (final label in ['1', '2', '3']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Barbell'), findsOneWidget);
    expect(find.text('Cable'), findsOneWidget);
    expect(find.byTooltip('Drag to move Synthetic squat'), findsOneWidget);
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
    expect(find.widgetWithText(FilledButton, 'Done'), findsOneWidget);
  });

  testWidgets('dragging the third row to the top and Done returns the new '
      'order', (tester) async {
    await open(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byTooltip('Drag to move Synthetic squat')),
    );
    await tester.pump();
    await dragUp(tester, gesture);
    expect(shownOrder(tester), ['c', 'a', 'b']);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, ['c', 'a', 'b']);
  });

  testWidgets('a long press anywhere on a row starts the drag', (tester) async {
    await open(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Synthetic squat')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await dragUp(tester, gesture);
    expect(shownOrder(tester), ['c', 'a', 'b']);
  });

  testWidgets('closing without Done returns null', (tester) async {
    await open(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byTooltip('Drag to move Synthetic squat')),
    );
    await tester.pump();
    await dragUp(tester, gesture);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);
  });

  testWidgets('Move up and Move down are offered to a screen reader and '
      'move the row', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    SemanticsNode node(String name) => tester.getSemantics(find.text(name));
    Set<String> actionsOf(String name) => {
      for (final id
          in node(name).getSemanticsData().customSemanticsActionIds ??
              const <int>[])
        CustomSemanticsAction.getAction(id)!.label ?? '',
    };
    expect(actionsOf('Synthetic press'), {'Move down'});
    expect(actionsOf('Synthetic row'), {'Move up', 'Move down'});
    expect(actionsOf('Synthetic squat'), {'Move up'});
    final squat = node('Synthetic squat');
    squat.owner!.performAction(
      squat.id,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Move up'),
      ),
    );
    await tester.pumpAndSettle();
    expect(shownOrder(tester), ['a', 'c', 'b']);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, ['a', 'c', 'b']);
    semantics.dispose();
  });
}
