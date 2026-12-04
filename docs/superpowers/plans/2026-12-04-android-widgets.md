# Android home screen widgets (#83 PR 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 13 Jetpack Glance home screen widgets that draw the PR 1 widget snapshot, open the right screen on tap and handle no-snapshot, not-connected, expired, stale and missing data.

**Architecture:** Pure Kotlin layers (reader, formatting, per-widget content, links, refresh time) carry all logic and are JVM unit tested against the contract fixtures. Thin Glance composables render content only. PR 1's `WidgetBridge` triggers a re-render after publish and clear; WorkManager re-renders at expiry.

**Tech Stack:** Kotlin 2.4.0 (AGP 9.1.0 built-in Kotlin), Jetpack Glance 1.2.0, WorkManager, JUnit 4, `org.json`.

**Spec:** `docs/superpowers/specs/2026-12-04-android-widgets-design.md` (read it first). Contract: `contracts/widget_snapshot/v1/` (README, schema, fixtures). PR 1 code: `apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/WidgetBridge.kt`, `apps/mobile/lib/features/widgets/application/widget_destination.dart`.

## Global Constraints

- Package `in.beyondrep.app.widgets`, under `apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/widgets/`. Tests in `apps/mobile/android/app/src/test/kotlin/in/beyondrep/app/widgets/`.
- Snapshot file: `File(context.noBackupFilesDir, "widgets/snapshot.json")`. Widgets only read it; never write, copy, log or cache values elsewhere (ADR-0024). Glance per-widget state may hold only the Metric widget's metric key.
- Dependencies: `androidx.glance:glance-appwidget:1.2.0`, `androidx.glance:glance-material3:1.2.0`, `androidx.work:work-runtime-ktx:2.10.x` (match what Glance 1.2.0 pulls; pin it), test: `junit:junit:4.13.2`, `org.json:json:20250517` (testImplementation only, because Android's `org.json` is stubbed on the JVM), `androidx.glance:glance-appwidget-testing:1.2.0`. Plugin `org.jetbrains.kotlin.plugin.compose` version `2.4.0` declared in `settings.gradle.kts` with `apply false`, applied in `app/build.gradle.kts`; `buildFeatures { compose = true }`.
- The local container cannot reach Google Maven, so the Android app cannot build here. Pure Kotlin layers must not import Android, Glance or `R` types so the scratch JVM harness (Task 1 Step 4) can compile and test them; Glance code, resources and the manifest are compiled only by CI (`mobile_ci`). Every commit must keep `flutter test`, `dart format`, `flutter analyze` and `python3 -m unittest discover -s tool -p 'test_*.py'` green.
- Missing is absent and shows "—" (U+2014), never 0. Energy low band uses an amber tag colour, never a red number.
- Wording: no "plan"/"planned", no "readiness", no weekday-program wording, no "Rest day" in any user-visible string. All user-visible text in `res/values/strings.xml` (prefix `widget_`).
- Colours (dark / light): surface `#171E24` / `#FFFFFF`; ink and secondary ink from `docs/DESIGN_SYSTEM.md`; training `#D6FF60` / `#3D7A12`; energy `#4EE6B0` / `#0A7A58`; sleep `#C1A9FF` / `#6650AB`; heart `#FF6B6B` / `#C0282D`; activity `#FFA24A` / `#A84E00`; body `#FF8AC2` / `#A8327A`; time `#FFD54A` / `#8A6400`. Card radius 22 dp, padding 16 dp.
- Week runs Sunday to Saturday (`week_start_local_date` is a Sunday).
- No `keyguard` widget category. `updatePeriodMillis="0"`.
- Links are exactly the ones `widgetRouteFor` accepts: `today`, `train`, `workout/active`, `workout/next?id=<uuid>`, `progress`, `recovery`, `health`, `health/energy`, `health/sleep`, `health/heart`, `health/activity`, `health/body`, all prefixed `beyondrep://open/`.

## Review Focus

1. Snapshot file mid-replace or corrupt (truncated JSON, unknown key): widget shows the no-snapshot state, never crashes the launcher host. Test in Task 1 (`truncatedFileIsNoSnapshot`).
2. Device time zone changed or clock past midnight while the app is closed: health values show "—" once `now >= expires_at_utc`, regardless of zone. Test in Task 3 (`expiredAfterZoneChange`).
3. Week rollover without opening the app (Sunday 00:05, snapshot from Saturday): week dots and counts show "—", next workout still shows. Test in Task 3 (`weekBlockHiddenAfterRollover`).
4. Metric widget configured, then health disconnected: shows "Connect health in BeyondRep", not a stale number. Test in Task 3 (`metricHealthWithoutConnection`).
5. 12-hour locale and lb units: "As of 8:42 AM" and "18,500 lb". Test in Task 2 (`asOfTwelveHour`, `volumeInPounds`).

---

### Task 1: Snapshot reader and Gradle setup

**Files:**
- Modify: `apps/mobile/android/settings.gradle.kts`, `apps/mobile/android/app/build.gradle.kts`
- Create: `widgets/Snapshot.kt` (data classes), `widgets/SnapshotReader.kt`
- Test: `widgets/SnapshotReaderTest.kt`

**Interfaces:**
- Produces: `data class Snapshot(accountKey: String, generatedAt: Instant, localDate: LocalDate, expiresAt: Instant, load: LoadUnit, uses24h: Boolean, training: Training, health: Health?)`; `enum LoadUnit { KG, LB }`; `Training(activeSession: ActiveSession?, nextWorkout: NextWorkout?, week: Week, recovery: List<RecoveryGroup>, latestWorkout: LatestWorkout?)`; `ActiveSession(source: String /*phone|watch*/, kind: String, title: String, startedAt: Instant, paused: Boolean)`; `NextWorkout(programUuid, planUuid, programTitle, workoutTitle: String, position: Int, roundLength: Int, exerciseCount: Int, setCount: Int, muscleGroups: List<String>)`; `Week(weekStart: LocalDate, workoutsDone: Int, target: Int?, dayCounts: List<Int>, trainingMinutes: Int, volume: Long?, streakWeeks: Int)`; `RecoveryGroup(group: String, loadMilli: Int, recovered: Boolean)`; `Health(stale: Boolean, energy: Energy?, sleep: Sleep?, heart: Heart?, activity: Activity?, body: Body?)`; `sealed interface Energy { Scored(score: Int, band: Band, headline: String, asOf: Instant); Learning(daysLeft: Int) }`; `enum Band { GOOD, FAIR, LOW }`; `Sleep(asleepMinutes: Int?, score: Int?, deepMinutes: Int?, remMinutes: Int?, coreMinutes: Int?)`, `Heart(restingBpm: Int?, hrvMs: Int?)`, `Activity(steps: Int?, activeKcal: Int?)`, `Body(weightKg: Double, measuredDate: LocalDate)`. Field optionality follows `snapshot.schema.json` exactly.
- Produces: `object SnapshotReader { fun parse(json: String): Snapshot?; fun read(file: File): Snapshot? }`, null on any violation or I/O error.

- [ ] **Step 1: Gradle.** Add the plugin and dependencies from Global Constraints, plus `testOptions { unitTests.isReturnDefaultValues = true }`. Add a `test` source set resource dir pointing at the repo fixtures: `sourceSets["test"].resources.srcDir("../../../../contracts/widget_snapshot/v1/fixtures")` so tests load `valid/full.json` from the classpath.
- [ ] **Step 2: Write failing tests** in `SnapshotReaderTest`:
  - `everyValidFixtureParses`: each of `valid/{full,training_only,no_program,watch_session,energy_learning,variants}.json` gives non-null.
  - `everyInvalidFixtureIsRejected`: each of the 12 `invalid/*.json` gives null.
  - `fullFixtureValues`: `full.json` → `training.week.target == 4`, `dayCounts == listOf(0,1,0,1,0,0,0)`, `health!!.energy == Energy.Scored(72, Band.GOOD, "Ready to train", Instant.parse("2026-12-04T06:45:00Z"))`, `health.body!!.weightKg == 78.4`, `load == LoadUnit.KG`, `uses24h`.
  - `learningEnergy`: `energy_learning.json` → `Energy.Learning`.
  - `truncatedFileIsNoSnapshot`: `parse(full.dropLast(10)) == null`; `read(nonexistentFile) == null`.
- [ ] **Step 3: Implement** `SnapshotReader` with `org.json`. Strict: reject unknown keys at every object (compare `keys()` with the allowed set), wrong types, nulls, out-of-range values, more than 8 recovery groups, `day_counts.size != 7`, `schema_version != 1`, `expires_at_utc <= generated_at_utc`, byte size > 8192. Do not reimplement every schema rule beyond those the invalid fixtures cover plus types and ranges.
- [ ] **Step 4: Verify locally with the JVM harness.** Google Maven is blocked here but Maven Central and the Gradle plugin portal work, and `/opt/gradle/bin/gradle` (8.14.3) is installed. Create `/tmp/claude-0/-home-user/ecb0788f-51b5-556f-99af-0a94da2f6aea/scratchpad/widget-jvm/` (never committed): `settings.gradle.kts` + `build.gradle.kts` with `kotlin("jvm") version "2.4.0"`, `mavenCentral()`, deps `org.json:json:20250517`, `junit:junit:4.13.2`; `sourceSets.main.kotlin.srcDir` = the repo's `widgets/` main dir with an include filter for the pure files (`Snapshot.kt`, `SnapshotReader.kt`, `Format.kt`, `Links.kt`, `WidgetContent.kt`, `RefreshTime.kt`), test srcDir = the repo's widgets test dir excluding Glance tests, test resources = the contract fixtures dir. Run `gradle test` there: expect the new tests to FAIL before Step 3 and PASS after. Later tasks reuse this harness. Also run `python3 -m unittest discover -s tool -p 'test_*.py'` (must stay green).
- [ ] **Step 5: Commit** `feat(android-widgets): snapshot reader`.

### Task 2: Formatting and links

**Files:** Create `widgets/Format.kt`, `widgets/Links.kt`. Test `FormatTest.kt`, `LinksTest.kt`. Modify `apps/mobile/test/widgets/widget_destination_test.dart`.

**Interfaces:**
- Produces: `object Format { const val MISSING = "—"; fun duration(minutes: Int?): String /*"7h 15m", "45m"*/; fun count(n: Number?): String /*grouping, Locale.getDefault()*/; fun weight(kg: Double?, unit: LoadUnit): String /*one decimal; lb = kg*2.20462*/; fun volume(v: Long?, unit: LoadUnit): String /*"18,500 lb"*/; fun clock(at: Instant, zone: ZoneId, uses24h: Boolean): String /*"08:42" or "8:42 AM"*/ }`. Missing input → `MISSING`.
- Produces: `object Links { const val PREFIX = "beyondrep://open/"; fun today(); train(); active(); next(planUuid: String); progress(); recovery(); health(); energy(); sleep(); heart(); activity(); body(): String; val ALL_STATIC: List<String> }`.

- [ ] **Step 1: Failing tests:** `durationFormats` (435 → "7h 15m", 45 → "45m", null → "—"); `asOfTwelveHour` (`clock(2026-12-04T03:12:00Z, Asia/Kolkata, false) == "8:42 AM"`, true → "08:42"); `volumeInPounds` (`volume(18500, LB) == "18,500 lb"` with `Locale.US`); `weightOneDecimal` (`weight(78.4, KG) == "78.4 kg"`, `weight(78.4, LB) == "172.8 lb"`); `nextLinkCarriesUuid` (`next("2222…") == "beyondrep://open/workout/next?id=2222…"`).
- [ ] **Step 2: Dart parity test** in `widget_destination_test.dart`: a `group('Android widget links')` listing the same 11 static links plus one `workout/next?id=` link literally, asserting `widgetRouteFor(link, …)` is not `/today` except for `beyondrep://open/today`. Add a comment pointing at `Links.kt`; add a Kotlin test `staticLinksMatchDartList` asserting `Links.ALL_STATIC` equals the same literal list.
- [ ] **Step 3: Implement**, run `flutter test test/widgets/widget_destination_test.dart` (PASS), commit `feat(android-widgets): formatting and links`.

### Task 3: Widget content and states

**Files:** Create `widgets/WidgetContent.kt`. Test `WidgetContentTest.kt`.

**Interfaces:**
- Consumes: Task 1 types, Task 2 `Format`, `Links`.
- Produces: `enum class WidgetKind { TODAY, NEXT_WORKOUT, ENERGY, WEEKLY, RECOVERY, SLEEP, HEALTH_OVERVIEW, VOLUME, STREAK, ACTIVITY, HEART, BODY, METRIC }`; `enum class Metric(val key: String) { ENERGY("energy"), SLEEP("sleep"), STEPS("steps"), ACTIVE_KCAL("active_kcal"), RESTING_HR("resting_hr"), HRV("hrv"), WEIGHT("weight"), VOLUME("volume"), STREAK("streak"), WORKOUTS_WEEK("workouts_week") }` with `fromKey(String?): Metric` defaulting to `ENERGY`.
- Produces: `class ContentInputs(snapshot: Snapshot?, now: Instant, zone: ZoneId)` and `object WidgetContent` with one function per kind returning a sealed result:
  - `sealed interface Content { object NoSnapshot; data class Ready<T>(val body: T, val footer: Footer?, val link: String) }`, `enum Footer { UPDATE /*"Open BeyondRep to update"*/, ESTIMATE /*"Estimated recovery"*/ }`.
  - Shared state helpers: `isExpired(s, now) = !now.isBefore(s.expiresAt)`; `weekCurrent(s, now, zone) = today in [weekStart, weekStart+6]` where today = `now.atZone(zone).toLocalDate()`; `healthState(s, now): HealthState { NOT_CONNECTED, EXPIRED, STALE, FRESH }`.
  - Bodies are plain data with already-formatted strings and a `colour: MetricColour` enum (`TRAINING, ENERGY, SLEEP, HEART, ACTIVITY, BODY, TIME, NEUTRAL, AMBER`) and a `contentDescription: String`. Exact fields per kind follow the spec table; name them in the code, not here.
  - Taps: TODAY body → `Links.today()`, its session button → `active()`, next workout → `next(planUuid)`; NEXT_WORKOUT → `active()` while `activeSession != null` else `next(...)` else `train()`; ENERGY → `energy()`; WEEKLY, VOLUME, STREAK → `progress()`; RECOVERY → `recovery()`; SLEEP → `sleep()`; HEALTH_OVERVIEW → `health()`; ACTIVITY → `activity()`; HEART → `heart()`; BODY → `body()`; METRIC → that metric's link; NoSnapshot → `today()`.
- [ ] **Step 1: Failing tests** (inputs built by loading fixtures and copying with `.copy`):
  - `noSnapshotForEveryKind`: null snapshot → `NoSnapshot` for all 13 kinds.
  - `energyFresh`: full at 2026-12-04T10:40Z → score "72", band GOOD, colour ENERGY, asOf "06:45" (zone UTC).
  - `energyLowUsesAmberTag`: band LOW → tag colour AMBER, number colour ENERGY.
  - `energyLearning`: → "2 days to learn" (use the fixture's value).
  - `expiredHealthShowsMissing`: now = expiresAt → energy value "—", footer UPDATE.
  - `expiredAfterZoneChange`: now = expiresAt + 1s, zone `Pacific/Kiritimati` → still expired.
  - `notConnected`: training_only → ENERGY body says not connected (string id `widget_connect_health`), TODAY still shows next workout.
  - `staleShowsAsOf`: `health.stale = true` → `stale == true` flag set in body.
  - `missingStepsIsDash`: activity.steps null → "—", description contains "not available".
  - `weekBlockHiddenAfterRollover`: full, now 2026-12-06T00:05 local (next Sunday) → week dots null, "—"; NEXT_WORKOUT still Ready with title "Upper A".
  - `weekTargetText`: target 4 → "2 of 4 this week"; target null → "2 this week".
  - `nextWorkoutResumeWhileActive`: full → link `active()`, label "Resume"; no_program → link `train()`.
  - `recoveryTopSixByLoad`: 8 groups → 6 rows sorted by `loadMilli` desc, footer ESTIMATE.
  - `metricHealthWithoutConnection`: Metric STEPS on training_only → not connected.
  - `metricVolumeAndStreak`: Metric VOLUME on full → "8,400 kg"; STREAK → "3".
- [ ] **Step 2: Implement** `WidgetContent`. String text that the user sees is produced as a string resource id plus args where it is a sentence (`@StringRes` ints from `R.string`), so Task 5's strings.xml is the source. To keep this layer JVM-testable, represent text as `data class Text(val res: TextRes, val args: List<String> = emptyList())` with `enum TextRes` mirroring the string names, mapped to `R.string` in the UI layer (Task 4).
- [ ] **Step 3: Run tests, commit** `feat(android-widgets): widget content and states`.

### Task 4: Glance widgets, receivers, resources, refresh

**Files:**
- Create: `widgets/ui/Theme.kt` (ColorProviders day/night from Global Constraints), `widgets/ui/Components.kt` (`WidgetCard`, `MetricValue`, `WeekDots`, `LoadBar`, `StateMessage`), `widgets/ui/<Kind>Widget.kt` per kind, `widgets/BeyondRepWidgets.kt` (13 `GlanceAppWidget` + 13 `GlanceAppWidgetReceiver`), `widgets/WidgetRefresher.kt`, `widgets/ExpiryWorker.kt`, `widgets/RefreshTime.kt` (pure).
- Create: `res/xml/widget_<kind>.xml` ×13, `res/values/strings.xml` additions (`widget_*`), `res/layout/widget_preview_<kind>.xml` or static `drawable` previews.
- Modify: `AndroidManifest.xml` (13 receivers, `exported="true"`, `APPWIDGET_UPDATE` filter, meta-data), `WidgetBridge.kt` (call `WidgetRefresher.refresh(context)` after a successful publish or clear).
- Test: `RefreshTimeTest.kt`, `WidgetGlanceTest.kt` (glance-appwidget-testing), `tool/test_widget_strings.py`, `tool/test_widget_platform_config.py` additions.

**Interfaces:**
- Consumes: Tasks 1-3.
- Produces: `object WidgetRefresher { fun refresh(context: Context) }` updates all 13 widgets (`GlanceAppWidget.updateAll`) on `Dispatchers.Default` in a `SupervisorJob` scope, catching all exceptions, then schedules expiry. `object RefreshTime { fun next(s: Snapshot?, now: Instant, zone: ZoneId): Instant? }` = earliest future of `expiresAt` and next Sunday 00:00 local after `now`; null when no snapshot. `ExpiryWorker : CoroutineWorker` → `updateAll` + reschedule; unique work name `beyondrep_widget_expiry`, `ExistingWorkPolicy.REPLACE`.

- [ ] **Step 1: Failing tests:** `RefreshTimeTest.earliestOfExpiryAndSunday` (full, now Sat 2026-12-05T10:00Z UTC → 2026-12-06T00:00Z, since expiry 2026-12-05T00:00Z is past); `nullWithoutSnapshot`. `tool/test_widget_strings.py`: parses `apps/mobile/android/app/src/main/res/values/strings.xml`, for every `widget_*` string fails on regex `\bplan(ned|s)?\b`, `readiness`, `rest day`, weekday names (case-insensitive); and asserts every `res/xml/widget_*.xml` has `updatePeriodMillis="0"` and no `keyguard`. `tool/test_widget_platform_config.py`: 13 receivers declared, none with `BROWSABLE`, Metric has `android:configure` pointing at `MetricConfigActivity`.
- [ ] **Step 2: Glance UI.** One `GlanceAppWidget` per kind with `SizeMode.Responsive(setOf(small, medium, large as applicable))` (small 110×110 dp, medium 250×110, large 250×250). `provideGlance` reads `SnapshotReader.read(file)` on IO, builds content with `Instant.now()` and `ZoneId.systemDefault()`, renders. Clicks use `actionStartActivity(Intent(ACTION_VIEW, Uri.parse(link)).setClass(context, MainActivity::class.java))`. Each composable sets `semantics { contentDescription = ... }` on the card.
- [ ] **Step 3: Glance tests** with `runGlanceAppWidgetUnitTest`: Today medium shows "Upper A" and "72"; NoSnapshot shows "Open BeyondRep to set up"; Energy click action has data `beyondrep://open/health/energy`.
- [ ] **Step 4: Bridge hook.** In `WidgetBridge.runOffMain` success path for `publish` and `clear`, call `WidgetRefresher.refresh(context)`; failures must not change the method result.
- [ ] **Step 5: Run** `python3 -m unittest tool.test_widget_strings tool.test_widget_platform_config` (PASS), full tool suite, commit `feat(android-widgets): Glance widgets and refresh`.

### Task 5: Metric widget configuration

**Files:** Create `widgets/MetricConfigActivity.kt`, `widgets/MetricStore.kt`, `res/layout/activity_metric_config.xml`. Modify manifest (activity `exported="true"` with `APPWIDGET_CONFIGURE` filter), `res/xml/widget_metric.xml` (`android:configure`, `widgetFeatures="reconfigurable|configuration_optional"`). Test `MetricStoreTest.kt`.

**Interfaces:**
- Consumes: `Metric` (Task 3).
- Produces: Metric key stored in Glance `PreferencesGlanceStateDefinition` under `stringPreferencesKey("metric")`; `MetricWidget` reads it via `currentState`, default `Metric.ENERGY`.
- [ ] **Step 1: Failing test** `fromKeyDefaultsToEnergy` (`Metric.fromKey(null)`, `fromKey("bogus")` → ENERGY; every `Metric.key` round-trips).
- [ ] **Step 2: Activity:** `RESULT_CANCELED` set first; list of the 10 metrics (labels in strings.xml, `widget_metric_*`); on tap write the key with `updateAppWidgetState(context, glanceId, ...)`, `MetricWidget().update(...)`, return `RESULT_OK` with `EXTRA_APPWIDGET_ID`. Plain Android views, app colours, light and dark via `values-night`. Invalid widget id → finish.
- [ ] **Step 3: Run tests, commit** `feat(android-widgets): Metric widget setup`.

### Task 6: CI, docs, release checks

**Files:** Modify `.github/workflows/mobile_ci.yml` (after "Android debug APK": step "Android widget unit tests", `working-directory: apps/mobile/android`, `run: ./gradlew :app:testDebugUnitTest --no-daemon`), `docs/ROADMAP.md`, `docs/RELEASE.md` (section "Android widgets (#83 PR 2)", device checks not run: add/resize/remove each widget, light and dark, largest font, signed out, account switch, midnight expiry, Sunday rollover, every tap destination with app closed and open, Metric configure and reconfigure, launcher previews), `docs/adr/0024-widget-snapshot-on-device.md` status line ("Android widgets implemented in source (PR 2)"), `docs/REPOSITORY_LAYOUT.md` if it lists Android sources.
- [ ] **Step 1:** If `tool/test_*` pins `mobile_ci.yml` steps, update that test first and watch it fail, then edit the workflow.
- [ ] **Step 2:** Run the full tool suite, `flutter test`, `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`. All green.
- [ ] **Step 3: Commit** `docs(android-widgets): CI step, roadmap and release checks`.
