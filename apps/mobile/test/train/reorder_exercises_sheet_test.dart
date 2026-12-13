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

  testWidgets('a screen reader gets the list Move actions once per row and '
      'they move the row', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);

    /// Each custom action label on the row's node and its ancestors, with
    /// the node that carries it.
    List<(String, SemanticsNode)> actionsOf(String name) {
      final found = <(String, SemanticsNode)>[];
      for (
        SemanticsNode? node = tester.getSemantics(find.text(name));
        node != null;
        node = node.parent
      ) {
        for (final id
            in node.getSemanticsData().customSemanticsActionIds ??
                const <int>[]) {
          found.add((CustomSemanticsAction.getAction(id)!.label ?? '', node));
        }
      }
      return found;
    }

    List<String> labels(String name) =>
        [for (final a in actionsOf(name)) a.$1]..sort();

    Future<void> perform(String name, String label) async {
      final node = actionsOf(name).singleWhere((a) => a.$1 == label).$2;
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          CustomSemanticsAction(label: label),
        ),
      );
      await tester.pumpAndSettle();
    }

    expect(labels('Synthetic press'), ['Move down', 'Move to the end']);
    expect(labels('Synthetic row'), [
      'Move down',
      'Move to the end',
      'Move to the start',
      'Move up',
    ]);
    expect(labels('Synthetic squat'), ['Move to the start', 'Move up']);

    await perform('Synthetic squat', 'Move up');
    expect(shownOrder(tester), ['a', 'c', 'b']);
    await perform('Synthetic press', 'Move down');
    expect(shownOrder(tester), ['c', 'a', 'b']);
    await perform('Synthetic row', 'Move to the start');
    expect(shownOrder(tester), ['b', 'c', 'a']);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, ['b', 'c', 'a']);
    semantics.dispose();
  });

  testWidgets('the drag handle is not read as row text', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    final row = tester
        .getSemantics(find.text('Synthetic squat'))
        .getSemanticsData();
    expect(row.label, isNot(contains('Drag to move')));
    expect(row.tooltip, isNot(contains('Drag to move')));
    expect(
      find.semantics.byPredicate(
        (node) => node.getSemanticsData().tooltip.contains('Drag to move'),
      ),
      findsNothing,
    );
    semantics.dispose();
  });
}
