import 'dart:ui' show Tristate;

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    int index,
    ValueChanged<int> onChanged,
  ) => tester.pumpWidget(
    MaterialApp(
      theme: BeyondRepTheme.build(Brightness.light),
      home: Scaffold(
        body: NsTabs(
          labels: const ['Summary', 'History'],
          index: index,
          onChanged: onChanged,
        ),
      ),
    ),
  );

  testWidgets('shows the labels and reports a tap', (tester) async {
    int? tapped;
    await pump(tester, 0, (i) => tapped = i);
    expect(find.text('Summary'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    await tester.tap(find.text('History'));
    expect(tapped, 1);
  });

  testWidgets('marks the selected tab for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, 1, (_) {});
    bool selected(String label) =>
        tester.getSemantics(find.text(label)).flagsCollection.isSelected ==
        Tristate.isTrue;
    expect(selected('History'), isTrue);
    expect(selected('Summary'), isFalse);
    handle.dispose();
  });

  testWidgets('each tab is at least 48 dp tall', (tester) async {
    await pump(tester, 0, (_) {});
    for (final label in ['Summary', 'History']) {
      final box = find.ancestor(
        of: find.text(label),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(box.first).height, greaterThanOrEqualTo(48));
    }
  });
}
