import 'dart:io';

import 'package:beyondrep/app/beyondrep_app.dart';
import 'package:beyondrep/app/floating_nav_bar.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/detail/heart_detail_page.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/health/health_page.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/catalog/application/catalog_providers.dart';
import 'package:beyondrep/features/catalog/data/catalog_repository.dart';
import 'package:beyondrep/features/train/exercise_catalog_page.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../catalog/catalog_fixtures.dart';
import '../support/fake_health_overview.dart';
import '../support/fake_health_reader.dart';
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
    tester.view.physicalSize = const Size(390, 600);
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
    // The last text of the page sits above the nav, close to it: a page that
    // pads for the nav twice leaves a dead band.
    var lowest = 0.0;
    find
        .descendant(of: find.byType(HealthPage), matching: find.byType(Text))
        .evaluate()
        .forEach((element) {
          final box = element.renderObject! as RenderBox;
          final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
          if (bottom > lowest) lowest = bottom;
        });
    expect(lowest, lessThanOrEqualTo(navTop));
    expect(navTop - lowest, lessThan(60));
  });

  testWidgets(
    'the last line on a Health detail page sits above the floating nav',
    (tester) async {
      tester.view.physicalSize = const Size(390, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeHealthOverview(FakeHealthOverviewController(overview())),
            healthReaderProvider.overrideWithValue(FakeHealthReader()),
            healthOwnerIdProvider.overrideWithValue('synthetic-owner'),
            healthClockProvider.overrideWithValue(() => overviewReadAt),
            localNowProvider.overrideWithValue(overviewReadAt),
          ],
          child: MaterialApp(
            theme: BeyondRepTheme.build(Brightness.light),
            home: const AdaptiveShell(
              location: '/today',
              child: HeartDetailPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -5000));
      await tester.pumpAndSettle();

      final navTop = tester.getTopLeft(find.byType(FloatingNavBar)).dy;
      var lowest = 0.0;
      find
          .descendant(
            of: find.byType(HeartDetailPage),
            matching: find.byType(Text),
          )
          .evaluate()
          .forEach((element) {
            final box = element.renderObject! as RenderBox;
            final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
            if (bottom > lowest) lowest = bottom;
          });
      expect(lowest, lessThanOrEqualTo(navTop));
      expect(navTop - lowest, lessThan(60));
    },
  );

  testWidgets('the library add button sits above the floating nav', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('beyondrep-nav-');
    final store = Store(getObjectBoxModel(), directory: directory.path);
    addTearDown(() {
      store.close();
      directory.deleteSync(recursive: true);
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          catalogRepositoryProvider.overrideWithValue(
            StubCatalogRepository(
              CatalogState(
                snapshot: catalogSnapshotOf([
                  catalogExercise('builtin.v1.row', 'Barbell row'),
                ]),
                status: CatalogStatus.ready,
              ),
              directory,
            ),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const AdaptiveShell(
            location: '/train/exercises',
            child: ExerciseCatalogPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final navTop = tester.getTopLeft(find.byType(FloatingNavBar)).dy;
    final fab = find.byType(FloatingActionButton);
    expect(tester.getRect(fab).bottom, lessThanOrEqualTo(navTop));
    expect(navTop - tester.getRect(fab).bottom, lessThan(60));

    final position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    // A lazy list learns its length as it scrolls: jump until it settles.
    for (var i = 0; i < 10; i++) {
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
    }
    final fabTop = tester.getRect(fab).top;
    var lowest = 0.0;
    find
        .descendant(
          of: find.byType(ExerciseCatalogPage),
          matching: find.byType(NsListCard),
        )
        .evaluate()
        .forEach((element) {
          final box = element.renderObject! as RenderBox;
          final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
          if (bottom > lowest) lowest = bottom;
        });
    expect(lowest, greaterThan(0));
    expect(lowest, lessThanOrEqualTo(fabTop));
  });
}
