# Exercise history and records page (design)

Date 2026-12-10. Requested by Adi. Status: Adi asked 2026-12-10 to drop the How to tab and keep Summary and History; built on that.

## Why
In Hevy, tapping an exercise during a workout or in a past workout shows its past sets, a progress chart and personal records. Adi wants the same in BeyondRep, in BeyondRep's own copper look.

## What exists today
- `ExerciseDetailPage` (`/train/exercises/:id`, `features/train/exercise_detail_page.dart`): muscles, body map, equipment, technique cues. Reached only from the exercise library and template rows. No history.
- Every completed session is already in memory through `completedWorkoutHistoryProvider` (the Previous column uses it). Sets keep `kind` (warm-up or working), `loadGrams`, `inputUnit`, `reps` or `durationSeconds`, and `drops`.
- Chart kit: `core/design/charts/line_chart.dart`. Route `/progress/workouts/:id` opens a past workout.
- The catalogue has **no exercise photos or animations**, so the Hevy image is replaced by the existing body map.

## Goals
- One exercise page with two tabs: **Summary** and **History**.
- Reachable by tapping the exercise name in an active workout and in a past workout, and still from the library.
- All numbers computed on the phone from existing data.

## Non-goals
- No exercise images/videos, share button, "..." menu, or in-workout "new record" badges. Watches unchanged.
- No new storage, sync, permission or telemetry.

## Design
**Summary tab**
```
 <  Lat Pulldown (Cable)            *       (star = favourite)
 [ Summary ]  History
 Primary: Lats   Secondary: Upper back, Biceps
 [ body map front / back ]
 50 kg  Nov 30                 [ Last 3 months v ]
 [ line chart, one point per session ]
 ( Heaviest weight )( One rep max )( Best set volume )
 Personal records                      (?)
  Heaviest weight        50 kg
  Best est. 1RM          61.7 kg
  Best set volume        45 kg x 12
  Best session volume    1,390 kg
 Set records            (best weight per rep count)
  Reps   Best
   6     50 kg
   7     50 kg
```
**History tab**: newest first, one card per past session that has a completed set of this exercise: workout name, date and time, then rows `Set | Weight & reps`. Warm-ups are labelled "Warm-up". Drops show under their set like the existing history. Tapping a card opens `/progress/workouts/:id`. Empty: "No sets logged yet."

**No How to tab** (Adi's call). The existing technique cues stay at the bottom of Summary under a "Technique" heading (my call: removing them would lose content the page has today). Custom exercises: "Custom exercise. Edit it to choose its muscles."

**Entry points**: the exercise title in the active workout card and in the finished-workout detail card becomes tappable (opens the page on top, back returns to the workout). Nothing changes while logging a set.

## Rules (my calls, change any)
- **Which sets count:** completed working sets only. Warm-ups are shown in History but excluded from every record and the chart. Unfinished, skipped and discarded sessions are excluded.
- **Which exercise:** all sessions that used the same exercise definition (same rule as the Previous column).
- **Heaviest weight** = highest main-set load. **Est. 1RM** = Epley, `w x (1 + reps/30)`, only for sets of 1 to 12 reps. **Best set volume** = highest `load x reps` of one set, drops added, shown as `45 kg x 12` for a set without drops. **Best session volume** = most total load in one session, drops added.
- **Set records:** for each exact rep count you have logged, the heaviest load at that count (main entry only). Drops do not create records because they are lighter fatigued reps; they do count in volume.
- **Units:** values are converted to the unit of your most recent set of this exercise (kg or lb). Stored grams never change.
- **Timed exercises:** metrics become Longest time and Best session time, no weight records. **Bodyweight (no load):** Most reps in a set and Most reps in a session.
- **Chart range:** 1M, 3M (default), 6M, 1Y, All. One point per session. The big number above it is the latest point's value and date.
- **Tablet (840 dp+):** two columns on Summary (chart and records left, muscles and set records right); History stays single column.
- Light and dark, text scaling, screen-reader labels for chart and tables, reduced motion, uses only kit widgets (a tab control is added to the kit if missing).

## Approaches
1. **Extend the existing detail page with tabs (chosen).** One page, one route, one place for muscles and cues; the new tabs add to it.
2. A new separate "performance" page next to the library page. Rejected: two pages about one exercise, and the library page would not show history.
3. Bottom sheet from the workout. Rejected: charts and long history need a full page, and tablet needs the layout.

## Delivery
- One PR, strict TDD. Pure functions first (records, chart series, unit choice) with tests for warm-ups, drops, lb and kg mix, timed, bodyweight, empty and one session; then widget tests (loading, empty, failure, light/dark, tablet, text scale) and guard tests.
- **No DB job** (no server change). No watch change. No ADR (no policy or data-ownership change).
- RELEASE.md section "Exercise history and records" with device checks (tap from active workout and from history, lb exercise, drop set, warm-up excluded, timed exercise, tablet).
