# Copper palette Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace lime and the cool blue-grey neutrals with Adi's copper palette on phone, Apple Watch, Wear OS and the home screen widgets.

**Architecture:** Colour values only. Each platform already keeps its colours in one or two token files; tasks swap those values, move the last phone literals into tokens, add a training copper ramp for charts, and update the tests and docs that pin the old values. No layout, copy, data or protocol change.

**Tech Stack:** Flutter 3.47.7 (Dart), SwiftUI (watchOS, iOS WidgetKit), Kotlin/Compose (Wear OS, Android Glance widgets), Python `tool/` tests.

**Spec:** `docs/superpowers/specs/2026-12-07-copper-palette-design.md`

## Global Constraints

- Dark: canvas `#171513`, surface `#23211F`, soft `#2D2A27`, border `#383431`, ink `#F5F3F0`, muted `#B5AA9F`, accent copper `#E49160`, on-accent `#171513`, accent soft `#382C25`.
- Light: canvas `#F5F0EA`, surface `#FFFFFF`, soft `#F4EEE7`, ink `#2A1F18`, muted `#6F5F54`, border `#E6DACD`, primary `#A05228`, on-primary white, accent soft `#FAEBDF`, accent text on accent soft `#8F4A24`.
- Metric colours: training dark `#E49160` / light `#A05228`; activity dark `#9BD27E` / light `#3F7A22`; time, distance, heart, energy, sleep, body unchanged.
- Training chart ramp (low, mid, high): dark `#7A533C`, `#A76E4C`, `#E49160`; light `#E9CDB8`, `#C98A63`, `#A05228`.
- Pace steady `#E8C8A0`; pace fast, easy, slow unchanged. Route line dark `#E49160`, light `#A05228`.
- Semantic colours unchanged: caution amber, destructive red, heart red, energy mint.
- Every dark neutral is warm: red ≥ green ≥ blue and red > blue.
- Text pairs pass WCAG AA 4.5:1. Never modify `prototypes/performance-v2/`. No website or app icon change.
- Run `dart format`, `flutter analyze` and the tests named in each task from `apps/mobile`. Widget tests need `libobjectbox.so` (see `.github/workflows/mobile_ci.yml`). Swift and Android `:app` only run on CI: say so.

## Review Focus

- Text on copper buttons in light mode (white on `#A05228`) and dark mode (`#171513` on `#E49160`): pinned in Task 1.
- The `Next` tag and selected chip text on accent soft in both modes: pinned in Task 1.
- Training calendar cells: day numbers stay readable on every ramp level (`_ink` picks black or white by brightness): pinned in Task 2.
- A leftover lime or blue-grey literal somewhere outside the token files: Task 1 adds a guard over `lib/`; Task 4 greps the native trees.
- Activity steps green next to energy mint on Today and Health: checked on the screenshots in Task 5.

---

### Task 1: Phone tokens, metric colours and warmth guard

**Files:**
- Modify: `apps/mobile/lib/core/design/beyondrep_theme.dart` (palette values; rename `lime` to `copper`; add `accentTextLight = #8F4A24`, `avatarFillLight`, `avatarBorderLight` tokens as needed)
- Modify: `apps/mobile/lib/core/design/page_header.dart:44-53,396` (literals to tokens), `apps/mobile/lib/app/floating_nav_bar.dart`, every other `BeyondRepPalette.lime` use
- Test: `apps/mobile/test/design/metric_colors_test.dart`, new `apps/mobile/test/design/palette_warmth_test.dart`, `apps/mobile/test/stats_widgets_test.dart:62`, `apps/mobile/test/core/design/charts/trend_label_test.dart:76`, `apps/mobile/test/design/literal_colour_guard_test.dart`

**Interfaces:**
- Produces: `BeyondRepPalette.copper` (replaces `lime`), all Global Constraints values in `BeyondRepPalette`; `theme.colorScheme.primary` = copper (dark) / `#A05228` (light).

- [ ] **Step 1: Write failing tests**
  - `metric_colors_test.dart`: surfaces lists become dark `[#23211F, #171513, #2D2A27]` and light `[#FFFFFF, #F5F0EA, #F4EEE7]`; add `expect(dark.metricColor(NsMetric.training), Color(0xFFE49160))`, light `Color(0xFFA05228)`, activity `0xFF9BD27E` / `0xFF3F7A22`.
  - `palette_warmth_test.dart`: test `'dark neutrals are warm'` over `darkCanvas, darkSurface, darkSoft, darkBorder, darkMuted, navInactiveDark` asserting `r >= g && g >= b && r > b`; test `'on-accent text passes AA'`: contrast(`colorScheme.onPrimary`, `colorScheme.primary`) ≥ 4.5 in both brightnesses; test `'accent text on accent soft passes AA'`: dark copper on `#382C25`, light `#8F4A24` on `#FAEBDF` ≥ 4.5. Reuse the contrast helper from `metric_colors_test.dart` (move it to `test/support/contrast.dart`).
  - `literal_colour_guard_test.dart`: add a case that fails if any file in `lib/` outside `core/design/beyondrep_theme.dart` and `core/design/charts/sleep_stages.dart` contains `Color(0x`.
  - Update `stats_widgets_test.dart` and `trend_label_test.dart` expectations to the copper token.
- [ ] **Step 2: Run** `flutter test test/design test/stats_widgets_test.dart test/core/design/charts/trend_label_test.dart` — expect the new cases to FAIL.
- [ ] **Step 3: Implement** the token values, the `copper` rename, the page header avatar and tag literals as tokens (light tag text `#8F4A24`, avatar fill accent soft, border light border), warm nav and hero values (builder's choice within the warmth rule; nav active light uses accent soft and `#8F4A24`).
- [ ] **Step 4: Run** the same tests, then the full `flutter test` — PASS. Fix any other test pinning a changed value by updating the expectation to the token, never weakening a guard.
- [ ] **Step 5:** `dart format`, `flutter analyze`, commit `feat(design): copper palette tokens`.

### Task 2: Training copper ramp in charts

**Files:**
- Modify: `apps/mobile/lib/core/design/metric_colors.dart` (add ramp), `apps/mobile/lib/core/design/stats.dart:142-152` (`NsMonthCalendar._fill`), `apps/mobile/lib/features/progress/progress_page.dart:~480` (strength trend segments)
- Test: `apps/mobile/test/design/metric_colors_test.dart`, the calendar and Progress tests that pin fills

**Interfaces:**
- Consumes: Task 1 tokens.
- Produces: `enum NsTrainingShade { low, mid, high }` and `Color ThemeData.trainingShade(NsTrainingShade shade)` in `metric_colors.dart`.

- [ ] **Step 1: Failing tests:** `trainingShade` returns the six ramp values from Global Constraints; `NsMonthCalendar` level 1, 2, 3 fill equals low, mid, high (level 0 unchanged); strength trend: the last bar is `high`, earlier bars `mid`; a calendar day number on each level has contrast ≥ 4.5 against its fill.
- [ ] **Step 2: Run** them — FAIL.
- [ ] **Step 3: Implement** `trainingShade`, use it in `_fill` (drop `_alphas`) and in the strength trend segments.
- [ ] **Step 4: Run** the tests and full `flutter test` — PASS.
- [ ] **Step 5:** format, analyze, commit `feat(design): copper ramp for training charts`.

### Task 3: Route map and pace colours

**Files:**
- Modify: `apps/mobile/lib/core/design/beyondrep_theme.dart` (`paceSteady`, `mapRoute*`, `mapLandDark`, `mapMarkerInk`, `mapRouteOutlineDark`), `apps/mobile/lib/features/progress/activity_route_map.dart:36` (doc comment), `apps/mobile/assets/map/route_dark.json` (warm the pure and blue greys: land, roads, buildings, labels; keep water blue)
- Test: `apps/mobile/test/progress/activity_route_map_test.dart:117-119,275-322,642,701-704`

**Interfaces:**
- Consumes: Task 1 tokens. `routePaceColor(double?)` keeps its signature.

- [ ] **Step 1: Failing tests:** replace `_lime` with `_copper = Color(0xFFE49160)` for the dark route line, glow and start marker; `_canvas = Color(0xFF171513)`; `routePaceColor(null)` and `routePaceColor(1/3)` equal `Color(0xFFE8C8A0)`; the 1/6 lerp is between fast green and that sand.
- [ ] **Step 2: Run** `flutter test test/progress/activity_route_map_test.dart` — FAIL.
- [ ] **Step 3: Implement** the token changes and the dark style JSON greys.
- [ ] **Step 4: Run** the map tests and full `flutter test` — PASS.
- [ ] **Step 5:** format, analyze, commit `feat(map): copper route and warm dark map`.

### Task 4: Apple Watch, Wear OS and home screen widgets

**Files:**
- Modify Apple Watch: `apps/watch_os/Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore/Look/WatchLook.swift` (training `0xE49160`, activity `0x9BD27E`, awake `0xB5AA9F`), `apps/watch_os/Sources/Features/Design/Palette.swift` (canvas, surface, ink, secondary, `performance` → copper, accentSoft `0x382C25`), `apps/watch_os/Sources/Features/Design/Components.swift` (comments; text on the copper button is canvas), `apps/watch_os/Sources/Widgets/ComplicationViews.swift`
- Test: `apps/watch_os/Packages/BeyondRepWatchCore/Tests/BeyondRepWatchCoreTests/WatchLookTests.swift`
- Modify Wear OS: `apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/look/WatchLook.kt`, `apps/wear_os/app/src/main/java/in/beyondrep/wear/ui/Palette.kt`, `.../tiles/TileLayouts.kt`, `.../complication/ComplicationDataMapper.kt` (comment), `apps/wear_os/app/src/main/res/drawable/tile_preview_*.xml`
- Test: `apps/wear_os/core/src/test/kotlin/in/beyondrep/wear/core/look/WatchLookTest.kt`
- Modify widgets: `apps/mobile/ios/BeyondRepWidgets/Theme.swift`, `apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/widgets/ui/Theme.kt`, `apps/mobile/android/app/src/main/res/values/widget_colors.xml`, `.../values-night/widget_colors.xml`
- Test: `tool/test_widget_embedding.py:260`

**Interfaces:**
- Consumes: Global Constraints values only (watches dark values; widgets dark and light pairs: surface, ink, inkSecondary, track = muted at 0x40, training, activity).

- [ ] **Step 1: Failing tests:** `WatchLookTest.kt` and `WatchLookTests.swift` expect training `E49160`, activity `9BD27E`, awake `B5AA9F`; `test_widget_embedding.py` hex list becomes `("23211F", "FFFFFF", "E49160", "A05228", "4EE6B0", "0A7A58", "FFD18B", "896123")`.
- [ ] **Step 2: Run** `cd apps/wear_os && ./gradlew :core:test -Pbeyondrep.coreOnly=true` and `python3 -m unittest tool.test_widget_embedding` — FAIL. (Swift test runs on CI only.)
- [ ] **Step 3: Implement** the values in every listed file.
- [ ] **Step 4: Run** the same commands — PASS. Then `grep -rniE "D6FF60|0B0F13|171E24|A5B0B8|303F26|F5F7F6|172B22|586E62|3D7A12|FFA24A|A84E00|A4552A|F0E8DF" apps/watch_os apps/wear_os apps/mobile/ios apps/mobile/android apps/mobile/lib` returns nothing.
- [ ] **Step 5:** commit `feat(watch,widgets): copper palette on watches and widgets`.

### Task 5: Docs and screenshots

**Files:**
- Modify: `docs/DESIGN_SYSTEM.md` (palette, Metric colours table and contrast column, rules naming lime: "Training lime…", "One accent job", stage 5/6 rulings that say lime become copper; add the ramp and warmth rule), `docs/WEARABLES.md` (watch look values), `docs/RELEASE.md` (new "Copper palette" device checks: phone light and dark, tablet, Apple Watch, Wear OS app, tiles, complications, iOS and Android widgets), `docs/ROADMAP.md` if it names lime as current.

- [ ] **Step 1:** Update the docs. `grep -rn -i "lime" docs/DESIGN_SYSTEM.md docs/WEARABLES.md` returns only historical mentions.
- [ ] **Step 2:** Run `python3 -m unittest discover -s tool -p 'test_*.py'` and full `flutter test` — PASS.
- [ ] **Step 3:** Commit `docs: copper palette`.
- [ ] **Step 4 (controller):** Screenshots of Today, Progress, Health, Train, logger in light and dark with the throwaway harness in `visual-refresh/shots`, saved to `copper-palette/after/` in the project files; check Review Focus items by eye.
