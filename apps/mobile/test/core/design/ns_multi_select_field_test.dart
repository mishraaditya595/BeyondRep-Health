import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';

const _options = [
  NsOption('chest', 'Chest'),
  NsOption('quads', 'Quads'),
  NsOption('glutes', 'Glutes'),
  NsOption('lats', 'Lats'),
];

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) => MaterialApp(
  theme: BeyondRepTheme.build(brightness),
  builder: (context, app) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: app!,
  ),
  home: Scaffold(body: Center(child: child)),
);

NsMultiSelectField<String> _field({
  List<String> selected = const [],
  ValueChanged<List<String>>? onChanged,
  int maxSelected = 3,
  Set<String> disabled = const {},
  String? errorText,
}) => NsMultiSelectField<String>(
  label: 'Primary muscles',
  options: _options,
  selected: selected,
  onChanged: onChanged ?? (_) {},
  maxSelected: maxSelected,
  disabled: disabled,
  errorText: errorText,
);

void main() {
  testWidgets('shows the label, an expand icon and the selected labels', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_field(selected: ['glutes', 'chest'])));
    expect(find.text('Primary muscles'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
    // Option order, not selection order.
    expect(find.text('Chest, Glutes'), findsOneWidget);
  });

  testWidgets('opens a checklist on tap and closes with Done', (tester) async {
    await tester.pumpWidget(_host(_field()));
    await tester.tap(find.byType(NsMultiSelectField<String>));
    await tester.pumpAndSettle();
    for (final option in _options) {
      expect(find.text(option.label), findsOneWidget);
    }
    expect(find.byType(CheckboxListTile), findsNWidgets(4));
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('toggling rows reports the selection in option order', (
    tester,
  ) async {
    final calls = <List<String>>[];
    await tester.pumpWidget(_host(_field(onChanged: calls.add)));
    await tester.tap(find.byType(NsMultiSelectField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Glutes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chest'));
    await tester.pumpAndSettle();
    expect(calls, [
      ['glutes'],
      ['chest', 'glutes'],
    ]);
    await tester.tap(find.text('Glutes'));
    await tester.pumpAndSettle();
    expect(calls.last, ['chest']);
  });

  testWidgets('at maxSelected unchecked rows are disabled', (tester) async {
    final calls = <List<String>>[];
    await tester.pumpWidget(
      _host(
        _field(
          selected: ['chest', 'quads'],
          maxSelected: 2,
          onChanged: calls.add,
        ),
      ),
    );
    await tester.tap(find.byType(NsMultiSelectField<String>));
    await tester.pumpAndSettle();
    CheckboxListTile tile(String label) =>
        tester.widget(find.widgetWithText(CheckboxListTile, label));
    expect(tile('Glutes').onChanged, isNull);
    expect(tile('Lats').onChanged, isNull);
    expect(tile('Chest').onChanged, isNotNull);
    await tester.tap(find.text('Glutes'), warnIfMissed: false);
    expect(calls, isEmpty);
    // Unchecking frees a slot again.
    await tester.tap(find.text('Chest'));
    await tester.pumpAndSettle();
    expect(tile('Glutes').onChanged, isNotNull);
  });

  testWidgets('disabled rows cannot be chosen', (tester) async {
    final calls = <List<String>>[];
    await tester.pumpWidget(
      _host(_field(disabled: {'quads'}, onChanged: calls.add)),
    );
    await tester.tap(find.byType(NsMultiSelectField<String>));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CheckboxListTile>(
            find.widgetWithText(CheckboxListTile, 'Quads'),
          )
          .onChanged,
      isNull,
    );
    await tester.tap(find.text('Quads'), warnIfMissed: false);
    expect(calls, isEmpty);
  });

  testWidgets('a disabled option that is selected can still be unchecked', (
    tester,
  ) async {
    final calls = <List<String>>[];
    await tester.pumpWidget(
      _host(
        _field(selected: ['quads'], disabled: {'quads'}, onChanged: calls.add),
      ),
    );
    await tester.tap(find.byType(NsMultiSelectField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Quads'));
    await tester.pumpAndSettle();
    expect(calls, [<String>[]]);
  });

  testWidgets('semantics read the label, the count and the choices', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(_field(selected: ['quads', 'glutes'])));
    final data = tester
        .getSemantics(find.byType(NsMultiSelectField<String>))
        .getSemanticsData();
    expect(data.label, 'Primary muscles, 2 selected: Quads, Glutes');
    expect(data.flagsCollection.isButton, isTrue);
    await tester.pumpWidget(_host(_field()));
    expect(
      tester
          .getSemantics(find.byType(NsMultiSelectField<String>))
          .getSemanticsData()
          .label,
      'Primary muscles, none selected',
    );
    handle.dispose();
  });

  testWidgets('shows the error text', (tester) async {
    await tester.pumpWidget(_host(_field(errorText: 'Pick one')));
    expect(find.text('Pick one'), findsOneWidget);
  });

  testWidgets('screen readers hear the error text', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(_field(errorText: 'Pick one')));
    expect(
      tester
          .getSemantics(find.byType(NsMultiSelectField<String>))
          .getSemanticsData()
          .label,
      'Primary muscles, none selected. Pick one',
    );
    handle.dispose();
  });

  testWidgets('closing the checklist does not bring the keyboard back', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [const TextField(autofocus: true), _field()],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byType(NsMultiSelectField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(
      FocusManager.instance.primaryFocus?.context?.widget,
      isNot(isA<EditableText>()),
    );
  });

  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('renders ${brightness.name} at text scale $scale without '
          'overflow', (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _host(
            _field(selected: ['chest', 'quads', 'glutes']),
            brightness: brightness,
            textScale: scale,
          ),
        );
        await tester.tap(find.byType(NsMultiSelectField<String>));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.widgetWithText(FilledButton, 'Done'), findsOneWidget);
      });
    }
  }
}
