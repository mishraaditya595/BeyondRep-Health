import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/floating_icon_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Brightness brightness, Widget child) => MaterialApp(
  theme: BeyondRepTheme.build(brightness),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('renders the icon', (tester) async {
    await tester.pumpWidget(
      _host(
        Brightness.light,
        NsFloatingIconButton(
          icon: Icons.my_location,
          tooltip: 'Re-centre map',
          onPressed: () {},
        ),
      ),
    );
    expect(find.byIcon(Icons.my_location), findsOneWidget);
  });

  testWidgets('tap calls onPressed', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        Brightness.light,
        NsFloatingIconButton(
          icon: Icons.my_location,
          tooltip: 'Re-centre map',
          onPressed: () => taps++,
        ),
      ),
    );
    await tester.tap(find.byType(NsFloatingIconButton));
    expect(taps, 1);
  });

  testWidgets('is a labelled button', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        Brightness.light,
        NsFloatingIconButton(
          icon: Icons.my_location,
          tooltip: 'Re-centre map',
          onPressed: () {},
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(IconButton)),
      isSemantics(tooltip: 'Re-centre map', isButton: true, hasTapAction: true),
    );
    expect(find.bySemanticsLabel('Re-centre map'), findsNothing);
    handle.dispose();
  });

  testWidgets('is at least 48 dp square', (tester) async {
    await tester.pumpWidget(
      _host(
        Brightness.light,
        NsFloatingIconButton(
          icon: Icons.my_location,
          tooltip: 'Re-centre map',
          onPressed: () {},
        ),
      ),
    );
    final size = tester.getSize(find.byType(NsFloatingIconButton));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  for (final brightness in Brightness.values) {
    testWidgets('uses surface fill and outline border in $brightness', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          brightness,
          NsFloatingIconButton(
            icon: Icons.my_location,
            tooltip: 'Re-centre map',
            onPressed: () {},
          ),
        ),
      );
      final scheme = BeyondRepTheme.build(brightness).colorScheme;
      final material = tester
          .widgetList<Material>(
            find.descendant(
              of: find.byType(NsFloatingIconButton),
              matching: find.byType(Material),
            ),
          )
          .firstWhere((m) => m.color == scheme.surface);
      final shape = material.shape! as RoundedRectangleBorder;
      expect(shape.side.color, scheme.outline);
      expect(shape.borderRadius, BorderRadius.circular(16));
    });
  }
}
