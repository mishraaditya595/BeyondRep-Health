import 'package:beyondrep/core/design/dot_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'sizes to its dots and asks colourAt once per cell, no semantics',
    (tester) async {
      final handle = tester.ensureSemantics();
      final seen = <(int, int)>{};
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: NsDotGrid(
              columns: 4,
              rows: 3,
              dot: 3,
              gap: 2,
              colorAt: (c, r) {
                seen.add((c, r));
                return Colors.red;
              },
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(NsDotGrid)),
        const Size(4 * 3 + 3 * 2, 3 * 3 + 2 * 2),
      );
      expect(seen.length, 12);
      expect(find.byType(ExcludeSemantics), findsWidgets);
      handle.dispose();
    },
  );
}
