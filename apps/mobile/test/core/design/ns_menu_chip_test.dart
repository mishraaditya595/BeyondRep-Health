import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';

Widget _host(Widget child) => MaterialApp(
  theme: BeyondRepTheme.build(Brightness.light),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('NsMenuChip shows label with an expand icon and calls '
      'onPressed', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      _host(
        NsMenuChip(label: 'Barbell', active: false, onPressed: () => pressed++),
      ),
    );
    expect(find.text('Barbell'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
    await tester.tap(find.text('Barbell'));
    expect(pressed, 1);
  });

  testWidgets('NsMenuChip exposes button semantics with its label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(NsMenuChip(label: 'Barbell', active: false, onPressed: () {})),
    );
    final data = tester
        .getSemantics(find.byType(NsMenuChip))
        .getSemanticsData();
    expect(data.label, 'Barbell');
    expect(data.flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  testWidgets('NsMenuChip semantics report the selected state', (tester) async {
    final handle = tester.ensureSemantics();
    for (final active in [true, false]) {
      await tester.pumpWidget(
        _host(NsMenuChip(label: 'Barbell', active: active, onPressed: () {})),
      );
      final data = tester
          .getSemantics(find.byType(NsMenuChip))
          .getSemanticsData();
      expect(data.flagsCollection.isSelected == Tristate.isTrue, active);
    }
    handle.dispose();
  });

  testWidgets('active and inactive NsMenuChip differ in background', (
    tester,
  ) async {
    final theme = BeyondRepTheme.build(Brightness.light);
    // Chip fill is painted by the chip itself, so assert it is the selected
    // chip state and that the theme's selected fill differs from the idle one.
    await tester.pumpWidget(
      _host(NsMenuChip(label: 'Barbell', active: false, onPressed: () {})),
    );
    expect(
      tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected,
      isFalse,
    );
    await tester.pumpWidget(
      _host(NsMenuChip(label: 'Barbell', active: true, onPressed: () {})),
    );
    expect(tester.widget<ChoiceChip>(find.byType(ChoiceChip)).selected, isTrue);
    expect(
      theme.chipTheme.selectedColor,
      isNot(theme.chipTheme.backgroundColor),
    );
  });
}
