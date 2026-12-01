import 'package:beyondrep/core/design/action_card.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/dialogs.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) => MaterialApp(
  theme: BeyondRepTheme.build(brightness),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('round primary is 48 dp and announces label + title', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          subtitle: '5 exercises',
          primary: NsActionCardButton('Start', () => taps++),
        ),
      ),
    );
    expect(tester.getSize(find.byType(FilledButton)), const Size(48, 48));
    expect(find.bySemanticsLabel('Start Pull day'), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('body tap calls onTap, not primary', (tester) async {
    var body = 0;
    var primary = 0;
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          onTap: () => body++,
          primary: NsActionCardButton('Start', () => primary++),
        ),
      ),
    );
    await tester.tap(find.text('Pull day'));
    expect(body, 1);
    expect(primary, 0);
    await tester.tap(find.byType(FilledButton));
    expect(body, 1);
    expect(primary, 1);
  });

  for (final brightness in Brightness.values) {
    testWidgets('icon uses metric colour in $brightness', (tester) async {
      await tester.pumpWidget(
        _host(
          const NsActionCard(
            icon: Icons.fitness_center,
            metric: NsMetric.training,
            title: 'Pull day',
          ),
          brightness: brightness,
        ),
      );
      final ctx = tester.element(find.byType(NsActionCard));
      final icon = tester.widget<Icon>(find.byIcon(Icons.fitness_center));
      expect(icon.color, Theme.of(ctx).metricColor(NsMetric.training));
    });
  }

  testWidgets('at 2x text puts a full-width labelled primary under the text', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day with a long name',
          subtitle: 'Back, biceps and rear delts',
          primary: NsActionCardButton('Start', () {}),
        ),
        textScale: 2,
      ),
    );
    expect(find.widgetWithText(FilledButton, 'Start'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Start Pull day with a long name'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    final button = tester.getSize(find.byType(FilledButton));
    final card = tester.getSize(find.byType(Card));
    expect(button.width, greaterThan(card.width - 40));
    expect(button.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('secondary buttons render as outlined buttons in order', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          secondary: [
            NsActionCardButton('Preview', () {}),
            NsActionCardButton('Skip', () {}),
          ],
        ),
      ),
    );
    expect(find.byType(OutlinedButton), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Preview')).dx,
      lessThan(tester.getTopLeft(find.text('Skip')).dx),
    );
  });

  testWidgets('shows tag and subtitle', (tester) async {
    await tester.pumpWidget(
      _host(
        const NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          subtitle: '5 exercises',
          tag: 'Next',
        ),
      ),
    );
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('5 exercises'), findsOneWidget);
  });

  testWidgets('semanticsLabel keeps the primary separately announced', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          semanticsLabel: 'Next, Pull day',
          onTap: () {},
          primary: NsActionCardButton('Start', () {}),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Start Pull day'), findsOneWidget);
    expect(find.bySemanticsLabel('Next, Pull day'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('primary semanticsLabel replaces the label + title default', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.add,
          metric: NsMetric.training,
          title: 'Add a workout to Push',
          primary: NsActionCardButton(
            'Add a workout',
            () {},
            semanticsLabel: 'Add a workout to Push',
          ),
        ),
      ),
    );
    // The title text and the round primary both read this.
    expect(find.bySemanticsLabel('Add a workout to Push'), findsNWidgets(2));
    expect(
      find.bySemanticsLabel('Add a workout Add a workout to Push'),
      findsNothing,
    );
    expect(find.byTooltip('Add a workout to Push'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('outlined primary is a round OutlinedButton', (tester) async {
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          primary: NsActionCardButton('Start', () {}, filled: false),
        ),
      ),
    );
    expect(find.bySubtype<OutlinedButton>(), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(
      tester.getSize(find.bySubtype<OutlinedButton>()),
      const Size(48, 48),
    );

    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          primary: NsActionCardButton('Start', () {}, filled: false),
        ),
        textScale: 1.6,
      ),
    );
    expect(find.bySubtype<OutlinedButton>(), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(
      tester.getSize(find.bySubtype<OutlinedButton>()).width,
      tester.getSize(find.byType(Card)).width - 32,
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'primary and more fit 2x text at 320 dp with a long title, $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _host(
            SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: NsActionCard(
                icon: Icons.fitness_center,
                metric: NsMetric.training,
                tag: 'Next',
                title: 'Synthetic upper body strength and hypertrophy day',
                subtitle: 'Press, row, curl, extension, raise, fly',
                primary: NsActionCardButton('Start', () {}),
                moreActions: const [NsAction(value: 'edit', label: 'Edit')],
                onMore: (_) {},
              ),
            ),
            brightness: brightness,
            textScale: 2,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(NsMoreButton), findsOneWidget);
        expect(find.byType(FilledButton), findsOneWidget);
      },
    );
  }

  testWidgets('more button is visible and long press also opens the sheet', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final chosen = <String>[];
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          moreActions: const [
            NsAction(value: 'edit', label: 'Edit'),
            NsAction(value: 'remove', label: 'Remove from program'),
          ],
          onMore: chosen.add,
        ),
      ),
    );
    final more = find.byType(NsMoreButton);
    expect(more, findsOneWidget);
    expect(tester.getSize(more).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(more).height, greaterThanOrEqualTo(48));
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Remove from program'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(chosen, ['edit']);

    await tester.longPress(find.text('Pull day'));
    await tester.pumpAndSettle();
    expect(find.text('Remove from program'), findsOneWidget);
    await tester.tap(find.text('Remove from program'));
    await tester.pumpAndSettle();
    expect(chosen, ['edit', 'remove']);

    final node = tester.getSemantics(find.text('Pull day'));
    expect(node.label, contains('Pull day'));
    final actions = node.getSemanticsData().customSemanticsActionIds?.map(
      (id) => CustomSemanticsAction.getAction(id)?.label,
    );
    expect(actions, contains('Remove from program'));
    handle.dispose();
  });

  testWidgets('custom actions sit on the labelled node itself', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          semanticsLabel: 'Pull day, 5 exercises',
          tapHint: 'Opens the workout',
          onTap: () {},
          moreActions: const [NsAction(value: 'remove', label: 'Remove')],
          onMore: (_) {},
        ),
      ),
    );
    final node = tester.getSemantics(
      find.bySemanticsLabel('Pull day, 5 exercises'),
    );
    expect(node.hint, 'Opens the workout');
    final actions = node.getSemanticsData().customSemanticsActionIds?.map(
      (id) => CustomSemanticsAction.getAction(id)?.label,
    );
    expect(actions, contains('Remove'));
    handle.dispose();
  });

  testWidgets('tapHint is the body semantics hint', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        NsActionCard(
          icon: Icons.fitness_center,
          metric: NsMetric.training,
          title: 'Pull day',
          semanticsLabel: 'Pull day, 5 exercises',
          tapHint: 'Open workout',
          onTap: () {},
        ),
      ),
    );
    final node = tester.getSemantics(
      find.bySemanticsLabel('Pull day, 5 exercises'),
    );
    expect(node.hint, 'Open workout');
    expect(node.flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  group('NsShortcutCard', () {
    testWidgets('looks and reads as one button', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(
        _host(
          NsShortcutCard(
            icon: Icons.directions_run,
            metric: NsMetric.distance,
            label: 'Start activity',
            onTap: () => taps++,
          ),
        ),
      );
      final theme = Theme.of(tester.element(find.byType(NsShortcutCard)));
      expect(
        tester.widget<Icon>(find.byIcon(Icons.directions_run)).color,
        theme.metricColor(NsMetric.distance),
      );
      expect(tester.widget<Icon>(find.byIcon(Icons.directions_run)).size, 20);
      expect(
        tester.widget<Text>(find.text('Start activity')).style,
        theme.textTheme.titleMedium,
      );
      expect(
        tester.getSize(find.byType(Card)).height,
        greaterThanOrEqualTo(64),
      );
      expect(find.bySemanticsLabel('Start activity'), findsOneWidget);
      await tester.tap(find.text('Start activity'));
      expect(taps, 1);
      handle.dispose();
    });

    testWidgets('does not overflow at 2x text and 160 dp', (tester) async {
      await tester.pumpWidget(
        _host(
          const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 160,
              child: NsShortcutCard(
                icon: Icons.directions_run,
                metric: NsMetric.distance,
                label: 'Start activity',
                onTap: _noop,
              ),
            ),
          ),
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}

void _noop() {}
