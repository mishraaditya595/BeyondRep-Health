# Card refresh stage 2 (Today) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Recompose the Today tab in the new card style: one action card on top (Next, Resume or Start with a program), an Energy card, four health tiles with a value and a tiny picture, and a This week summary card.

**Architecture:** Two small kit additions (`NsCardTitle`, `NsActionCard`) in `lib/core/design/`, then Today, the Today health row and the week card are rebuilt from them. Tile data stays pure (`TodayTile` records built in `today_health_tiles.dart`); widgets only render it. No data, storage, sync or health-read changes.

**Tech Stack:** Flutter 3.47.7, Riverpod, go_router. Stage 1 kit: `NsMetric`, `ThemeData.metricColor`, `NsMetricValue`, `NsMetricSize`, `formatTotalDuration`, `formatDayLabel`, `navClearedBottomPadding`.

**Spec:** `docs/superpowers/specs/2026-12-01-visual-refresh-design.md` (sections "Cards", "Numbers", "Same situation, same look", "Screens > Today").

## Global Constraints

- Builds on stage 1 (branch `claude/project-thread-psuiof`, PR #143). Kit only: features never use raw `TextField`, `AlertDialog`, `showDialog`, `SnackBar` etc.; no literal colours, font sizes or letter spacing in `lib/features` (guard tests).
- Cards: filled, no border, radius 22, padding 16, gap 10 between cards and grid tiles. Inner tiles and icon circles: radius 14 or circle.
- Card title: 17 w700 sentence case ink (`titleMedium`). A tappable card shows a small chevron in a muted circle right of its title, never an arrow or "View details".
- Numbers: `NsMetricValue` medium (24) for card values; the number and its unit take the metric colour; labels stay ink or muted.
- Colours: training (workouts, trained-day dots, Next icon), time (week time), energy (score and ring), sleep, activity (steps), heart (resting HR), body (weight). Charts in the metric colour; "not today" bars at 25% opacity.
- Energy: always energy colour (mint). The band is a word beside the number; Low adds the existing amber `NsTag`; never a red number.
- Errors: `InsightCard`, one sentence starting "Couldn't …", action "Try again" (except where noted). Empty: a card with one sentence and the one action that fixes it.
- No hero frame on Today (`NsHeroFrame` stays in the kit for Health until stage 4).
- No user-visible "plan", "readiness" or weekday-program wording (wording guard tests).
- Times follow `MediaQuery.alwaysUse24HourFormatOf`; durations via `formatTotalDuration`; dates via `formatDayLabel` / `formatHealthDate` as today.
- Every task: `dart format`, `flutter analyze` clean, and the touched test files pass; light and dark, 2x text (no overflow), tablet (two columns from 840 dp via `NsSplitColumns`).
- Commits end with the session trailer lines given in the dispatch.

## Review Focus

1. No health connection, or a tile with no data / not allowed / failed read: the tile says what's missing in words and shows no picture; its action (Manage, Try again, Allow more data) still works.
2. 2x text and narrow phones (< 360 dp): the tile grid drops to one column, action card text wraps without overflow, round Start stays 48 dp and reachable.
3. Unfinished workout, recovery error and program load failure take priority over Next exactly as today; a second Start tap while starting does nothing (`_starting` guard kept).
4. Week data loading (values show the kit's muted "—"), failed (InsightCard with Try again) and an empty week (0 workouts, time from `formatTotalDuration(Duration.zero)`) all render without throwing.
5. Screen reader: action card reads "Next, Pull day. Upper-lower, 6 exercises" with a separately focusable "Start Pull day" button; each tile reads label, value and unit as one phrase; the energy card reads "Energy 74 of 100, Good to train".

---

### Task 1: Kit: `NsCardTitle` and `NsActionCard`

**Files:**
- Create: `apps/mobile/lib/core/design/action_card.dart`
- Modify: `apps/mobile/lib/core/design/page_header.dart` (add `NsCardTitle` next to `SectionHeading`) or a new `card_title.dart`; implementer's choice, one file.
- Modify: `docs/DESIGN_SYSTEM.md` (kit table rows for both)
- Test: `apps/mobile/test/design/action_card_test.dart`, `apps/mobile/test/design/card_title_test.dart`

**Interfaces:**
- Produces:
  - `NsCardTitle(String title, {VoidCallback? onTap, Widget? leading, Key? key})`: row with optional leading (e.g. icon), title in `titleMedium` (17 w700), and when `onTap != null` a 24 dp muted circle (`mutedColor` at 12% alpha) holding `Icons.chevron_right` size 18 in `mutedColor`. Does not itself handle taps (the card does); `onTap` only decides the chevron. Semantics: title text only.
  - `NsActionCard({required IconData icon, required NsMetric metric, required String title, String? subtitle, String? tag, NsActionCardButton? primary, List<NsActionCardButton> secondary = const [], VoidCallback? onTap, String? semanticsLabel, Key? key})`
  - `NsActionCardButton(String label, VoidCallback? onPressed, {IconData? icon})`
  - Layout: `Card` > padding 16 > Row[ icon circle 44 dp (metric colour at 16% alpha fill, icon 22 in metric colour), 12 gap, Expanded Column[ tag? (`NsTag`) , title `titleMedium`, subtitle `bodySmall` muted (max 2 lines, ellipsis) ], 12 gap, primary? as a round `FilledButton` 48x48 (`CircleBorder`, lime primary, white/onPrimary icon `primary.icon ?? Icons.play_arrow`) with `tooltip`/semantics label `"${primary.label} $title"` ]. When `secondary` is non-empty, a `Wrap` (spacing 8, runSpacing 8) of `OutlinedButton`s under the row (top 12). The body (excluding buttons) is an `InkWell` when `onTap` is set, radius 22.
  - When text scale ≥ 1.6 the round button moves under the text as a full-width `FilledButton.icon` labelled `primary.label` (min height 48) so the title keeps its width.

- [ ] **Step 1: Write failing tests**
  - `NsCardTitle shows chevron only when tappable`: `find.byIcon(Icons.chevron_right)` findsOneWidget with onTap, findsNothing without.
  - `NsActionCard round primary is 48 dp and announces label + title`: `tester.getSize(find.byType(FilledButton)) == const Size(48, 48)`; `find.bySemanticsLabel('Start Pull day')` findsOneWidget; tapping it calls the callback once.
  - `NsActionCard body tap calls onTap, not primary`.
  - `NsActionCard icon circle uses metric colour`: the `Icon` colour equals `Theme.of(ctx).metricColor(NsMetric.training)` in light and dark.
  - `NsActionCard at 2x text puts a full-width labelled primary under the text`: with `MediaQuery(textScaler: TextScaler.linear(2))`, `find.widgetWithText(FilledButton, 'Start')` findsOneWidget, no overflow exceptions.
  - `NsActionCard secondary buttons render as outlined buttons in order`.
- [ ] **Step 2:** Run `flutter test --no-pub test/design/action_card_test.dart test/design/card_title_test.dart`; expect FAIL (missing classes).
- [ ] **Step 3:** Implement both widgets per the interface above.
- [ ] **Step 4:** Run the tests plus `test/design/` and the design guard tests; expect PASS.
- [ ] **Step 5:** Add DESIGN_SYSTEM.md kit rows ("NsCardTitle: card title with chevron for tappable cards"; "NsActionCard: one workout or next step with an icon circle and a round Start"). Commit.

---

### Task 2: Today top card states

**Files:**
- Modify: `apps/mobile/lib/features/today/today_page.dart` (the `hero` chain, `_Hero`)
- Modify: `apps/mobile/lib/features/today/today_program_card.dart` (`TodayProgramHero` → renders `NsActionCard`; keep the class name to limit churn)
- Test: `apps/mobile/test/today/today_page_test.dart`, `apps/mobile/test/today/today_program_card_test.dart`, `apps/mobile/test/today/today_wide_layout_test.dart` (update finders)

**Interfaces:**
- Consumes: `NsActionCard`, `NsActionCardButton` (Task 1).
- Exact states and copy (priority order unchanged):
  1. Unfinished workout: `NsActionCard(icon: strength → Icons.fitness_center, activity → Icons.directions_run, metric: NsMetric.training, tag: 'Unfinished', title: session.name, subtitle: activity ? 'Saved on this device. Time keeps counting.' : 'Saved on this device. Pick up where you left off.', primary: NsActionCardButton('Resume', push '/train/workout', icon: Icons.play_arrow), onTap: same push)`.
  2. Recovery error (`active.hasError`): `InsightCard` text "Couldn't recover your unfinished workout. No local data was deleted." action "Open Train" → `context.go('/train')`. (Ruling: Train holds the recovery tools, so the action names where to go.)
  3. Active program with a Next workout: `NsActionCard(icon: Icons.fitness_center, metric: training, tag: 'Next', title: next.name, subtitle: '${program.name} · ${routineCountLabel(exerciseCount)}', primary: NsActionCardButton('Start', onStart), onTap: onOpenTrain)`.
  4. Active program with no workouts: `NsActionCard(icon: Icons.add, metric: training, title: 'Add a workout to $name', subtitle: 'Your program has no workouts yet.', primary: NsActionCardButton('Add a workout', onOpenProgram, icon: Icons.add), onTap: onOpenProgram)`.
  5. Programs failed to load: `InsightCard` "Couldn't load your program. Your local workouts were not changed." action "Try again" → `invalidatePrograms(ref)`.
  6. No program: `NsActionCard(icon: Icons.fitness_center, metric: training, title: 'Start with a program', subtitle: 'A program gives you a workout each time you train.', primary: NsActionCardButton('Pick a program', → '/train/programs', icon: Icons.arrow_forward), secondary: [NsActionCardButton('Build your own', → '/train/programs/new'), NsActionCardButton('Quick workout', onQuick)])`.
- `today_page.dart` no longer imports `hero_frame.dart`; `today_program_card.dart` no longer imports `hero_frame.dart` or `start_card.dart`.

- [ ] **Step 1: Update/write failing tests** in `today_page_test.dart` for each state: the tag/title/subtitle text, `find.bySemanticsLabel('Start Pull day')` (state 3), `Resume <name>` (1), "Couldn't recover your unfinished workout…" + "Open Train" (2), "Couldn't load your program…" + "Try again" retries (5), "Start with a program" with three buttons and each route (6), "Add a workout to <name>" (4). Add `expect(find.byType(NsHeroFrame), findsNothing)` for every state. Keep the existing double-tap Start test (one start only).
- [ ] **Step 2:** Run those files; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/today/` and the wording guard tests; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 3: Energy card on Today

**Files:**
- Create: `apps/mobile/lib/features/health/widgets/today_energy_card.dart`
- Modify: `apps/mobile/lib/features/health/widgets/today_health_row.dart` (replace the `NsStatusLine` energy line)
- Modify: `apps/mobile/lib/features/health/widgets/readiness_card.dart` only to add `String energyBandShort(ReadinessBand band)` next to `readinessBandWords` (good → 'Good', fair → 'Fair', low → 'Low').
- Test: `apps/mobile/test/today/today_energy_card_test.dart`, `apps/mobile/test/today/today_health_row_test.dart`

**Interfaces:**
- Produces: `TodayEnergyCard({required Energy energy, required VoidCallback onTap, Key? key})`.
- Layout: `Card` > InkWell(onTap) > padding 16 > Row[ `NsScoreRing(value: energy.value, size: 56, color: metricColor(NsMetric.energy))`, 14 gap, Expanded Column[ `NsCardTitle('Energy', onTap: onTap)`, 4, Row[ `NsMetricValue('${energy.value}', metric: NsMetric.energy)`, 8, band: Low → `NsTag('Low')` in the existing caution style; Good/Fair → `Text(energyBandShort(band), style: bodyMedium muted)` ], 2, `Text(readinessBandWords(band), style: bodySmall muted)` ] ].
- Semantics: one merged node, label `'Energy ${energy.value} of 100, ${readinessBandWords(band)}'`, button true.

- [ ] **Step 1: Failing tests:** score text is in energy colour (light and dark) for all three bands (Low never red: colour equals energy colour); Low shows an `NsTag` with "Low"; semantics label as above; tap calls onTap; `today_health_row_test` finds `TodayEnergyCard` when energy exists and no `NsStatusLine`.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement; in `TodayHealthRow` render `TodayEnergyCard(energy: energy, onTap: () => context.push('/health'))` followed by a 10 gap.
- [ ] **Step 4:** Run `test/today/` and `test/health/`; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 4: Health tiles with a value and a tiny picture

**Files:**
- Modify: `apps/mobile/lib/features/health/widgets/today_health_tiles.dart` (`TodayTile` record, `sleepTile`, `stepsTile`, `restingHrTile`, new `weightTile`; remove `workoutsTile` and its private helpers)
- Modify: `apps/mobile/lib/features/health/widgets/today_health_row.dart` (`_tile` renders the new tile widget; the label-string metric switch goes)
- Create: `apps/mobile/lib/features/health/widgets/today_health_tile.dart` (the tile widget)
- Test: `apps/mobile/test/today/today_health_tiles_test.dart`, `apps/mobile/test/today/today_health_row_test.dart`

**Interfaces:**
- `TodayTile` becomes `({String label, IconData icon, NsMetric metric, String? when, String? value, String? unit, String caption, MetricGap? gap, String? route, MetricUsual? usual, TodayPicture? picture})` (`sleepTint` goes: the metric decides the colour).
- `sealed class TodayPicture` with `TodaySleepStages(Map<NsStage, Duration> totals)`, `TodayBars(List<double?> values)` (last 7 days, oldest first, last = today), `TodayLine(List<double?> values)` (30 daily slots via `dailySlots`).
- `TodayTile weightTile(HealthOverview o)` from `o.body`: value `weight.value.toStringAsFixed(1)`, unit 'kg', `when` = `formatHealthDate(weight.day)` (or 'Today'), caption = the existing 30-day change wording used by the body card (`healthTrendLabel`'s text for `TrendMetric.weight`, as a plain string; find or extract the string function, do not duplicate wording), or 'No change data yet' when there is no trend; route '/health/body'; no picture. Gap caption for no data: 'No weight in 30 days'.
- `when` values: sleep 'Last night', steps 'Today', resting HR 'Today' or `formatHealthDate(day)`, weight as above. The tile's old caption text that duplicated "when" ("Ended 6:31 AM", "As of 7:42 AM", "Today · 2 below usual") becomes: sleep 'Ended <time>', steps 'As of <time>', resting HR '<n> below usual' / 'about usual' / '<n> above usual' or empty when no usual.
- Pictures: sleep `NsStageBar(totals:, semanticsLabel: 'Sleep stages last night')`; steps `NsBarChart` height 36, 7 `NsBar`s, today `highlight: true`, no axis labels, semantics 'Steps, last 7 days' (bars in activity colour; if `NsBarChart` can't take a colour, add an optional `color` parameter to it, defaulting to today's colour); resting HR `NsSparkline` height 30 in heart colour, semantics 'Resting heart rate, last 30 days', only when ≥ 2 values.
- Tile widget `TodayHealthTile(TodayTile tile, {VoidCallback? onTap})`: `Card` > InkWell > padding 16 > Column[ `NsCardTitle(label, onTap: route != null ? onTap : null)`, 4, `Text(when)` labelMedium muted (if any), 2, `NsMetricValue(value, unit:, metric:)` (null → muted "—" from the kit), 4, caption bodySmall muted (if non-empty), 8, picture (only when value != null and picture != null) ]. One semantics node for label, when, value+unit, caption; pictures keep their own semantics label.
- Grid order: Sleep, Steps, Resting HR, Weight. Narrow rule unchanged (one column at text scale ≥ 1.6 or width < 360).

- [ ] **Step 1: Failing tests** (pure, in `today_health_tiles_test.dart`): `weightTile` data/gap/trend cases; `stepsTile.picture` is `TodayBars` of length 7 with today's value last; `restingHrTile.picture` is `TodayLine` of length 30; `sleepTile.picture` has the night's stage totals; every gap tile has `picture == null` and value null; metrics: sleep→sleep, steps→activity, resting HR→heart, weight→body. Widget tests (`today_health_row_test.dart`): four tiles in order; "Workouts" tile gone; no-data tile shows words and no `NsBarChart`/`NsSparkline`/`NsStageBar`; at 2x text one column and no overflow; value colours equal `metricColor` for each tile.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement. Delete `workoutsTile` and its tests (now unused); report any other dead code instead of deleting it.
- [ ] **Step 4:** Run `test/today/`, `test/health/`, `test/design/`; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 5: This week card

**Files:**
- Modify: `apps/mobile/lib/features/today/today_page.dart` (`_WeekCard`, `_Day`; the "This week" `SectionHeading` above it goes, the card carries its own title)
- Modify: `apps/mobile/lib/features/today/today_overview.dart` (add a week time function)
- Test: `apps/mobile/test/today/today_overview_test.dart`, `apps/mobile/test/today/today_page_test.dart`

**Interfaces:**
- Produces: `Duration timePerWeek(WorkoutHistorySnapshot snapshot, DateTime today)`: sum of `completedAtUtc - startedAtUtc` for completed sessions whose `originalLocalDay` falls in `weekDays(today)` (same filter as `sessionsPerDay`); negative or null durations count as zero.
- Card: `Card` > InkWell(→ `context.go('/progress')`) > padding 16 > Column[ `NsCardTitle('This week', onTap: …)`, 12, Row[ Expanded(Column[ 'Workouts' labelMedium muted, `NsMetricValue('$total', metric: training)` ]), Expanded(Column[ 'Time' labelMedium muted, `NsMetricValue(formatTotalDuration(time), metric: time)` ]) ], 14, day dots ].
- Workouts is a plain count, no "of N" (spec ruling). Time 0 shows "0m" (`formatTotalDuration(Duration.zero)`; if it returns something else, use what it returns).
- Day dots: 10 dp circles; trained = filled `metricColor(training)`; not trained = 1 px `outline` border; today = 2 px ink (`onSurface`) ring around (trained or not); day letter `labelSmall`, today in ink w700 (theme weight via `labelMedium`? keep `labelSmall` and colour only — no literal weight). Semantics per day unchanged ("Wednesday, today, trained").
- Loading: values show the kit's "—"; dots hidden. Failed: the card shows "Couldn't load finished workouts." with "Try again" (`ref.invalidate(completedWorkoutHistoryProvider)`) via `InsightCard` in place of the card.
- Remove the "Sunday to Saturday · finished workouts on this device" line (ruling: the dots already show the week; Progress explains the source).

- [ ] **Step 1: Failing tests:** `timePerWeek` cases (two sessions this week sum; last week's session excluded; incomplete session excluded); widget: Workouts value in training colour, Time value in time colour, `find.text('0m')` or the kit's zero text on an empty week, trained dot fill colour equals training colour, card tap goes to /progress, failed state shows the InsightCard and Try again re-reads.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/today/`; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 6: Layout pass, docs and checks

**Files:**
- Modify: `apps/mobile/lib/features/today/today_page.dart` (spacing: 10 between cards; 24 above the Health heading; keep `SectionHeading('Health', action: 'Open')` — ruling: it is the only way into the Health overview when there is no energy card; wide layout keeps `NsSplitColumns` with action card, Start activity and This week on the left and Health on the right)
- Modify: `docs/DESIGN_SYSTEM.md` (Today composition note), `docs/RELEASE.md` (new "Card refresh stage 2 (Today)" device checks: light/dark, 2x text, tablet, no program / Next / unfinished / energy Low / health not connected / missing data tiles), `docs/ROADMAP.md` (stage 2 implemented in source)
- Test: `apps/mobile/test/today/today_wide_layout_test.dart`, a 2x-text no-overflow test of the whole Today page in `today_page_test.dart` at 390x844 and 320x640.

- [ ] **Step 1: Failing tests:** whole-page 2x text at 320 dp width throws no overflow for: no program, Next with health connected, unfinished; wide layout shows the action card and tiles side by side (existing test updated).
- [ ] **Step 2:** Run; fix layout until PASS.
- [ ] **Step 3:** Full checks: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test --no-pub`; from the repo root `python3 -m unittest discover -s tool -p 'test_*.py'`.
- [ ] **Step 4:** Docs. Commit.
