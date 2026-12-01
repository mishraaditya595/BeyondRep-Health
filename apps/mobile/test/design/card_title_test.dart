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
    expect(find.text('Pull day'), findsOneWidget);

    await tester.pumpWidget(_host(const NsCardTitle('Pull day')));
    expect(find.byIcon(Icons.chevron_right), findsNothing);
  });

  testWidgets('NsCardTitle shows leading widget', (tester) async {
    await tester.pumpWidget(
      _host(const NsCardTitle('Sleep', leading: Icon(Icons.bedtime))),
    );
    expect(find.byIcon(Icons.bedtime), findsOneWidget);
  });
}
