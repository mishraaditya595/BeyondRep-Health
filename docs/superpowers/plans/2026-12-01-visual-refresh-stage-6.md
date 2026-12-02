# Card refresh stage 6 (Watches: Apple Watch and Wear OS) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put both watch apps on the phone's metric palette and number style. Each number and its smaller unit take the metric colour, labels are ink, and the energy ring and score are mint with a Good, Fair or Low band word. Sleep stages become shades of the sleep colour, and both watches share one title style. The Next card gets a "Next" tag instead of a lime border, cards and inner boxes use radius 12 and 10, and the one primary action per screen gets a lime fill. Layouts and behaviour stay as they are.

**Architecture:** The colour values and the logic that can be tested live in each watch's pure core: Wear `:core` (`in.beyondrep.wear.core.look`) and the Swift `BeyondRepWatchCore` package (`Look/`). That logic is the eight metric colours, the glance metric to colour mapping, the sleep stage shades, the energy band word, "missing takes no colour", the elapsed clock and the summary lines. The two `Palette`s turn those values into `Color`s. Small shared views (title, tag, metric value, band mark, primary button) go in `Components.kt` and a new `Features/Design/Components.swift`, and the screens switch to them. Tasks 1 and 2 are the two cores, Tasks 3 and 4 are Wear OS screens, Tasks 5 and 6 are Apple Watch screens, and Task 7 is docs and checks.

**Tech Stack:** Kotlin 2.1.20, Wear Compose Material3 1.5.0, JUnit 5 (`:core`), JUnit 4 + Robolectric 4.14.1 (`:app`); Swift 5.9, SwiftUI (watchOS 10), XCTest (`BeyondRepWatchCore`), XcodeGen; `tool/embed_watch_target.rb` (Ruby, `xcodeproj` 1.28.1).

**Spec:** `docs/superpowers/specs/2026-12-01-visual-refresh-design.md`, section "Watches", plus "The visual language > Metric colours" and "Numbers", and "Left for later". The colour values come from the "Metric colours" table in `docs/DESIGN_SYSTEM.md`.

## Global Constraints

- Builds on stage 5 (`visual-refresh-stage-5` at `8f1bddf`). Work on branch `visual-refresh-stage-6`. One PR covers both watches.
- **Dark values only.** Training `#D6FF60`, time `#FFD54A`, distance `#5CC8FF`, heart `#FF6B6B`, energy `#4EE6B0`, sleep `#C1A9FF`, activity `#FFA24A`, body `#FF8AC2`. `heart` is its own token and `destructive` stays `#FF8587`. `canvas`, `surface`, `ink`, `secondary`, `performance` and `caution` keep their values.
- **Layouts and behaviour stay as they are** (spec: "layouts and behaviour stay"). Do not change navigation, which buttons exist, their actions or enabled rules, page order, ScalingLazyColumn and ScrollView structure, rotary and crown handling, or ambient and always-on content. Wear OS keeps Start on every Train card and Apple Watch keeps preview-then-Start ("Left for later").
- **Saved only after the local journal commit.** Do not touch `WorkoutController`, `SessionMachine`, `WatchJournal`, `CompletedWorkoutBuilder`, the outbox and ack code, `AppModel` logic (`finishWorkout`, `act`, `summaryStatus`), `WorkoutRunner`, the `summaryStatus`/status-line code in `WorkoutActions.kt`, or `LiveLink`/`PhoneLink`/`DataLayerLink`. The Summary and its status line appear exactly when they do today.
- Do not touch `contracts/`, `prototypes/`, `apps/mobile/` (except `ios/Runner.xcodeproj/project.pbxproj` through the embed script), `supabase/`, `codemagic.yaml`, permissions, manifests, entitlements, Info.plist or `project.yml`.
- **Never colour a missing value.** "—" (`GlanceState.missing` / `GlanceState.MISSING`) or a null value is drawn in `secondary` with no unit.
- **Labels next to a number are ink.** Helper captions stay `secondary`: the as-of line, "Last 7 days", averages, hints, "Not resting" and the set position line. Tile status lines keep their `Tone` colours.
- Numbers that are not measurements stay ink: set counts, "3 / 12", the set input boxes (they are editable inputs), the exercise count and the sleep score inside a tile status line.
- Ambient (Wear `AmbientWorkout`) and always-on dimmed (Swift `isLuminanceReduced`) content stays `secondary`.
- Swift watch sources live only in `apps/watch_os/Sources` and `apps/watch_os/Packages/BeyondRepWatchCore/Sources`. After adding a Swift file, run `cd tool && bundle install && bundle exec ruby embed_watch_target.rb` and commit the `apps/mobile/ios/Runner.xcodeproj/project.pbxproj` change, or `tool/test_watch_embedding.py` fails.
- No user-visible "readiness" in Swift string literals (`tool/test_watch_energy_wording.py`). Identifiers such as `ReadinessRing` are fine.
- **What runs where.**
  - This container has OpenJDK 21 and the Gradle 8.11.1 wrapper downloads, so `:core` can build with any JDK 17 or newer. On 2026-12-02, though, dependency resolution failed: Maven Central answered 429 and `dl.google.com` was refused by the proxy (403). Try `./gradlew :core:test -Pbeyondrep.coreOnly=true`. If it still cannot resolve, record it as not run and rely on `mobile_ci.yml`.
  - Wear `:app` (Robolectric and Compose UI tests, `assembleDebug`) runs only on GitHub CI (`mobile_ci.yml`, `./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug`). There is no Android SDK here.
  - `swift test` and `xcodebuild` run only on macOS or CI (`watchos_smoke.yml`). There is no Swift toolchain here.
  - The Swift app has no UI tests. Its screens are checked by the CI simulator build and the `#Preview`s.
  - `python3 -m unittest discover -s tool -p 'test_*.py'` runs here.
  - `rubygems.org` is reachable (HTTP 200), so `bundle install` for the embed script should work.
- Commits end with the session trailer lines given in the dispatch.

### Rulings (spec gaps, proposed)

1. **Band word:** the wire band is `good`, `fair` or `low` (contract `oneOf`), so the words are "Good", "Fair" and "Low", as on the phone (`energyBandShort`). The spec only says "Low/Good". Low is a warning tag (`cautionSoft` fill, `caution` text). Good and Fair are `secondary` caption text. An unknown wire string shows no word, never "Low". The word sits in the text column above the headline. It is hidden from screen readers because the spoken label already carries the headline, and that label stays "Energy N of 100, <headline>…".
2. **The duplicated Apple Watch band switch** (`ReadinessHero.color` in `HomePage.swift` and `ReadinessDetailView.color`) is deleted, because the ring is always mint. One `Palette.band(_ band: EnergyBand) -> Color` gives the band word's colour on both watches. Wear's `Palette.band(String)` (the ring colour) is replaced by the same function.
3. **Titles:** one style, ink semibold (Swift `.footnote.weight(.semibold)`, Wear 13 sp `SemiBold`). It applies to "Train", "Rest" (own and follower), "Done", "End workout?" and the detail screen titles ("Sleep", the trend title). "Next" is the tag, not a title.
4. **Next tag:** the phone `NsTag` look, a pill with `accentSoft` `#303F26` fill and lime text (warning: `cautionSoft` `#473625` with `caution` text). The card's spoken label stays "Next, <name>, <subtitle>" and the tag is hidden from screen readers.
5. **Summary heart rate:** the label becomes "Average heart rate", the value is the number and the unit is "bpm", spoken as "Average heart rate 71 beats per minute". "avg" moves to the label, as the phone's stage 1 did. Time is in the time colour. Sets stay ink, as the spec names only heart rate and time.
6. **Rest ring and clocks:** the rest ring arc and its countdown, the elapsed clock on the Set page and follower header, and the Overview "Time" value all take the time colour, matching the phone's rest bar (stage 5, ruling 4). Live heart rate stays in the heart token, which is now `#FF6B6B`.
7. **Charts:** week bars and lines draw in the metric colour. Bars that are not today use 0.25 alpha instead of 0.45, matching the phone's "25% opacity" rule.
8. **Sleep stages** use the phone's dark stage colours (`NsStageColors` in `sleep_stages.dart`): deep `#5B48A8`, core `#8E7AE0`, REM `#C1A9FF` (the sleep colour) and awake `#A5B0B8` (muted). The sleep score caption on Sleep detail ("Score 81") takes the sleep colour instead of lime.
9. **Radii:** cards stay at 12. Inner boxes are 10: Wear `Surface(radius = 10)` for set value boxes and energy factor rows, which Apple Watch already draws at 10. Buttons stay pills.
10. **Primary fill:** Log set (own and follower), Start (plan preview, and the Wear Train Next card), Save workout (Apple Watch: now `borderedProminent` lime, still disabled without sets) and summary Done (Apple Watch: now prominent). Every other button keeps its style.
11. **Clock in core:** `SetPage.clock` (Swift) and `formatClock` (Kotlin) move to `WatchLook.clock`, so the summary lines can be tested. The output is unchanged ("47:12", "1:17:32").

## Review Focus

1. **A missing value painted as data:** a tile, a detail value or a summary row with no value must show a muted "—" with no unit, never in a metric colour and never as 0 (Tasks 1, 2, 3, 5).
2. **Saved before the journal commit:** restyling Save workout, Log set and Done must not change when the summary appears or what its status line says (Tasks 4, 6). The existing tests `aFailedLogAsksNoRpeQuestion`, `endWithNoSetsOffersOnlyDiscard` and `summaryStatusSaysWaitingForPhoneWhenUnreachable` must pass unchanged.
3. **An unexpected band string:** a wire band other than good, fair or low shows no band word (never "Low" and never red), and the ring is still mint (Tasks 1, 2, 3).
4. **Large text on a small round watch:** at Wear font scale 1.3 and Apple Watch accessibility sizes, the Next tag with a long workout name, a tile value with its unit, and the summary rows fit, and Log set stays reachable (Tasks 4, 6).
5. **Screen readers:** the band word and the Next tag are not read twice, and summary rows read as one phrase with "beats per minute" (Tasks 3, 4, 5, 6).

---

### Task 1: Wear OS core look (`in.beyondrep.wear.core.look`)

**Files:**
- Create: `apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/look/WatchLook.kt`
- Test: create `apps/wear_os/core/src/test/kotlin/in/beyondrep/wear/core/look/WatchLookTest.kt`

**Interfaces:**
- Consumes: `in.beyondrep.wear.core.glance.Metric` (`SLEEP, RESTING_HR, HRV, STEPS`), `GlanceState.MISSING`, `in.beyondrep.wear.core.session.WorkoutSummary` (`elapsed: Duration`, `sets: Int`, `averageHeartRate: Int?`).
- Produces (all in package `in.beyondrep.wear.core.look`):
  - `enum class MetricColor(val argb: Long) { TRAINING(0xFFD6FF60), TIME(0xFFFFD54A), DISTANCE(0xFF5CC8FF), HEART(0xFFFF6B6B), ENERGY(0xFF4EE6B0), SLEEP(0xFFC1A9FF), ACTIVITY(0xFFFFA24A), BODY(0xFFFF8AC2) }` with `fun forValue(value: String?): MetricColor?`, which returns null when `value` is null or `GlanceState.MISSING`, otherwise `this`.
  - `fun metricColorOf(metric: Metric): MetricColor`: SLEEP→SLEEP, RESTING_HR and HRV→HEART, STEPS→ACTIVITY.
  - `enum class SleepStageShade(val argb: Long) { DEEP(0xFF5B48A8), CORE(0xFF8E7AE0), REM(0xFFC1A9FF), AWAKE(0xFFA5B0B8) }`
  - `enum class EnergyBand(val wire: String, val word: String, val isWarning: Boolean) { GOOD("good","Good",false), FAIR("fair","Fair",false), LOW("low","Low",true) }` with `companion object { fun fromWire(wire: String): EnergyBand? }`, an exact, case-sensitive match.
  - `data class StatLine(val label: String, val value: String, val unit: String?, val color: MetricColor?, val spoken: String)`
  - `object WatchLook { fun clock(duration: Duration): String; fun summaryLines(summary: WorkoutSummary): List<StatLine> }`. `clock` is today's `formatClock` (negative→"0:00", "m:ss", "h:mm:ss"). `summaryLines` returns, in order: Time (`TIME`), Sets (no colour), then Average heart rate (`HEART`, unit "bpm") only when it is known.

- [ ] **Step 1: Write the failing tests** (`WatchLookTest`, JUnit 5 `@Test`, `kotlin.test` asserts):
  - `metricColorsAreTheDesignSystemDarkValues`: assert `TRAINING.argb == 0xFFD6FF60`, `TIME == 0xFFFFD54A`, `DISTANCE == 0xFF5CC8FF`, `HEART == 0xFFFF6B6B`, `ENERGY == 0xFF4EE6B0`, `SLEEP == 0xFFC1A9FF`, `ACTIVITY == 0xFFFFA24A`, `BODY == 0xFFFF8AC2`, and `MetricColor.entries.size == 8`.
  - `heartIsNotTheDestructiveRed`: `assertNotEquals(0xFFFF8587, MetricColor.HEART.argb)`.
  - `glanceMetricsMapToTheirColour`: SLEEP→SLEEP, RESTING_HR→HEART, HRV→HEART, STEPS→ACTIVITY.
  - `sleepStagesAreShadesOfSleep`: the four values above, and `SleepStageShade.REM.argb == MetricColor.SLEEP.argb`.
  - `energyBandWordsComeFromTheWire`: `fromWire("good")` is GOOD with word "Good" and not a warning; "fair" gives "Fair"; "low" gives "Low" and is a warning; `fromWire("excellent")` and `fromWire("Good")` are null.
  - `aMissingValueTakesNoColour`: `HEART.forValue("—")` is null, `HEART.forValue(null)` is null, and `HEART.forValue("54")` is HEART.
  - `clockFormatsElapsedTime`: `clock(Duration.ZERO) == "0:00"`, `clock(ofSeconds(2832)) == "47:12"`, `clock(ofSeconds(4652)) == "1:17:32"` and `clock(ofSeconds(-5)) == "0:00"`.
  - `summaryLinesColourTimeAndHeart`: `WorkoutSummary("s", "Push", ofSeconds(2832), 12, 71, null)` gives exactly `[StatLine("Time","47:12",null,TIME,"Time 47:12"), StatLine("Sets","12",null,null,"Sets 12"), StatLine("Average heart rate","71","bpm",HEART,"Average heart rate 71 beats per minute")]`.
  - `summaryLinesLeaveOutAnUnknownHeartRate`: with `averageHeartRate = null` there are 2 lines and none has `color == HEART`.
- [ ] **Step 2: Run them and see them fail**
  Run: `cd apps/wear_os && ./gradlew :core:test -Pbeyondrep.coreOnly=true --tests 'in.beyondrep.wear.core.look.WatchLookTest'`
  Expected: compile FAIL (`Unresolved reference: MetricColor`). If dependency resolution fails (Maven Central 429 or `dl.google.com` 403), retry once. If it still fails, note "core tests not run locally (dependency download blocked)" and continue. CI covers it.
- [ ] **Step 3: Implement `WatchLook.kt`** with the signatures above. The KDoc names `docs/DESIGN_SYSTEM.md` "Metric colours" as the source of the values.
- [ ] **Step 4: Run the tests and see them pass**
  Run: the command in Step 2, then the whole `./gradlew :core:test -Pbeyondrep.coreOnly=true`.
  Expected: PASS, including the contract golden files.
- [ ] **Step 5: Commit**
  `git add apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/look apps/wear_os/core/src/test/kotlin/in/beyondrep/wear/core/look && git commit -m "Wear core: metric colours, band words, clock and summary lines"`

---

### Task 2: Apple Watch core look (`BeyondRepWatchCore/Look`)

**Files:**
- Create: `apps/watch_os/Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore/Look/WatchLook.swift`
- Test: create `apps/watch_os/Packages/BeyondRepWatchCore/Tests/BeyondRepWatchCoreTests/WatchLookTests.swift`
- Modify (generated): `apps/mobile/ios/Runner.xcodeproj/project.pbxproj` (embed script)

**Interfaces:**
- Consumes: `Metric` (`.sleep, .restingHr, .hrv, .steps`), `GlanceState.missing`.
- Produces (all `public`), mirroring Task 1:
  - `enum MetricColor: CaseIterable, Equatable { case training, time, distance, heart, energy, sleep, activity, body; var rgb: UInt32; func forValue(_ value: String?) -> MetricColor? }`. The `rgb` values are `0xD6FF60, 0xFFD54A, 0x5CC8FF, 0xFF6B6B, 0x4EE6B0, 0xC1A9FF, 0xFFA24A, 0xFF8AC2`.
  - `extension Metric { var color: MetricColor }` with the same mapping as Task 1.
  - `enum SleepStageShade: CaseIterable { case deep, core, rem, awake; var rgb: UInt32 }`, which is `0x5B48A8, 0x8E7AE0, 0xC1A9FF, 0xA5B0B8`.
  - `enum EnergyBand: String { case good, fair, low; var word: String; var isWarning: Bool }`. The wire string goes in with `EnergyBand(rawValue:)`.
  - `extension ReadinessLine { var energyBand: EnergyBand? }`, which is `EnergyBand(rawValue: band)`.
  - `struct StatLine: Equatable { let label: String; let value: String; let unit: String?; let color: MetricColor?; let spoken: String }` with a public memberwise `init`.
  - `enum WatchLook { static func clock(_ seconds: TimeInterval) -> String; static func summaryLines(elapsed: TimeInterval, sets: Int, averageHeartRate: Int?) -> [StatLine] }`. `clock` is today's `SetPage.clock` body.

- [ ] **Step 1: Write the failing tests** (`final class WatchLookTests: XCTestCase`, `@testable import BeyondRepWatchCore`). They are the same cases as Task 1, with the same values:
  - `testMetricColorsAreTheDesignSystemDarkValues`: the eight `rgb` values, and `MetricColor.allCases.count == 8`.
  - `testHeartIsNotTheDestructiveRed`: `XCTAssertNotEqual(MetricColor.heart.rgb, 0xFF8587)`.
  - `testGlanceMetricsMapToTheirColour`.
  - `testSleepStagesAreShadesOfSleep`: includes `SleepStageShade.rem.rgb == MetricColor.sleep.rgb`.
  - `testEnergyBandWordsComeFromTheWire`: includes `EnergyBand(rawValue: "excellent") == nil` and `ReadinessLine(score: 40, band: "low", headline: "x").energyBand?.isWarning == true`.
  - `testAMissingValueTakesNoColour`: `.heart.forValue("—")` and `.heart.forValue(nil)` are nil, and `.heart.forValue("54") == .heart`.
  - `testClockFormatsElapsedTime`: 0 gives "0:00", 2832 gives "47:12", 4652 gives "1:17:32" and -5 gives "0:00".
  - `testSummaryLinesColourTimeAndHeart` and `testSummaryLinesLeaveOutAnUnknownHeartRate`: the same `StatLine`s as Task 1.
- [ ] **Step 2: Run them and see them fail** (macOS or CI only)
  Run: `swift test --package-path apps/watch_os/Packages/BeyondRepWatchCore --filter WatchLookTests`
  Expected: FAIL with "cannot find 'MetricColor' in scope". Without macOS, record "not run locally, CI `watchos_smoke.yml`".
- [ ] **Step 3: Implement `Look/WatchLook.swift`** with the signatures above. It is Foundation only, with no SwiftUI import, because the core package also builds for macOS tests.
- [ ] **Step 4: Embed and verify**
  Run: `cd tool && bundle install && bundle exec ruby embed_watch_target.rb && cd .. && python3 -m unittest tool.test_watch_embedding tool.test_watch_energy_wording`
  Expected: the pbxproj gains `Look/WatchLook.swift`, and both modules report OK. On macOS, Step 2's command PASSES.
- [ ] **Step 5: Commit**
  `git add apps/watch_os/Packages/BeyondRepWatchCore apps/mobile/ios/Runner.xcodeproj/project.pbxproj && git commit -m "Watch core: metric colours, band words, clock and summary lines"`

---

### Task 3: Wear OS palette, components, Home and health detail screens

**Files:**
- Modify: `apps/wear_os/app/src/main/java/in/beyondrep/wear/ui/Palette.kt`, `Components.kt`, `HomeScreen.kt`, `ReadinessDetailScreen.kt`, `SleepDetailScreen.kt`, `TrendDetailScreen.kt`
- Test: create `apps/wear_os/app/src/test/java/in/beyondrep/wear/ui/PaletteTest.kt`; modify `apps/wear_os/app/src/test/java/in/beyondrep/wear/ui/WatchScreensTest.kt`

**Interfaces:**
- Consumes: Task 1 (`MetricColor`, `metricColorOf`, `SleepStageShade`, `EnergyBand`).
- Produces:
  - `Palette`: it keeps `canvas, surface, ink, secondary, performance, caution, destructive` and adds `accentSoft = Color(0xFF303F26)`, `cautionSoft = Color(0xFF473625)`, `training, time, distance, heart, energy, sleep, activity, body` (each `Color(MetricColor.X.argb)`), `fun metric(color: MetricColor): Color`, `fun accent(metric: Metric): Color = metric(metricColorOf(metric))`, `fun stage(shade: SleepStageShade): Color` and `fun band(band: EnergyBand): Color` (`caution` if `isWarning`, otherwise `secondary`). `steps` and `band(String)` are removed, and `tone` is unchanged. The KDoc points at the "Metric colours" table.
  - In `Components.kt`:
    - `enum class MetricSize(val valueSp: Int, val unitSp: Int) { LARGE(24, 13), MEDIUM(20, 11), SMALL(13, 10) }`
    - `@Composable fun MetricValue(value: String?, unit: String?, color: MetricColor?, size: MetricSize = MetricSize.MEDIUM, modifier: Modifier = Modifier)`: a Row with bottom alignment and 3 dp between value and unit, Bold, `maxLines = 1`. A missing value (null or "—") is "—" in `secondary` with no unit. Otherwise the text is `color?.let(Palette::metric) ?: Palette.ink` for both value and unit.
    - `@Composable fun BrTitle(text: String, modifier: Modifier = Modifier)`: 13 sp, `SemiBold`, ink.
    - `@Composable fun BrTag(text: String, warning: Boolean = false, modifier: Modifier = Modifier)`: a pill (`RoundedCornerShape(50)`) with padding 8×2 dp and 11 sp `ExtraBold` text. The fill is `accentSoft` or `cautionSoft` and the text `performance` or `caution`. It sets `clearAndSetSemantics {}`.
    - `@Composable fun BandMark(band: String)`: nothing for an unknown band, `BrTag("Low", warning = true)` for LOW, otherwise `BrText(word, color = Palette.band(it), size = 11)` with `clearAndSetSemantics {}`.
    - `Surface(..., radius: Int = 12, borderColor: Color? = null, ...)` uses `radius` for both the background and the border.
    - `ScoreRing(score: Int, size: Int, modifier)`: the `color` parameter is gone. The arc and the centre number are `Palette.energy`.
  - Screens:
    - Home `ReadinessHero`: `ScoreRing(score, 52)`, then a column with `BandMark(band)`, the headline and the reason. The content description is unchanged.
    - Home `Tile`: the label is ink, `MetricValue(tile.value, tile.unit, metricColorOf(tile.metric), MEDIUM)`, and the status line is unchanged.
    - Readiness detail: the same ring and band mark. Factor rows use `Surface(radius = 10)` with an ink name.
    - Sleep detail: `BrTitle("Sleep")`, `MetricValue(detail.value, null, MetricColor.SLEEP, LARGE)` and the caption in `Palette.sleep`. `StagesBar` uses `Palette.stage(DEEP/CORE/REM/AWAKE)` for deep, core, REM and awake.
    - Trend detail: `BrTitle(detail.title)` and `MetricValue(detail.value, detail.unit, metricColorOf(metric), LARGE)`.
    - `WeekChart`: bars that are not today use `tint.copy(alpha = 0.25f)`.

- [ ] **Step 1: Write the failing tests**
  - `PaletteTest` (JUnit 4, no Robolectric):
    - `heartIsItsOwnToken`: `assertNotEquals(Palette.destructive, Palette.heart)` and `assertEquals(Color(0xFFFF6B6B), Palette.heart)`.
    - `glanceMetricsUseTheMetricColours`: `accent(Metric.STEPS) == Color(0xFFFFA24A)`, `accent(Metric.HRV) == Palette.heart` and `accent(Metric.SLEEP) == Color(0xFFC1A9FF)`.
    - `energyIsMint`: `Palette.energy == Color(0xFF4EE6B0)`.
    - `bandWordColours`: `band(EnergyBand.LOW) == Palette.caution` and `band(EnergyBand.GOOD) == Palette.secondary`.
    - `awakeIsMuted`: `stage(SleepStageShade.AWAKE) == Palette.secondary`.
  - In `WatchScreensTest`, add:
    - `homeShowsTheEnergyBandWord`: `bind(); saveFullHealth(); showRoot(); waitForText("Ready to train")`, then `onNodeWithText("Good").assertIsDisplayed()`, and `onNodeWithContentDescription("Energy 72 of 100, Ready to train", substring = true)` still exists.
    - `aLowBandShowsTheLowTag`: a new helper `saveHealthWithBand(band: String)` reads `health_snapshot_full.json` as text and replaces `"band": "good"` with `"band": "$band"`, the same way `fixture()` parses it. With `"low"`, `onNodeWithText("Low").assertIsDisplayed()` and `onAllNodesWithText("Good").assertCountEquals(0)`.
    - An unknown band is not tested here, because the strict `watch_link` decoder rejects it before the screen sees it. `energyBandWordsComeFromTheWire` in Task 1 covers it.
  - Existing tests `homeShowsReadinessAndFourTiles`, `missingValueShowsDashNeverZero` (3 dashes, no "0"), `descriptionsExistForTheRingAndTheTiles` and `theSleepTileOpensSleepDetail` must pass unchanged.
- [ ] **Step 2: Run them and see them fail** (CI only; there is no Android SDK here)
  Run: `cd apps/wear_os && ./gradlew :app:testDebugUnitTest --tests 'in.beyondrep.wear.ui.PaletteTest' --tests 'in.beyondrep.wear.ui.WatchScreensTest'`
  Expected: FAIL (`Unresolved reference: energy`). Locally, record "not run (no Android SDK)".
- [ ] **Step 3: Implement** the palette, components and the four screens as listed. Keep every `item {}` and every arrangement as it is.
- [ ] **Step 4: Run them and see them pass**
  Run: the Step 2 command, then `./gradlew :app:testDebugUnitTest :app:assembleDebug` (CI).
  Expected: PASS. Locally, at least `./gradlew :core:test -Pbeyondrep.coreOnly=true` still passes.
- [ ] **Step 5: Commit**
  `git commit -am "Wear OS: metric palette, energy in mint with band word, sleep shades, metric values"` (also `git add` the new test file).

---

### Task 4: Wear OS Train, workout pages and summary

**Files:**
- Modify: `apps/wear_os/app/src/main/java/in/beyondrep/wear/ui/TrainScreen.kt`, `ui/workout/SetPage.kt`, `ui/workout/OverviewPage.kt`, `ui/workout/RestPage.kt`, `ui/workout/SummaryScreen.kt`, `ui/workout/EndConfirmScreen.kt`, `ui/workout/WorkoutScreen.kt` (`formatClock` → `WatchLook.clock` only), `ui/workout/WorkoutActions.kt` (delete `formatClock` only)
- Test: modify `apps/wear_os/app/src/test/java/in/beyondrep/wear/ui/WorkoutScreensTest.kt`, `WatchScreensTest.kt`

**Interfaces:**
- Consumes: Task 1 `WatchLook.clock`, `WatchLook.summaryLines`, `StatLine`, `MetricColor`. Task 3 `BrTitle`, `BrTag`, `MetricValue`, `MetricSize`, `Surface(radius)` and `Palette.time/heart`.
- Produces (screen changes only, no new public API):
  - Train: `BrTitle("Train")`. The Next card has no `borderColor` and its first child is `BrTag("Next")`. Its description is unchanged. Start buttons are unchanged (Next prominent, plans plain).
  - SetPage: the top-row clock is `Palette.time`, and `HeartRateText` stays `Palette.heart` (the new value). `ValueBox` uses `Surface(radius = 10, borderColor = lime when focused)` with ink values. Log set stays prominent.
  - Overview: `StatRow` labels are ink. The Time value is `Palette.time` (Paused stays `caution`), Heart rate is `Palette.heart` and Sets stays ink.
  - Rest: `BrTitle("Rest")`. The ring arc and its clock text use `Palette.time`.
  - Summary: `BrTitle("Done")`. One `Stat(line: StatLine)` per `WatchLook.summaryLines(summary)` puts an ink label (11 sp) and `MetricValue(line.value, line.unit, line.color, SMALL)` in a Row with `clearAndSetSemantics { contentDescription = line.spoken }`. The status line and Done (prominent) are unchanged.
  - EndConfirm: `BrTitle("End workout?")`. The buttons are unchanged (Save workout is prominent when `canSave`).
  - `AmbientWorkout`: only `formatClock` → `WatchLook.clock`. The colours stay `secondary`.

- [ ] **Step 1: Write the failing tests** (`WorkoutScreensTest`)
  - Change `summaryShowsHeartRateRowOnlyWhenKnown`: drop `"71 avg"`. Assert `onNodeWithContentDescription("Average heart rate 71 beats per minute").assertExists()` and `onAllNodesWithText("71")` is non-empty.
  - Change `summaryHasNoHeartRateRowWithoutAMeasurement`: `onAllNodesWithContentDescription("Average heart rate", substring = true)` has 0 nodes.
  - Add `summaryReadsTimeAsOnePhrase`: after `finishWithOneSet()`, `onNodeWithContentDescription("Time ", substring = true).assertExists()` and `onNodeWithContentDescription("Sets 1").assertExists()`.
  - Add (in `WatchScreensTest`) `trainNextCardShowsTheNextTag`: `savePlans(listOf("Synthetic push day", "Synthetic pull day"), today = "Week 1 day 1"); showRoot(initialPage = 1); waitForText("Week 1 day 1")`. Then `onNodeWithText("Next", useUnmergedTree = true).assertExists()` and `onNodeWithContentDescription("Next, Week 1 day 1, 2 exercises").assertExists()`.
  - Add `largeFontScaleShowsTheNextTagAndName`: the same set-up with `showRoot(initialPage = 1, fontScale = 1.3f)`. `onNodeWithText("Week 1 day 1").assertIsDisplayed()`.
  - These must pass unchanged: `trainShowsStartOnTodayAndPlansAndQuickWorkout`, `aFailedLogAsksNoRpeQuestion`, `ambientUpdateRefreshesTheClock`, `logSetShowsRestPageWithCountdown`, `overviewShowsDashWhenHeartRateUnavailable`, `endWithNoSetsOffersOnlyDiscard`, `summaryStatusSaysWaitingForPhoneWhenUnreachable` and `largeFontScaleKeepsLogSetReachable`.
- [ ] **Step 2: Run them and see them fail** (CI only)
  Run: `cd apps/wear_os && ./gradlew :app:testDebugUnitTest --tests 'in.beyondrep.wear.ui.WorkoutScreensTest' --tests 'in.beyondrep.wear.ui.WatchScreensTest'`
  Expected: FAIL (no "Average heart rate" description).
- [ ] **Step 3: Implement** the screen changes. `grep -rn formatClock apps/wear_os` must find nothing afterwards. `git diff 8f1bddf -- apps/wear_os/app/src/main/java/in/beyondrep/wear/ui/workout/WorkoutActions.kt` shows only the removed `formatClock`.
- [ ] **Step 4: Run them and see them pass**
  Run: `./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug` (CI); locally `./gradlew :core:test -Pbeyondrep.coreOnly=true`.
  Expected: PASS.
- [ ] **Step 5: Commit**
  `git commit -am "Wear OS: one title style, Next tag, time and heart colours on workout pages and summary"`

---

### Task 5: Apple Watch palette, components, Home and health detail views

**Files:**
- Modify: `apps/watch_os/Sources/Features/Design/Palette.swift`, `Features/Home/HomePage.swift`, `Features/Detail/ReadinessDetailView.swift`, `Features/Detail/SleepDetailView.swift`, `Features/Detail/TrendDetailView.swift`
- Create: `apps/watch_os/Sources/Features/Design/Components.swift`
- Modify (generated): `apps/mobile/ios/Runner.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: Task 2 (`MetricColor`, `Metric.color`, `SleepStageShade`, `EnergyBand`, `ReadinessLine.energyBand`).
- Produces:
  - `Palette`: it keeps `canvas, surface, ink, secondary, performance, caution, destructive` and adds `accentSoft` (`#303F26`), `cautionSoft` (`#473625`), `training, time, distance, heart, energy, sleep, activity, body`, `static func metric(_ c: MetricColor) -> Color`, `static func accent(_ m: Metric) -> Color` (through `m.color`), `static func stage(_ s: SleepStageShade) -> Color` and `static func band(_ b: EnergyBand) -> Color` (`caution` if `isWarning`, otherwise `secondary`). `steps` is removed, `tone` is unchanged, and the header comment is updated. A private `extension Color { init(rgb: UInt32) }` goes in `Palette.swift`.
  - `Components.swift`:
    - `enum MetricTextSize { case large, medium, small }`. The value and unit fonts are: large `.system(.title2, design: .rounded).bold()` and `.footnote.bold()`; medium `.system(.title3, design: .rounded).bold()` and `.caption2.bold()`; small `.footnote.weight(.semibold)` and `.caption2.weight(.semibold)`. All are `.monospacedDigit()`.
    - `struct MetricValueText: View { let value: String?; let unit: String?; let color: MetricColor?; var size: MetricTextSize = .medium }`: an `HStack(alignment: .firstTextBaseline, spacing: 3)` with `lineLimit(1)` and `minimumScaleFactor(0.6)`. A missing value (nil or "—") is "—" in `secondary` with no unit, otherwise the colour is `Palette.metric` or ink.
    - `extension Text { func watchTitle() -> Text }`: `.font(.footnote.weight(.semibold)).foregroundStyle(Palette.ink)`.
    - `struct WatchTag: View { let text: String; var warning = false }`: `caption2.weight(.heavy)`, padding h 8 / v 2, a `Capsule` fill, `.accessibilityHidden(true)`, with the colours from ruling 4.
    - `struct EnergyBandMark: View { let band: String }`: `EmptyView` when the band is unknown, `WatchTag(text: "Low", warning: true)` for low, otherwise `Text(word).font(.caption2).foregroundStyle(Palette.band(b))`. It is `.accessibilityHidden(true)`.
    - `extension View { func primaryAction() -> some View }`: `.buttonStyle(.borderedProminent).tint(Palette.performance).foregroundStyle(Palette.canvas)`.
  - Views:
    - `ReadinessRing(score: Int, size: CGFloat)`: the `color` parameter is gone, and the arc and score are `Palette.energy`.
    - `ReadinessHero`: its `color` property is deleted. It has the ring plus a `VStack` with `EnergyBandMark(band: line.band)`, the headline and the reason. The accessibility label is unchanged.
    - `ReadinessDetailView`: its `color` property is deleted. It uses the same ring and band mark, and the factor name is ink.
    - `TileView`: the label is ink, followed by `MetricValueText(value: tile.value, unit: tile.unit, color: tile.metric.color, size: .medium)`. The status line is unchanged.
    - `SleepDetailView`: `Text("Sleep").watchTitle()`, `MetricValueText(value: detail.value, unit: nil, color: .sleep, size: .large)` and the caption in `Palette.sleep`. `StagesBar` parts use `Palette.stage(.deep/.core/.rem/.awake)`.
    - `TrendDetailView`: `Text(detail.title).watchTitle()` and `MetricValueText(value: detail.value, unit: detail.unit, color: metric.color, size: .large)`.
    - `WeekChart`: bars that are not today use `tint.opacity(0.25)`.

- [ ] **Step 1: Check the duplicated switch.** There are no Swift UI tests. The checks are the CI build and a grep. Before the change, `grep -rn 'case "fair"' apps/watch_os/Sources` finds 2 hits (`HomePage.swift`, `ReadinessDetailView.swift`). Afterwards it must find 0, and `grep -rn "Palette.band(" apps/watch_os/Sources` finds only `Components.swift`.
- [ ] **Step 2: Implement** the palette, `Components.swift` and the four views. Update the `#Preview`s only where an initializer changed (`ReadinessRing`).
- [ ] **Step 3: Embed and run the repository checks**
  Run: `cd tool && bundle exec ruby embed_watch_target.rb && cd .. && python3 -m unittest tool.test_watch_embedding tool.test_watch_energy_wording`
  Expected: OK, with `Components.swift` referenced in the pbxproj.
- [ ] **Step 4: Build** (macOS or CI only)
  Run: `cd apps/watch_os && xcodegen generate --spec project.yml && xcodebuild -project BeyondRepWatch.xcodeproj -scheme BeyondRepWatch -configuration Debug -sdk watchsimulator -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build`
  Expected: `** BUILD SUCCEEDED **`. Locally, record "not run (no Xcode)". Check the Home, Sleep, Resting HR and Energy previews in Xcode where available.
- [ ] **Step 5: Commit**
  `git add apps/watch_os/Sources apps/mobile/ios/Runner.xcodeproj/project.pbxproj && git commit -m "Apple Watch: metric palette, energy in mint with one band function, sleep shades, metric values"`

---

### Task 6: Apple Watch Train, workout pages, follower and summary

**Files:**
- Modify: `apps/watch_os/Sources/Features/Train/TrainPage.swift`, `Features/Workout/SetPage.swift`, `OverviewPage.swift`, `RestPage.swift`, `SummaryView.swift`, `EndConfirmView.swift`, `PlanPreviewView.swift`, `Features/Follower/FollowerView.swift`

**Interfaces:**
- Consumes: Task 2 `WatchLook.clock`, `WatchLook.summaryLines`, `StatLine`. Task 5 `watchTitle()`, `WatchTag`, `MetricValueText`, `primaryAction()` and `Palette.time/heart`.
- Produces (view changes only):
  - Train: `Text("Train").watchTitle()`. The Next card's `.overlay(... stroke(Palette.performance))` is removed and its "Next" `Text` becomes `WatchTag(text: "Next")`. Its accessibility label is unchanged. Plan cards are unchanged at radius 12.
  - `SetPage`: `static func clock` is deleted and the callers use `WatchLook.clock`. The top-row clock is `Palette.time`. Log set uses `.primaryAction()`. Boxes stay radius 10 with ink values.
  - `OverviewPage`: labels are ink, the Time value is `Palette.time`, Heart rate is `Palette.heart` and Sets is ink. "Paused" stays `caution` and the dimmed "—" stays `secondary`.
  - `RestPage` and `FollowerRestPage`: `Text("Rest").watchTitle()`, with the ring arc and the countdown in `Palette.time`. The dimmed "N min" text keeps `secondary`.
  - `SummaryView`: `Text("Done").watchTitle()`. Rows come from `WatchLook.summaryLines(elapsed: summary.elapsed, sets: summary.sets, averageHeartRate: summary.averageHeartRate)`, each an `HStack` of an ink `caption2` label, a `Spacer` and `MetricValueText(value:unit:color:size: .small)`, with `.accessibilityElement(children: .ignore).accessibilityLabel(line.spoken)`. The status text is unchanged. `Button("Done") { model.dismissSummary() }` gets `.primaryAction()`.
  - `EndConfirmView`: `Text("End workout?").watchTitle()`. "Save workout" gets `.primaryAction()`, and its action (`dismiss(); Task { await model.finishWorkout() }`) and `.disabled(!hasSets)` are unchanged.
  - `PlanPreviewView`: Start's three style modifiers become `.primaryAction()`.
  - `FollowerView`: the `FollowerHeader` clock is `Palette.time`. The follower Log set uses `.primaryAction()`. `FollowerRestPage` is as above.

- [ ] **Step 1: Check before** (no Swift UI tests): `grep -rn "SetPage.clock" apps/watch_os/Sources` finds 4 hits, and `grep -rn "stroke(Palette.performance, lineWidth: 1)" apps/watch_os/Sources/Features/Train` finds 1.
- [ ] **Step 2: Implement** the view changes. Do not edit `AppModel.swift`, `WorkoutRecorder.swift` or `LiveLink.swift`.
- [ ] **Step 3: Check after.** Both greps find 0. `grep -rn "borderedProminent" apps/watch_os/Sources/Features` finds only `Components.swift` and the Home toolbar's Train button. `git diff 8f1bddf --stat -- apps/watch_os/Sources/App apps/watch_os/Sources/HealthKit apps/watch_os/Sources/Connectivity apps/watch_os/Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore/Session apps/watch_os/Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore/Store apps/watch_os/Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore/Link` is empty.
- [ ] **Step 4: Build and run the checks**
  Run: `python3 -m unittest tool.test_watch_embedding tool.test_watch_energy_wording` (locally), then the Task 5 `xcodebuild` command and `swift test --package-path apps/watch_os/Packages/BeyondRepWatchCore` (macOS or CI).
  Expected: OK and `** BUILD SUCCEEDED **`. Check the Workout, Summary and Follower previews at the largest accessibility size where Xcode is available: Log set is reachable and the summary rows do not clip.
- [ ] **Step 5: Commit**
  `git commit -am "Apple Watch: one title style, Next tag, prominent Save and Done, time and heart colours"`

---

### Task 7: Docs and full checks

**Files:**
- Modify: `docs/WEARABLES.md`, `docs/DESIGN_SYSTEM.md` (line 36 and a rulings bullet), `docs/ROADMAP.md`, `docs/RELEASE.md`

**Interfaces:**
- `docs/WEARABLES.md` gets a new `## Watch look` section before "## Repository entry points". It is at most 8 lines:
  - Both watches are dark only and use the dark column of [Metric colours](DESIGN_SYSTEM.md#metric-colours).
  - The values live in each core (`apps/wear_os/core/.../look/WatchLook.kt` and `BeyondRepWatchCore/Look/WatchLook.swift`, tested). The `Palette`s only turn them into colours.
  - A number and its smaller unit take the metric colour, labels are ink, and missing is a muted "—".
  - Energy is mint, with a Good, Fair or Low band word (Low as a warning tag).
  - Sleep stages are shades of the sleep colour.
  - There is one ink semibold title style, the Next tag, cards at radius 12 and inner boxes at 10, and a lime fill only for Log set, Start, Save workout and summary Done.
  - It closes with "Implemented in source; not device-verified."
- `docs/DESIGN_SYSTEM.md`:
  - Line 36: "(phone and tablet; both watches follow in stage 6)" becomes "(phone, tablet and both watches; the watches are dark only and take the dark values from `WatchLook` in their core packages, see `docs/WEARABLES.md` "Watch look")".
  - Add a "**Stage 6 rulings (watches):**" bullet that lists rulings 1-11 of this plan in one line each.
- `docs/ROADMAP.md`:
  - Add the paragraph "**Card refresh, stage 6, watches (implemented in source, not released or device-verified, UI only):**". It says what changed on each watch, in the Goal's words, and that no journal, session, link, contract, permission or health read changed. Wear `formatClock` and Swift `SetPage.clock` moved to `WatchLook.clock` with the same output. It links to RELEASE.md for the device checks.
  - In the stage 1 paragraph, "Stage 6 (the watches) is pending" becomes "Stage 6 (the watches) is implemented in source".
  - Never say released, deployed or device-verified.
- `docs/RELEASE.md` gets the section "## Card refresh stage 6 (watches) device checks (none run)". The header line reads: "Owner actions on a physical Apple Watch (with iPhone) and on small and large round Wear OS watches. Every row is not run on Apple Watch and not run on Wear OS. UI only: no journal, session, link, contract, permission or health read change. No deploy order: UI only. Screenshots are not taken. Apple Watch: only the unsigned simulator build runs in CI."
  - Rows, each "(Apple Watch: not run; Wear OS: not run)":
    - Home glance: tile labels ink, values and units in the metric colours, "—" muted.
    - The energy ring and score in mint, with Good, Fair and Low (Low as a tag).
    - Energy detail factor rows.
    - Sleep detail stage shades and the score caption in the sleep colour.
    - Resting HR, HRV and Steps detail values and charts, with faint bars that are not today.
    - Train title, and the Next card with a tag and no border.
    - Set page clock in time, heart rate in the new heart red, and Log set lime.
    - Rest ring and countdown in time.
    - Overview Time and Heart rate colours.
    - End: Save workout lime, still disabled with no sets.
    - Summary: Time in time, Average heart rate in heart with bpm, Done lime, status line unchanged.
    - Saved only after the journal commit: the summary appears only after Save succeeds, and a failed log shows no RPE.
    - Always-on and ambient stay grey.
    - Largest text size: no clipping, and Log set is reachable.
    - The Apple Watch follower header, rest and Log set.

- [ ] **Step 1: Write the docs** as listed.
- [ ] **Step 2: Run the full checks**
  Run, from the repository root:
  - `python3 -m pip install -r tool/requirements-ci.txt && python3 -m unittest discover -s tool -p 'test_*.py'`. Expected: OK.
  - `cd apps/wear_os && ./gradlew :core:test -Pbeyondrep.coreOnly=true`. Expected: PASS, or recorded as not run if dependency download is still blocked.
  - `git diff --stat 8f1bddf -- contracts prototypes supabase codemagic.yaml apps/mobile/lib apps/mobile/test apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/session apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/store apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/link apps/wear_os/app/src/main/java/in/beyondrep/wear/link apps/wear_os/app/src/main/java/in/beyondrep/wear/workout apps/wear_os/app/src/main/java/in/beyondrep/wear/exercise apps/wear_os/app/src/main/AndroidManifest.xml apps/watch_os/project.yml apps/watch_os/Sources/Resources`. Expected: empty.
  - `git status`: no unexpected files (no `build/`, `.gradle/`, `.build/` or xcodeproj under `apps/watch_os`).
  - Flutter checks are not needed (no `apps/mobile/lib` change). Say so in the PR.
- [ ] **Step 3: Commit**
  `git commit -am "Docs: watch look, stage 6 roadmap and device checks"`
- [ ] **Step 4: PR text.** It covers the review checklist:
  - why
  - changed behaviour ("visual only; spoken summary heart rate now 'Average heart rate N beats per minute'")
  - data ownership and privacy (unchanged)
  - offline and sync (unchanged)
  - UI evidence (light: n/a, dark only; screenshots not taken)
  - tests actually run, with `swift test`, `xcodebuild` and Wear `:app` marked CI-only, and `:core` marked as run or not run
  - failure and rollback (revert the PR)
  - deferred ("Left for later": Start alignment, a light watch theme)
  - deploy order: none, UI only.
