# Card refresh stage 1: kit and colours Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the whole phone app the new look through the design kit alone: metric colours, one number style, borderless cards, one type scale, one set of formats and nav-safe page padding, with no layout changes.

**Architecture:** New kit pieces live in `apps/mobile/lib/core/design/` (metric colours, `NsMetricValue`) and `apps/mobile/lib/core/formats.dart`. Existing value widgets (`StatTile`, `HealthValue`, `DetailStat`, `DetailRow`) render through `NsMetricValue`, so every screen picks up the style; call sites only gain a `metric:` (and where already separate, `unit:`) argument. Guard tests stop literal colours and literal type from creeping back into features.

**Tech Stack:** Flutter 3.47.7, Riverpod, flutter_test. Commands from `apps/mobile/`.

**Spec:** `docs/superpowers/specs/2026-12-01-visual-refresh-design.md` (read the "Visual language" section before any task).

## Global Constraints

- Metric colours, exactly (dark / light): training `#D6FF60` / `#3D7A12`; time `#FFD54A` / `#8A6400`; distance `#5CC8FF` / `#0B6BA8`; heart `#FF6B6B` / `#C0282D`; energy `#4EE6B0` / `#0A7A58`; sleep `#C1A9FF` / `#6650AB` (existing `sleepDark` / `sleepLight`); activity `#FFA24A` / `#A84E00`; body `#FF8AC2` / `#A8327A`.
- Light canvas becomes `#F2F4F2`. Dark canvas `#0B0F13`, surfaces and other tokens unchanged.
- Cards: filled, no border in either mode, radius 22. Inner tiles radius 14.
- Type: page title 34 w800; section heading 20 w800; card and sheet title 17 w700; body 15; secondary 13; tag 12. Metric values 34 / 24 / 17, w700, tabular figures; unit at 0.55 of the value size, same colour and weight.
- Formats: date "Tue 24 Nov" (year added only when not the current year), "Today"/"Yesterday" when they apply; time of day follows `MediaQuery.alwaysUse24HourFormatOf`; one session's elapsed time "47:12" / "1:17:32"; totals and sleep "1h 15m", "1h 3m", "45m", "2h"; distance "5.20 km".
- No layout changes in this stage. No behaviour, data, sync or permission changes.
- Missing values stay "—" in muted ink, never 0 and never in a metric colour.
- Keep every existing guard test green (`design_kit_guard_test.dart`, `calm_ui_guard_test.dart`, wording guards). Fix code, not guards.
- Before handing off: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`, and `python3 -m unittest discover -s tool -p 'test_*.py'` from the repository root.

## Review Focus

1. **2x text on a 320 dp phone:** a medium metric value with a long unit ("12,400 kg", "1h 15m") inside a half-width tile must wrap the unit under the value, never overflow. Pinned in Task 3.
2. **Screen readers:** a value and unit read as one phrase ("6,420 kilograms"), and a missing value reads "No data", not "dash". Pinned in Task 3.
3. **Light mode on the inner tile colour `#EAF0EA`:** metric colours still pass 4.5:1 there as well as on white and `#F2F4F2`. Pinned in Task 1.
4. **A workout that crosses midnight or the new year:** the day label uses the local day the workout finished and adds the year only when it differs from today's. Pinned in Task 5.
5. **Phones set to 24-hour time:** no "AM"/"PM" anywhere a time of day is shown by the new formatter. Pinned in Task 5.

---

### Task 1: Metric colour tokens, contrast test and no literal colours in features

**Files:**
- Create: `apps/mobile/lib/core/design/metric_colors.dart`
- Modify: `apps/mobile/lib/core/design/beyondrep_theme.dart` (palette constants, light canvas, nav indicator literals)
- Modify: `apps/mobile/lib/app/floating_nav_bar.dart:24-44`, `apps/mobile/lib/features/train/rest_bar.dart:119`, `apps/mobile/lib/features/progress/workout_history_detail_page.dart:285`, `apps/mobile/lib/features/train/active_workout_page.dart:1234`
- Test: `apps/mobile/test/design/metric_colors_test.dart`, `apps/mobile/test/design/literal_colour_guard_test.dart`

**Interfaces:**
- Produces: `enum NsMetric { training, time, distance, heart, energy, sleep, activity, body }`; `extension NsMetricColors on ThemeData { Color metricColor(NsMetric metric); }` in `metric_colors.dart`; palette constants `BeyondRepPalette.<metric>Dark` / `<metric>Light` for training, time, distance, heart, energy, activity, body (sleep reuses `sleepDark` / `sleepLight`); `BeyondRepPalette.lightCanvas` = `#F2F4F2`; nav colours as named palette constants (`navBackgroundDark`, `navBackgroundLight`, `navBorderDark`, `navBorderLight`, `navInactiveDark`, `navIndicatorLight`, `navActiveLight`, `navShadow`); `BeyondRepPalette.forestSoftDark` replaces the theme's `0xFF303F26` literal and a new `navIndicatorLight` replaces `0xFFDBEBCD`.

- [ ] **Step 1: Write the failing tests**

`metric_colors_test.dart`:
- `every metric colour passes 4.5:1 on its surfaces`: for each `NsMetric`, dark colour vs `#171E24` and `#0B0F13`; light colour vs `#FFFFFF`, `#F2F4F2` and `#EAF0EA`. Each ratio `>= 4.5` (WCAG relative luminance; write the helper in the test).
- `metricColor follows brightness`: `BeyondRepTheme.build(Brightness.dark).metricColor(NsMetric.time) == Color(0xFFFFD54A)` and light gives `Color(0xFF8A6400)`; same check for `NsMetric.sleep` against `BeyondRepPalette.sleepDark` / `sleepLight`.
- `heart is not the destructive colour`: dark heart `!= BeyondRepPalette.redDark`.
- `light canvas`: `BeyondRepTheme.build(Brightness.light).scaffoldBackgroundColor == Color(0xFFF2F4F2)`.

`literal_colour_guard_test.dart`: scans `lib/features` and `lib/app` `.dart` files line by line; a hit is `Color(0x` or `Colors.` followed by anything other than `transparent`. Expect no hits (print `path:line` on failure).

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/design/metric_colors_test.dart test/design/literal_colour_guard_test.dart`
Expected: FAIL (`metric_colors.dart` missing; guard lists the warm-up amber, rest bar `black54` and nav bar literals).

- [ ] **Step 3: Implement**

Add the constants and `metric_colors.dart`. Move each nav bar literal into a named palette constant with the same value (no visual change to the nav). Warm-up amber `0xFFE5A92B` becomes `amberDark` / `amberLight` by brightness. `Colors.black54` and `Colors.black` shadows become `BeyondRepPalette.navShadow` (`0xFF000000`) with the existing alpha.

- [ ] **Step 4: Run to verify they pass**

Run: `flutter test test/design/ test/design_kit_guard_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/core/design lib/app lib/features test/design
git commit -m "feat(design): metric colour tokens and no literal colours in features"
```

### Task 2: Borderless cards and the type scale in the theme

**Files:**
- Modify: `apps/mobile/lib/core/design/beyondrep_theme.dart` (`cardTheme`, `textTheme`)
- Modify: `apps/mobile/lib/core/design/page_header.dart:26-29` (drop literal 35 / −2.2), `apps/mobile/lib/core/design/section.dart:26-28`
- Modify every literal in features: `watch_workout_mirror_page.dart:273,524`, `workout_history_detail_page.dart:149,519`, `muscle_map.dart:280`, `account_sign_in_page.dart:65`, `exercise_detail_page.dart:160`, `workout_edit_page.dart:369`, `activity_session_body.dart:224`, `train_page.dart:295,328,336`, `active_workout_page.dart:699,1271,1311`, `health_card_frame.dart:269,271`
- Test: `apps/mobile/test/design/theme_scale_test.dart`, `apps/mobile/test/design/literal_type_guard_test.dart`

**Interfaces:**
- Produces: theme text roles that later tasks and stages use by name: `headlineLarge` 34 w800 letterSpacing −0.8 (page title); `titleLarge` 20 w800 −0.5 (section heading); `titleMedium` 17 w700 (card and sheet title); `bodyMedium` 15; `bodySmall` 13; `labelMedium` 13; `labelSmall` 12. Card shape: `RoundedRectangleBorder(borderRadius: 22)` with `BorderSide.none`.

- [ ] **Step 1: Write the failing tests**

`theme_scale_test.dart`, for both brightnesses:
- `cards have no border`: `(theme.cardTheme.shape as RoundedRectangleBorder).side == BorderSide.none` and radius `BorderRadius.circular(22)`.
- `type roles`: `headlineLarge` fontSize 34 weight w800; `titleLarge` 20 w800; `titleMedium` 17 w700; `bodyMedium` 15; `bodySmall` 13; `labelSmall` 12.
- `PageHeader title uses headlineLarge as is`: pump `PageHeader(title: 'Today')`, the title `Text` style fontSize is 34.

`literal_type_guard_test.dart`: no `fontSize:` and no `letterSpacing:` in `lib/features` `.dart` files. (Font weights are not guarded in this stage.)

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/design/theme_scale_test.dart test/design/literal_type_guard_test.dart`
Expected: FAIL (border present, sizes differ, guard lists the 17 literals).

- [ ] **Step 3: Implement**

Set the card theme and text roles. Replace each feature literal with the closest role: sizes 17 → `titleMedium`, 13 → `bodySmall`, 12 → `labelSmall`, 26 → handled in Task 4 (`HealthValue` moves to `NsMetricValue`; until then use `headlineSmall` without overrides); drop letter-spacing overrides (the +1 / +1.4 table-head and Front/Back labels become `labelSmall` muted; the −1 / −2 big numbers keep their role's default). `PageHeader` and `SectionHeading` use their roles without size or spacing overrides.

- [ ] **Step 4: Run the theme tests and the widget tests that measure layout**

Run: `flutter test test/design/ test/today test/train/train_header_text_scale_test.dart test/train/train_routine_list_test.dart test/progress/progress_wide_layout_test.dart`
Expected: PASS. If a geometry test fails only because the header grew 1 dp or a border went away, update its expected number and say so in the commit message; anything else is a real regression.

- [ ] **Step 5: Commit**

```bash
git commit -am "feat(design): borderless cards and one type scale in the theme"
```

### Task 3: `NsMetricValue`

**Files:**
- Create: `apps/mobile/lib/core/design/metric_value.dart`
- Test: `apps/mobile/test/design/metric_value_test.dart`

**Interfaces:**
- Consumes: `NsMetric`, `ThemeData.metricColor` (Task 1).
- Produces:
  ```dart
  enum NsMetricSize { large, medium, small } // 34, 24, 17
  class NsMetricValue extends StatelessWidget {
    const NsMetricValue(this.value, {this.unit, this.metric, this.size = NsMetricSize.medium, this.semanticsLabel, super.key});
    final String? value;      // null → muted "—"
    final String? unit;       // drawn after the value at 0.55 × size, same colour and weight
    final NsMetric? metric;   // null → ink
    final NsMetricSize size;
    final String? semanticsLabel; // overrides the spoken text
  }
  ```

- [ ] **Step 1: Write the failing tests**

- `value and unit in the metric colour`: dark theme, `NsMetricValue('54', unit: 'bpm', metric: NsMetric.heart)`; both text runs have colour `#FF6B6B`; value fontSize 24, unit fontSize `24 * 0.55`; both weight w700; value has `FontFeature.tabularFigures()`.
- `sizes`: large 34, small 17.
- `no metric is ink`: colour equals `theme.colorScheme.onSurface`.
- `missing value`: `NsMetricValue(null, unit: 'kg', metric: NsMetric.training)` shows "—" in `theme.mutedColor`, shows no "kg", semantics label "No data".
- `reads as one phrase`: `find.bySemanticsLabel('54 bpm')` finds one node for the heart example; with `semanticsLabel: '54 beats per minute'` that label wins.
- `wraps at 2x text in a narrow box`: in a 150 dp wide box at `TextScaler.linear(2)`, `NsMetricValue('12,400', unit: 'kg', metric: NsMetric.training)` throws no overflow (`tester.takeException()` is null).

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/design/metric_value_test.dart`
Expected: FAIL (file missing).

- [ ] **Step 3: Implement** with `Text.rich` inside a `Wrap`-free layout: one `Text.rich` of two spans (value, thin space, unit) so the unit wraps with the line, wrapped in `Semantics(label: …, excludeSemantics: true)`. Add the widget to the kit table in `docs/DESIGN_SYSTEM.md`.

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/design/metric_value_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/core/design/metric_value.dart test/design/metric_value_test.dart docs/DESIGN_SYSTEM.md
git commit -m "feat(design): NsMetricValue for every headline number"
```

### Task 4: Existing value widgets render through `NsMetricValue`, one trend style, metrics at call sites

**Files:**
- Modify: `apps/mobile/lib/core/design/stats.dart` (`StatTile`), `apps/mobile/lib/features/health/widgets/health_card_frame.dart` (`HealthValue`), `apps/mobile/lib/features/health/widgets/detail_layout.dart` (`DetailStat`, `DetailRow`), `apps/mobile/lib/features/progress/progress_page.dart` (`_Fact`, `_SummaryCard`)
- Modify call sites: the 10 `StatTile` uses (`today_health_row.dart`, `progress_page.dart`, `workout_history_detail_page.dart`) and 15 `HealthValue` uses (grep `HealthValue(`)
- Test: `apps/mobile/test/stats_widgets_test.dart` (extend), `apps/mobile/test/health/health_cards_test.dart` (extend)

**Interfaces:**
- Consumes: `NsMetricValue`, `NsMetric` (Tasks 1, 3); `NsTrendLabel`, `NsTrendTone` (existing `charts/trend_label.dart`).
- Produces: new optional `NsMetric? metric` on `StatTile`, `HealthValue`, `DetailStat`, `DetailRow`; `DetailStat` and `DetailRow` also gain `String? unit`. `StatTile` drops its own trend icon and literal green/red and renders `NsTrendLabel(direction: trend, tone: up → better, down → worse, flat → same, text: trendLabel)`.

Metric per call site (no other call-site changes):
- Progress: volume tile and volume facts → training; time tile and duration facts → time; completed workouts and working sets → training.
- Workout detail: duration → time; volume, sets → training; exercises → none; distance and pace → distance; heart rate → heart; kcal → activity; effort → none.
- Health and Today: sleep values → sleep; resting HR, HRV, VO2 max, walking HR → heart; steps, active kcal → activity; weight, body fat → body; energy score → energy.

- [ ] **Step 1: Write the failing tests**

- `stats_widgets_test.dart` `StatTile value uses its metric colour`: dark theme, `StatTile(label: 'Volume', value: '500', unit: 'kg', metric: NsMetric.training)` → value text colour `#D6FF60`; and it contains one `NsMetricValue`.
- `StatTile trend uses NsTrendLabel`: with `trend: NsTrend.up, trendLabel: '8%'` → finds `NsTrendLabel` with text "▲ 8%" and no `Icon(Icons.trending_up)`.
- `health_cards_test.dart` `resting HR value is heart red`: pump the heart card from the existing fixture in dark mode; the "54" text colour is `#FF6B6B`. Same for sleep "6h 12m" → `#C1A9FF`, steps "8,214" → `#FFA24A`, weight "78.4" → `#FF8AC2`.
- `missing stays muted`: a `HealthValue(null, metric: NsMetric.heart)` shows "—" in `mutedColor`.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/stats_widgets_test.dart test/health/health_cards_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement** the widget changes and the call-site `metric:` arguments listed above. Where a call site today passes a unit inside the value string and the widget already has a `unit` slot, leave it (splitting strings is screen-stage work).

- [ ] **Step 4: Run the affected suites**

Run: `flutter test test/stats_widgets_test.dart test/health test/today test/progress`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git commit -am "feat(design): value widgets use NsMetricValue and metric colours"
```

### Task 5: One set of formats

**Files:**
- Create: `apps/mobile/lib/core/formats.dart`
- Modify: `apps/mobile/lib/features/progress/domain/workout_history_models.dart:37` (`formatWorkoutDay` removed), `apps/mobile/lib/features/progress/domain/progress_overview.dart:179-193` (`formatDurationShort`, `formatDurationClock` removed), `apps/mobile/lib/features/health/health_format.dart:56-62` (`formatDuration` delegates), and their callers (`grep -rn "formatWorkoutDay\|formatDurationShort\|formatDurationClock\|formatDuration(" lib`)
- Modify: `apps/mobile/lib/features/progress/workout_history_detail_page.dart:135,526` (time of day and the "(UTC±hh:mm)" suffix)
- Test: `apps/mobile/test/core/formats_test.dart`, plus existing tests that assert old strings

**Interfaces:**
- Produces, in `lib/core/formats.dart`:
  - `String formatDayLabel(DateTime local, {required DateTime today})` → "Today", "Yesterday", "Tue 24 Nov", "Tue 24 Nov 2025".
  - `String formatTimeOfDay(DateTime local, {required bool use24h})` → "18:05" or "6:05 PM".
  - `String formatElapsedClock(Duration d)` → "0:42", "47:12", "1:17:32".
  - `String formatTotalDuration(Duration d)` → "45m", "1h 3m", "1h 15m", "2h".
  - `String formatDistanceValue(int meters)` → "5.20" (unit "km" passed separately to `NsMetricValue`).
- `formatDistanceKm` in `activity_format.dart` stays (it already gives "5.20 km") and becomes `'${formatDistanceValue(m)} km'`.

- [ ] **Step 1: Write the failing tests** (`formats_test.dart`)

- `formatDayLabel`: today 2026-12-01 → `2026-12-01` "Today", `2026-11-30` "Yesterday", `2026-11-24` "Tue 24 Nov", `2025-12-31` "Wed 31 Dec 2025".
- `formatTimeOfDay`: 18:05 → "18:05" with `use24h: true`, "6:05 PM" with false; 00:07 → "00:07" / "12:07 AM".
- `formatElapsedClock`: 42 s "0:42", 47 min 12 s "47:12", 1 h 17 min 32 s "1:17:32".
- `formatTotalDuration`: 45 min "45m", 63 min "1h 3m", 75 min "1h 15m", 120 min "2h", 30 s "0m".
- `formatDistanceValue`: 5200 → "5.20", 999 → "1.00".

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/core/formats_test.dart`
Expected: FAIL (file missing).

- [ ] **Step 3: Implement and migrate callers.** Progress and workout detail dates use `formatDayLabel(day, today: <the page's existing clock>)`; elapsed times of one workout use `formatElapsedClock`; totals and sleep use `formatTotalDuration`; workout detail times use `formatTimeOfDay(…, use24h: MediaQuery.alwaysUse24HourFormatOf(context))` and show the "(UTC±hh:mm)" suffix only when the workout's offset differs from the phone's current offset. Update every test that asserted an old string (for example "22/10/2026", "00:30:00", "1h 03m"), changing only the expected text.

- [ ] **Step 4: Run to verify**

Run: `flutter test test/core/formats_test.dart test/progress test/health test/today test/watch`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git commit -am "feat(core): one set of date, time, duration and distance formats"
```

### Task 6: Nothing sits under the floating nav

**Files:**
- Modify bottom padding to `navClearedBottomPadding(context)` in: `features/today/today_page.dart:183`, `features/progress/progress_page.dart:84,396`, `features/progress/workout_history_detail_page.dart:126`, `features/progress/outside_workout_detail_page.dart:90`, `features/health/health_page.dart:100`, `features/health/widgets/detail_layout.dart:49`, `features/health/detail/health_terms_page.dart:47`, `features/account/account_sync_page.dart:210`, `features/train/exercise_detail_page.dart:167`, `features/sync/workout_conflict_review_page.dart:177`
- Modify: `features/train/exercise_catalog_page.dart:311-316` (the add button's bottom offset is `navClearedBottomPadding(context) - 12` so it sits above the nav)
- Test: `apps/mobile/test/design/nav_clearance_test.dart`

**Interfaces:**
- Consumes: `navClearedBottomPadding` (existing, `core/design/layout.dart`).

- [ ] **Step 1: Write the failing test**

`nav_clearance_test.dart`: a static check over the listed page files. For each, the file contains `navClearedBottomPadding(`. Plus one widget test: pump Health inside `AdaptiveShell` at 390×844 using the Health page test's fakes (`test/health/health_page_test.dart` `pumpPage` setup), scroll to the end, and assert the bottom of the last text is above the top of `FloatingNavBar`.

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/design/nav_clearance_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement** the padding changes.

- [ ] **Step 4: Run**

Run: `flutter test test/design/nav_clearance_test.dart test/health test/progress test/account test/train/exercise_catalog_page_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git commit -am "fix(ui): every page clears the floating nav"
```

### Task 7: Documentation, release checks and screenshots

**Files:**
- Modify: `docs/DESIGN_SYSTEM.md` (new "Metric colours" section with the spec's table, rules and contrast figures; card and type rules; light canvas token; the calm rule "One accent job" rewritten: lime marks the one primary action and the selected tab, and in dark mode training data; data takes its metric colour; kit table rows for `NsMetricValue`, `NsMetric`, `formats.dart`; the outlined-card wording removed)
- Modify: `docs/RELEASE.md` (a "Card refresh stage 1" device-check list: light and dark on iPhone and Android, 2x text, tablet; numbers coloured on Today, Health, Progress, workout detail; nothing under the nav; times follow the 24-hour setting)
- Modify: `docs/ROADMAP.md` (card refresh stage 1 implemented in source, stages 2 to 6 pending)

- [ ] **Step 1: Write the docs.** Copy the colour table and rules from the spec word for word.

- [ ] **Step 2: Full checks**

Run, from `apps/mobile`: `dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test`
Then from the repository root: `python3 -m unittest discover -s tool -p 'test_*.py'`
Expected: all pass. Record the test count.

- [ ] **Step 3: Screenshots for the PR.** Apply the screenshot harness from project files `visual-refresh/shots/` (a throwaway patch, never committed), capture Today, Progress, workout detail, Health, Train and the logger in light and dark at 390 dp, plus Today at 1194 dp, and save them to project files `visual-refresh/stage-1/`. Revert the harness.

- [ ] **Step 4: Commit**

```bash
git add docs
git commit -m "docs: metric colours, card and type rules, stage 1 release checks"
```
