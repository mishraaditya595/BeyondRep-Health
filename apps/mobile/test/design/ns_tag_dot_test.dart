import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dot_number.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app({double scale = 1}) => MaterialApp(
  theme: BeyondRepTheme.build(Brightness.dark),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: const Scaffold(body: NsTag('PR weight', dotPrefix: 'PR')),
  ),
);

void main() {
  testWidgets('PR draws as dots, the rest as text, one spoken label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app());
    expect(find.byType(NsDotNumber), findsOneWidget);
    expect(find.text(' weight'), findsOneWidget);
    expect(find.bySemanticsLabel('PR weight'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('large text shows the plain label', (tester) async {
    await tester.pumpWidget(_app(scale: 2));
    expect(find.byType(NsDotNumber), findsNothing);
    expect(find.text('PR weight'), findsOneWidget);
  });

  testWidgets('a prefix the label does not start with is ignored', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.dark),
        home: const Scaffold(body: NsTag('Best', dotPrefix: 'PR')),
      ),
    );
    expect(find.byType(NsDotNumber), findsNothing);
    expect(find.text('Best'), findsOneWidget);
  });
}
