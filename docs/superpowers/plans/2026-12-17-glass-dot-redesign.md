# Glass and dot-matrix redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Give the phone app frosted-glass surfaces and a few dot-matrix numbers and textures, with the copper palette and every readable number unchanged.

**Architecture:** Two new kit pieces in `apps/mobile/lib/core/design/` (`NsGlass`, `NsDotNumber`, plus a `NsDotGrid` painter) land first in their own PR. Later PRs only swap existing widgets for them, one screen group per PR. Dots are drawn by a `CustomPainter` from a 5x7 glyph table, not a font file, so there is no asset, no licence and semantics are trivial.

**Tech Stack:** Flutter 3.47.7, `dart:ui` `ImageFilter.blur` (already used in `lib/app/floating_nav_bar.dart`), Riverpod, flutter_test. No new dependency.

**Spec:** GitHub issue #218; prototype `docs/design/glass-dot/prototype.html` on branch `claude/project-thread-k3r0wi` (brought into `main` by PR 1).

## Global Constraints

- Copper palette unchanged: dark bg `#171513`, surface `#23211F`, accent `#E49160`; light copper `#A05228`. Existing metric colours stay.
- Three tabs only (Today, Train, Progress). Today top (Next card, then Start activity) is not redesigned.
- Plain text, unchanged: set rows, weights, reps, volume, time, settings, Health values. Dot numbers only for: rest countdown, Energy score, PR badge, brand mark (watch-follow elapsed time on the phone mirror counts only if PR 3 stays small).
- Glass only on: tab bar, `showNsSheet` sheets, rest bar, logger stats strip, Energy hero. No blur over scrolling lists.
- Features never call `BackdropFilter` or `CustomPaint` dot code directly; they use the kit. Guard tests stay green; fix code, not guards.
- Dot number has a text semantics label of the real value and falls back to plain text at text scale above 1.3 or when it would not fit.
- Glass falls back to a solid tinted surface under `MediaQuery.disableAnimations` and `highContrast`, and when `NsGlass.blurEnabled` is false (one switch, see Open decisions).
- Light and dark, phone and tablet (two columns from 840 dp), split screen, 200% text, reduced motion. UI only: no DB job, no data change, watches and widgets untouched. Synthetic data only.
- Every PR: AGENTS.md checklist (why, changed behavior, data ownership, privacy, offline, light/dark/tablet screenshots next to the prototype, tests run, rollback, deferred, deploy order "none"). Adi merges; nothing is merged by the agent.

## Review Focus

- Text scale 2.0 on a dot number: plain-text fallback, never clipped (PR 1 test).
- Screen reader on a dot number: reads "1:30", not dots (PR 1 test).
- Rest countdown crossing 9:59 to 10:00 and hitting 0:00: widths and glyphs stay correct (PR 3 test).
- Reduce motion / high contrast: solid fallback, no blur, text contrast still meets `nav_contrast_test.dart` style checks (PR 1, PR 2 tests).
- Sheet with a long scrolling list inside glass: list is not blurred, scrolling stays smooth (PR 2 device check).
- Missing Energy score: stays a muted "—", never shown as zero dots (PR 3 test).

## Open decisions for Adi (recommendations in bold)

1. Dot font vs painter: **painter** (no asset). The issue says "own dot font"; same look, simpler.
2. Low-end Android detection: there is no signal today and device_info_plus would be a new dependency. **Ship blur everywhere except reduce-motion/high-contrast, with the single `NsGlass.blurEnabled` switch, and decide on the measured device check whether to default it off on Android.** Alternative: glass on iOS only at first.
3. Watch-follow elapsed time in dots: **skip in PR 3** (it sits in the live mirror where readability matters most); revisit after device check.

---

### PR 1: Kit (glass, dot number, dot grid, docs, ADR)

**Files:**
- Create: `lib/core/design/glass.dart`, `lib/core/design/dot_number.dart`, `lib/core/design/dot_grid.dart`, `test/design/glass_test.dart`, `test/design/dot_number_test.dart`, `test/design/dot_grid_test.dart`, `docs/adr/0029-glass-and-dot-matrix-design.md`, `docs/design/glass-dot/` (copied from the prototype branch)
- Modify: `lib/core/design/beyondrep_theme.dart` (glass tint, border and dot colours as theme getters), `docs/DESIGN_SYSTEM.md` (new "Glass and dot-matrix" section, calm-rules note that dot numbers are the one exception to "numbers stay plain"), `docs/REPOSITORY_LAYOUT.md` if it lists `docs/design/`

**Interfaces:**
- Produces: `class NsGlass extends StatelessWidget { const NsGlass({required Widget child, double radius = 20, EdgeInsetsGeometry padding = EdgeInsets.zero, Key? key}); static bool blurEnabled = true; }` returns blur+tint+1 px border when allowed, else a solid `Color` surface with the same border.
- Produces: `class NsDotNumber extends StatelessWidget { const NsDotNumber(String value, {required double dotSize, Color? color, String? semanticsLabel, Key? key}); }` supports digits, `:`, `.`, `%`, `-`, space; unsupported character or text scale > 1.3 renders a plain `Text`.
- Produces: `class NsDotGrid extends StatelessWidget { const NsDotGrid({required int columns, required int rows, required Color Function(int col,int row) colorAt, double dot = 3, double gap = 3, Key? key}); }` (used in PR 4; also the chart backdrop).
- Theme getters on `ThemeData`: `glassTintColor`, `glassBorderColor`, `dotOffColor`.

- [ ] **Step 1: Failing tests.** `glass_test.dart`: with default media query it builds a `BackdropFilter`; with `disableAnimations: true`, with `highContrast: true`, and with `NsGlass.blurEnabled = false` it builds none and the child is still found. `dot_number_test.dart`: `NsDotNumber('1:30', dotSize: 4)` has semantics label `1:30` and no visible `Text` at scale 1.0; at `textScaler: TextScaler.linear(2.0)` it renders `Text('1:30')`; unsupported `'a'` renders plain text; custom `semanticsLabel` wins. `dot_grid_test.dart`: paints `columns*rows` cells and is excluded from semantics.
- [ ] **Step 2: Run** `flutter test test/design/glass_test.dart test/design/dot_number_test.dart test/design/dot_grid_test.dart`; expected FAIL, files missing.
- [ ] **Step 3: Implement** the three widgets and theme getters at the signatures above. 5x7 glyph table as `const Map<String, List<int>>` of row bitmasks in `dot_number.dart`. Dot colour = `color ?? theme.colorScheme.primary`, off dots at `dotOffColor` only where a number is drawn (no ghost grid on numbers). Respect light/dark.
- [ ] **Step 4: Docs.** Write ADR 0029 (decision: glass on six surfaces, dot numbers on four, readable numbers stay plain, painter not font, fallback rules, performance switch). Add the DESIGN_SYSTEM section and update the calm rules sentence; copy `docs/design/glass-dot/` from the prototype branch.
- [ ] **Step 5: Verify** `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test` (all, incl. `design_kit_guard_test`, `calm_ui_guard_test`, literal guards) pass. Python `tool/` tests if `docs/` layout test pins paths: `python3 -m unittest discover -s tool -p 'test_*.py'`.
- [ ] **Step 6: Commit and open PR** (nothing uses the kit yet, so no visible change; screenshots are a widget-gallery golden of the three pieces in light and dark).

### PR 2: Glass on tab bar, sheets and rest bar

**Files:**
- Modify: `lib/app/floating_nav_bar.dart` (replace its own `BackdropFilter` with `NsGlass`), `lib/core/design/dialogs.dart` (`showNsSheet`, `showNsActionSheet`, `showNsInputSheet` surfaces use `NsGlass`; theme sheet colour made translucent), `lib/features/train/rest_bar.dart` (card wrapped in `NsGlass`), `docs/RELEASE.md` (device checks "Glass surfaces")
- Test: `test/design/nav_contrast_test.dart` (extend), `test/design/nav_clearance_test.dart` (must still pass), `test/train/rest_bar_test.dart` (existing; add glass present case), new `test/design/sheet_glass_test.dart`

**Interfaces:** Consumes `NsGlass` from PR 1. Produces nothing new.

- [ ] **Step 1: Failing tests.** Nav bar and rest bar contain an `NsGlass`; `showNsSheet` content is inside `NsGlass`; with `disableAnimations` no `BackdropFilter` in any of them; nav item label contrast over the dark and light glass tint stays at or above the ratio `nav_contrast_test.dart` already asserts.
- [ ] **Step 2: Run** the four test files; expected FAIL.
- [ ] **Step 3: Implement** the swaps. Keep tab bar geometry and tap targets identical (`nav_clearance_test`). Sheets blur their own background only, never the list inside.
- [ ] **Step 4: Verify** format, analyze, full `flutter test`. Screenshots (light, dark, tablet 1024) of tab bar, a sheet and rest bar via Playwright/emulator-less golden renders next to the prototype PNGs.
- [ ] **Step 5: Commit, PR.** RELEASE.md gate: scroll a long list under the tab bar on a low-end Android and an iPhone, note frame feel; if poor, flip `NsGlass.blurEnabled` for Android in a one-line follow-up.

### PR 3: Dot-matrix hero numbers (rest countdown, Energy score, PR badge, brand mark)

**Files:**
- Modify: `lib/features/train/rest_bar.dart` (clock via `NsDotNumber`, keeps time colour), `lib/features/health/widgets/today_energy_card.dart` and the Health Energy hero (score via `NsDotNumber`; hero on `NsGlass`), the PR `NsTag` used in `workout_history_detail_page.dart` (PR text kept plain inside the tag; dot mark only on the badge icon area), brand mark where the app shows the wordmark (sign-in page header), `docs/RELEASE.md`
- Test: `test/train/rest_bar_test.dart`, `test/health/today_energy_card_test.dart` (existing names; extend), new `test/design/dot_number_clock_test.dart`

**Interfaces:** Consumes `NsDotNumber`, `NsGlass`. Rest clock string format unchanged (`m:ss`, from the existing formatter).

- [ ] **Step 1: Failing tests.** Rest bar with 90 s shows semantics `1:30` and an `NsDotNumber`; 599 to 600 s and 0 s render correct text; "Rest paused"/"Rest done" captions still present. Energy card with score 72 has semantics "72"; null score shows a muted "—" `Text`, no dots. 200% scale falls back to plain text in both.
- [ ] **Step 2: Run**; expected FAIL.
- [ ] **Step 3: Implement** the swaps; the existing rest tick drives repaint (no new timer).
- [ ] **Step 4: Verify** format, analyze, full tests; screenshots light/dark/tablet; check that existing wording guards and `metric_value_width_test` pass.
- [ ] **Step 5: Commit, PR.**

### PR 4: Dot textures (muscle recovery map, goal rows)

**Files:**
- Modify: `lib/features/progress/muscle_map.dart` (530 lines; add a dot rendering of the existing region paths by sampling a `NsDotGrid` masked by the current fatigue colours, selected behaviour and legend unchanged; the workout page's `WorkoutMusclesCard` uses the same widget so it follows), the small steps and sleep goal progress rows in `lib/features/health/widgets/`, chart backdrop dots in `lib/core/design/charts/`, `docs/RELEASE.md`
- Test: `test/progress/muscle_map_test.dart` (existing; extend), new `test/design/goal_row_dots_test.dart`

**Interfaces:** Consumes `NsDotGrid`. Muscle level to colour mapping stays the existing fatigue colours (sand, copper, brick).

- [ ] **Step 1: Failing tests.** Every muscle that has a level still reports that level in semantics; tapping a muscle region still selects it; a goal row at 6,000 of 10,000 steps lights 60% of dots and its semantics read "6,000 of 10,000 steps"; chart backdrop is excluded from semantics.
- [ ] **Step 2: Run**; expected FAIL.
- [ ] **Step 3: Implement.** Precompute the dot mask once per size (cache by size and brightness); no per-frame path hit tests. Low-end budget: at most about 2,500 dots per map.
- [ ] **Step 4: Verify** format, analyze, full tests, screenshots for both views (front, back) light/dark/tablet.
- [ ] **Step 5: Commit, PR.**

### PR 5: Logger stats strip, evidence and release gates

**Files:**
- Modify: `lib/features/train/session_stats_strip.dart` (strip on `NsGlass`; numbers stay plain), `docs/RELEASE.md` (consolidated "Glass and dot-matrix" device checks: reduce motion, 200% text, low-end Android, TestFlight iPhone, tablet), `docs/ROADMAP.md`
- Test: `test/train/session_stats_strip_test.dart`

- [ ] **Step 1: Failing test.** Strip is inside `NsGlass`; Volume, Sets and mini body map text stay plain `Text`.
- [ ] **Step 2: Run**; expected FAIL.
- [ ] **Step 3: Implement** the wrap; collect before/after screenshots of all stages into `/mnt/project-files/glass-dot-build/` for Adi.
- [ ] **Step 4: Verify** full checks as above.
- [ ] **Step 5: Commit, PR.**

## Self-review

- Spec coverage: glass surfaces (PR 2, 5), dot hero numbers (PR 3), dot textures (PR 4), kit, ADR, DESIGN_SYSTEM (PR 1), screenshots and RELEASE gates (each PR, consolidated PR 5). Today top untouched; watches and widgets untouched.
- Issue stage 5 ("screenshots") becomes part of every PR plus a final gate PR, not a separate screenshot-only PR.
- Checks I cannot run here: iOS/Android device builds and low-end performance; they are recorded as not run in each PR.
