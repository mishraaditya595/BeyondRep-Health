import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? result;
  var resolved = false;

  Future<void> open(
    WidgetTester tester, {
    String initial = 'Push',
    String confirmLabel = 'Rename',
    bool allowEmpty = false,
    bool multiline = false,
    String? hint = 'Name',
    MediaQueryData? media,
  }) async {
    result = null;
    resolved = false;
    if (media != null) {
      tester.view.physicalSize = media.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    final home = Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showNsTextInput(
              context,
              title: 'Rename workout',
              confirmLabel: confirmLabel,
              initial: initial,
              hint: hint,
              maxLength: 100,
              allowEmpty: allowEmpty,
              multiline: multiline,
            );
            resolved = true;
          },
          child: const Text('go'),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        builder: media == null
            ? null
            : (context, child) => MediaQuery(data: media, child: child!),
        home: home,
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('returns the trimmed text', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), '  Legs  ');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();
    expect(result, 'Legs');
  });

  testWidgets('confirm is disabled for blank text', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Rename'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('allowEmpty lets blank text through', (tester) async {
    await open(tester, allowEmpty: true, confirmLabel: 'Save');
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(result, '');
  });

  testWidgets('close returns null', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(resolved, isTrue);
    expect(result, isNull);
  });

  testWidgets('done key confirms a single-line field', (tester) async {
    await open(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(result, 'Push');
  });

  testWidgets('field autofocuses and has no floating label', (tester) async {
    await open(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.labelText, isNull);
    expect(field.decoration?.hintText, 'Name');
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('sits on top of the keyboard', (tester) async {
    await open(
      tester,
      media: const MediaQueryData(
        size: Size(390, 844),
        viewInsets: EdgeInsets.only(bottom: 300),
      ),
    );
    final bottom = tester
        .getBottomLeft(find.widgetWithText(FilledButton, 'Rename'))
        .dy;
    expect(bottom, lessThanOrEqualTo(844 - 300));
    expect(bottom, greaterThan(844 - 300 - 40));
  });

  testWidgets('a prefilled field keeps its name for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(
      tester.getSemantics(find.byType(EditableText)),
      isSemantics(label: 'Name', value: 'Push', isTextField: true),
    );
    handle.dispose();
  });

  testWidgets('done key on blank text keeps the keyboard up', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), '  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(resolved, isFalse);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('large text on a small phone does not overflow', (tester) async {
    await open(
      tester,
      media: const MediaQueryData(
        size: Size(320, 568),
        viewInsets: EdgeInsets.only(bottom: 260),
        textScaler: TextScaler.linear(2.0),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('NsInputSheet shows its error line', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Scaffold(
          body: NsInputSheet(
            title: 'New exercise',
            confirmLabel: 'Save',
            onConfirm: () {},
            error: 'Could not save.',
            children: const [Text('field')],
          ),
        ),
      ),
    );
    expect(find.text('Could not save.'), findsOneWidget);
  });

  testWidgets('sheet title is the plain titleMedium', (tester) async {
    await open(tester);
    final style = tester.widget<Text>(find.text('Rename workout')).style;
    expect(style?.fontSize, 17);
    expect(style?.fontWeight, FontWeight.w700);
  });
}
