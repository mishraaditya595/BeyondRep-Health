import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/page_header.dart';

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.light,
  double scale = 1,
}) => MaterialApp(
  theme: BeyondRepTheme.build(brightness),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 320, child: child),
      ),
    ),
  ),
);

void main() {
  _cardTests();
  testWidgets('leading replaces the glyph box', (tester) async {
    await tester.pumpWidget(
      _host(
        NsListRow(
          leading: const Text('1'),
          title: 'Squat',
          subtitle: '3 sets',
          onTap: () {},
        ),
      ),
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.byType(Icon), findsNothing);
  });

  testWidgets('NsListRow shows title, subtitle and trailing, taps, and is at '
      'least 56 tall', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        NsListRow(
          icon: Icons.fitness_center,
          title: 'Bench press',
          subtitle: 'Chest, Barbell',
          trailing: const Icon(Icons.check_circle),
          onTap: () => taps++,
        ),
      ),
    );
    expect(find.text('Bench press'), findsOneWidget);
    expect(find.text('Chest, Barbell'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(
      tester.getSize(find.byType(NsListRow)).height,
      greaterThanOrEqualTo(56),
    );
    await tester.tap(find.text('Bench press'));
    expect(taps, 1);
  });

  testWidgets('NsListRow omits an empty subtitle', (tester) async {
    await tester.pumpWidget(
      _host(
        const NsListRow(icon: Icons.add, title: 'Only title', subtitle: ''),
      ),
    );
    expect(find.byType(Text), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('NsListRow grows with text scale 2 without overflow '
        '(${brightness.name})', (tester) async {
      await tester.pumpWidget(
        _host(
          const NsListRow(
            icon: Icons.fitness_center,
            title: 'Dumbbell incline alternating hammer curl with long name',
            subtitle: 'Biceps, Forearms, Dumbbell, Strength',
            trailing: Icon(Icons.check_circle),
          ),
          brightness: brightness,
          scale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(NsListRow)).height,
        greaterThanOrEqualTo(56),
      );
    });
  }

  testWidgets('NsListRow with onTap is a button and reports selected', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final selected in [true, false]) {
      await tester.pumpWidget(
        _host(
          NsListRow(
            icon: Icons.fitness_center,
            title: 'Bench press',
            subtitle: 'Chest',
            selected: selected,
            onTap: () {},
          ),
        ),
      );
      final data = tester
          .getSemantics(find.byType(NsListRow))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isSelected == Tristate.isTrue, selected);
      expect(data.flagsCollection.isSelected == Tristate.none, isFalse);
    }
    handle.dispose();
  });

  testWidgets('NsListRow without selected has no selected state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        NsListRow(
          icon: Icons.fitness_center,
          title: 'Bench press',
          subtitle: 'Chest',
          onTap: () {},
        ),
      ),
    );
    final data = tester.getSemantics(find.byType(NsListRow)).getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.flagsCollection.isSelected, Tristate.none);
    handle.dispose();
  });

  testWidgets('action tap does not trigger onTap', (tester) async {
    var taps = 0;
    var actions = 0;
    await tester.pumpWidget(
      _host(
        NsListRow(
          icon: Icons.fitness_center,
          title: 'Bench press',
          subtitle: 'Chest',
          action: GestureDetector(
            onTap: () => actions++,
            child: const Icon(Icons.star_border),
          ),
          trailing: const Icon(Icons.check_circle),
          onTap: () => taps++,
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.star_border));
    expect(actions, 1);
    expect(taps, 0);
    await tester.tap(find.text('Bench press'));
    expect(taps, 1);
    expect(actions, 1);
    // The action takes the leading position, before the title.
    expect(
      tester.getCenter(find.byIcon(Icons.star_border)).dx,
      lessThan(tester.getTopLeft(find.text('Bench press')).dx),
    );
  });

  testWidgets('action replaces the glyph box and the title does not move', (
    tester,
  ) async {
    Future<double> titleLeft(Widget? action) async {
      await tester.pumpWidget(
        _host(
          ListView(
            shrinkWrap: true,
            children: [
              NsListRow(
                icon: Icons.fitness_center,
                title: 'Bench press',
                subtitle: 'Chest',
                action: action,
                trailing: const Icon(Icons.check_circle),
                onTap: () {},
              ),
            ],
          ),
        ),
      );
      return tester.getTopLeft(find.text('Bench press')).dx;
    }

    final plain = await titleLeft(null);
    final withAction = await titleLeft(const Icon(Icons.star_border));
    expect(withAction, plain);
    expect(find.byIcon(Icons.fitness_center), findsNothing);
    expect(
      tester.getSize(find.byType(NsListRow)).height,
      56,
      reason: 'the 48 dp action fits the 56 dp row',
    );
  });

  testWidgets('action has a 48 dp target', (tester) async {
    await tester.pumpWidget(
      _host(
        NsListRow(
          icon: Icons.fitness_center,
          title: 'Bench press',
          subtitle: 'Chest',
          action: const Icon(Icons.star_border, size: 18),
          onTap: () {},
        ),
      ),
    );
    final size = tester.getSize(find.byKey(NsListRow.actionSlotKey));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  testWidgets('row without action is unchanged', (tester) async {
    await tester.pumpWidget(
      _host(
        ListView(
          shrinkWrap: true,
          children: [
            NsListRow(
              icon: Icons.fitness_center,
              title: 'Bench press',
              subtitle: 'Chest',
              onTap: () {},
            ),
          ],
        ),
      ),
    );
    expect(find.byKey(NsListRow.actionSlotKey), findsNothing);
    expect(tester.getSize(find.byType(NsListRow)).height, 56);
    expect(tester.getTopLeft(find.byIcon(Icons.fitness_center)).dx, 16);
  });

  for (final withAction in [false, true]) {
    testWidgets('main tap area spans the full row height '
        '(action: $withAction)', (tester) async {
      await tester.pumpWidget(
        _host(
          ListView(
            shrinkWrap: true,
            children: [
              NsListRow(
                icon: Icons.fitness_center,
                title: 'Bench press',
                subtitle: 'Chest',
                action: withAction ? const Icon(Icons.star_border) : null,
                onTap: () {},
              ),
            ],
          ),
        ),
      );
      final row = tester.getSize(find.byType(NsListRow)).height;
      expect(row, 56);
      final ink = find.descendant(
        of: find.byType(NsListRow),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(ink.first).height, row);
    });
  }

  testWidgets('tapping trailing on a row with an action calls onTap', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        NsListRow(
          icon: Icons.fitness_center,
          title: 'Bench press',
          subtitle: 'Chest',
          action: const Icon(Icons.star_border),
          trailing: const Icon(Icons.check_circle),
          onTap: () => taps++,
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.check_circle));
    expect(taps, 1);
  });

  testWidgets('row with an action keeps button and selected; the action is '
      'its own node', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        NsListRow(
          icon: Icons.fitness_center,
          title: 'Bench press',
          subtitle: 'Chest',
          selected: true,
          action: Semantics(
            button: true,
            label: 'Add to favourites',
            child: const Icon(Icons.star_border),
          ),
          onTap: () {},
        ),
      ),
    );
    final data = tester.getSemantics(find.byType(NsListRow)).getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.flagsCollection.isSelected == Tristate.isTrue, isTrue);
    expect(data.label, isNot(contains('Add to favourites')));
    expect(find.bySemanticsLabel('Add to favourites'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Add to favourites')).id,
      isNot(tester.getSemantics(find.byType(NsListRow)).id),
    );
    handle.dispose();
  });
}

void _cardTests() {
  testWidgets('NsListCard action is its own semantics node', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        NsListCard(
          icon: Icons.fitness_center,
          title: 'Bench press',
          subtitle: 'Chest',
          action: Semantics(
            button: true,
            label: 'Add to favourites',
            child: const Icon(Icons.star_border),
          ),
          onTap: () {},
        ),
      ),
    );
    final card = tester.getSemantics(find.byType(NsListCard));
    expect(card.getSemanticsData().label, isNot(contains('Add to favourites')));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Add to favourites')).id,
      isNot(card.id),
    );
    handle.dispose();
  });

  testWidgets('NsListCard action replaces the glyph and the title stays put', (
    tester,
  ) async {
    var taps = 0;
    var actions = 0;
    Future<double> titleLeft(Widget? action) async {
      await tester.pumpWidget(
        _host(
          NsListCard(
            icon: Icons.fitness_center,
            title: 'Bench press',
            subtitle: 'Chest',
            action: action,
            onTap: () => taps++,
          ),
        ),
      );
      return tester.getTopLeft(find.text('Bench press')).dx;
    }

    final plain = await titleLeft(null);
    final withAction = await titleLeft(
      GestureDetector(
        onTap: () => actions++,
        child: const Icon(Icons.star_border),
      ),
    );
    expect(withAction, plain);
    expect(find.byIcon(Icons.fitness_center), findsNothing);
    await tester.tap(find.byIcon(Icons.star_border));
    expect(actions, 1);
    expect(taps, 0);
    await tester.tap(find.text('Bench press'));
    expect(taps, 1);
  });
}
