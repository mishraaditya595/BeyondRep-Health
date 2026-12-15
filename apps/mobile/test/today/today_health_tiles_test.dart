import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/health/application/health_overview.dart';
import 'package:beyondrep/features/health/domain/trend.dart';
import 'package:beyondrep/core/design/charts/sleep_stages.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/features/health/domain/sleep_nights.dart';
import 'package:beyondrep/features/health/widgets/today_health_tiles.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/health_overview_fixtures.dart';

HeartOverview _heart({required double today, required int days}) =>
    HeartOverview(
      restingHr: (day: DateTime(2026, 11, 24), value: today),
      restingHrDaily: daily(days, (i) => i == days - 1 ? today : 60.0),
      hrv: null,
      hrvDaily: const [],
      vo2Max: null,
      vo2MaxDaily: const [],
      restingHrVsMonth: null,
      hrvVsNormal: null,
      hrvIsSdnn: true,
    );

void main() {
  test('sleepTile caption is Ended 7:59 AM', () {
    final base = night();
    final late = SleepNight(
      date: base.date,
      start: base.start,
      end: DateTime(2026, 11, 24, 7, 59),
      source: base.source,
      segments: base.segments,
      asleep: base.asleep,
      deep: base.deep,
      light: base.light,
      rem: base.rem,
      awake: base.awake,
      inBed: null,
    );
    final tile = sleepTile(
      overview(sleep: SectionData(sleepOverview(late))),
      use24h: false,
    );
    expect(tile.label, 'Sleep');
    expect(tile.value, '6h 12m');
    expect(tile.caption, 'Ended 7:59 AM');
  });

  test('stepsTile caption is As of the read time', () {
    final tile = stepsTile(overview(), use24h: false);
    expect(tile.value, '8,214');
    expect(tile.caption, 'As of 7:42 AM');
  });

  test('stepsTile caption uses a 24-hour read time on a 24-hour phone', () {
    final tile = stepsTile(overview(), use24h: true);
    expect(tile.caption, 'As of 07:42');
  });

  test('restingHrTile says 2 below usual', () {
    final tile = restingHrTile(
      overview(heart: SectionData(_heart(today: 58, days: 30))),
    );
    expect(tile.value, '58');
    expect(tile.unit, 'bpm');
    expect(tile.when, 'Today');
    expect(tile.caption, '2 below usual');
  });

  test('a resting HR from an earlier day has no usual caption', () {
    final heart = HeartOverview(
      restingHr: (day: DateTime(2026, 11, 22), value: 58),
      restingHrDaily: daily(30, (i) => 60.0),
      hrv: null,
      hrvDaily: const [],
      vo2Max: null,
      vo2MaxDaily: const [],
      restingHrVsMonth: null,
      hrvVsNormal: null,
      hrvIsSdnn: true,
    );
    final tile = restingHrTile(overview(heart: SectionData(heart)));
    expect(tile.caption, '');
  });

  test('a difference under 1 bpm reads about usual before rounding', () {
    final tile = restingHrTile(
      overview(heart: SectionData(_heart(today: 60.6, days: 30))),
    );
    expect(tile.caption, 'about usual');
  });

  test('restingHrTile says above and about usual', () {
    expect(
      restingHrTile(overview(heart: SectionData(_heart(today: 63, days: 30))))
          .caption,
      '3 above usual',
    );
    expect(
      restingHrTile(overview(heart: SectionData(_heart(today: 60.4, days: 30))))
          .caption,
      'about usual',
    );
  });

  test('restingHrTile omits usual under 14 days', () {
    final tile = restingHrTile(
      overview(heart: SectionData(_heart(today: 58, days: 13))),
    );
    expect(tile.when, 'Today');
    expect(tile.caption, '');
  });

  test('gap tiles keep Allow more data, Not allowed and Try again', () {
    String caption(MetricGap gap) =>
        stepsTile(overview(activity: SectionGap(gap)), use24h: false).caption;
    expect(caption(MetricGap.needsAccess), 'Allow more data');
    expect(caption(MetricGap.notAllowed), 'Not allowed · Manage');
    expect(caption(MetricGap.failed), "Couldn't read · Try again");
    expect(caption(MetricGap.unsupported), 'Not available on this device');
    expect(caption(MetricGap.noData), 'No steps yet today');
    expect(
      sleepTile(
        overview(sleep: const SectionGap(MetricGap.noData)),
        use24h: false,
      ).caption,
      'No sleep recorded last night',
    );
    expect(
      restingHrTile(overview(heart: const SectionGap(MetricGap.noData)))
          .caption,
      'None in the last 30 days',
    );
  });

  test('missing steps never shows 0', () {
    final tile = stepsTile(
      overview(
        activity: SectionData(
          ActivityOverview(
            stepsToday: null,
            stepsDaily: const [],
            activeEnergyToday: null,
            activeEnergyDaily: const [],
            stepsWeekAverage: null,
          ),
        ),
      ),
      use24h: false,
    );
    expect(tile.value, isNull);
    expect(tile.caption, 'No steps yet today');
  });

  test('tiles carry their metric and a when line', () {
    final o = overview();
    final sleep = sleepTile(o, use24h: false);
    final steps = stepsTile(o, use24h: false);
    final hr = restingHrTile(o);
    final weight = weightTile(o);
    expect(sleep.metric, NsMetric.sleep);
    expect(steps.metric, NsMetric.activity);
    expect(hr.metric, NsMetric.heart);
    expect(weight.metric, NsMetric.body);
    expect(sleep.when, 'Last night');
    expect(steps.when, 'Today');
    expect(hr.when, 'Today');
  });

  test('a resting HR from an earlier day says that day in when', () {
    final heart = HeartOverview(
      restingHr: (day: DateTime(2026, 11, 22), value: 58),
      restingHrDaily: daily(30, (i) => 60.0),
      hrv: null,
      hrvDaily: const [],
      vo2Max: null,
      vo2MaxDaily: const [],
      restingHrVsMonth: null,
      hrvVsNormal: null,
      hrvIsSdnn: true,
    );
    final tile = restingHrTile(overview(heart: SectionData(heart)));
    expect(tile.when, '22 Nov');
    expect(tile.caption, '');
  });

  test('weightTile shows kg, the day, the 30-day change and no picture', () {
    final tile = weightTile(overview());
    expect(tile.label, 'Weight');
    expect(tile.value, '78.4');
    expect(tile.unit, 'kg');
    expect(tile.when, 'Today');
    expect(tile.caption, 'Down 0.9 kg in 30 days');
    expect(tile.route, '/health/body');
    expect(tile.picture, isNull);
  });

  test('weightTile shows pounds when the setting is pounds', () {
    final tile = weightTile(overview(), unit: LoadUnit.lb);
    expect(tile.value, '172.8');
    expect(tile.unit, 'lb');
    expect(tile.caption, 'Down 2.0 lb in 30 days');
  });

  test('weightTile names an increase in words', () {
    final up = BodyOverview(
      weight: fullBody.weight,
      weightDaily: fullBody.weightDaily,
      bodyFat: null,
      weightVsMonth: const TrendResult(
        direction: TrendDirection.up,
        tone: TrendTone.neutral,
        delta: 0.9,
      ),
    );
    expect(
      weightTile(overview(body: SectionData(up))).caption,
      'Up 0.9 kg in 30 days',
    );
  });

  test('weightTile from an earlier day names the date', () {
    final body = BodyOverview(
      weight: (day: DateTime(2026, 11, 20), value: 78.0),
      weightDaily: [(day: DateTime(2026, 11, 20), value: 78.0)],
      bodyFat: null,
      weightVsMonth: null,
    );
    final tile = weightTile(overview(body: SectionData(body)));
    expect(tile.when, '20 Nov');
    expect(tile.caption, 'No change data yet');
  });

  test('weightTile with no weight is a gap in words', () {
    final tile = weightTile(overview(body: const SectionGap(MetricGap.noData)));
    expect(tile.value, isNull);
    expect(tile.caption, 'No weight in 30 days');
    expect(tile.gap, MetricGap.noData);
    expect(tile.route, isNull);
    expect(tile.picture, isNull);
    final empty = weightTile(
      overview(
        body: SectionData(
          const BodyOverview(
            weight: null,
            weightDaily: [],
            bodyFat: null,
            weightVsMonth: null,
          ),
        ),
      ),
    );
    expect(empty.value, isNull);
    expect(empty.caption, 'No weight in 30 days');
  });

  test('stepsTile picture is 7 bars, oldest first, today last', () {
    final tile = stepsTile(overview(), use24h: false);
    final picture = tile.picture! as TodayBars;
    expect(picture.values, hasLength(7));
    expect(picture.values.last, 8214);
    expect(picture.values.take(6), [9900, 10200, 9000, 9300, 9600, 9900]);
  });

  test('stepsTile picture has null for a day without steps', () {
    final tile = stepsTile(
      overview(
        activity: SectionData(
          ActivityOverview(
            stepsToday: 5000,
            stepsDaily: [
              for (final d in [20, 21, 23, 24])
                (day: DateTime(2026, 11, d), value: 7000.0),
            ],
            activeEnergyToday: null,
            activeEnergyDaily: const [],
            stepsWeekAverage: null,
          ),
        ),
      ),
      use24h: false,
    );
    final values = (tile.picture! as TodayBars).values;
    // 18..23 Nov, then today.
    expect(values, [null, null, 7000, 7000, null, 7000, 5000]);
  });

  test('restingHrTile picture is 30 daily slots', () {
    final tile = restingHrTile(overview());
    final picture = tile.picture! as TodayLine;
    expect(picture.values, hasLength(30));
  });

  test('sleepTile picture holds the night stage totals', () {
    final tile = sleepTile(overview(), use24h: false);
    final picture = tile.picture! as TodaySleepStages;
    expect(picture.totals, {
      NsStage.deep: const Duration(minutes: 63),
      NsStage.core: const Duration(minutes: 216),
      NsStage.rem: const Duration(minutes: 93),
      NsStage.awake: const Duration(minutes: 22),
    });
  });

  test('every gap tile has no value and no picture', () {
    final o = overview(
      sleep: const SectionGap(MetricGap.noData),
      activity: const SectionGap(MetricGap.failed),
      heart: const SectionGap(MetricGap.notAllowed),
      body: const SectionGap(MetricGap.needsAccess),
    );
    for (final t in [
      sleepTile(o, use24h: false),
      stepsTile(o, use24h: false),
      restingHrTile(o),
      weightTile(o),
    ]) {
      expect(t.value, isNull);
      expect(t.picture, isNull);
      expect(t.when, isNull);
    }
  });
}
