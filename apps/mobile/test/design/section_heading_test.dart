import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('heading trailing sits at the end', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: SectionHeading(
              'PPL',
              trailing: NsMoreButton(
                tooltip: 'Program options',
                onPressed: () {},
              ),
            ),
          ),
        ),
      ),
    );
    final heading = tester.getRect(find.byType(SectionHeading));
    final more = tester.getRect(find.byType(NsMoreButton));
    expect(more.right, greaterThanOrEqualTo(heading.right - 1));
    final theme = Theme.of(tester.element(find.byType(SectionHeading)));
    expect(
      tester.widget<Text>(find.text('PPL')).style,
      theme.textTheme.titleLarge,
    );
  });

  testWidgets('the title is a header to a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: const Scaffold(body: SectionHeading('PPL', action: 'All')),
      ),
    );
    final node = tester.getSemantics(find.text('PPL'));
    expect(node.flagsCollection.isHeader, isTrue);
    expect(node.label, 'PPL');
    handle.dispose();
  });

  test('trailing cannot be combined with action', () {
    expect(
      () => SectionHeading('PPL', action: 'All', trailing: const SizedBox()),
      throwsAssertionError,
    );
  });
}
