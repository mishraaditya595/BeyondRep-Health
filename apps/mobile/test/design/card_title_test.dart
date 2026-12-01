import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/card_title.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
  theme: BeyondRepTheme.build(Brightness.light),
  home: Scaffold(body: child),
);

void main() {
  testWidgets('NsCardTitle shows chevron only when tappable', (tester) async {
    await tester.pumpWidget(_host(NsCardTitle('Pull day', onTap: () {})));
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(find.byType(NsCardChevron), findsOneWidget);
    expect(find.text('Pull day'), findsOneWidget);

    await tester.pumpWidget(_host(const NsCardTitle('Pull day')));
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(find.byType(NsCardChevron), findsNothing);
  });

  testWidgets('NsCardChevron is one muted circle without semantics', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const Center(child: NsCardChevron())));
    expect(tester.getSize(find.byType(NsCardChevron)), const Size(24, 24));
    final icon = tester.widget<Icon>(find.byIcon(Icons.chevron_right));
    expect(icon.size, 18);
    expect(
      find.descendant(
        of: find.byType(NsCardChevron),
        matching: find.byType(ExcludeSemantics),
      ),
      findsWidgets,
    );
    expect(find.bySemanticsLabel(RegExp('.')), findsNothing);
  });
}
