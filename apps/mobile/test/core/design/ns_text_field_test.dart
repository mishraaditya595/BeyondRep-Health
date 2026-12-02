import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, Widget field) => tester.pumpWidget(
  MaterialApp(
    theme: BeyondRepTheme.build(Brightness.light),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: field),
    ),
  ),
);

void main() {
  testWidgets('counter hidden while far from the limit', (tester) async {
    final c = TextEditingController(text: 'Push');
    addTearDown(c.dispose);
    await _pump(tester, NsTextField(controller: c, maxLength: 100));
    expect(find.text('4/100'), findsNothing);
  });

  testWidgets('counter shows within 20 of the limit', (tester) async {
    final near = TextEditingController(text: 'a' * 85);
    addTearDown(near.dispose);
    await _pump(tester, NsTextField(controller: near, maxLength: 100));
    expect(find.text('85/100'), findsOneWidget);
    final counter = tester.widget<Text>(find.text('85/100'));
    expect(counter.semanticsLabel, '15 characters remaining');

    final far = TextEditingController(text: 'a' * 79);
    addTearDown(far.dispose);
    await _pump(tester, NsTextField(controller: far, maxLength: 100));
    expect(find.text('79/100'), findsNothing);
  });

  testWidgets('initialValue field hides the counter too', (tester) async {
    await _pump(
      tester,
      const NsTextField(initialValue: 'Push', maxLength: 100),
    );
    expect(find.text('4/100'), findsNothing);
  });

  testWidgets('clear button empties the field', (tester) async {
    final c = TextEditingController(text: 'Push');
    addTearDown(c.dispose);
    await _pump(tester, NsTextField(controller: c, clearable: true));
    expect(find.byTooltip('Clear'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    expect(c.text, '');
    expect(find.byTooltip('Clear'), findsNothing);
  });

  testWidgets('no clear button when empty', (tester) async {
    final c = TextEditingController();
    addTearDown(c.dispose);
    await _pump(tester, NsTextField(controller: c, clearable: true));
    expect(find.byTooltip('Clear'), findsNothing);
  });

  testWidgets('maxCodePoints caps typed and pasted text at code points', (
    tester,
  ) async {
    final c = TextEditingController();
    addTearDown(c.dispose);
    await _pump(tester, NsTextField(controller: c, maxCodePoints: 500));
    await tester.enterText(find.byType(TextField), '\u{1F4AA}' * 501);
    expect(c.text.runes.length, 500);
    // 300 emoji are 600 UTF-16 units and still fit.
    await tester.enterText(find.byType(TextField), '\u{1F4AA}' * 300);
    expect(c.text.runes.length, 300);
    // One family emoji is one grapheme but seven code points.
    const family = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}';
    await tester.enterText(find.byType(TextField), family * 100);
    expect(c.text.runes.length, lessThanOrEqualTo(500));
    expect(c.text.runes.length, greaterThan(490));
  });

  testWidgets('tabular field uses tabular figures', (tester) async {
    await _pump(tester, const NsTextField(tabular: true, initialValue: '12'));
    final style = tester.widget<EditableText>(find.byType(EditableText)).style;
    expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
    await _pump(tester, const NsTextField(initialValue: '12'));
    final plain = tester.widget<EditableText>(find.byType(EditableText)).style;
    expect(
      plain.fontFeatures ?? const [],
      isNot(contains(const FontFeature.tabularFigures())),
    );
  });
}
