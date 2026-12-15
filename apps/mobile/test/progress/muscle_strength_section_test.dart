import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/charts/multi_line_chart.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/progress/muscle_strength_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'muscle_strength_test.dart' show lift, today;

const _months = ['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

Widget _app(
  List sessions, {
  Brightness brightness = Brightness.light,
  LoadUnit unit = LoadUnit.kg,
}) => MaterialApp(
  theme: BeyondRepTheme.build(brightness),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: MuscleStrengthSection(
        sessions: [...sessions],
        today: today,
        unit: unit,
        monthLabels: _months,
      ),
    ),
  ),
);

final _two = [
  lift(DateTime.utc(2026, 11, 5), 'bench', 60),
  lift(DateTime.utc(2026, 12, 5), 'bench', 66),
  lift(DateTime.utc(2026, 11, 6), 'row', 40, primary: ['lats']),
  lift(DateTime.utc(2026, 12, 6), 'row', 44, primary: ['lats']),
];

void main() {
  testWidgets('a drop reads as a negative percent', (tester) async {
    await tester.pumpWidget(
      _app([
        lift(DateTime.utc(2026, 11, 5), 'bench', 60),
        lift(DateTime.utc(2026, 12, 5), 'bench', 54),
      ]),
    );
    expect(find.text('60 kg → 54 kg  -10%'), findsOneWidget);
  });

  testWidgets('no data says how to get a trend', (tester) async {
    await tester.pumpWidget(_app([]));
    expect(find.text('Monthly · last 6 months'), findsOneWidget);
    expect(find.textContaining('Not enough strength data yet'), findsOneWidget);
    expect(find.byType(NsMultiLineChart), findsNothing);
  });

  for (final b in Brightness.values) {
    testWidgets('shows lines and exercises in $b', (tester) async {
      await tester.pumpWidget(_app(_two, brightness: b));
      expect(tester.takeException(), isNull);
      expect(find.byType(NsMultiLineChart), findsOneWidget);
      expect(
        tester.widget<NsMultiLineChart>(find.byType(NsMultiLineChart)).series,
        hasLength(2),
      );
      expect(find.text('60 kg → 66 kg  +10%'), findsOneWidget);
      expect(find.text('+10%'), findsNWidgets(2));
    });
  }

  testWidgets('a chip hides and shows its muscle', (tester) async {
    await tester.pumpWidget(_app(_two));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Lats'));
    await tester.pump();
    expect(
      tester.widget<NsMultiLineChart>(find.byType(NsMultiLineChart)).series,
      hasLength(1),
    );
    expect(find.text('40 kg → 44 kg  +10%'), findsNothing);
  });

  testWidgets('the all-muscles sheet lists 17 and dims those without data', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_two));
    await tester.tap(find.text('All 17 muscles'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not enough data'), findsWidgets);
    expect(find.text('Choose up to 4'), findsOneWidget);
  });

  testWidgets('loads follow the unit', (tester) async {
    await tester.pumpWidget(_app(_two, unit: LoadUnit.lb));
    expect(find.textContaining('lb →'), findsWidgets);
    expect(find.textContaining(' kg'), findsNothing);
  });

  testWidgets('a fifth chip replaces the oldest of four', (tester) async {
    final sessions = [
      for (final (i, m) in [
        'chest',
        'lats',
        'quads',
        'glutes',
        'shoulders',
      ].indexed) ...[
        lift(DateTime.utc(2026, 11, 5 + i), 'a$i', 60, primary: [m]),
        lift(DateTime.utc(2026, 12, 5 + i), 'a$i', 66, primary: [m]),
      ],
    ];
    await tester.pumpWidget(_app(sessions));
    NsMultiLineChart chart() =>
        tester.widget<NsMultiLineChart>(find.byType(NsMultiLineChart));
    expect(chart().series, hasLength(4));
    final quads = find.widgetWithText(ChoiceChip, 'Quads');
    await tester.ensureVisible(quads);
    await tester.tap(quads);
    await tester.pump();
    expect(chart().series, hasLength(4));
    expect(tester.widget<ChoiceChip>(quads).selected, isTrue);
  });

  for (final scale in [1.5, 2.0]) {
    testWidgets('large text at 320 dp does not overflow ($scale)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: _app([
            lift(
              DateTime.utc(2026, 11, 5),
              'bench',
              102.5,
              name: 'Incline dumbbell press',
            ),
            lift(
              DateTime.utc(2026, 12, 5),
              'bench',
              112.5,
              name: 'Incline dumbbell press',
            ),
          ]),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
