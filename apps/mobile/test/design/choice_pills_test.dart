import 'package:beyondrep/core/design/inputs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _options = [
  NsPill<int>(1, 'Easy', detail: '4+ left', semanticsLabel: 'Easy, 4 or more'),
  NsPill<int>(2, 'Good', detail: '2-3 left'),
  NsPill<int>(3, 'Hard', detail: '1 left'),
  NsPill<int>(4, 'Max', detail: '0 left'),
];

Widget _host(
  ValueChanged<int>? onSelected, {
  int? selected,
  double scale = 1,
  double width = 360,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          child: NsChoicePills<int>(
            options: _options,
            selected: selected,
            onSelected: onSelected,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('renders labels and details and reports taps', (tester) async {
    int? tapped;
    await tester.pumpWidget(_host((v) => tapped = v));
    expect(find.text('Easy'), findsOneWidget);
    expect(find.text('1 left'), findsOneWidget);
    await tester.tap(find.text('Hard'));
    expect(tapped, 3);
  });

  testWidgets('selected pill carries the selected semantics flag', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host((_) {}, selected: 2));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Good 2-3 left')),
      matchesSemantics(
        label: 'Good 2-3 left',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
        isEnabled: true,
        hasEnabledState: true,
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Easy, 4 or more')),
      matchesSemantics(
        label: 'Easy, 4 or more',
        isButton: true,
        hasSelectedState: true,
        hasTapAction: true,
        isEnabled: true,
        hasEnabledState: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('null onSelected disables the pills', (tester) async {
    await tester.pumpWidget(_host(null));
    await tester.tap(find.text('Max'));
    final chips = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip));
    expect(chips.every((c) => c.onSelected == null), isTrue);
  });

  testWidgets('pills are at least 48 high', (tester) async {
    await tester.pumpWidget(_host((_) {}));
    for (final chip in find.byType(ChoiceChip).evaluate()) {
      expect(tester.getSize(find.byWidget(chip.widget)).height, ge(48));
    }
  });

  testWidgets('four pills wrap at 2x text in 320 dp without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(_host((_) {}, scale: 2, width: 320));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(NsChoicePills<int>)).width, 320);
  });
}

Matcher ge(num n) => greaterThanOrEqualTo(n);
