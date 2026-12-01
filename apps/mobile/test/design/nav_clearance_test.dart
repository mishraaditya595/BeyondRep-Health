import 'dart:io';

import 'package:beyondrep/app/beyondrep_app.dart';
import 'package:beyondrep/app/floating_nav_bar.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/health/health_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_health_overview.dart';
import '../support/fake_health_summary.dart';
import '../support/health_overview_fixtures.dart';

const _pages = [
  'today/today_page.dart',
  'progress/progress_page.dart',
  'progress/workout_history_detail_page.dart',
  'progress/outside_workout_detail_page.dart',
  'health/health_page.dart',
  'health/widgets/detail_layout.dart',
  'health/detail/health_terms_page.dart',
  'account/account_sync_page.dart',
  'train/exercise_detail_page.dart',
  'sync/workout_conflict_review_page.dart',
  'train/exercise_catalog_page.dart',
];

void main() {
  for (final page in _pages) {
    test('$page pads its bottom past the floating nav', () {
      final source = File('lib/features/$page').readAsStringSync();
      expect(source, contains('navClearedBottomPadding('));
    });
  }

  testWidgets('the last line on Health sits above the floating nav', (
    tester,
  ) async {
    final now = DateTime(2026, 11, 24, 18, 20);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fakeHealthSummary(
            FakeHealthSummaryController(
              HealthConnected(
                readAt: now,
                platform: HealthPlatformKind.appleHealth,
              ),
            ),
          ),
          fakeHealthOverview(FakeHealthOverviewController(overview())),
          healthClockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const AdaptiveShell(location: '/today', child: HealthPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -5000));
    await tester.pumpAndSettle();

    final navTop = tester.getTopLeft(find.byType(FloatingNavBar)).dy;
    // At the end of the scroll the lowest box is the last content on the page.
    var lowest = 0.0;
    find
        .descendant(
          of: find.byType(SliverList).first,
          matching: find.byWidgetPredicate((_) => true),
        )
        .evaluate()
        .forEach((element) {
          final box = element.renderObject;
          if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return;
          final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
          if (bottom > lowest) lowest = bottom;
        });
    expect(lowest, lessThanOrEqualTo(navTop));
  });
}
