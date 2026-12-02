import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a long trailing is capped and the title keeps its room at 2x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const Scaffold(
          body: NsListCard(
            icon: Icons.watch_outlined,
            title: 'Workout on your Apple Watch',
            subtitle: 'Synthetic push day',
            trailing: NsTag('A very long trailing tag that must wrap'),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final trailing = tester.getSize(find.byType(NsTag));
    expect(trailing.width, lessThanOrEqualTo(320 * 0.3 + 0.5));
    expect(
      tester.getSize(find.text('Workout on your Apple Watch')).width,
      greaterThan(trailing.width),
    );
  });
}
