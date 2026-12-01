# Card refresh stage 3 (finished workout and Progress) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Recompose the finished workout page (BeyondRep strength, activity and outside workouts) and the Progress tab in the new card style: one headline value and a quiet line, a "Workout details" grid, route and splits cards, one card per exercise with a Best set; on Progress two week tiles, a calendar card, the recoloured muscle recovery card, a strength trend card on `NsBarChart`, and a Sessions list of one row-card per session.

**Architecture:** Kit additions first (`NsFactGrid`/`NsFact`, `NsSessionRow`, `NsSkeletonCard`, a `trendTone` on `StatTile`, the calendar in the training colour), then pure helpers in `lib/features/progress/finished_workout_format.dart` (quiet line, headline choice, best set, pace parts, kind icons), then the two detail pages, then Progress top and Sessions. Widgets only render data; no data, storage, sync, backup or health-read changes.

**Tech Stack:** Flutter 3.47.7, Riverpod, go_router. Kit after stages 1 and 2: `NsMetric`, `ThemeData.metricColor`, `NsMetricValue`/`NsMetricSize`, `NsCardTitle`, `NsActionCard`, `StatTile`, `NsBarChart`/`NsBar`, `NsSparkline`, `NsTrendLabel`/`NsTrendTone`, `InsightCard`, `NsTag`, `NsListRow`, `SectionHeading`, `navClearedBottomPadding`, `NsSplitColumns`, `NsResponsiveGrid`, `NsListDetail`; `lib/core/formats.dart` (`formatDayLabel`, `formatTimeOfDay`, `formatElapsedClock`, `formatTotalDuration`, `formatDistanceValue`, `timeZoneSuffix`).

**Spec:** `docs/superpowers/specs/2026-12-01-visual-refresh-design.md` (sections "The visual language", "Screens > Finished workout", "Screens > Progress", "Accessibility", "Stages").

## Global Constraints

- Builds on stage 2 (branch `visual-refresh-stage-2`). One PR. Kit only: features never use raw `TextField`, `AlertDialog`, `showDialog`, `SnackBar`, `ChoiceChip`/`FilterChip`; no literal colours, font sizes or letter spacing in `lib/features` (guard tests). Remove the `fontWeight: FontWeight.w800` overrides on titles you touch (the theme's `titleMedium` is 17 w700).
- No user-visible "plan", "readiness" or weekday-program wording (wording guard tests).
- Cards: filled, no border, radius 22, padding 16, gap 10 between cards and grid tiles; inner tiles and icon circles radius 14 or circle. Card titles are `NsCardTitle` inside the card (the `SectionHeading` above a single card goes); a tappable card shows the chevron (`onTap` set) and is one semantics node carrying the spoken text and the tap action (the `NsActionCard` pattern).
- Numbers: `NsMetricValue` with value and unit as separate arguments; Large (34) only for the one headline value on a page, Medium (24) for grid values and session rows, Small (17) for set and split rows. Labels stay ink or muted. Metrics: volume, working sets, sessions, streak, best set, best load, trend bars → training; workout time, moving time → time; distance, pace, speed → distance; heart rate → heart; active energy / calories → activity. Exercise count, set numbers, dates, the 1-10 rating stay ink.
- Missing data is never 0 and never a coloured dash: a missing grid value is left out of the grid (health values) or shows the kit's muted "—".
- **Route map ownership:** `ActivityRouteMap` and `route_map_tiles.dart` belong to the vector map thread (pace colours, full-screen map). Do not change either file. Only place `ActivityRouteMap(segments:, height:)` inside the new Route card. Any new map colour goes in `BeyondRepPalette`, never in a feature file.
- **Workout rating stays:** the "How it felt" content (rating `Felt n/10` / `Effort n/10`, the note, `Add how it felt` / `Edit`, the blocked reasons for a backup conflict and for an untracked older workout, the `showEditReflectionSheet` path with its invalidations, upload kick and "Saved." message) keeps working and visible as its own card on the finished workout page. `edit_reflection_sheet.dart` is not changed. Ruling: the spec's "read-only note goes" is the `InsightCard` "Historical snapshots are read-only. …" under the exercises; that card goes, the user's note stays.
- Outside workouts stay exactly as included today on Progress: calendar dots, the Sessions list, streak and week workout time; volume stays BeyondRep only; merged outside workouts stay merged into their session; "Workouts from other apps go back 90 days." stays under the All time list.
- Times follow `MediaQuery.alwaysUse24HourFormatOf`; elapsed times `formatElapsedClock`; totals `formatTotalDuration`; days `formatDayLabel`; distances `formatDistanceValue` + unit `km` (two decimals, also for outside workouts, which show one decimal today).
- Errors: `InsightCard`, one sentence starting "Couldn't …", action "Try again". Empty: a card with one sentence and the one action that fixes it. Loading on the Progress tab: skeleton cards; spinner only on the pushed detail pages.
- Every task: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze` clean, and the touched test files plus `test/design/` guards and the wording guard tests pass; light and dark, 2x text (no overflow at 320 dp), tablet (Progress list/detail from 840 dp unchanged).
- Commits end with the session trailer lines given in the dispatch.

### Rulings on items parked from earlier stages

1. **Trend amber next to time yellow (dark):** week-over-week volume and time changes on Progress are not "better" or "worse" by themselves, so their `NsTrendLabel` uses `NsTrendTone.neutral` (muted, ▲▼ plus words). No amber sits beside the time value. `StatTile` gains an optional `trendTone` (Task 1); its default mapping (up better, down worse) is unchanged for other callers.
2. **Front/Back body map labels:** they are secondary labels (spec "Label above a number, secondary: 13, 500, muted"), not tags (12). Keep `labelMedium` (13) muted. No change; record the ruling in DESIGN_SYSTEM.md.
3. **Detail page plain rows** (duration header, heart rate, kcal): all become `NsMetricValue` in the details grid with their metrics (Task 3).
4. **`ref.watch` inside a loop** in `_trainingList`: `progressNowProvider` and `workoutSyncFlagsProvider` are watched once before the loop (Task 7).
5. **`_RecentLoadBars`** is in `progress_page.dart`; it is replaced by `NsBarChart` (Task 6).

## Review Focus

1. Reflection: rating and note show, `Add how it felt` / `Edit` open the sheet, a conflict or untracked workout shows the blocked reason and a disabled button; after a save the page shows the new values and "Saved.". Nothing about the rating is lost from the page.
2. The route map file and tiles file have no diff; the Route card shows the map at 220 dp (320 dp on wide windows) and "No route on this phone…" when a GPS route is missing.
3. Health values: iOS shows heart rate and Active energy for any workout with a receipt; Android only for a watch-origin workout and labels it "Calories"; values never appear while loading or on failure, and the source line names Apple Health or Health Connect only when at least one Health value is shown.
4. Progress with health connected vs not: identical sessions, calendar marks, streak and week time to today's build for the same data (outside workouts included exactly as before, volume BeyondRep only); 30/90/All chips filter the Sessions list, the strength trend's exercises and outside workouts.
5. Screen reader: each session row reads as one node ("Push day, 6,420 kilograms, Tue 24 Nov, Not synced") with a tap action; each grid fact reads "Workout time, 47:12"; the Best set reads "Set 3, 8 reps × 62.5 kg, best set"; 2x text drops the grids to one column without overflow.

---

### Task 1: Kit additions

**Files:**
- Create: `apps/mobile/lib/core/design/fact_grid.dart` (`NsFact`, `NsFactGrid`)
- Create: `apps/mobile/lib/core/design/session_row.dart` (`NsSessionRow`)
- Create: `apps/mobile/lib/core/design/skeleton.dart` (`NsSkeletonCard`)
- Modify: `apps/mobile/lib/core/design/stats.dart` (`StatTile.trendTone`; `NsMonthCalendar` fill and month title)
- Modify: `docs/DESIGN_SYSTEM.md` (kit table rows)
- Test: `apps/mobile/test/design/fact_grid_test.dart`, `apps/mobile/test/design/session_row_test.dart`, `apps/mobile/test/design/skeleton_test.dart`, `apps/mobile/test/stats_widgets_test.dart`

**Interfaces:**
- Produces:
  - `NsFact({required String label, String? value, String? unit, NsMetric? metric, String? semanticsLabel, Key? key})`: Column[ label `labelMedium` muted, 2, `NsMetricValue(value, unit:, metric:, size: medium)` ]. One semantics node, label `semanticsLabel ?? '$label, $value $unit'` (`'$label, no data'` when value is null).
  - `NsFactGrid({required List<NsFact> facts, Key? key})`: `NsResponsiveGrid(minItemWidth: 140, maxColumns: 2, spacing: 10)`; rows of two on a phone, one column at 2x text.
  - `NsSessionRow({required IconData icon, required NsMetric metric, required String title, required String trailing, String? value, String? unit, String? subtitle, List<String> tags = const [], String? warningTag, required VoidCallback onTap, String? semanticsLabel, Key? key})`: `Card` > `InkWell` (radius 22) > padding 16 > Row[ icon circle 40 dp (metric colour at 16% alpha, icon 20 in metric colour), 12, Expanded Column[ title `titleMedium` (max 2 lines), `NsMetricValue(value, unit:, metric:, size: medium)`, subtitle `bodySmall` muted if any, `Wrap(spacing 6, runSpacing 4)` of `NsTag`s then `NsTag(warningTag, warning: true)` if any ], 8, trailing `bodySmall` muted top-aligned ]. One semantics node: `semanticsLabel ?? [title, '$value $unit', trailing, subtitle, ...tags, warningTag].whereNotNull.join(', ')`, `button: true`, `onTap`.
  - `NsSkeletonCard({double height = 96, Key? key})`: a `Card` of that height with one muted bar (`mutedColor` 12% alpha, radius 6) 40% wide; no animation (reduced motion, low-end Android); `ExcludeSemantics`.
  - `StatTile(..., NsTrendTone? trendTone)`: when set, used for the trend label; when null, today's mapping.
  - `NsMonthCalendar`: trained-day fill uses `theme.metricColor(NsMetric.training)` (levels 1-3 keep the 0.3/0.6/1.0 alphas over `surface`; the legend squares follow); month title `titleMedium` without the w800 override. Ink on a filled day keeps `_ink` (estimate brightness).

- [ ] **Step 1: Failing tests:**
  - `NsFact reads label and value as one phrase`: `find.bySemanticsLabel('Workout time, 47:12')` findsOneWidget; null value reads "Workout time, no data" and shows "—".
  - `NsFactGrid is two columns at 390 dp and one at 2x text`: compare `getTopLeft` dy of the first two facts; no overflow at 320 dp and 2x.
  - `NsSessionRow`: value colour equals `metricColor(metric)` in light and dark; one semantics node with the joined label and a tap action (`tester.semantics.tap`) calls onTap once; `warningTag` renders an `NsTag` with `warning: true`; no overflow at 320 dp, 2x text, long title.
  - `NsSkeletonCard` has no semantics and no `AnimationController` (`find.byType(AnimatedBuilder)` findsNothing inside it).
  - `StatTile trendTone neutral draws the trend in mutedColor` (dark), default still primary for up.
  - `NsMonthCalendar trained day fill uses the training colour`: the `ns-calendar-day-<n>` container's colour equals `Color.alphaBlend(training.withValues(alpha: 1.0), surface)` at level 3 in light and dark.
- [ ] **Step 2:** Run `flutter test --no-pub test/design/ test/stats_widgets_test.dart`; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the same plus `test/progress/training_calendar_test.dart` and the guard tests; expect PASS.
- [ ] **Step 5:** DESIGN_SYSTEM.md kit rows ("NsFact / NsFactGrid: label over a medium value, two columns, one at large text"; "NsSessionRow: one finished session in a list: icon, name, one value, day"; "NsSkeletonCard: loading placeholder on tab pages"). Commit.

---

### Task 2: Finished workout helpers (pure)

**Files:**
- Create: `apps/mobile/lib/features/progress/finished_workout_format.dart`
- Test: `apps/mobile/test/progress/finished_workout_format_test.dart`

**Interfaces:**
- Produces:
  - `String quietWhenLine({required DateTime startUtc, required DateTime endUtc, required Duration recordedOffset, required Duration phoneOffsetAtEnd, required DateTime today, required bool use24h, String? source})` → `"Tue 24 Nov · 18:05–18:52 · iPhone"`: day from `formatDayLabel` of the recorded-offset local start; times `formatTimeOfDay` in the recorded offset joined by an en dash; `timeZoneSuffix(recordedOffset:, phoneOffsetAtThatTime: phoneOffsetAtEnd)` appended after the end time when non-null; `· source` only when `source != null`.
  - `String? phoneSourceName(TargetPlatform platform)` → `'iPhone'` on iOS, `'Phone'` otherwise. Ruling: a watch-origin workout passes `source: null` because the Watch tag beside the line already names it; an outside workout passes `workout.source`.
  - `typedef Headline = ({String? value, String? unit, NsMetric metric})`; `Headline sessionHeadline(WorkoutSessionRecord s, LoadUnit unit)`: strength with loaded working sets → volume (`formatLoadAmount`, `kg`/`lb`, training); activity with `takesDistance` and a distance → `formatDistanceValue`, `km`, distance; otherwise elapsed time `formatElapsedClock` (negative → zero), no unit, time. Ruling: a strength workout with no loaded sets falls back to time.
  - `Headline outsideHeadline(OutsideWorkout w)`: distance when present, else elapsed `end - start`.
  - `String? bestSetUuid(Iterable<WorkoutSetRecord> sets)`: among completed working sets with `loadGrams > 0`, highest load, then more reps, then lower position; null when none (no Best for bodyweight-only or timed exercises, matching the strength trend's "top working-set weight").
  - `({String value, String unit})? paceParts(String? formatted)`: splits a `formatPace`/`formatAveragePace` string at its first space ("5:12 /km" → "5:12", "/km"; "24.0 km/h" → "24.0", "km/h"; "2:10 /100 m" → "2:10", "/100 m"); null for null.
  - `IconData activityKindIcon(ActivityKind kind)` and `IconData sessionIcon(WorkoutSessionRecord s)` (strength → `Icons.fitness_center`; walk `directions_walk`, run `directions_run`, cycle `directions_bike`, hike `hiking`, swim `pool`, football `sports_soccer`, cricket `sports_cricket`, basketball `sports_basketball`, tennis and badminton `sports_tennis`, other `sports`; the `_outlined` variant where Flutter has one).
  - `NsMetric headlineMetric` is carried in `Headline`, used for row icon circles too.

- [ ] **Step 1: Failing tests:** `quietWhenLine` 24 h and 12 h, today/yesterday/older/last-year day labels, suffix only when offsets differ (DST alone no suffix), with and without source; `sessionHeadline` strength with volume (kg and lb), strength without loaded sets → time, run with distance → distance, sport → time, negative duration → "0:00"; `outsideHeadline` both cases; `bestSetUuid` load, tie on reps, tie on position, warm-ups and skipped ignored, zero-load ignored, none → null; `paceParts` three kinds and null; `activityKindIcon` returns a distinct icon for every `ActivityKind.values` except tennis/badminton.
- [ ] **Step 2:** Run the file; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 3: Finished workout: header, Workout details card, How it felt card

**Files:**
- Modify: `apps/mobile/lib/features/progress/workout_history_detail_page.dart` (`build`, `_detail`, `_activityFacts`, `_healthSection`, `_reflectionSection`; `_friendlyFinish` goes)
- Test: `apps/mobile/test/progress/progress_page_widget_test.dart`, `apps/mobile/test/progress/watch_workout_health_section_test.dart`, `apps/mobile/test/progress/workout_history_reflection_test.dart`, `apps/mobile/test/progress/activity_history_test.dart`, `apps/mobile/test/progress/workout_delete_widget_test.dart` (update finders)

**Interfaces:**
- Consumes: `NsFact`, `NsFactGrid` (Task 1); `quietWhenLine`, `phoneSourceName`, `sessionHeadline`, `activityKindIcon` (Task 2).
- App bar: `NsBackButton` (not embedded), no title text (ruling: the name is the page title and "Workout details" is now the card title).
- Header, top to bottom:
  1. Row[ activity only: `Icon(activityKindIcon(kind), size: 28)` in ink with `semanticLabel: kind.label`, 10, Expanded `Text(session.name, style: titleLarge)` ].
  2. 6, `NsMetricValue(headline.value, unit: headline.unit, metric: headline.metric, size: large)`.
  3. 6, `Wrap(spacing 8, runSpacing 6, crossAxisAlignment center)`[ `Text(quietWhenLine(...), bodySmall muted)`, watch origin → `NsTag(watchName(defaultTargetPlatform))`, sync flag → `NsTag(flag.label, warning: true)` ]. The "started at" `NsTag` and the activity kind `NsTag` go (kind is the icon; ruling).
- "Workout details" card (`Card` > padding 16 > Column[ `NsCardTitle('Workout details')`, 12, `NsFactGrid`, source line ]):
  - Strength: `Workout time` (elapsed, time), `Volume` (training; "—" with no loaded sets), `Working sets` (`countWorkingSets`, training), `Exercises` (ink).
  - Activity: `Workout time` (elapsed, time), `Moving time` (if saved, time), `Distance` (if `takesDistance`, `formatDistanceValue` + `km`, distance; "—" when null as today), pace or speed (`paceLabel(kind)`, `paceParts`, distance, if any), `Effort` (value `'$effort'`, unit `'/10'`, ink, if any).
  - Then Health values when the existing `ownWorkoutHealthProvider` gate (same iOS / Android watch-origin condition, unchanged) returns values: `Avg heart rate` (`bpm`, heart), `Max heart rate` (`bpm`, heart), `Active energy` on iOS / `Calories` on Android (`kcal`, activity). Each only when non-null.
  - Source line (12 above, `bodySmall` muted): `From Apple Health` / `From Health Connect`, only when at least one Health value is shown.
- "How it felt" card: same content, copy, blocked reasons and `_edit` flow as today, with `NsCardTitle('How it felt')` inside the card (the `SectionHeading` goes) and the rating `Text` in `titleMedium` without the weight override.
- Error state (history failed): centred `InsightCard` "Couldn't load this workout. Your workout was not changed." action "Try again" → `ref.invalidate(completedWorkoutHistoryProvider)`. Missing session: centred text "This completed workout is unavailable." (unchanged). Loading: centred spinner (full-page push).
- Order on the page after this task: header, Workout details, (route/splits as today until Task 4), How it felt, exercises (as today until Task 4), Delete.

- [ ] **Step 1: Failing tests:** strength header shows name, volume in training colour at 34, quiet line `'Tue 24 Nov · 18:05–18:52 · iPhone'` style text (fixed clock, `debugDefaultTargetPlatformOverride = iOS`, `alwaysUse24HourFormat: true`), no `started at` text; watch workout shows the Watch tag and no source in the line; sync flag shows the warning tag; grid facts by semantics (`'Workout time, 47:12'`, `'Working sets, 12'`, `'Exercises, 4'`); activity: kind icon with semantics label, distance headline, `'Pace, 5:12 /km'`, `'Effort, 7 /10'`; health on iOS with values: `'Avg heart rate, 128 bpm'` in heart colour, `Active energy`, source line `From Apple Health`; Android phone-origin: no health facts and no source line; Android watch-origin: `Calories` and `From Health Connect`; health loading: no source line; reflection tests unchanged in behaviour (Felt 7/10, Edit, Add how it felt, blocked texts, save shows "Saved."); failed history shows the InsightCard and Try again re-reads.
- [ ] **Step 2:** Run the files above; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/progress/` and the guard tests; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 4: Finished workout: route, splits and exercise cards

**Files:**
- Modify: `apps/mobile/lib/features/progress/workout_history_detail_page.dart` (`_routeSection`, the exercise list, `_head`, the read-only `InsightCard`, Delete)
- Modify: `apps/mobile/lib/features/progress/activity_splits_card.dart`
- Do not modify: `activity_route_map.dart`, `route_map_tiles.dart`
- Test: `apps/mobile/test/progress/activity_route_detail_test.dart`, `apps/mobile/test/progress/progress_page_widget_test.dart`, `apps/mobile/test/progress/workout_delete_widget_test.dart`

**Interfaces:**
- Consumes: `bestSetUuid`, `paceParts` (Task 2).
- Route card (outdoor activity with a stored route): `Card` > padding 16 > Column[ `NsCardTitle('Route')` (no chevron; ruling: the map thread adds the full-screen tap), 10, `ClipRRect(radius 14)` around `ActivityRouteMap(segments: route.segments, height: isWideWindow ? 320 : 220)` (skip the clip if the map already rounds its corners), 8, `'Your route is kept only on this phone.'` bodySmall muted ]. GPS activity with no route on this phone: the muted line "No route on this phone. A route stays on the phone that recorded it." stays, as today.
- `ActivitySplitsCard` (same constructor): `Card` > padding 16 > Column[ Row[ Expanded `NsCardTitle('Splits')`, `Text(paceLabel(kind), labelMedium muted)` ], 8, rows ]. Row: name (`Km n` / `0.45 km`) `bodyMedium`, value `NsMetricValue(parts?.value, unit: parts?.unit, metric: distance, size: small)` (null → kit "—"). Row semantics unchanged (`'Km 1, 5:12 per km'`, `'no pace'`). The `SectionHeading('Splits', …)` above it goes. Shown under the Route card with the same ≥ 2 splits rule.
- Exercises: `SectionHeading('Exercises')` (ruling: replaces "n exercises"; the count is in the grid), then one `Card` per exercise, 10 apart: `NsCardTitle(exercise.nameSnapshot)`, equipment `bodySmall` muted if any, 10, set rows. The "Set / Performance / Type" header row and `Divider` go.
- Set row (padding vertical 6): Row[ SizedBox(width 64) leading: working → `'${position + 1}'` `bodyMedium` ink; warm-up → `'Warm-up'` `bodySmall` muted (replaces the amber "W"; the literal `BeyondRepPalette.amber*` use goes); unknown kind → number plus muted ` ?`; then Expanded value; then `NsTag('Best')` for the best set ].
  - Completed loaded: `NsMetricValue('${reps ?? '?'} × ${load}', unit: 'kg'|'lb', size: small, metric: best ? training : null)`; bodyweight: `NsMetricValue('${reps}', unit: 'reps', size: small)`; timed: `NsMetricValue(formatDurationSeconds(s), size: small)`; RPE as ` · RPE 8` `bodySmall` muted after the value. Planned / skipped / unsupported: the existing words `Not recorded` / `Skipped` / `Unsupported set status` in `bodySmall` muted.
  - One semantics node per row: `'Set ${position + 1}, ${_label(set)}'` (`'Warm-up, …'` for warm-ups), plus `', best set'` for the best.
  - Best tag: `NsTag('Best')` coloured as a normal tag (the value carries the training colour; the tag carries meaning without colour).
- The "Historical snapshots are read-only…" `InsightCard` goes. Empty exercise list card "No exercises were recorded in this session." stays.
- Delete: at the bottom, 24 above, unchanged `TextButton.icon('Delete workout')` and `_confirmDelete`.
- Final page order: header, Workout details, Route, Splits, How it felt, Exercises, Delete.

- [ ] **Step 1: Failing tests:** route card has `NsCardTitle` "Route" and one `ActivityRouteMap` inside a `Card`; no-route GPS activity shows the "No route on this phone" line; splits card shows "Splits", "Pace" (run) / "Speed" (cycle), `'Km 1'` with the pace value in the distance colour, missing pace reads "no pace"; strength: the best set's value is training colour and an `NsTag` "Best" exists once per exercise with loads; a bodyweight-only exercise has no Best tag; warm-up row shows "Warm-up" in mutedColor and no "W"; `find.textContaining('Historical snapshots')` findsNothing; Delete still deletes (existing delete tests pass with new finders).
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement. Confirm `git diff --stat -- apps/mobile/lib/features/progress/activity_route_map.dart apps/mobile/lib/features/progress/route_map_tiles.dart` is empty.
- [ ] **Step 4:** Run `test/progress/` (including `activity_route_map_test.dart`, `route_map_tiles_test.dart` unchanged) and the guard tests; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 5: Outside workout page on the same structure

**Files:**
- Modify: `apps/mobile/lib/features/progress/outside_workout_detail_page.dart`
- Test: `apps/mobile/test/progress/progress_outside_workouts_test.dart`

**Interfaces:**
- Consumes: `NsFact`, `NsFactGrid`, `quietWhenLine`, `outsideHeadline` (Tasks 1-2), `outsideWorkoutIcon`, `outsideWorkoutName`.
- App bar: `NsBackButton` (not embedded), no title text. Loading (no overview yet): spinner as today; gone: "This workout is no longer available." as today.
- Header: Row[ `Icon(outsideWorkoutIcon(kind), size: 28)` ink, semantics `outsideWorkoutName(kind)`, 10, Expanded `Text(outsideWorkoutName(kind), titleLarge)` ], 6, large `NsMetricValue` from `outsideHeadline`, 6, quiet line `quietWhenLine(startUtc: start, endUtc: end, recordedOffset: start.toLocal().timeZoneOffset, phoneOffsetAtEnd: end.toLocal().timeZoneOffset, today:, use24h:, source: workout.source)` (no suffix: outside workouts carry no recorded offset).
- "Workout details" card: `Workout time` (elapsed `end - start`, time), `Distance` (if any, distance), `Active energy` on iOS / `Calories` on Android (if any, `kcal`, activity; ruling: same label rule as BeyondRep workouts, replacing "Active calories"), `Avg heart rate` (only when `workoutAverageHrProvider` has a value; the "—" row goes, per "Health values only when Health has them"). Source line under the grid: `'Read from ${healthPlatformName(platform)}. Read only and not saved in BeyondRep.'` bodySmall muted.
- The `Date`, `Time`, `Duration` and `Source` rows are folded into the header (day and time range in the quiet line, source at its end, duration in Workout time). The info button (`metricInfoButton(…, MetricKey.otherAppWorkouts …)`) goes (spec "Smaller fixes"); `DetailPanel`, `DetailRow`, `HealthCaption` imports go from this file. Report, do not delete, `MetricKey.otherAppWorkouts` if it becomes unused.

- [ ] **Step 1: Failing tests:** header name and icon; distance headline in distance colour (or time headline without distance); quiet line ends with `· From-app-name` source (e.g. `Synthetic app`); facts by semantics (`'Workout time, 48:00'`, `'Distance, 5.20 km'`, `'Avg heart rate, 131 bpm'` only when the provider has a value); Android label `Calories`; no `NsInfoButton` on the page; read-only source line text; embedded pane shows no back button.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/progress/`, `test/health/` and the guard tests; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 6: Progress top: week tiles, calendar card, muscle recovery, strength trend

**Files:**
- Modify: `apps/mobile/lib/features/progress/progress_page.dart` (`build` loading/error, `_overview`, the strength trend card; `_RecentLoadBars` goes; `_Fact` stays until Task 7 because `_SessionSummaryCard` still uses it)
- Modify: `apps/mobile/lib/features/progress/muscle_map.dart` (`MuscleMap` worked colour, `MuscleRecoveryCard` title and legend)
- Test: `apps/mobile/test/progress/progress_overview_test.dart`, `apps/mobile/test/progress/progress_page_widget_test.dart`, `apps/mobile/test/progress/muscle_map_test.dart`, `apps/mobile/test/progress/muscle_recovery_test.dart`, `apps/mobile/test/progress/training_calendar_test.dart`

**Interfaces:**
- Consumes: `StatTile.trendTone`, calendar fill, `NsSkeletonCard` (Task 1).
- Loading: `ListView` with `PageHeader('Progress')` and three `NsSkeletonCard`s (heights 110, 360, 300), 10 apart. Error: `InsightCard` "Couldn't load your finished workouts. Your local workout records were not changed." action "Try again" → invalidate history.
- Tiles row (unchanged data from `weekOverview`): `StatTile(label: 'Volume', value:, unit: 'kg'|'lb', metric: training, trend:, trendLabel: '<n>%', trendTone: NsTrendTone.neutral, caption: volume == null && sessions > 0 ? 'No loaded sets this week' : 'This week')` and `StatTile(label: 'Time', value: formatTotalDuration(workoutTime), metric: time, trend:, trendLabel:, trendTone: NsTrendTone.neutral, caption: 'This week')`. 10 between.
- Calendar card: `Card` > padding 16 > Column[ `NsMonthCalendar` (unchanged props), 14, Row[ Expanded `NsFact(label: 'Sessions', value: '${consistency.totalSessions}', metric: training)`, Expanded `NsFact(label: 'Week streak', value: streak == 0 ? null : '$streak', unit: streak == 1 ? 'week' : 'weeks', metric: training)` ] ]. The fire icon goes (decoration). Ruling: "Sessions" keeps today's count (every finished session, BeyondRep plus standalone outside, as `monthConsistency` computes it); a zero streak keeps today's "—".
- `MuscleRecoveryCard`: title `NsCardTitle('Muscle recovery')`; card padding 16; `MuscleMap` `worked` colour = `metricColor(NsMetric.training)` (fade from 40% alpha to full by load, unchanged formula), idle stays `onSurface` 20% (the muted fill); legend "Recently trained" swatch in the training colour; worked-groups line `titleSmall` without the weight override; Front/Back labels unchanged (ruling 2). Map semantics unchanged.
- Strength trend card (replaces the `SectionHeading('Strength trend')` + card): `Card` > padding 16 > Column[ `NsCardTitle('Strength trend')`, 2, period word `bodySmall` muted (`'Last 30 days'` / `'Last 90 days'` / `'All time'`; ruling: the Sessions chips below drive this card, so it says which period it shows), 12, `NsDropdown` exercise picker (unchanged), 12, `'Best logged load'` `labelMedium` muted, `NsMetricValue(formatLoadAmount(best, unit), unit: 'kg'|'lb', metric: training)`, 10, kg/lb `NsChip`s (unchanged behaviour), 12, `NsBarChart`, 8, caption `'Top working-set weight per workout · actual logs, not an estimated 1-rep maximum'` bodySmall muted, then the zero-load note when `zeroLoadWorkingSets > 0` (same copy, bodySmall muted) ]. No selected trend: the card shows its title and "Record a completed working set with weight to see exercise-level load history." in place of the chart.
- `NsBarChart(bars: last 8 points as NsBar(segments: [(value: grams.toDouble(), color: metricColor(training))]), height: 120, axisLabels: ['${d.day}/${d.month}' per point], semanticsLabel: the existing spoken list "Recent best working-set loads for <name>: <day>: <mass> for <reps> reps; …")`. `_RecentLoadBars` and its horizontal scroller go.
- The unloaded-sets note ("n working sets had no logged weight…") goes with the summary tiles in Task 7 (ruling: it explained the removed "Loaded volume" tile).

- [ ] **Step 1: Failing tests:** tiles labelled "Volume" and "Time" with values in training and time colours; trend label colour equals mutedColor in dark for up and down; calendar card shows `NsFact` "Sessions" and "Week streak" (`'Week streak, 3 weeks'` semantics), no fire icon; "Muscle recovery" (sentence case) found, "Muscle Recovery" not; `MuscleMap` painter `worked` equals training colour (light and dark); strength trend: `find.text('Best logged load')` and the value `62.5` with unit `kg` in training colour, `NsBarChart` present with the spoken label, `_RecentLoadBars`' "8 reps" bar labels gone, switching to lb shows `137.79` `lb`; loading shows `NsSkeletonCard`s and no spinner; error shows the InsightCard with Try again.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/progress/` and the guard tests; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 7: Progress Sessions section

**Files:**
- Modify: `apps/mobile/lib/features/progress/progress_page.dart` (`_content`, `_trainingList`, `_outsideRow`; `_SummaryCard`, `_SessionSummaryCard`, `_Fact`, `_MergedLine` widget body, `_EmptyProgress`, the footnote go or change as below)
- Modify: `apps/mobile/lib/features/progress/training_day_sheet.dart` (rows use `NsSessionRow`)
- Test: `apps/mobile/test/progress/progress_page_widget_test.dart`, `apps/mobile/test/progress/progress_outside_workouts_test.dart`, `apps/mobile/test/progress/progress_wide_layout_test.dart`, `apps/mobile/test/progress/training_day_sheet_test.dart`, `apps/mobile/test/progress/progress_now_resume_test.dart`, `apps/mobile/test/design/nav_clearance_test.dart`

**Interfaces:**
- Consumes: `NsSessionRow` (Task 1), `sessionHeadline`, `outsideHeadline`, `sessionIcon` (Task 2), `outsideWorkoutIcon`, `outsideWorkoutName`.
- Page order: header, tiles, calendar card, muscle recovery, strength trend (Task 6), 24, `SectionHeading('Sessions')`, 8, the existing three `NsChip`s (`30 days`, `90 days`, `All time`, same `_period` state and effect), 12, then the list or empty state.
- `_trainingList` watches `progressNowProvider` and `workoutSyncFlagsProvider` once before the loop (ruling 4); merge order unchanged (outside workouts between sessions by start, newest first).
- BeyondRep row: `NsSessionRow(icon: sessionIcon(s), metric: headline.metric, title: s.name, value: headline.value, unit: headline.unit, trailing: formatDayLabel(originalLocalDay(s), today:), subtitle: merged line or null, tags: [if watch origin watchName(defaultTargetPlatform)], warningTag: syncFlag?.label, onTap: openListItem(... '/progress/workouts/<uuid>' ...))`. The merged line keeps its exact text (`From Apple Watch · 131 kcal · avg 112 bpm`, each part left out when unknown) and its `workoutAverageHrProvider` read: keep `_MergedLine` as a small `ConsumerWidget` that returns the string through a builder, or pass it as `subtitle` from a `Consumer`; implementer's choice, one widget.
- Outside row: `NsSessionRow(icon: outsideWorkoutIcon(kind), metric: headline.metric, title: outsideWorkoutName(kind), value/unit from outsideHeadline, trailing: formatDayLabel(local start day, today:), subtitle: 'From ${w.source}', onTap: → '/progress/health-workouts/<id>')`. The old date · time · min · km · kcal subtitle goes (day is on the right, the value is the headline, kcal is on the detail page).
- The three `_SummaryCard` tiles, the "Training summary" heading with "n finished", "View details" buttons, `_SessionSummaryCard` and the footnote ("Only finished BeyondRep workouts…") go. The list is not capped.
- Empty states (cards with one sentence, `_EmptyProgress` restyled: `NsCardTitle(title)` + body text, no icon):
  - No finished workouts: title "Nothing logged yet", body "Finish a workout in Train and it shows here. Only finished workouts count; paused and discarded ones are left out." When outside workouts exist they follow as rows under it (the "From other apps" heading goes; each row says "From <source>").
  - None in period: title "No sessions in this period", body "Try 90 days or All time to find older workouts." Outside rows follow as above.
  - `Workouts from other apps go back 90 days.` stays under the list with All time and outside rows (bodySmall muted).
- Day sheet rows: `NsSessionRow` with `trailing: formatTimeOfDay(local start, use24h:)` (the sheet heading already names the day), same values and icons as the list; sort and routes unchanged.

- [ ] **Step 1: Failing tests:** a strength session row shows the volume in training colour and "Tue 24 Nov"-style day on the right; an activity row shows distance in the distance colour; a sport row shows time; tapping a row (by its semantics label) opens `/progress/workouts/<uuid>` on a phone and the detail pane on a wide window; sync flag row has the warning tag; watch row has the watch tag; merged session row shows "From Apple Watch · 131 kcal · avg 112 bpm"; outside row shows "From Synthetic app" and opens `/progress/health-workouts/<id>`; chips: 30 days hides a 40-day-old session and outside workout, 90 days shows both, All time adds the "go back 90 days" line; 35 sessions in All time render 35 rows (uncapped; scroll to the last); `find.text('View details')`, `'Training summary'`, `'Completed'`, `'Loaded volume'`, `textContaining('Only finished BeyondRep workouts')` all findNothing; empty states show the new copy; with health connected vs not, the calendar marks, streak and week time match today's expectations in `progress_outside_workouts_test.dart`; day sheet rows show the time on the right and open the right route; `_trainingList` change verified by the existing `progress_now_resume_test.dart`.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/progress/`, `test/design/`, `test/health/` and the guard tests; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 8: Layout pass, docs and checks

**Files:**
- Modify: `apps/mobile/lib/features/progress/progress_page.dart`, `workout_history_detail_page.dart`, `outside_workout_detail_page.dart` (spacing only, if the tests below need it: 10 between cards, 24 above section headings)
- Modify: `docs/DESIGN_SYSTEM.md`, `docs/RELEASE.md`, `docs/ROADMAP.md`
- Test: `apps/mobile/test/progress/progress_wide_layout_test.dart`, `apps/mobile/test/progress/progress_page_widget_test.dart`

**Interfaces:**
- DESIGN_SYSTEM.md: a "Finished workout composition (card refresh stage 3)" bullet (header with kind icon, large headline, quiet line with Watch and sync tags; Workout details grid with the Health source line; Route, Splits, How it felt, one card per exercise with Best; Delete) and a "Progress composition (card refresh stage 3)" bullet (tiles, calendar, Muscle recovery, Strength trend, Sessions with the period chips and `NsSessionRow`s; neutral trend tone on week changes); the rulings on Front/Back label size and the route map ownership.
- RELEASE.md: new section "Card refresh stage 3 (finished workout and Progress) device checks (none run)" with rows, each "not run" for iOS and Android: light/dark; 2x text; tablet list/detail; strength workout with Health values (iOS) and watch workout (Android, Calories); outdoor run with route and splits; workout with no route on this phone; rating add and edit, conflict-blocked edit; delete; outside workout page; Progress with and without Health connected; empty history; period chips.
- ROADMAP.md: "Card refresh, stage 3, finished workout and Progress (implemented in source, not released or device-verified, UI only)" paragraph naming what changed and that the route map is unchanged (owned by the vector map thread); update the stage 1 paragraph's pending list to stages 4 to 6. Never say released or deployed.

- [ ] **Step 1: Failing tests:** whole-page 2x text at 320x640 with no overflow for: Progress with sessions, Progress empty, strength detail with Health values, activity detail with route and splits, outside detail; wide layout (1200 dp) opens a session in the detail pane from a row tap.
- [ ] **Step 2:** Run; fix layout until PASS.
- [ ] **Step 3:** Full checks: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test --no-pub`; from the repository root `python3 -m unittest discover -s tool -p 'test_*.py'`. Confirm no diff in `activity_route_map.dart`, `route_map_tiles.dart`, `edit_reflection_sheet.dart`.
- [ ] **Step 4:** Docs. Commit. The PR lists device checks, light/dark/tablet/2x screenshots as not run unless taken, and "no deploy order: UI only".
