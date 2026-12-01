import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    group('theme ${brightness.name}', () {
      final theme = BeyondRepTheme.build(brightness);

      test('cards have no border', () {
        final shape = theme.cardTheme.shape! as RoundedRectangleBorder;
        expect(shape.side, BorderSide.none);
        expect(shape.borderRadius, BorderRadius.circular(22));
      });

      test('type roles', () {
        final t = theme.textTheme;
        expect(t.headlineLarge!.fontSize, 34);
        expect(t.headlineLarge!.fontWeight, FontWeight.w800);
        expect(t.titleLarge!.fontSize, 20);
        expect(t.titleLarge!.fontWeight, FontWeight.w800);
        expect(t.titleMedium!.fontSize, 17);
        expect(t.titleMedium!.fontWeight, FontWeight.w700);
        expect(t.bodyMedium!.fontSize, 15);
        expect(t.bodySmall!.fontSize, 13);
        expect(t.labelMedium!.fontSize, 13);
        expect(t.labelSmall!.fontSize, 12);
      });
    });
  }

  testWidgets('PageHeader title uses headlineLarge as is', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const Scaffold(body: PageHeader(title: 'Today')),
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('Today'));
    expect(text.style!.fontSize, 34);
  });
}
