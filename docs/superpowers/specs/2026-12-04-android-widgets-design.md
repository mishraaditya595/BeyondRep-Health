# Widgets and complications, PR 2: Android home screen widgets (design)

Issue: [#83](https://github.com/mishraaditya595/BeyondRep-Health/issues/83), PR 2 of 4 in the [four-PR plan](https://github.com/mishraaditya595/BeyondRep-Health/issues/83#issuecomment-7403333230). Builds on PR 1 ([#160](https://github.com/mishraaditya595/BeyondRep-Health/pull/160), [foundation design](2026-12-04-widgets-foundation-design.md), [ADR-0024](../../adr/0024-widget-snapshot-on-device.md), contract `contracts/widget_snapshot/v1`). Mockups (concept only): branch `design/issue-83-widget-mockups`, `docs/design/issue-83/home-screen-widgets.svg`.

Status: design, awaiting owner approval.

## Intent

Android users can add BeyondRep widgets to the home screen. Each one draws the PR 1 snapshot natively, opens the right screen on tap, and handles signed-out, not-connected, missing, stale and expired data, without any business logic in Kotlin.

## Owner decisions

- Catalogue from the plan, minus Personal Records (2026-12-04).
- **One configurable Metric widget; every other widget is fixed** (decision card, 2026-12-04).
- No rest-day state; weekly target = active program's routine length; no "planned" wording; four PRs only, no hardening PR.
- Hybrid health and training content; native rendering with Jetpack Glance; Performance V2 colours.

## Catalogue (13 widgets)

Sizes are Android cells. "Small" = 2x2, "medium" = 4x2, "large" = 4x4. Each widget is resizable within its range; Glance `SizeMode.Responsive` picks the closest layout.

| Widget | Sizes | Shows | Tap |
| --- | --- | --- | --- |
| Today (flagship) | medium, large | Active session ("Resume") or next workout with exercise and set counts; energy score and band; last night's sleep; week dots and done/target. Large adds steps and resting HR. | body: `today`; Resume: `workout/active`; next workout: `workout/next?id=` |
| Next workout | small, medium | Program and workout title, position "2 of 4", exercises and sets; medium adds muscle groups. "Resume" while a session runs. | `workout/next?id=` or `workout/active` |
| Energy | small | Score in mint, band word, "As of 8:42". Learning state: "N days to learn". | `health/energy` |
| Weekly training | medium | Seven Sunday-to-Saturday dots, "3 of 4 this week" (or "3 this week"), training time. | `progress` |
| Muscle recovery | medium | Up to 6 groups as rows with a load bar, "Recovered" when the flag says so, footer "Estimated recovery". | `recovery` |
| Sleep | small, medium | Asleep time, score; medium adds deep, REM and core bars. | `health/sleep` |
| Health overview | large | Energy, sleep, resting HR, HRV, steps, active kcal, weight in a grid. | `health` |
| Training volume | small | This week's volume with unit. | `progress` |
| Training streak | small | Weeks in a row. | `progress` |
| Activity | small | Steps and active kcal. | `health/activity` |
| Heart | small | Resting HR and HRV. | `health/heart` |
| Body weight | small | Latest weight and its date. | `health/body` |
| Metric (configurable) | small | One chosen metric: energy, sleep, steps, active kcal, resting HR, HRV, weight, week volume, streak, workouts this week. | that metric's destination |

The Metric widget opens a configuration screen when added (`android:configure`, `widgetFeatures="reconfigurable|configuration_optional"`, default Energy). The choice is stored per widget id in Glance's widget state (a metric key, never a value) and is removed when the widget is removed.

## States (every widget)

Evaluated in Kotlin from the snapshot and the device clock, never by recomputing scores:

1. **No snapshot** (never signed in, signed out, other account cleared it): logo plus "Open BeyondRep to set up". Tap: `today` (the app's sign-in gate takes over).
2. **Health not connected** (no `health` block): health parts show "Connect health in BeyondRep"; training parts still show.
3. **Expired** (now ≥ `expires_at_utc`): every health and energy value shows "—" and the footer "Open BeyondRep to update"; the week block is shown only while `local_date` of the device is inside the snapshot's week, otherwise "—"; next workout and recovery stay (they are not day-bound, recovery is labelled an estimate).
4. **Stale** (`health.stale`): values shown with "As of" time in secondary ink.
5. **Missing value**: "—" with a content description "not available", never 0.

## Architecture

All new Kotlin lives in `apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/widgets/`:

- `SnapshotReader.kt` (pure): reads `noBackupFilesDir/widgets/snapshot.json`, decodes it strictly with `org.json` (already in the platform; no new JSON dependency) into data classes mirroring the contract, rejects unknown keys and any rule the contract states. A file that fails to parse is treated as "no snapshot".
- `WidgetContent.kt` (pure): one function per widget kind, `(Snapshot?, Instant, ZoneId) -> <Kind>Content`, applying the states above and formatting (24-hour flag, units, "As of"). This is the layer the tests cover.
- `Format.kt` (pure): durations ("7h 42m"), numbers with grouping, weight to 0.1, volume with unit, using the snapshot's `uses_24h`.
- `Links.kt` (pure): builds `beyondrep://open/...` strings from content; the intent is `ACTION_VIEW` with that data, explicit component `MainActivity`. MainActivity is already `singleTop`-style for links (PR 1 handles `onNewIntent`), so a tap while the app runs reuses it; the device check confirms this. Every link is one the PR 1 Dart allowlist accepts (`widget_destination.dart`).
- `ui/` Glance composables, one file per widget plus shared pieces (`WidgetCard`, `MetricValue` big-number-small-unit, `WeekDots`, `LoadBar`, `StateMessage`). They render content only.
- `BeyondRepWidgets.kt`: one `GlanceAppWidget` + `GlanceAppWidgetReceiver` per widget kind (13 receivers in the manifest, each with `res/xml/widget_<kind>.xml`: min/target cells, `resizeMode`, `updatePeriodMillis="0"`, description, `previewLayout` (API 31+) and a static `previewImage` drawable for older launchers; no `keyguard` category).
- `MetricConfigActivity.kt`: a small native list (plain Android views in the app's colours, no new UI library) to choose the metric; sets `RESULT_OK` with the widget id.
- `WidgetRefresher.kt`: `updateAll()` for every kind, called by PR 1's `WidgetBridge` after `publish` and `clear` (the deferred broadcast), plus scheduling.

### Refresh and expiry

- After every publish or clear: update all widgets (coroutine on `Dispatchers.Default`, errors caught, nothing logged but the type).
- At `expires_at_utc`: one WorkManager one-time request (unique name, `REPLACE`) re-renders widgets so values turn into "—" at midnight. WorkManager is already a Glance dependency; no exact-alarm permission. Also at the next Sunday 00:00 for the week rollover (the same request, at the earlier of the two times).
- `updatePeriodMillis = 0`; no polling, no background health reads.
- On boot or app update, receivers re-render from the file (Glance handles `onUpdate`).

### Appearance

- Colours: Performance V2 tokens from `docs/DESIGN_SYSTEM.md` (surface, ink, secondary ink, metric colours: training lime / forest, energy mint, sleep purple, heart red, activity orange, body pink, time yellow), light and dark via `GlanceTheme` `ColorProviders` with day/night pairs. Not Material You dynamic colour: the brand colours carry meaning.
- Card: filled surface, radius 22 (system `cornerRadius` from API 31 where the launcher clips), padding 16, big number + small unit.
- Text in `sp` so system font size applies; at the largest scale layouts drop secondary lines rather than clip.
- Content descriptions per widget ("Energy 72, good, as of 8:42"), the same spoken forms the app uses.
- Muscle recovery uses load bars, not the anatomical artwork: the app's muscle map is drawn in Flutter and cannot be reused natively without duplicating it (builder's call, flagged to the owner).

### Strings and wording

All text in `res/values/strings.xml`. A tool test (`tool/test_widget_strings.py`) fails on "plan", "planned", "readiness", weekday-program wording and "Rest day", matching the app's wording guards.

## Testing

- JVM unit tests (`app/src/test`, JUnit 4, no Robolectric) for `SnapshotReader` against every contract fixture (valid decodes, invalid rejects), `WidgetContent` for every widget and state (no snapshot, not connected, expired across midnight and week rollover, stale, missing, learning energy, active session, no program, watch session), `Format`, `Links` (every link is in a list that a Dart test also checks against `widgetRouteFor`, so both sides agree), expiry scheduling time.
- Glance unit tests with `androidx.glance:glance-appwidget-testing` for a few layouts (Today medium and large, Metric) to assert key texts and click actions.
- CI: `mobile_ci` gains `./gradlew :app:testDebugUnitTest` after the debug APK step (an owner-reviewed workflow change).
- Device checks in `docs/RELEASE.md`: add, resize, remove each widget; light and dark; largest font; signed out; account switch; midnight expiry; tap destinations; Metric configure and reconfigure; launcher preview images.

## Dependencies and build

- `androidx.glance:glance-appwidget:1.2.0` and `glance-material3:1.2.0` (latest stable, August 2026), `androidx.work:work-runtime-ktx` at the version Glance resolves, `glance-appwidget-testing` for tests, JUnit 4.
- The Compose compiler Gradle plugin `org.jetbrains.kotlin.plugin.compose` at the app's Kotlin version (2.4.0) and `buildFeatures { compose = true }` in `apps/mobile/android/app`.
- If AGP 9.1.0 and Glance 1.2.0 do not resolve together on CI, the builder records it and the owner decides on an AGP bump; no silent downgrade of the catalogue.

## Non-goals

- No Dart or contract change expected (every value is already in the snapshot). If one turns out to be needed, it is additive and goes through the contract test.
- No lock screen or Glanceable Hub category; no Wear OS or iOS work.
- No personal records widget.

## Risks

- PR size: 13 widgets in one PR (owner's choice).
- Native build only on CI (the container cannot reach Google's Maven).
- Launcher differences in sizing and corner radius; verified on Adi's devices only.
