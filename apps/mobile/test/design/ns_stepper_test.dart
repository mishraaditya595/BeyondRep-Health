import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<List<int>> pump(
    WidgetTester tester, {
    int start = 3,
    int min = 1,
    int max = 5,
    int step = 1,
    String Function(int)? format,
    double textScale = 1,
  }) async {
    final changes = <int>[];
    var value = start;
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => NsStepper(
              label: 'Sets',
              value: value,
              min: min,
              max: max,
              step: step,
              format: format,
              onChanged: (next) {
                changes.add(next);
                setState(() => value = next);
              },
            ),
          ),
        ),
      ),
    );
    return changes;
  }

  testWidgets('plus and minus change the value by step', (tester) async {
    final changes = await pump(tester, step: 1);
    await tester.tap(find.byTooltip('Increase Sets'));
    await tester.pump();
    await tester.tap(find.byTooltip('Decrease Sets'));
    await tester.pump();
    await tester.tap(find.byTooltip('Decrease Sets'));
    await tester.pump();
    expect(changes, [4, 3, 2]);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('clamps at min and max and disables the buttons there', (
    tester,
  ) async {
    final changes = await pump(tester, start: 5, step: 3);
    final plus = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.add),
    );
    expect(plus.onPressed, isNull, reason: 'disabled at max');
    await tester.tap(find.byTooltip('Decrease Sets'));
    await tester.pump();
    expect(changes, [2]);
    await tester.tap(find.byTooltip('Decrease Sets'));
    await tester.pump();
    expect(changes, [2, 1], reason: 'clamped to min, not -1');
    final minus = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.remove),
    );
    expect(minus.onPressed, isNull);
  });

  testWidgets('buttons are at least 48 dp, also at 2x text', (tester) async {
    await pump(tester, textScale: 2);
    for (final icon in [Icons.add, Icons.remove]) {
      final size = tester.getSize(find.widgetWithIcon(IconButton, icon));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses the format and is announced with increase and decrease', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final changes = await pump(
      tester,
      start: 90,
      min: 0,
      max: 600,
      step: 15,
      format: (s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
    );
    expect(find.text('1:30'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Sets 1:30')),
      containsSemantics(
        label: 'Sets 1:30',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    tester.semantics.increase(find.semantics.byLabel('Sets 1:30'));
    await tester.pump();
    expect(changes, [105]);
    handle.dispose();
  });
}
