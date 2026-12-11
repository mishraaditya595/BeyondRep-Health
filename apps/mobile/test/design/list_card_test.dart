import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a long trailing is capped and the title keeps its room at 2x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const Scaffold(
          body: NsListCard(
            icon: Icons.watch_outlined,
            title: 'Workout on your Apple Watch',
            subtitle: 'Synthetic push day',
            trailing: NsTag('A very long trailing tag that must wrap'),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final trailing = tester.getSize(find.byType(NsTag));
    expect(trailing.width, lessThanOrEqualTo(320 * 0.3 + 0.5));
    expect(
      tester.getSize(find.text('Workout on your Apple Watch')).width,
      greaterThan(trailing.width),
    );
  });

  Future<void> show(
    WidgetTester tester,
    Widget body, {
    double width = 320,
  }) async {
    tester.view.physicalSize = Size(width, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Scaffold(body: body),
      ),
    );
  }

  const tile = SizedBox.square(key: Key('thumb'), dimension: 44);

  testWidgets('a card thumbnail replaces the glyph box', (tester) async {
    await show(
      tester,
      const NsListCard(
        icon: Icons.fitness_center,
        title: 'Face pull',
        subtitle: 'Shoulders',
        thumbnail: tile,
      ),
    );
    expect(find.byKey(const Key('thumb')), findsOneWidget);
    expect(find.byIcon(Icons.fitness_center), findsNothing);
  });

  testWidgets('a card thumbnail sits after the action', (tester) async {
    await show(
      tester,
      const NsListCard(
        icon: Icons.fitness_center,
        title: 'Face pull',
        subtitle: 'Shoulders',
        action: Icon(Icons.star_border, key: Key('star')),
        thumbnail: tile,
      ),
    );
    expect(
      tester.getTopLeft(find.byKey(const Key('star'))).dx,
      lessThan(tester.getTopLeft(find.byKey(const Key('thumb'))).dx),
    );
    expect(
      tester.getTopLeft(find.byKey(const Key('thumb'))).dx,
      lessThan(tester.getTopLeft(find.text('Face pull')).dx),
    );
  });

  testWidgets('a row thumbnail replaces the glyph, or follows leading/action', (
    tester,
  ) async {
    await show(
      tester,
      const NsListRow(
        icon: Icons.fitness_center,
        title: 'Face pull',
        subtitle: 'Shoulders',
        thumbnail: tile,
      ),
    );
    expect(find.byIcon(Icons.fitness_center), findsNothing);
    expect(find.byKey(const Key('thumb')), findsOneWidget);

    await show(
      tester,
      const NsListRow(
        leading: Text('1', key: Key('number')),
        title: 'Face pull',
        subtitle: 'Shoulders',
        thumbnail: tile,
      ),
    );
    expect(
      tester.getTopLeft(find.byKey(const Key('number'))).dx,
      lessThan(tester.getTopLeft(find.byKey(const Key('thumb'))).dx),
    );

    await show(
      tester,
      const NsListRow(
        icon: Icons.fitness_center,
        title: 'Face pull',
        subtitle: 'Shoulders',
        action: Icon(Icons.star_border, key: Key('star')),
        thumbnail: tile,
      ),
    );
    expect(
      tester.getTopLeft(find.byKey(const Key('star'))).dx,
      lessThan(tester.getTopLeft(find.byKey(const Key('thumb'))).dx),
    );
    expect(tester.takeException(), isNull);
  });
}
