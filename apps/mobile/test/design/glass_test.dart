import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app({bool reduce = false, bool contrast = false}) => MaterialApp(
  theme: BeyondRepTheme.build(Brightness.dark),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(disableAnimations: reduce, highContrast: contrast),
      child: const Scaffold(body: NsGlass(child: Text('hello'))),
    ),
  ),
);

void main() {
  tearDown(() => NsGlass.blurEnabled = true);

  testWidgets('blurs by default', (tester) async {
    await tester.pumpWidget(_app());
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('hello'), findsOneWidget);
  });

  testWidgets('reduce motion gives a solid surface', (tester) async {
    await tester.pumpWidget(_app(reduce: true));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('hello'), findsOneWidget);
  });

  testWidgets('high contrast gives a solid surface', (tester) async {
    await tester.pumpWidget(_app(contrast: true));
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('blurEnabled false gives a solid surface', (tester) async {
    NsGlass.blurEnabled = false;
    await tester.pumpWidget(_app());
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('hello'), findsOneWidget);
  });

  testWidgets('light theme and 2x text still show the child', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: const Scaffold(body: NsGlass(child: Text('hello'))),
        ),
      ),
    );
    expect(find.text('hello'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
