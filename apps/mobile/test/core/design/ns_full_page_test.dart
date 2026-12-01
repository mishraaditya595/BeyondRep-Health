import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';

void main() {
  testWidgets('pushNsFullPage covers the tab shell and returns the popped '
      'value', (tester) async {
    final rootKey = GlobalKey<NavigatorState>();
    String? result;
    late BuildContext innerContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        navigatorKey: rootKey,
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (context) {
              innerContext = context;
              return const Scaffold(body: Text('shell'));
            },
          ),
        ),
      ),
    );

    final future = pushNsFullPage<String>(
      innerContext,
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).pop('x'),
          child: const Text('pick'),
        ),
      ),
    ).then((value) => result = value);
    await tester.pumpAndSettle();

    final pageContext = tester.element(find.text('pick'));
    final route = ModalRoute.of(pageContext)!;
    expect(route.isFirst, isFalse);
    expect((route as MaterialPageRoute<String>).fullscreenDialog, isFalse);
    expect(route.navigator, same(rootKey.currentState));
    expect(
      Navigator.of(pageContext, rootNavigator: true),
      same(rootKey.currentState),
    );

    await tester.tap(find.text('pick'));
    await tester.pumpAndSettle();
    await future;
    expect(result, 'x');
  });
}
