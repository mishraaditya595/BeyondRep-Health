import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('NsSkeletonCard has no semantics and no animation', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: const Scaffold(body: NsSkeletonCard()),
      ),
    );
    expect(tester.getSize(find.byType(Card)).height, 96);
    expect(
      find.descendant(
        of: find.byType(NsSkeletonCard),
        matching: find.byType(AnimatedBuilder),
      ),
      findsNothing,
    );
    expect(tester.getSemantics(find.byType(NsSkeletonCard)).label, isEmpty);
    expect(find.byType(ExcludeSemantics), findsWidgets);
    handle.dispose();
  });
}
