# Card refresh stage 4 (Health and its detail pages) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Recompose the Health page and its five detail pages (Energy, Sleep, Heart, Activity, Body) in the new card style. The Health page gets an Energy card at the top with a bigger mint ring, then Sleep, Heart, Activity and Body cards with values and mini charts in their metric colours. Each detail page gets one large value with its unit, the range chips, a chart in the metric colour with "your normal" as a soft fill of that colour, and its facts as label-over-value pairs.

**Architecture:** Kit changes come first: a chart `color`, the awake stage in muted grey and a shared `NsCardChevron`. Then the Health building blocks in `widgets/detail_layout.dart` and `widgets/health_card_frame.dart`, then the Energy card, then the four overview cards, then the Health page layout and its loading and error states, then the detail pages in two tasks. This is presentation only: no reads, writes, permissions, storage, sync or provider changes. `application/`, `data/` and `domain/` under `lib/features/health/` keep an empty diff.

**Tech Stack:** Flutter 3.47.7, Riverpod, go_router. Kit after stages 1-3: `NsMetric`, `ThemeData.metricColor`, `NsMetricValue`/`NsMetricSize`, `NsCardTitle`, `NsActionCard`, `NsFact`/`NsFactGrid`, `NsSessionRow`, `NsSkeletonCard`, `StatTile.trendTone`, `NsBarChart`/`NsBar`, `NsLineChart`, `NsSparkline`, `NsScoreRing`, `NsStageBar`/`NsStageTimeline`, `NsTrendLabel`, `InsightCard`, `NsTag`, `NsResponsiveGrid`, `NsSplitColumns`, `navClearedBottomPadding`; `lib/core/formats.dart`.

**Spec:** `docs/superpowers/specs/2026-12-01-visual-refresh-design.md` (sections "The visual language", "Screens > Health and its detail pages", "Stages", "Accessibility").

## Global Constraints

- Builds on stage 3 (branch `visual-refresh-stage-3`). One PR. Kit only. Features never use raw `TextField`, `AlertDialog`, `showDialog`, `SnackBar` or `ChoiceChip`/`FilterChip`. `lib/features` has no literal colours, font sizes or letter spacing (guard tests). Remove the `fontWeight` overrides on every title and value you touch.
- No user-visible "plan", "readiness" or weekday-program wording (wording guard tests). Class and file names that say `readiness` stay as they are.
- **Presentation only.** No change to providers, reads, permissions, `HealthReader`, `health_overview.dart`, `health_details.dart`, storage or sync. Do not touch `activity_route_map.dart`, `route_map_tiles.dart` or `prototypes/`.
- Cards are filled with no border: radius 22, padding 16, a gap of 10 between cards and between grid tiles. Inner tiles have radius 14. Card titles are 17 w700 (`titleMedium`), and a tappable card shows the muted chevron circle.
- **Numbers.** Use `NsMetricValue` with value and unit as separate arguments. Large (34) is only for the one headline per page. Medium (24) is for card values and facts. Small (17) is for rows and secondary values. Metrics: energy score and ring → energy; time asleep, sleep score and stages → sleep; resting HR, HRV, VO₂ max, walking HR and sleep HR → heart; steps and active kcal → activity; weight, body fat and lean mass → body; workout minutes → time. Breathing, blood oxygen, temperatures and energy points stay ink (no palette colour).
- **Words leave units.** "today" becomes a label line "Today", "avg" becomes "Average", and "bpm today" becomes unit `bpm` with the label "Today" or "Latest · 24 Nov". Spoken labels keep their current words.
- **Charts** draw in the metric colour. In bar charts, every bar except today's uses that colour at 25% alpha. The "your normal" band is the same colour at 0.12 alpha. The rolling average stays muted.
- **Missing is never 0** and never shown in a metric colour: show muted "—" or the existing words, and draw no picture.
- **Energy is always mint.** The band is a word ("Good", "Fair"); Low is `NsTag('Low', warning: true)`. Nothing about energy is red or amber.
- **States.** Errors use `InsightCard` with one sentence starting "Couldn't …" and the action "Try again". Loading on the Health page uses `NsSkeletonCard`s. Detail pages are full-page pushes and keep the centred `DetailLoading` spinner.
- Info buttons stay, on Health only, each with its own 48 dp semantics node.
- Every task runs `dart format --output=none --set-exit-if-changed lib test` and `flutter analyze` clean, then the touched tests plus `test/design/` and the wording guards. Check light and dark, 2x text at 320 dp, and from 840 dp two columns.
- Commits end with the session trailer lines given in the dispatch.

### Rulings (spec gaps, proposed)

1. **One large value per detail page:** the first panel's headline is large (Heart: resting HR; Activity: steps; Body: weight; Sleep: time asleep; Energy: the score or the period average). Headlines in later panels (HRV, active calories) are medium.
2. **Health page Energy card:** it is built on `HealthCardFrame` (header "Energy" with a bolt icon, info and chevron like its siblings). Under the header sit the Today arrangement with an 88 dp ring and a **large** score (the page's one headline number), the change line, the reasons and the three input tiles. No content is lost.
3. **Facts and rows:** measurements become `DetailStat`s (label over a medium value) in a `DetailPairs` grid. Non-measurement lists stay `DetailRow`s: "Since you woke", "Why you started at", "What made the score".
4. **Wide Health (840 dp and up):** the Energy card is full width, then the four cards sit in two columns. Before this stage, five cards sat in three columns.
5. **Sleep stages:** awake becomes the muted grey (`BeyondRepPalette.darkMuted`/`lightMuted`). Deep, core and REM keep their sleep shades.
6. **Dates in Health** keep `formatHealthDate` ("24 Nov") this stage.
7. **VO₂ max:** on the card it is a small value with no unit, as it is today. On the detail page it has the unit `ml/kg/min`.
8. **Not changed:** the metric info sheet (`NsRangeBar`), `health_export_row.dart`, `WorkoutRowCard` rows and `HealthConnectCard`. Stage 5 handles them. `NsHeroFrame` becomes unused: report it here and leave it in the kit for stage 5.

## Review Focus

1. Missing data: iOS steps of 0, no sleep last night, a declined or failed metric, or no active calories. A card or detail shows muted "—" or its words, never "0" and never a coloured dash, with no sparkline or bar for that value. Manage and Try again taps still work.
2. Info buttons after the header restyle: every About button keeps a 48 dp target and its own node, tapping it never opens the card, the card tap still opens its detail, and Log weight stays a separate button.
3. Stale energy: while a re-read runs, the card and the Energy detail show loading, never yesterday's score. A Low score is mint with a Low tag.
4. Large text: at 2x and 320 dp, a card header (icon, title, sleep score, info, chevron), a `DetailRow` with a long label and the fact grids do not overflow. The grids drop to one column.
5. Light mode: values in metric colours on white cards, the 0.12 band behind the line and 25% bars all stay readable. Each chart's spoken label is unchanged.

---

### Task 1: Kit: chart colour, awake grey, card chevron

**Files:**
- Modify: `apps/mobile/lib/core/design/charts/line_chart.dart` (`NsLineChart.color`)
- Modify: `apps/mobile/lib/core/design/charts/sleep_stages.dart` (`NsStageColors` awake)
- Modify: `apps/mobile/lib/core/design/card_title.dart` (extract `NsCardChevron`)
- Test: `apps/mobile/test/core/design/charts/line_chart_test.dart`, `apps/mobile/test/core/design/charts/sleep_stages_test.dart`, `apps/mobile/test/design/card_title_test.dart`

**Interfaces:**
- Produces:
  - `NsLineChart({..., required Color color})`: the line and dots use `color`, the band fill is `color.withValues(alpha: 0.12)` and the rolling average stays `mutedColor`. Callers in `lib/features/health/detail/` pass `theme.metricColor(...)` in this task to keep compiling (heart for Heart and sleep HR, body for weight).
  - `NsStageColors.of(NsStage.awake, b)` returns `BeyondRepPalette.darkMuted` or `lightMuted`. The other stages are unchanged.
  - `NsCardChevron()`: a 24 dp muted circle with `chevron_right` 18, wrapped in `ExcludeSemantics`. `NsCardTitle` uses it with no visual change.

- [ ] **Step 1: Failing tests:**
  - `NsLineChart draws line and band in the given colour`: pump with `color: Colors.red` and a band. The `CustomPaint` painter's `color` equals red and its `bandColor` equals `Colors.red.withValues(alpha: 0.12)`. Find the painter with `tester.widget<CustomPaint>(...).painter`, expose `@visibleForTesting` getters if needed.
  - `NsStageColors exact values`: change the awake expectations to `BeyondRepPalette.darkMuted` and `BeyondRepPalette.lightMuted`, and keep deep, core and REM as they are.
  - `NsCardChevron is one muted circle without semantics`: `find.byType(NsCardChevron)` is found once inside `NsCardTitle('X', onTap: () {})` and not found without `onTap`.
- [ ] **Step 2:** Run `flutter test --no-pub test/core/design/charts/ test/design/card_title_test.dart`; expect FAIL.
- [ ] **Step 3:** Implement and update the three `NsLineChart` call sites.
- [ ] **Step 4:** Run the same files plus `test/health/` and the guards; expect PASS.
- [ ] **Step 5:** Update the DESIGN_SYSTEM.md kit rows ("NsLineChart takes the metric colour; the normal band is that colour at 0.12"; the sleep stage rule now holds in code). Commit.

---

### Task 2: Health building blocks: card frame, headline, stat, row, pairs, panel

**Files:**
- Modify: `apps/mobile/lib/features/health/widgets/health_card_frame.dart` (`HealthCardFrame`, `HealthCardPlaceholder`)
- Modify: `apps/mobile/lib/features/health/widgets/detail_layout.dart` (`DetailHeadline`, `DetailStat`, `DetailRow`, `DetailPairs`, `DetailPanel`, `DetailUnavailableTile`)
- Modify: the callers of `sleepTint` (`sleep_card.dart`, `health_page.dart`), and only so that they compile
- Create: `apps/mobile/test/health/detail_layout_test.dart`, `apps/mobile/test/health/health_card_frame_test.dart`

**Interfaces:**
- Consumes: `NsCardChevron` (Task 1).
- Produces:
  - `HealthCardFrame({required String title, required IconData icon, required List<Widget> children, NsMetric? metric, ...unchanged})`. `sleepTint` is removed. The header is Row[ 32 dp **circle** filled with `metricColor(metric)` at 16% alpha and a 16 dp icon in the metric colour (muted when `metric` is null), 10, Expanded title in `titleMedium` (no override), trailing, info target, `NsCardChevron` when `onTap` is set ]. Semantics, info followers and the footer are unchanged. Callers pass sleep, heart, activity, body or energy.
  - `DetailHeadline(String? value, {String? label, String? unit, NsMetric? metric, Widget? trend, NsMetricSize size = NsMetricSize.medium})` is Column[ label `labelMedium` muted if any, 2, Wrap[ `NsMetricValue(value, unit:, metric:, size:)`, trend ] ].
  - `DetailStat(String label, String? value, {String? unit, NsMetric? metric, String? caption, Widget? info})` is Column[ Row[ label `labelMedium` muted, info ], 2, `NsMetricValue(..., size: medium)`, caption ]. A null value or `'—'` gives the kit's muted "—". Label, value and unit read as one node, `'$label, $value $unit'` (or `'$label, no data'`). Info stays its own node.
  - `DetailPairs(List<Widget> children)` is `NsResponsiveGrid(minItemWidth: 140, maxColumns: 2, spacing: 10)`.
  - `DetailRow`: with no info, label and value share the first line's **baseline** (`CrossAxisAlignment.baseline`, `TextBaseline.alphabetic`). With info, the value aligns to the label's first line, not the centre of a wrapped label. Value is small. When the label's min width plus the value's width does not fit, the value goes under the label (end-aligned).
  - `DetailPanel` title is `titleMedium` with no override. `DetailUnavailableTile` label is `labelMedium` muted.

- [ ] **Step 1: Failing tests:**
  - `HealthCardFrame icon circle and title follow the metric`: with `metric: NsMetric.heart` in light and dark, the icon colour equals `metricColor(heart)`. The circle's `BoxDecoration.shape == BoxShape.circle`. The title style `fontSize == 17` and `fontWeight == FontWeight.w700`. With `onTap` there is one `NsCardChevron`; without `onTap` there is none.
  - `HealthCardFrame info keeps its own node and does not tap the card`: tap the `NsInfoButton` and `onTap` is not called. `tester.getSize` of the info button is at least 48x48.
  - `DetailHeadline large shows label over value`: `'Today'` is above the value (smaller dy). The value `Text.rich` first span has fontSize 34 and colour `metricColor(heart)`. `find.bySemanticsLabel('52 bpm')` is found.
  - `DetailStat reads as one phrase`: `find.bySemanticsLabel('Body fat, 21.3 %')` is found. `DetailStat('VO₂', null)` reads `'VO₂, no data'` and shows "—" in mutedColor.
  - `DetailPairs two columns at 390 dp, one at 2x`: compare the dy of the first two children. No overflow at 320 dp and 2x.
  - `DetailRow baseline`: with a one-line label, the bottoms of the label and value differ by less than 3 px. With a 3-line label at width 220, the value's bottom is less than the label's top plus 1.6 times the label's line height. At 2x and 320 dp with a long value, the value sits under the label and nothing overflows.
- [ ] **Step 2:** Run the two new files; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/health/` and the guards; expect PASS. Update existing finders that matched `labelSmall` styles or a single "62 bpm today"-style string only where this task changed them.
- [ ] **Step 5:** Commit.

---

### Task 3: Energy card on Health

**Files:**
- Modify: `apps/mobile/lib/features/health/widgets/readiness_card.dart` (`ReadinessCard` states, `_Chip`, `_OutlinedCard`, `_OutlinedTitle`; add `energyBandMark`)
- Modify: `apps/mobile/lib/features/health/widgets/today_energy_card.dart` (use `energyBandMark`; no visual change)
- Test: `apps/mobile/test/health/readiness_card_test.dart`, `apps/mobile/test/today/today_energy_card_test.dart`

**Interfaces:**
- Consumes: `HealthCardFrame(metric:)` (Task 2).
- Produces:
  - `Widget energyBandMark(ThemeData theme, ReadinessBand band)`: Low → `NsTag('Low', warning: true)`, otherwise `Text(energyBandShort(band), bodyMedium muted)`.
  - Ready state: `HealthCardFrame(title: 'Energy', icon: Icons.bolt_outlined, metric: energy, onTap:, info: metricInfoButton(MetricKey.readiness), semanticsLabel: <today's label, unchanged>)` with children:
    1. Row[ `NsScoreRing(value, size: 88, color: metricColor(energy), caption: 'Energy')`, 16, Expanded Column[ Wrap[ `NsMetricValue('${energy.value}', metric: energy, size: large)`, `energyBandMark` ], 2, `readinessBandWords` `bodySmall` muted ] ]
    2. 10, then the change line, the tuned line, reasons and based-on as `HealthCaption`s (same text).
    3. 12, then Row of three input tiles, 8 apart.
    4. The learning note if any.
  - Input tile (renames `_Chip` to `_InputTile`, keeping `spoken`): a Container with radius 14, fill `mutedColor` at 0.08 alpha and padding 10. Column[ label `labelMedium` muted, `NsMetricValue(value, unit:, metric:, size: small)` (HRV `ms`, resting HR `bpm` → heart; sleep duration with no unit → sleep), trend `NsTrendLabel` or the note `labelSmall` muted ]. Values are split, for example `'$hrv'` with unit `'ms'`.
  - Not-enough, building, resets and gap states: `HealthCardFrame(title: 'Energy', icon: Icons.bolt_outlined, metric: energy, info:, onTap:, semanticsLabel: <unchanged>)` with children: state title `bodyLarge` ink, 6, caption, 10, `NsTag` wrap. `_OutlinedCard` and `_OutlinedTitle` are deleted.
  - Loading (`overview == null`, or stale while `refreshing`): `Semantics(label: 'Loading energy', child: NsSkeletonCard(height: 180))`. Nothing in `readiness_card.dart` uses `NsHeroFrame` or `readinessBandColor` after this task. `readinessBandColor` stays until Task 7 (the Energy detail page still uses it), and `readinessBandSoftColor` is deleted.

- [ ] **Step 1: Failing tests:**
  - Replace `the Low ring is red on the Health tab` with `energy is mint in every band`: at 45, 62 and 82, in light and dark, the `NsScoreRing.color` and the score text colour equal `metricColor(NsMetric.energy)`. At 45 an `NsTag` "Low" exists.
  - `ready card: 88 dp ring, large score, Energy title with chevron`: `NsScoreRing.size == 88`. The score's first span has fontSize 34. `find.text('Energy')` has `titleMedium`. One `NsCardChevron`.
  - `input tiles split value and unit`: `find.bySemanticsLabel(RegExp('^HRV \\(SDNN\\) 48 ms'))` is still in the card label. The HRV value text is in the heart colour. No `fontWeight: w700` override.
  - `loading shows an energy skeleton, no score`: one `NsSkeletonCard`, `find.bySemanticsLabel('Loading energy')`, no `NsScoreRing`, no `CircularProgressIndicator`, no `NsHeroFrame`.
  - `a re-read in flight shows loading, not the old score`: update it to expect the skeleton, and check that `find.text('82')` is not found.
  - The existing tests for band words, reasons, tuned, learning, building, not-enough, resets, phone-only "none", Not allowed/Try again taps, the About button and 2x at 320 dp still pass with the same text.
  - `today_energy_card_test.dart` is unchanged and passes.
- [ ] **Step 2:** Run both files; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/health/`, `test/today/` and the guards; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 4: Sleep, Heart, Activity and Body cards

**Files:**
- Modify: `apps/mobile/lib/features/health/widgets/sleep_card.dart`, `heart_card.dart`, `activity_card.dart`, `body_card.dart`
- Test: `apps/mobile/test/health/health_cards_test.dart`

**Interfaces:**
- Consumes: `HealthCardFrame(metric:)` (Task 2).
- Each card passes its `metric` to every `HealthCardFrame` it builds, including gap frames. The semantics labels keep today's text.
- **Sleep:** the trailing score is Wrap[ 'Score' `bodySmall` muted, `NsMetricValue('$score', metric: sleep, size: small)` ]. The body is the label `'Last night'` `labelMedium` muted, then Wrap[ `HealthValue(asleep, metric: sleep)`, trend ], then the stage bar (kit colours), then the stats row. Each stat is a label (`labelMedium` muted, with an anchor) over `NsMetricValue(v, size: small, metric: sleep)`. Sleep HR is `NsMetricValue('${hr.round()}', unit: 'bpm', metric: heart, size: small)`, or the kit "—" when null. The source and range captions are unchanged. The `BeyondRepPalette.sleep*` use goes.
- **Heart:** `_Metric` shows the name `labelMedium` muted, `HealthValue(value, unit:, metric: heart)`, then the trend or the none caption, then `NsSparkline(color: metricColor(heart))`. VO₂ max is Row[ 'VO₂ max' `labelMedium` muted, 6, `NsMetricValue(vo2, metric: heart, size: small)`, anchor ] (ruling 7).
- **Activity:** the label `'Today'`, then `HealthValue(stepsText, unit: 'steps', metric: activity)` with anchor 0, then the caption `'Average ${formatCount(average)}'` (or the existing no-steps or gap wording; nothing when the average is null). Bars use `metricColor(activity)`, with today full and other days at 25%. Active energy with a value is Row[ 'Active calories' `labelMedium` muted, 6, `NsMetricValue('${energy.round()}', unit: 'kcal', metric: activity, size: small)`, anchor 1 ]. The gap and "need a watch" captions are unchanged.
- **Body:** the label `'Weighed ${formatHealthDate(day)}'` (or the existing none text as a caption under a "—"), then `HealthValue(weightText, unit: 'kg', metric: body)` with an anchor, then the trend, then `NsSparkline(color: metricColor(body))`. Body fat with a value is Row[ 'Body fat' muted, 6, `NsMetricValue(fat, unit: '%', metric: body, size: small)`, anchor ]. The gap text stays a caption. The Log weight footer is unchanged.

- [ ] **Step 1: Failing tests** (in `health_cards_test.dart`):
  - Extend `card values use their metric colours in dark` to light. The sleep score, the stage values (Deep), sleep HR (heart), resting HR and HRV (heart), steps and kcal (activity), weight and body fat (body) each equal `metricColor(...)`.
  - `charts use the metric colour`: the Heart `NsSparkline.color` equals heart. The Body sparkline equals body. The Activity `NsBarChart` last bar segment equals activity and the earlier bars equal activity at 25% alpha.
  - `units are split from values`: `find.text('6,420')` is found with `'steps'` as the unit span. `find.text('Today')` is found. `find.textContaining('steps · avg')`, `find.textContaining('active kcal')` and `find.textContaining('Body fat 21')` are not found.
  - `card icons and titles follow the metric`: the Sleep, Heart, Activity and Body header icons are in their metric colours, and nothing uses `colorScheme.primary`.
  - Existing tests stay green: "iOS steps of 0 today show no steps, never 0", "an older last night is not shown as last night", phone-only explanations, About buttons at 48 dp that do not open the card, each data card opens its route, and 2x at 320 dp in both themes.
- [ ] **Step 2:** Run `flutter test --no-pub test/health/health_cards_test.dart`; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/health/`, `test/today/` and the guards; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 5: Health page layout, loading, errors and nav clearance

**Files:**
- Modify: `apps/mobile/lib/features/health/health_page.dart` (`_body`, `_connected`)
- Modify: `apps/mobile/lib/features/health/widgets/health_card_frame.dart` (delete `HealthCardPlaceholder`)
- Test: `apps/mobile/test/health/health_page_test.dart`, `apps/mobile/test/health/health_wide_layout_test.dart`, `apps/mobile/test/design/nav_clearance_test.dart`

**Interfaces:**
- Consumes: the Energy card (Task 3), the cards (Task 4) and `NsSkeletonCard`.
- Order: date line, 14, the overview error or "Allow more data" `InsightCard` (unchanged), Energy card full width, 10, then the four cards, then the insight line, iOS hint and Disconnect row (unchanged). The export row stays at the end.
- Phone: the pairing rules are unchanged (Sleep and Heart side by side from 560 dp; Activity and Body when they fit). From 840 dp (`isWideWindow`): Energy card full width, 10, `NsResponsiveGrid(minItemWidth: 320, maxColumns: 2, spacing: 10)` of the four (ruling 4).
- Summary loading (`state == null`, no error): `Semantics(label: 'Loading health')` around Column[ `NsSkeletonCard(height: 180)`, 10, `NsSkeletonCard(height: 150)` ×2, 10 apart ]. The spinner goes.
- Overview loading: the Energy card's skeleton (Task 3), then four `NsSkeletonCard(height: 150)`, each in `Semantics(label: '<Sleep|Heart|Activity|Body> loading')`, in the same layout as the cards. No values are shown.
- Errors are unchanged in text and action: `"Couldn't load health."` and `"Couldn't read health data."` with "Try again". Both use `InsightCard`.

- [ ] **Step 1: Failing tests:**
  - `first load shows skeletons, no spinner, no demo values`: `find.byType(NsSkeletonCard)` finds 3, `find.byType(CircularProgressIndicator)` finds nothing, and `find.bySemanticsLabel('Loading health')` is found.
  - `connected while the overview loads shows skeletons only`: 5 `NsSkeletonCard`s, `find.bySemanticsLabel('Sleep loading')` is found, and no `NsMetricValue` shows a value.
  - `energy sits above Sleep`: the Energy card's top dy is less than the Sleep card's.
  - `an overview error offers Try again`: unchanged; also check it is an `InsightCard` with the text starting "Couldn't".
  - Replace `wide Health lays the five cards in three columns` with `wide Health: energy full width, four cards in two columns` at 1200 dp. The Energy card's width is about the content width. Sleep and Heart share a dy, Activity is below Sleep, and Sleep's and Activity's dx are equal.
  - `nav_clearance_test`: add `the last line on a Health detail page sits above the floating nav` (HeartDetailPage in `AdaptiveShell`, scroll to the end, last `Text` bottom ≤ the nav top).
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/health/`, `test/design/` and `test/today/`; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 6: Heart, Activity and Body detail pages

**Files:**
- Modify: `apps/mobile/lib/features/health/detail/heart_detail_page.dart`, `activity_detail_page.dart`, `body_detail_page.dart`
- Test: `apps/mobile/test/health/detail_pages_test.dart`

**Interfaces:**
- Consumes: `DetailHeadline(label:, size:)`, `DetailStat(unit:)` and `DetailPairs` (Task 2), and `NsLineChart(color:)` (Task 1).
- Range chips (`DetailRangeChips`, 7 or 30 days) are unchanged.
- **Heart:**
  - Resting HR: `DetailHeadline('$value', label: latest.day == today ? 'Today' : 'Latest · ${formatHealthDate(day)}', unit: 'bpm', metric: heart, size: large, trend:)`, then `NsLineChart(color: heart, band:)`.
  - HRV: the same with unit `ms` at size medium.
  - VO₂ max: `DetailStat(_vo2Name, value, unit: 'ml/kg/min', caption: formatHealthDate(day), metric: heart)`.
  - Walking HR: `DetailStat(_walkingName, '${round}', unit: 'bpm', caption: 'Average ${_when(day)}', metric: heart)`.
  - The "None in the last 90 days" stat keeps its caption with a null value.
- **Activity:**
  - Steps: `DetailHeadline(todayText, label: 'Today', unit: 'steps', metric: activity, size: large)`. Bars use activity, with today full and the rest at 25%. Then `DetailPairs[ DetailStat('Daily average', avg, unit: 'steps', metric: activity), DetailStat('Best day', formatCount(best), unit: 'steps', caption: formatHealthDate(best.day), metric: activity) ]`.
  - Active calories: `DetailHeadline(today, label: 'Today', unit: 'kcal', metric: activity)` (medium), the same bars, then `DetailPairs[ DetailStat('Daily average', '${avg.round()}', unit: 'kcal', metric: activity) ]`.
  - Workouts: minute bars in `metricColor(time)`, with today full and the rest at 25%. When `history.hasError`, show `InsightCard("Couldn't read your BeyondRep workouts.", actionLabel: 'Try again', onAction: () => ref.invalidate(completedWorkoutHistoryProvider))`. "Reading your workouts…" stays. The rows, the cap of 10 and "See all in Progress" are unchanged.
- **Body:** `({String value, String unit}) _rateParts(double perWeek)` (for example `('+0.3', 'kg a week')`, `('0.0', 'kg a week')`) replaces `_rate` in the display, and the spoken label keeps the joined text.
  - Weight: `DetailHeadline(latestText, label: 'Weighed ${formatHealthDate(day)}', unit: 'kg', metric: body, size: large, trend:)`. The separate "Weighed" caption goes, and "No weight in 30 days" stays when null.
  - Then `NsLineChart(color: body)` and `DetailPairs[ DetailStat('Average weekly change', parts?.value, unit: parts?.unit, metric: body) ]` with the "Needs 4 weigh-ins" caption, then Log weight.
  - Body fat: `DetailStat('Body fat', fat.toStringAsFixed(1), unit: '%', ...)`. Lean mass: `DetailStat('Lean mass', ..., unit: 'kg', ...)`.

- [ ] **Step 1: Failing tests** (`detail_pages_test.dart`):
  - Heart: the resting HR value has fontSize 34 in the heart colour with the label 'Today'. HRV is 24. `find.textContaining('bpm today')` is not found. `NsLineChart.color` equals heart.
  - `resting HR shows the normal band and Lower is better`: still passes.
  - `VO2 max` reads `'Cardio fitness (VO₂ max), 47.3 ml/kg/min'`. Walking HR reads `'Walking heart rate, 104 bpm'` with the caption 'Average today'.
  - Activity: the steps headline is 34 with unit 'steps' and label 'Today'. `'Best day, 12,000 steps'` is found. The steps bars are today activity and earlier days activity at 25%. Workouts bars are in the time colour. A failed history shows the InsightCard, and tapping Try again re-reads (a fake history provider counts its builds).
  - Body: the weight is 34 in the body colour with the label 'Weighed 24 Nov'. `'Average weekly change, +0.3 kg a week'` is found and so is `'Body fat, 21.3 %'`. The existing 3 and 4 weigh-in tests still pass with new finders.
  - All three: no overflow at 2x in dark (existing tests).
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/health/` and the guards; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 7: Sleep and Energy detail pages

**Files:**
- Modify: `apps/mobile/lib/features/health/detail/sleep_detail_page.dart`, `readiness_detail_page.dart`
- Modify: `apps/mobile/lib/features/health/widgets/readiness_card.dart` (delete `readinessBandColor`)
- Test: `apps/mobile/test/health/sleep_detail_test.dart`, `apps/mobile/test/health/readiness_detail_test.dart`

**Interfaces:**
- Consumes: Tasks 1-3.
- **Sleep, last night:**
  - `_summary`: Row[ `NsScoreRing(size: 88, color: metricColor(sleep))`, 16, Expanded Column[ `DetailHeadline(formatDuration(asleep), label: 'Time asleep', metric: sleep, size: large)`, the in-bed and range captions unchanged ], info ]. `_sleepColor` and the titleLarge w800 text go.
  - Stages: timeline unchanged, `DetailStat`s medium.
  - Heart rate while asleep: `DetailPairs[ DetailStat('Average', '${avg.round()}', unit: 'bpm', metric: heart), DetailStat('Lowest', '${low}', unit: 'bpm', caption: 'at <time>', metric: heart) ]`, then `NsLineChart(color: heart)`. The spoken label keeps "Avg … · lowest … bpm at …".
  - Contributors stay `DetailRow`s.
  - Extras split units and stay ink: `('16.2', '/min')`, `('97', '%')`, `('36.4', '°C')`, `('+0.3', '°C')`.
- **Sleep, range:**
  - Time asleep: `DetailHeadline(avgText, label: 'Average', metric: sleep, size: large, trend:)`. The stage bars are unchanged (kit colours).
  - Averages panel: `DetailPairs` of `DetailStat`s with info buttons: Sleep score (sleep), Deep (sleep), REM (sleep), Sleep heart rate (`'${hr}'`, `bpm`, heart), Usual bedtime (the time, ink, caption `'± ${spread} min'`). The explanatory captions are unchanged.
- **Energy, today:**
  - `_summary`: Row[ `NsScoreRing(size: 88, color: metricColor(energy))`, 16, Expanded Column[ Wrap[ `NsMetricValue('${e.value}', metric: energy, size: large)`, `energyBandMark` ], `readinessBandWords` `bodyMedium` ] ], then the captions unchanged.
  - "Since you woke" and "Why you started at" stay `DetailRow`s (ink, small).
  - Missing states reuse `ReadinessCard` (Task 3).
- **Energy, range:** `DetailHeadline(avgText, label: 'Average', metric: energy, size: large, trend:)`. Every bar is `metricColor(energy)`, today full and the rest at 25%, with the dashed reference line, its label and the spoken label unchanged. `readinessBandColor` is deleted.

- [ ] **Step 1: Failing tests:**
  - Sleep, last night: 'Time asleep' label, the value '7h 12m' at fontSize 34 in the sleep colour. The ring colour equals sleep. `find.text('7h 12m asleep')` is not found. Sleep HR facts read `'Average, 52 bpm'` and `'Lowest, 48 bpm'`. The HR chart colour equals heart. Extras read `'Breathing, 16.2 /min'` and `'Blood oxygen, 97 %'` in ink.
  - Sleep, range: the headline label is 'Average' and `find.text('avg')` is not found. `'Sleep heart rate, 51 bpm'` and `'Usual bedtime, 23:10'` (24 h) are found, with the caption `'± 25 min'`.
  - Energy (`readiness_detail_test.dart`): at 45 the ring and score are mint (light and dark) with a Low tag. The score is 34. The range bars are all mint at 25% except today. `find.textContaining('avg')` is not found next to the average.
  - The existing timeline, contributor, About button, back button, range read-count and 2x overflow tests still pass.
- [ ] **Step 2:** Run both files; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/health/` and the guards. `grep -rn "readinessBandColor\|NsHeroFrame(" lib/features` finds nothing. Expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 8: Layout pass, docs and checks

**Files:**
- Modify: `health_page.dart` and `detail/*_page.dart` (spacing only, if the tests below need it)
- Modify: `docs/DESIGN_SYSTEM.md`, `docs/RELEASE.md`, `docs/ROADMAP.md`
- Test: `apps/mobile/test/health/health_wide_layout_test.dart`, `apps/mobile/test/health/health_page_test.dart`

**Interfaces:**
- DESIGN_SYSTEM.md:
  - Add a "Health composition (card refresh stage 4)" bullet: the Energy card on top with an 88 dp ring and a large score, then the Sleep, Heart, Activity and Body cards with metric icons, values and charts, info buttons, skeletons while loading, and two columns from 840 dp.
  - Add a "Health detail pages" bullet: one large headline with its label line, range chips, the chart in the metric colour with the normal band at 0.12, `DetailStat` facts in `DetailPairs`, and `DetailRow` only for non-measurement lists.
  - Remove "(some Health detail pages still pass such words as units until stage 4)". Record rulings 1, 3, 5, 6 and 8.
- RELEASE.md: add a section "Card refresh stage 4 (Health and detail pages) device checks (none run)". Each row is "not run" for iOS and Android: light and dark; 2x text; tablet at 840 dp; Health connected with full data; phone only (no watch); a declined metric (Manage) and a failed read (Try again); first load skeletons; energy Good, Fair and Low; building and not-enough energy; stale energy after midnight; each detail page at 7 and 30 days; sleep last night with and without stages; log weight from the Body card and detail.
- ROADMAP.md: add the paragraph "Card refresh, stage 4, Health and its detail pages (implemented in source, not released or device-verified, UI only)". It names what changed and says that no read, permission or storage changed. Update the stage 1 paragraph's pending list to stages 5 and 6. Never say released or deployed.

- [ ] **Step 1: Failing tests:** whole-page 2x text at 320x640 with no overflow, in light and dark, for: Health connected with full data, Health loading, Health with every card in a gap, and each of the Energy, Sleep (last night and 30 days), Heart, Activity and Body detail pages. Also `wide health details at 2x text have no overflow` at 1200 dp, and `wide sleep detail shows later panels beside the first` still passes.
- [ ] **Step 2:** Run the tests and fix the layout until they PASS.
- [ ] **Step 3:** Run the full checks: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze` and `flutter test --no-pub`; then from the repository root `python3 -m unittest discover -s tool -p 'test_*.py'`. Confirm `git diff --stat visual-refresh-stage-3 -- apps/mobile/lib/features/health/application apps/mobile/lib/features/health/data apps/mobile/lib/features/health/domain apps/mobile/lib/features/progress/activity_route_map.dart apps/mobile/lib/features/progress/route_map_tiles.dart prototypes` is empty.
- [ ] **Step 4:** Update the docs and commit. The PR lists the device checks and the light, dark, tablet and 2x screenshots as not run unless taken, states "no deploy order: UI only", and reports `NsHeroFrame` as unused (for stage 5).
