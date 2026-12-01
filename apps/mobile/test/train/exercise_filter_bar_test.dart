import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/features/train/exercise_filter_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    String? equipment,
    List<String> choices = const ['Barbell', 'Dumbbell'],
    ValueChanged<String?>? onEquipment,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: BeyondRepTheme.build(Brightness.light),
      home: Scaffold(
        body: ExerciseFilterBar(
          group: null,
          equipment: equipment,
          equipmentChoices: choices,
          onGroup: (_) {},
          onEquipment: onEquipment ?? (_) {},
        ),
      ),
    ),
  );

  testWidgets('equipment is a chip in the muscle row', (tester) async {
    await pump(tester);
    expect(find.byType(NsDropdown<String>), findsNothing);
    expect(
      tester.getCenter(find.byType(NsMenuChip)).dy,
      tester.getCenter(find.widgetWithText(NsChip, 'Chest')).dy,
    );
  });

  testWidgets('choosing equipment from the sheet reports it, All equipment '
      'clears it', (tester) async {
    final calls = <String?>[];
    await pump(tester, onEquipment: calls.add);
    await tester.tap(find.widgetWithText(NsMenuChip, 'Equipment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dumbbell'));
    await tester.pumpAndSettle();
    expect(calls, ['Dumbbell']);

    await pump(tester, equipment: 'Dumbbell', onEquipment: calls.add);
    expect(find.widgetWithText(NsMenuChip, 'Dumbbell'), findsOneWidget);
    await tester.tap(find.widgetWithText(NsMenuChip, 'Dumbbell'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All equipment'));
    await tester.pumpAndSettle();
    expect(calls, ['Dumbbell', null]);
  });

  testWidgets('an equipment no longer offered shows as Equipment', (
    tester,
  ) async {
    await pump(tester, equipment: 'Kettlebell', choices: const ['Dumbbell']);
    expect(find.widgetWithText(NsMenuChip, 'Equipment'), findsOneWidget);
    expect(tester.widget<NsMenuChip>(find.byType(NsMenuChip)).active, isFalse);
  });

  testWidgets('dismissing the sheet changes nothing', (tester) async {
    final calls = <String?>[];
    await pump(tester, onEquipment: calls.add);
    await tester.tap(find.widgetWithText(NsMenuChip, 'Equipment'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  });
}
