import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/start_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget card, {
  double textScale = 1,
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: BeyondRepTheme.build(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: card)),
    ),
  );
}

void main() {
  testWidgets('primary uses a FilledButton, secondary an OutlinedButton', (
    tester,
  ) async {
    await _pump(
      tester,
      Column(
        children: [
          NsStartCard(
            title: 'Legs',
            primary: true,
            startLabel: 'Start',
            onStart: () {},
          ),
          NsStartCard(
            title: 'Pull',
            primary: false,
            startLabel: 'Start',
            onStart: () {},
          ),
        ],
      ),
    );
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsOneWidget);
  });

  testWidgets('preview is capped at two lines', (tester) async {
    await _pump(
      tester,
      NsStartCard(
        title: 'Legs',
        preview: List.filled(40, 'Back squat').join(', '),
        primary: false,
        startLabel: 'Start',
        onStart: () {},
      ),
    );
    final text = tester.widget<Text>(find.textContaining('Back squat'));
    expect(text.maxLines, 2);
    expect(text.overflow, TextOverflow.ellipsis);
  });

  testWidgets('more shows the actions and reports the chosen value', (
    tester,
  ) async {
    String? chosen;
    await _pump(
      tester,
      NsStartCard(
        title: 'Legs',
        primary: false,
        startLabel: 'Start',
        onStart: () {},
        moreActions: const [
          NsAction(value: 'edit', label: 'Edit'),
          NsAction(value: 'remove', label: 'Remove from program'),
        ],
        onMore: (v) => chosen = v,
      ),
    );
    await tester.tap(find.byType(NsMoreButton));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    await tester.tap(find.text('Remove from program'));
    await tester.pumpAndSettle();
    expect(chosen, 'remove');
  });

  testWidgets('no more button without actions', (tester) async {
    await _pump(
      tester,
      NsStartCard(
        title: 'Legs',
        primary: false,
        startLabel: 'Start',
        onStart: () {},
      ),
    );
    expect(find.byType(NsMoreButton), findsNothing);
  });

  testWidgets('at 2x text on 360 dp the Start button is visible and 48 dp', (
    tester,
  ) async {
    await _pump(
      tester,
      NsStartCard(
        title: 'A very long workout name that must wrap on a small phone',
        preview: List.filled(20, 'Romanian deadlift').join(', '),
        tag: 'Next',
        primary: true,
        startLabel: 'Start',
        onStart: () {},
        moreActions: const [NsAction(value: 'edit', label: 'Edit')],
        onMore: (_) {},
      ),
      textScale: 2,
      width: 360,
    );
    expect(tester.takeException(), isNull);
    final rect = tester.getRect(find.byType(FilledButton));
    expect(rect.height, greaterThanOrEqualTo(48));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(360));
    expect(rect.bottom, lessThanOrEqualTo(900));
  });

  testWidgets("semantics reads 'Next, Legs'", (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      NsStartCard(
        title: 'Legs',
        tag: 'Next',
        primary: true,
        startLabel: 'Start',
        onStart: () {},
        onTap: () {},
      ),
    );
    expect(find.bySemanticsLabel(RegExp('Next, Legs')), findsWidgets);
    semantics.dispose();
  });

  testWidgets('semantics reads tag, title and preview as one button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      NsStartCard(
        title: 'Legs',
        tag: 'Next',
        preview: 'Back squat, Leg press',
        primary: true,
        startLabel: 'Start',
        onStart: () {},
        onTap: () {},
        tapHint: 'Edit',
      ),
    );
    final node = tester.getSemantics(
      find.bySemanticsLabel('Next, Legs. Back squat, Leg press'),
    );
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.hint, 'Edit');
    semantics.dispose();
  });

  testWidgets('no hint by default', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      NsStartCard(
        title: 'Legs',
        primary: false,
        startLabel: 'Start',
        onStart: () {},
        onTap: () {},
      ),
    );
    final node = tester.getSemantics(find.bySemanticsLabel('Legs'));
    expect(node.hint, isEmpty);
    semantics.dispose();
  });

  testWidgets('body tap target is at least 48 dp without a preview', (
    tester,
  ) async {
    await _pump(
      tester,
      NsStartCard(
        title: 'Legs',
        primary: false,
        startLabel: 'Start',
        onStart: () {},
        onTap: () {},
      ),
    );
    final rect = tester.getRect(find.byType(InkWell).first);
    expect(rect.height, greaterThanOrEqualTo(48));
  });

  testWidgets('tapping the body calls onTap', (tester) async {
    var taps = 0;
    await _pump(
      tester,
      NsStartCard(
        title: 'Legs',
        primary: false,
        startLabel: 'Start',
        onStart: () {},
        onTap: () => taps++,
      ),
    );
    await tester.tap(find.text('Legs'));
    expect(taps, 1);
  });
}
