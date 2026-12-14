# Health insights stage 4: weekly and monthly trends on Progress

**Date:** 2026-12-14 · **Builds on:** [health insights design](../specs/2026-11-24-health-insights-design.md) (stage 3 left "weekly volume vs readiness, weight vs strength trend, insights on Progress") · **Owner ask:** "this has to be done - monthly and weekly trends"

## Goal

Finish the last two joined insights of the health insights design and put them on Progress, with a Weekly and a Monthly view:

1. **Volume and energy:** training volume per week or month next to the average morning energy (the energy score's start of day, formerly readiness) in the same period.
2. **Weight and strength:** average body weight per period next to the change in top working-set loads.
3. **Insights on Progress:** a sentence for each pair when it passes a minimum-data rule, plus the two existing training insights (sleep after training, resting HR after the biggest sessions).

## Decisions (builder's calls, owner may override)

| Question | Call |
| --- | --- |
| Periods | Weekly: the last 8 Sunday-to-Saturday weeks (same week as the Progress tiles). Monthly: the last 6 calendar months. The current period is included and marked as in progress. |
| Volume | `calculateWorkoutHistory(...).loadedVolumeGramReps` of the period's finished sessions on their original local day, with the latest body weight like the Progress tiles; null (a stub bar) when the period has no loaded set, never zero. |
| Morning energy | The day's start score (`readinessOn`) from the 120-day energy history that the energy tuning already reads and holds in memory (`EnergyHistoryCache`, same key, so no second read). Averaged per period over days that have a score; at least 3 scored days for a week and 7 for a month, otherwise no value. Months older than the 120-day read show no energy. |
| Weight | The year of weight samples Progress already reads for bodyweight volume, reduced to one value per day (latest), averaged per period. Shown as neutral change (no better/worse colour), as the design says. |
| Strength | Per exercise (the Strength trend card's key), the best top working-set load in each period, compared with the same exercise in the first period of the view where it was logged. A period's value is the mean percent change over exercises logged in it whose first period is earlier; the earliest period with any loaded set is the 0% baseline; a period with only first-time exercises has no value. Actual logged loads, no estimated 1-rep maximum. |
| Volume vs energy insight | Completed periods only (the current one is partial). At least 4 periods with both values; split at the volume median into bigger and smaller halves (at least 2 each); shown when the two energy averages differ by 5 points or more. No split when the two halves meet at the same volume (a tie). Weekly view only: the 120-day energy read leaves too few scored months for the 6-month view. |
| Weight vs strength insight | First and last periods of the view that hold a weight, and the latest period that holds a strength value past the baseline; shown when both exist. Worded "Since <first weight period>, …" so the span is the real one. A description, not a claim of cause. |
| Health reads | The trends wait for the Health overview and take its held history read. When the overview made none (under 8 logged workouts) or it failed, the trends read once per key and do not repeat that on refresh. Access not allowed and a failed read get different messages. |
| Known differences | Morning energy here is scored without sleep heart rate and with today's training load, so a day can differ by a point or two from the Health tab's own score for that morning. The strength line averages each exercise against its own first period, as its caption says. |
| Health not connected | Volume and strength still show; energy and weight rows say they need Apple Health or Health Connect. |

## Data ownership and privacy

Workout data comes from ObjectBox (read-only). Health values are read fresh, joined with workouts in memory and never written to ObjectBox, the outbox, Supabase, the export, logs or telemetry (ADR-0008, ADR-0009, ADR-0013). The energy history read is the existing once-a-day 120-day read; opening Progress with health connected can now trigger it even below the 8-session tuning gate. No new permission, read type, dependency, migration or wire change.

## Changed files

- `lib/features/progress/domain/training_trends.dart` (new, pure Dart): periods, buckets, both insights. Test: `test/progress/training_trends_test.dart`.
- `lib/features/health/application/energy_history_cache.dart`: the history read moves here as `readEnergyHistory` so the overview and the trends share it. Test: existing overview and cache tests.
- `lib/features/health/application/body_weight.dart`: `bodyWeightSamplesProvider` (the one 365-day read), `bodyWeightGramsProvider` derives from it. Test: `test/health/body_weight_test.dart`.
- `lib/features/health/application/trend_health.dart` (new): morning energy per day and daily weight for the trends, owner-checked, memory only. Test: `test/health/trend_health_test.dart`.
- `lib/features/progress/training_trends_card.dart` (new) and `progress_page.dart`: the Trends card after Strength trend. Test: `test/progress/training_trends_card_test.dart`.
- Docs: this plan, the design's status line, `docs/ROADMAP.md`, `docs/RELEASE.md` device checks.

## Steps (each test-first)

1. Domain: periods (week starts Sunday, month starts, DST-safe UTC dates), volume and session buckets, energy and weight averages with minimum days, strength change, both insights. `flutter test test/progress/training_trends_test.dart`.
2. Share the energy history read; weight samples provider. Existing tests stay green.
3. Trend health provider: energy per day from the cached history; null without an overview for the current owner; account switch drops it. `flutter test test/health/trend_health_test.dart`.
4. Card: Weekly/Monthly tabs, bars and lines from the kit, captions for not connected and too little data, insight lines, the two existing insights, semantics text, light/dark, text scale 2.0. `flutter test test/progress/training_trends_card_test.dart`.
5. `dart format`, `flutter analyze`, full `flutter test`; Opus review; PR.

## Not run here

Device checks (iPhone with Apple Watch, Android with and without the history permission), real Health Connect quota behaviour, tablet two-column by eye.
