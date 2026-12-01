import 'package:beyondrep/core/clock.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/health/widgets/readiness_card.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/application/health_summary_controller.dart';
import 'package:beyondrep/features/health/data/health_reader.dart';
import 'package:beyondrep/features/health/detail/activity_detail_page.dart';
import 'package:beyondrep/features/health/detail/body_detail_page.dart';
import 'package:beyondrep/features/health/detail/heart_detail_page.dart';
import 'package:beyondrep/features/health/detail/readiness_detail_page.dart';
import 'package:beyondrep/features/health/detail/sleep_detail_page.dart';
import 'package:beyondrep/features/health/health_page.dart';
import 'package:beyondrep/features/health/widgets/detail_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_health_overview.dart';
import '../support/fake_health_reader.dart';
import '../support/fake_health_summary.dart';
import '../support/health_overview_fixtures.dart';

const _gaps = [MetricGap.noData, MetricGap.notAllowed, MetricGap.failed];

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  required Brightness brightness,
  HealthOverview? data,
  FakeHealthOverviewController? controller,
  bool connected = true,
}) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        fakeHealthOverview(
          controller ?? FakeHealthOverviewController(data ?? overview()),
        ),
        healthReaderProvider.overrideWithValue(FakeHealthReader()),
        healthOwnerIdProvider.overrideWithValue('synthetic-owner'),
        healthClockProvider.overrideWithValue(() => overviewReadAt),
        localNowProvider.overrideWithValue(overviewReadAt),
        if (page is HealthPage)
          fakeHealthSummary(
            FakeHealthSummaryController(
              connected
                  ? HealthConnected(
                      readAt: overviewReadAt,
                      platform: HealthPlatformKind.appleHealth,
                    )
                  : null,
            ),
          ),
      ],
      child: MaterialApp(
        theme: BeyondRepTheme.build(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(body: page),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _scrollThrough(WidgetTester tester) async {
  final list = find.byType(Scrollable).first;
  expect(
    tester.widget<Scrollable>(list).axis,
    Axis.vertical,
    reason: 'the dragged Scrollable is the page list',
  );
  for (var i = 0; i < 8; i++) {
    await tester.drag(list, const Offset(0, -500));
    await tester.pump();
  }
}

Future<void> _scrollBack(WidgetTester tester) async {
  final list = find.byType(Scrollable).first;
  for (var i = 0; i < 8; i++) {
    await tester.drag(list, const Offset(0, 500));
    await tester.pump();
  }
}

void main() {
  for (final brightness in Brightness.values) {
    group('2x text at 320x640, ${brightness.name}', () {
      testWidgets('Health with full data', (tester) async {
        await _pump(tester, const HealthPage(), brightness: brightness);
        await _scrollThrough(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Health loading', (tester) async {
        await _pump(
          tester,
          const HealthPage(),
          brightness: brightness,
          controller: FakeHealthOverviewController(null, pending: true),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('Health with every card in a gap', (tester) async {
        await _pump(
          tester,
          const HealthPage(),
          brightness: brightness,
          data: overview(
            sleep: const SectionGap(MetricGap.notAllowed),
            heart: const SectionGap(MetricGap.noData),
            activity: const SectionGap(MetricGap.failed),
            body: const SectionGap(MetricGap.notAllowed),
          ),
        );
        await _scrollThrough(tester);
        expect(tester.takeException(), isNull);
      });

      // Every detail page has range chips; the anchor is a panel title that
      // only shows once the page has left loading.
      final pages = <String, (Widget, Finder)>{
        'Energy': (const ReadinessDetailPage(), find.byType(ReadinessCard)),
        'Sleep': (const SleepDetailPage(), find.text('Time asleep')),
        'Heart': (const HeartDetailPage(), find.text('Resting heart rate')),
        'Activity': (const ActivityDetailPage(), find.text('Steps')),
        'Body': (const BodyDetailPage(), find.text('Weight')),
      };
      for (final MapEntry(:key, value: (page, anchor)) in pages.entries) {
        testWidgets('$key detail, 7 days then 30 days', (tester) async {
          await _pump(tester, page, brightness: brightness);
          expect(find.byType(DetailLoading), findsNothing);
          expect(anchor, findsWidgets);
          await _scrollThrough(tester);
          expect(tester.takeException(), isNull);
          for (final chip in const ['7 days', '30 days']) {
            await _scrollBack(tester);
            expect(find.text(chip), findsOneWidget);
            await tester.ensureVisible(find.text(chip));
            await tester.tap(find.text(chip));
            await tester.pump(const Duration(milliseconds: 400));
            await _scrollThrough(tester);
            expect(tester.takeException(), isNull);
          }
        });
      }

      testWidgets('detail pages with every metric in a gap', (tester) async {
        for (final page in const <Widget>[
          ReadinessDetailPage(),
          SleepDetailPage(),
          HeartDetailPage(),
          ActivityDetailPage(),
          BodyDetailPage(),
        ]) {
          await _pump(
            tester,
            page,
            brightness: brightness,
            data: overview(
              sleep: SectionGap(_gaps[0]),
              heart: SectionGap(_gaps[1]),
              activity: SectionGap(_gaps[2]),
              body: SectionGap(_gaps[1]),
            ),
          );
          await _scrollThrough(tester);
          expect(tester.takeException(), isNull, reason: '${page.runtimeType}');
        }
      });
    });
  }
}
