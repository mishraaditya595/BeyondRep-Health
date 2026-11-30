import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/health/widgets/detail_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_health_overview.dart';

void main() {
  testWidgets('a detail screen without health access says Health page', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fakeHealthOverview(FakeHealthOverviewController(null))],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: HealthDetailScaffold(
            title: 'Sleep',
            icon: Icons.bedtime,
            chips: const SizedBox.shrink(),
            builder: (_) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Connect health on the Health page first.'), findsOne);
  });
}
