import 'package:beyondrep/app/floating_nav_bar.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/contrast.dart';

Widget _app(
  Widget home, {
  bool reduce = false,
  Brightness b = Brightness.dark,
}) => MaterialApp(
  theme: BeyondRepTheme.build(b),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
    child: child!,
  ),
  home: home,
);

void main() {
  for (final b in Brightness.values) {
    for (final reduce in [false, true]) {
      testWidgets('sheets are glass (${b.name}, reduce motion $reduce)', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            Builder(
              builder: (c) => TextButton(
                onPressed: () => showNsSheet<void>(
                  c,
                  builder: (_) => const Center(child: Text('picker body')),
                ),
                child: const Text('open'),
              ),
            ),
            reduce: reduce,
            b: b,
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('picker body'), findsOneWidget);
        expect(find.byType(NsGlass), findsOneWidget);
        expect(
          find.byType(BackdropFilter),
          reduce ? findsNothing : findsOneWidget,
        );
      });
    }
  }

  testWidgets('action sheet keeps its rows and is glass', (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (c) => TextButton(
            onPressed: () => showNsActionSheet<int>(
              c,
              actions: const [NsAction(label: 'Rename', value: 1)],
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    expect(find.byType(NsGlass), findsOneWidget);
  });

  testWidgets('tab bar is glass and drops the blur on reduce motion', (
    tester,
  ) async {
    Widget bar(bool reduce) => _app(
      Scaffold(
        bottomNavigationBar: FloatingNavBar(
          selectedIndex: 0,
          onSelected: (_) {},
          destinations: const [
            NavigationDestination(icon: Icon(Icons.today), label: 'Today'),
            NavigationDestination(icon: Icon(Icons.timer), label: 'Train'),
          ],
        ),
      ),
      reduce: reduce,
    );
    await tester.pumpWidget(bar(false));
    expect(find.byType(NsGlass), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
    await tester.pumpWidget(bar(true));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('Train'), findsOneWidget);
  });

  for (final b in Brightness.values) {
    test(
      'text on the glass tint passes AA over the modal scrim (${b.name})',
      () {
        final theme = BeyondRepTheme.build(b);
        // Worst case: a page of the opposite extreme behind the glass, under
        // the 54% black modal scrim.
        final page = b == Brightness.dark
            ? BeyondRepPalette.darkMuted
            : const Color(0xFFFFFFFF);
        final scrimmed = Color.alphaBlend(const Color(0x8A000000), page);
        final fill = Color.alphaBlend(theme.glassTintColor, scrimmed);
        expect(
          contrast(theme.colorScheme.onSurface, fill),
          greaterThanOrEqualTo(4.5),
        );
        expect(contrast(theme.mutedColor, fill), greaterThanOrEqualTo(4.5));
      },
    );
  }

  testWidgets('sheet handle is a dismiss button for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (c) => TextButton(
            onPressed: () =>
                showNsSheet<void>(c, builder: (_) => const Text('x')),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.button == true &&
            w.properties.label == 'Dismiss',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });
}
