# Fatigue levels on the muscle recovery map Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show Light, Moderate and Heavy fatigue in distinct colours (sand, copper, brick) on the phone body map, phone widgets and both watches, and make walks light-only with a 12 h recovery.

**Architecture:** One level rule (load 0..1: below 0.1 recovered, below 0.4 light, below 0.7 moderate, else heavy) implemented once per platform next to the existing recovery code: Dart `muscle_recovery.dart`, iOS widget core, Android widget content, Apple Watch core `WatchLook.swift`, Wear core `WatchLook.kt`. Native surfaces derive the level from `load_milli` (cut points 400 and 700) plus the existing `recovered` flag; no wire or contract change.

**Tech Stack:** Flutter 3.47.7 (Riverpod, CustomPainter), Swift (WidgetKit, SwiftUI, Swift packages), Kotlin (Glance, Wear Compose, ProtoLayout tiles).

**Spec:** `docs/superpowers/specs/2026-12-07-fatigue-levels-design.md`

## Global Constraints

- Cut points: recovered `< 0.1` (`recoveredBelow`, unchanged; wire `recovered` flag), light `< 0.4`, moderate `< 0.7`, heavy `>= 0.7`. On the wire: `load_milli < 400` light, `< 700` moderate, else heavy, when `recovered` is false.
- Colours, dark / light: light `#E8C8A0` / `#E3BE8E`; moderate `#E49160` / `#C0763F`; heavy `#DF5A42` / `#A3361F`. Watches are dark only.
- Recovered stays `onSurface` at alpha .2 on the phone; watch bars keep their current tracks.
- Walks: per session load `min(stimulus/10, 0.35)` fading over 12 h; all walks together capped at 0.35 per muscle; added to other load on that muscle, total capped at 1.
- Copy: legend "Recovered", "Light", "Moderate", "Heavy". List lines "Heavy: Quads, Glutes". Screen reader "Body map. Heavy fatigue: Quads, Glutes. Moderate fatigue: Chest. Light fatigue: Abs, Calves." and "Body map. No muscle group trained recently." Spoken row "Chest, heavy fatigue, 70 percent load". Level words in spoken text are lower case ("light fatigue").
- No `Color(0x` outside `beyondrep_theme.dart` (literal colour guard). No wire/contract, sync, backup or DB change. No uppercase eyebrows.
- Swift and Android `:app` / phone Kotlin only build on GitHub CI; run `:core` Wear tests and Flutter locally and say which checks were not run.

## Review Focus

- A muscle at exactly 0.4 or 0.7 (and `load_milli` 400 / 700): boundaries go to the higher level. Pinned in Tasks 1, 4, 5, 6, 7.
- A walk plus a strength session on the same muscle: walk adds to strength load, the strength part keeps its 72 h fade. Pinned in Task 1.
- Two walks the same day: never above 0.35. Pinned in Task 1.
- Custom groups that map to no drawn muscle ("Neck"): still listed under their level on the card. Pinned in Task 3.
- Large text on a phone: three level lines and four legend items wrap instead of overflowing. Pinned in Task 3.

---

### Task 1: Fatigue level and the walk rule (Dart domain)

**Files:**
- Modify: `apps/mobile/lib/features/progress/muscle_recovery.dart`
- Test: `apps/mobile/test/progress/muscle_recovery_test.dart`

**Interfaces:**
- Produces: `enum FatigueLevel { light, moderate, heavy }` with `String get label` ("Light", "Moderate", "Heavy"); top-level `FatigueLevel? fatigueLevelOf(double load)` (null when `load < recoveredBelow`); constants `moderateFrom = 0.4`, `heavyFrom = 0.7`, `walkLoadCap = 0.35`, `MuscleRecovery.walkWindow = Duration(hours: 12)`.

- [ ] **Step 1: Write failing tests**
  - `fatigueLevelOf`: 0.09 → null, 0.1 → light, 0.39 → light, 0.4 → moderate, 0.69 → moderate, 0.7 → heavy, 1.0 → heavy.
  - Replace "60 minute walk loads legs 0.3" (keep, still 0.3), and change "long walk is capped at 120 minutes" to expect `0.35` for both 120 and 300 minutes.
  - `walk is recovered after 12 hours`: walk finished 12 h ago → `loadOf(quads) == 0` and `groups` has no Quads entry above 0; finished 6 h ago, 60 min → `closeTo(0.15, .001)`.
  - `two walks never pass the walk cap`: two 120 min walks 1 h apart → quads `<= 0.35`.
  - `a walk adds to strength load`: a 10-set legs workout (catalogue quads snapshot, load 0.5 at its age) plus a 60 min walk now → quads `closeTo(0.5 + 0.3, .01)`.
  - `run is unchanged`: existing 45 min run test still 0.6.
- [ ] **Step 2:** `flutter test test/progress/muscle_recovery_test.dart` → the new tests FAIL.
- [ ] **Step 3: Implement.** In `fromWorkouts`, for `activity.kind == ActivityKind.walk` put the activity stimulus into a separate `walk` map instead of `fineStimulus`: per session `value = min(stimulus / 10, walkLoadCap) * _fade(age, walkWindow)`, `walk[m] = min(walk[m] + value, walkLoadCap)`. After the session loop, merge `fine[m] = min(1, fine[m] + walk[m])` before building `load` and `groups`. Strength sets in a walk session (none today) keep the normal path. Update the doc comment of `fromWorkouts`.
- [ ] **Step 4:** Run the file → PASS. Run `flutter test test/train` (plan fit reads loads) → PASS.
- [ ] **Step 5:** Commit `feat(progress): fatigue levels and light-only walks`.

### Task 2: Fatigue colour tokens

**Files:**
- Modify: `apps/mobile/lib/core/design/beyondrep_theme.dart` (`BeyondRepPalette`), `apps/mobile/lib/core/design/metric_colors.dart`, `docs/DESIGN_SYSTEM.md` (new "Fatigue levels" bullet beside the training ramp; update the `MuscleMap` sentence in the feature-level widgets paragraph)
- Test: `apps/mobile/test/design/metric_colors_test.dart`

**Interfaces:**
- Consumes: `FatigueLevel` (Task 1).
- Produces: palette constants `fatigueLightDark`, `fatigueModerateDark`, `fatigueHeavyDark`, `fatigueLightLight`, `fatigueModerateLight`, `fatigueHeavyLight`; `extension on ThemeData`: `Color fatigueColor(FatigueLevel level)` in `metric_colors.dart`.

- [ ] **Step 1: Failing test** `fatigueColor follows brightness`: dark returns `Color(0xFFE8C8A0)`, `Color(0xFFE49160)`, `Color(0xFFDF5A42)`; light `Color(0xFFE3BE8E)`, `Color(0xFFC0763F)`, `Color(0xFFA3361F)`. Plus `the three levels differ from each other and from the recovered fill` in both brightnesses.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Add the constants and `fatigueColor`. Importing `features/progress/muscle_recovery.dart` from `core/design` is not allowed if a layering guard forbids it; if so, move `FatigueLevel` into `lib/core/design/metric_colors.dart` and have Task 1 import it from there (keep `fatigueLevelOf` in `muscle_recovery.dart`). Check `test/design` guards before choosing.
- [ ] **Step 4:** `flutter test test/design` → PASS (literal colour and warmth guards included).
- [ ] **Step 5:** Commit `feat(design): fatigue level colours`.

### Task 3: Body map, legend, grouped list and screen reader

**Files:**
- Modify: `apps/mobile/lib/features/progress/muscle_map.dart`
- Test: `apps/mobile/test/progress/muscle_map_test.dart`

**Interfaces:**
- Consumes: `fatigueLevelOf`, `FatigueLevel.label`, `ThemeData.fatigueColor`.

- [ ] **Step 1: Failing tests** (replace the training-colour tests in `_workedColourTests` and the "Recently trained" expectations):
  - `muscles take their level colour ($brightness)`: `MuscleRecovery({Muscle.shoulders: 0.2})` paints the shoulder `fatigueColor(light)`; 0.5 → moderate; 0.9 → heavy (painter check as in the existing test).
  - `legend lists Recovered, Light, Moderate and Heavy with their swatches ($brightness)`.
  - `groups the list by level, heaviest first`: groups `{'Quads': .9, 'Glutes': .8, 'Chest': .5, 'Abs': .2, 'Neck': .15}` → texts `Heavy: Quads, Glutes`, `Moderate: Chest`, `Light: Abs, Neck`; a level with no muscles has no line.
  - `names levels for screen readers`: semantics label `Body map. Heavy fatigue: Quads, Glutes. Moderate fatigue: Chest. Light fatigue: Abs, Neck.`; with nothing trained `Body map. No muscle group trained recently.`
  - Keep: nothing-trained text, below-threshold not listed, legend wraps at 2x text on 320 dp (now four items), legend fills the width.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Painter: replace `worked` with three colours (`light`, `moderate`, `heavy`) and fill each muscle with its level's flat colour (no lerp). Card: four `_Legend`s; one centred `titleSmall` line per level in heavy, moderate, light order (names in descending load within a level, ties by name); semantics label as above. Keep the footnote.
- [ ] **Step 4:** `flutter test test/progress` → PASS.
- [ ] **Step 5:** Commit `feat(progress): body map shows light, moderate and heavy fatigue`.

### Task 4: iOS widgets

**Files:**
- Modify: `apps/mobile/ios/Packages/BeyondRepWidgetCore/Sources/BeyondRepWidgetCore/{ContentTypes,WidgetContent,TextRes,WidgetStrings}.swift`, `apps/mobile/ios/BeyondRepWidgets/{Theme,RecoveryWidget}.swift`
- Test: `apps/mobile/ios/Packages/BeyondRepWidgetCore/Tests/BeyondRepWidgetCoreTests/WidgetContentTests.swift`

**Interfaces:**
- Produces: `MetricColour` cases `fatigueLight`, `fatigueModerate`, `fatigueHeavy`; `RecoveryRow.colour: MetricColour` (`.training` kept for recovered rows, unused); `TextRes` `fatigueLight` "light fatigue", `fatigueModerate` "moderate fatigue", `fatigueHeavy` "heavy fatigue"; `static func fatigueColour(loadMilli: Int, recovered: Bool) -> MetricColour?`.

- [ ] **Step 1: Failing tests:** rows at load_milli 150, 400, 699, 700 get `fatigueLight`, `fatigueModerate`, `fatigueModerate`, `fatigueHeavy`; recovered row gets nil level; description for a 640 row contains `.fatigueModerate` immediately before `.loadPercent ["64%"]`.
- [ ] **Step 2:** CI only (no Swift here): note "not run locally".
- [ ] **Step 3:** Implement; `WidgetColors` gains the three dark/light pairs from Global Constraints; `RecoveryLine` uses `row.colour`. Add the strings to `WidgetStrings.english` and any string-parity list.
- [ ] **Step 4:** Commit `feat(widgets-ios): recovery bars in fatigue colours`.

### Task 5: Android widgets

**Files:**
- Modify: `apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/widgets/{WidgetContent.kt,ui/Theme.kt,ui/Strings.kt,ui/RecoveryWidget.kt}`, `apps/mobile/android/app/src/main/res/values/strings.xml`, `values/widget_colors.xml` and `values-night/widget_colors.xml` if colours live there
- Test: `apps/mobile/android/app/src/test/kotlin/in/beyondrep/app/widgets/WidgetContentTest.kt`

Mirror Task 4 exactly (enum names `FATIGUE_LIGHT`, `FATIGUE_MODERATE`, `FATIGUE_HEAVY`; `RecoveryRow.colour`; strings `widget_fatigue_light` "light fatigue" etc.), same tests. CI only. Commit `feat(widgets-android): recovery bars in fatigue colours`.

### Task 6: Apple Watch

**Files:**
- Modify: `apps/watch_os/Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore/Look/WatchLook.swift`, `apps/watch_os/Sources/Features/Detail/RecoveryDetailView.swift`, `apps/watch_os/Sources/Widgets/ComplicationViews.swift` (recovery rows), `apps/watch_os/Sources/Features/Design/Palette.swift` if it maps core colours
- Test: `apps/watch_os/Packages/BeyondRepWatchCore/Tests/BeyondRepWatchCoreTests/WatchLookTests.swift`

**Interfaces:**
- Produces: `public enum FatigueLevel: CaseIterable { case light, moderate, heavy }` with `rgb` (`0xE8C8A0`, `0xE49160`, `0xDF5A42`), `spoken` ("light fatigue"…), `static func of(loadMilli: Int, recovered: Bool) -> FatigueLevel?`; `WatchLook.recoverySpoken(group: String, loadMilli: Int, recovered: Bool) -> String` returning "Chest, recovered" or "Chest, heavy fatigue, 70 percent load".

- [ ] **Step 1: Failing tests** for `of` (99/recovered → nil, 100 → light, 399 → light, 400 → moderate, 700 → heavy) and `recoverySpoken`.
- [ ] **Step 2:** CI only.
- [ ] **Step 3:** Detail bar and complication bar use the level colour (complication keeps `.widgetAccentable()`); detail label uses `recoverySpoken`.
- [ ] **Step 4:** Commit `feat(watch): recovery bars in fatigue colours`.

### Task 7: Wear OS

**Files:**
- Modify: `apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/look/WatchLook.kt`, `apps/wear_os/app/src/main/java/in/beyondrep/wear/ui/RecoveryDetailScreen.kt`, `apps/wear_os/app/src/main/java/in/beyondrep/wear/tiles/TileLayouts.kt`, `ui/Palette.kt` if needed
- Test: `apps/wear_os/core/src/test/kotlin/in/beyondrep/wear/core/look/WatchLookTest.kt`

Mirror Task 6 (`enum class FatigueLevel(val argb: Long, val spoken: String)` with `of(loadMilli, recovered)`; `WatchLook.recoverySpoken`). Tile `groupRow` and the detail bar use the level colour. Run `cd apps/wear_os && ./gradlew :core:test -Pbeyondrep.coreOnly=true` (FAIL then PASS). Commit `feat(wear): recovery bars in fatigue colours`.

### Task 8: Release notes and final checks

**Files:** `docs/RELEASE.md` (new "Fatigue levels" device rows: phone light/dark map and legend, VoiceOver/TalkBack reading, walk recovered after 12 h, iOS and Android widget bars, Apple Watch detail + complication, Wear detail + tile; UI only, no DB job, no deploy order), `docs/ROADMAP.md` if it lists Progress features.

- [ ] Run from `apps/mobile`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`; from root `python3 -m unittest discover -s tool -p 'test_*.py'`; Wear `:core:test`. Commit `docs: fatigue levels release checks`.
