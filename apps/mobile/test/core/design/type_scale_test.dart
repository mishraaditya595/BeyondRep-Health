import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/page_header.dart';

void main() {
  for (final brightness in Brightness.values) {
    test('body and secondary text meet the minimum sizes in $brightness', () {
      final t = BeyondRepTheme.build(brightness).textTheme;
      expect(t.bodyMedium!.fontSize, 15);
      expect(t.bodySmall!.fontSize, 13);
      expect(t.labelSmall!.fontSize, 12);
      expect(t.labelMedium!.fontSize, 13);
    });

    testWidgets('text buttons are neutral in $brightness', (tester) async {
      final theme = BeyondRepTheme.build(brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: TextButton(onPressed: () {}, child: const Text('x')),
          ),
        ),
      );
      final style = TextButtonTheme.of(tester.element(find.byType(TextButton)))
          .style!;
      expect(style.foregroundColor!.resolve({}), theme.colorScheme.onSurface);
    });

    testWidgets('NsTag uses 12 in $brightness', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: BeyondRepTheme.build(brightness),
          home: const Scaffold(body: NsTag('Next')),
        ),
      );
      expect(tester.widget<Text>(find.text('Next')).style!.fontSize, 12);
    });
  }
}
