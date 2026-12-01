import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? result;
  var resolved = false;

  Future<void> open(WidgetTester tester, List<NsAction<String>> actions) async {
    result = null;
    resolved = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showNsActionSheet<String>(
                  context,
                  title: 'Options',
                  actions: actions,
                );
                resolved = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('showNsActionSheet returns the tapped value', (tester) async {
    await open(tester, const [
      NsAction(value: 'rest', label: 'Rest time'),
      NsAction(value: 'remove', label: 'Remove', destructive: true),
    ]);
    await tester.tap(find.text('Rest time'));
    await tester.pumpAndSettle();
    expect(result, 'rest');
  });

  testWidgets('dismissing returns null', (tester) async {
    await open(tester, const [NsAction(value: 'rest', label: 'Rest time')]);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(resolved, isTrue);
    expect(result, isNull);
  });

  testWidgets('a disabled action does nothing', (tester) async {
    await open(tester, const [
      NsAction(value: 'rest', label: 'Rest time', enabled: false),
    ]);
    await tester.tap(find.text('Rest time'));
    await tester.pumpAndSettle();
    expect(find.text('Rest time'), findsOneWidget);
    expect(resolved, isFalse);
  });

  testWidgets('a destructive action uses the error colour', (tester) async {
    await open(tester, const [
      NsAction(value: 'remove', label: 'Remove', destructive: true),
      NsAction(value: 'other', label: 'Other'),
    ]);
    final scheme = BeyondRepTheme.build(Brightness.light).colorScheme;
    final remove = tester.widget<Text>(find.text('Remove'));
    final other = tester.widget<Text>(find.text('Other'));
    expect(remove.style?.color, scheme.error);
    expect(other.style?.color, isNot(scheme.error));
  });

  testWidgets('NsMoreButton has its tooltip and a 48 dp target', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Scaffold(
          body: Center(
            child: NsMoreButton(
              tooltip: 'Workout options',
              onPressed: () => taps++,
            ),
          ),
        ),
      ),
    );
    expect(find.byTooltip('Workout options'), findsOneWidget);
    final size = tester.getSize(find.byType(IconButton));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    await tester.tap(find.byTooltip('Workout options'));
    expect(taps, 1);
  });

  testWidgets('sheet title is the plain titleMedium', (tester) async {
    await open(tester, const [NsAction(value: 'rest', label: 'Rest time')]);
    final style = tester.widget<Text>(find.text('Options')).style;
    expect(style?.fontSize, 17);
    expect(style?.fontWeight, FontWeight.w700);
  });
}
