import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dot_number.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {double scale = 1}) => MaterialApp(
  theme: BeyondRepTheme.build(Brightness.dark),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  testWidgets('draws dots and reads the value, not dots', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(const NsDotNumber('1:30', dotSize: 4)));
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.text('1:30'), findsNothing);
    expect(find.bySemanticsLabel('1:30'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('custom semantics label wins', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(const NsDotNumber('72', dotSize: 4, semanticsLabel: 'Energy 72')),
    );
    expect(find.bySemanticsLabel('Energy 72'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('large text falls back to plain text', (tester) async {
    await tester.pumpWidget(
      _app(const NsDotNumber('1:30', dotSize: 4), scale: 2),
    );
    expect(find.text('1:30'), findsOneWidget);
  });

  testWidgets('unsupported character falls back to plain text', (tester) async {
    await tester.pumpWidget(_app(const NsDotNumber('ab', dotSize: 4)));
    expect(find.text('ab'), findsOneWidget);
  });

  testWidgets('width grows with the number of glyphs', (tester) async {
    await tester.pumpWidget(_app(const NsDotNumber('8', dotSize: 4)));
    final one = tester.getSize(find.byType(NsDotNumber)).width;
    await tester.pumpWidget(_app(const NsDotNumber('88', dotSize: 4)));
    expect(tester.getSize(find.byType(NsDotNumber)).width, greaterThan(one));
  });
  testWidgets('empty string falls back, no negative size', (tester) async {
    await tester.pumpWidget(_app(const NsDotNumber('', dotSize: 4)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow glyphs: size is the right edge of the last dot', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const NsDotNumber('1:30', dotSize: 4)));
    // cells = (5+1)+(1+1)+(5+1)+(5+1)-1 = 19, pitch = 6.2
    expect(
      tester.getSize(find.byType(NsDotNumber)).width,
      closeTo(19 * 6.2 - (6.2 - 4), 0.01),
    );
  });

  testWidgets('works in the light theme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: const Scaffold(body: NsDotNumber('9.5%', dotSize: 4)),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
