# Widgets and complications, PR 4: Apple Watch complications and Wear OS complications and Tiles (design)

Issue: [#83](https://github.com/mishraaditya595/BeyondRep-Health/issues/83), PR 4 of 4 in the [four-PR plan](https://github.com/mishraaditya595/BeyondRep-Health/issues/83#issuecomment-7403333230). This PR builds on:

- PR 1 ([#160](https://github.com/mishraaditya595/BeyondRep-Health/pull/160)), which added [ADR-0024](../../adr/0024-widget-snapshot-on-device.md) and the widget rules.
- PR 2 ([#161](https://github.com/mishraaditya595/BeyondRep-Health/pull/161), Android).
- PR 3 ([#162](https://github.com/mishraaditya595/BeyondRep-Health/pull/162), iPhone and iPad).

It also uses the watch link `watch_link/v1`, [ADR-0012](../../adr/0012-apple-watch-companion.md) (Apple Watch) and [ADR-0015](../../adr/0015-wear-os-companion.md) (Wear OS).

Status: design, awaiting owner approval.

## Intent

Apple Watch and Wear OS users can put BeyondRep on the watch face and in quick-glance surfaces:

- On the Apple Watch, these are complications and Smart Stack widgets.
- On Wear OS, these are complications and Tiles.

Each one shows today's training and recovery at a glance and opens the right watch screen. Each works offline from what the watch already has. Each follows the widget rules: midnight expiry, missing values shown as "—", cleared on sign-out, and health values never shown as 0.

## Owner decisions

- **Scope:** the full catalogue from the plan, both watches, in this one PR (2026-12-04: strictly four PRs, no scope reduction, no hardening PR).
- **Apple Watch on-disk copy (2026-12-05):** the Apple Watch may keep a small copy of the health values on disk for its complications, under the same rules as the phone widgets.
  - It expires at local midnight.
  - It is deleted on sign-out and on an account change.
  - It is file-protected, so it can't be read while the watch is locked.
  - It is excluded from backup.
  - This amends ADR-0012 decision 4, which so far kept health values on the watch in memory only.
- **Data path (2026-12-05, approach A):** each watch builds its complication data from what it already receives, `health_snapshot` and `plans_snapshot`, plus new optional weekly-training and recovery fields. The phone does **not** send the PR 1 widget snapshot to the watches.
- **Wear OS's own data (2026-12-04):** Wear OS reads its own passive steps, calories and heart rate through Health Services, which needs new watch permissions and amends ADR-0015. Resting HR, HRV, sleep and every score still come from the phone.
- **Carried over from PRs 1 to 3:**
  - There is no rest-day state.
  - The weekly target is the active program's routine count.
  - The wording never says "plan", "planned" or "readiness".
  - A tap never starts a workout; it opens a screen.
  - The week starts on Sunday.

## Approaches considered

- **A. Each watch builds from what it receives (chosen by Adi).** This is the smallest change to the link. The cost is two more implementations of the widget rules (Swift on the Apple Watch, Kotlin in the Wear core). That is mitigated by golden cases shared with the phone (see Testing).
- B. The phone sends the PR 1 widget snapshot to both watches, and the Apple Watch reuses `BeyondRepWidgetCore`. One source of truth, but a new message type that duplicates health values. Not chosen.
- C. The phone pushes complication updates directly (complication user-info transfer, Data Layer to the complication). It doesn't work offline and still needs a stored copy. Rejected.

## Catalogue

### Apple Watch (WidgetKit, watchOS 10+)

| Kind | Circular | Rectangular | Inline | Corner | Tap |
| --- | --- | --- | --- | --- | --- |
| Energy | gauge 0-100 with score | score, band word, "As of" | "Energy 72 · Good" | gauge + score | Energy detail |
| Next workout | dumbbell + "2/4" | title, "2 of 4", exercises and sets | "Upper A · 2 of 4" | — | workout preview |
| Train / Resume | dumbbell, or "Resume" | — | — | dumbbell | Train, or the running workout |
| Weekly training | ring done/target, "3/4" | 7 day dots, "3 of 4 this week" | "3 of 4 this week" | ring | Train |
| Sleep | asleep time | asleep time and score | "Slept 7h 15m" | asleep time | Sleep detail |
| Resting HR | bpm | — | "Resting 54 bpm" | bpm | Heart detail |
| HRV | ms | — | "HRV 62 ms" | ms | HRV detail |
| Steps | steps | — | "6,400 steps" | steps | Steps detail |
| Active calories | kcal (phone's `active_energy_kcal` only; no new watch HealthKit read) | — | "320 kcal" | kcal | Home |
| Muscle recovery | "4/6" recovered | up to 3 groups with load bars, "Estimated recovery" | "4 of 6 recovered" | — | Recovery |

That makes 10 widget kinds.

- **Smart Stack:** the rectangular family of Next workout, Energy, Weekly training and Muscle recovery. Next workout's rectangular (and every Next workout family) shows Resume and the session title while a workout runs, so Train/Resume needs no rectangular family. Each supplies `relevance`:
  - Next workout is higher in the morning and on days without a finished workout.
  - Train/Resume ranks first while a workout runs, through the rectangular Next workout showing Resume.
  - The exact relevance scores are the builder's call.
- **Missing families:** a family left out in the table ("—") isn't offered for that kind.

### Wear OS

- **Complications:** one data source per kind, the same 10 kinds.
  - Types offered: `SHORT_TEXT` for all, `LONG_TEXT` (Next workout, Weekly training, Energy, Sleep, Muscle recovery), `RANGED_VALUE` (Energy 0-100, Weekly training done/target, Muscle recovery recovered/total) and `MONOCHROMATIC_IMAGE` (Train/Resume).
  - Every one has a content description.
- **Tiles (four):**
  - **Today:** Next workout or Resume, energy score and band, and last night's sleep. It also shows the heart rate now (from the watch, with its time), shown only on this tile and never as resting HR.
  - **Training:** this week's dots, done of target, training time, volume and streak.
  - **Recovery:** up to 6 groups with load bars and "Estimated recovery".
  - **Consistency:** week streak and the last 7 days of workouts (dots). Steps today as a number (the phone has no steps goal).
  - **Tile taps:** they open the matching watch screen and never start a workout.

## Data

### New optional fields (watch_link/v1, build level 3)

These are additive under `schema_version` 1. `link_revision` goes 2 to 3 (bump rule), and Dart, Swift, Kotlin and the fixtures move together. An older watch rejects the new keys and shows "—" until it updates. Phone and watches ship from the same commit, as with level 2.

- **`plans_snapshot.training`** (optional; carries no health values, so it is allowed in `plans_snapshot`). Its fields mirror PR 1 `training.week`, `training.recovery` and `training.next_workout` and are built by the **same** Dart code that builds the widget snapshot (`widget_snapshot_builder.dart`), so nothing is recomputed:
  - `week`: `week_start_local_date`, `workouts_done`, optional `target`, `day_counts` (7), `training_minutes`, optional `volume`, `streak_weeks`.
  - `recovery`: 1 to 8 `{group, load_milli, recovered}`.
  - `next_position`, `round_length`: the "2 of 4" for `today`.
  - `local_date`, the day it was computed.
- No steps goal field: the phone has no steps goal, so steps show as a number everywhere (builder check, 2026-12-05).
- **Older watches:** a watch below level 3 rejects the whole `plans_snapshot` with the new key (strict decoders), so it loses today's workout list until it updates. As at level 2, this is accepted because the phone and watches ship from one commit and nothing is released; the phone does not gate on the watch's level.

### Apple Watch storage (new)

- **New WidgetKit extension `BeyondRepWatchWidgets`.**
  - Bundle id `in.beyondrep.app.watchkitapp.widgets`, watchOS 10.0, embedded in the watch app.
  - It is added through `apps/watch_os/project.yml` and `tool/embed_watch_target.rb`, which embeds the watch app into `Runner.xcodeproj`. The builder confirms which tool owns which target.
  - No signing team goes in the repository.
- **App Group:** the watch app and its extension get `group.in.beyondrep.app` through their entitlements files. This is the same group id as the iPhone; containers are per device.
- **The file and when it's written:** after each `health_snapshot` or `plans_snapshot` it accepts, after its own HealthKit reads, and at session start and end, the watch app writes `<group>/complications/snapshot.json`.
  - It is a small, watch-only JSON with its own versioned shape, defined in `BeyondRepWatchCore`.
  - The write is atomic, with `.completeFileProtectionUntilFirstUserAuthentication` and `isExcludedFromBackup`.
  - It contains `account_key`, `local_date`, `expires_at_utc` (next local midnight), the merged health values, `training` and the active-session title.
  - Merging follows the existing rule: the phone wins for sleep, resting HR and HRV, and steps take the larger value.
  - After writing, the app calls `WidgetCenter.shared.reloadAllTimelines()`.
- **Deletion:**
  - On sign-out, on `account_cleared`, on an account change and on a binding drop (the existing paths).
  - When the read finds `local_date` past or `expires_at_utc` reached, the health values are treated as missing.
- **ADR-0012 decision 4 amendment:** only this file may hold the copy. The journal, `UserDefaults`, logs and the `ack` stay free of health values.

### Wear OS storage

- **Phone values:** the journal already keeps today's `health_snapshot` (with `local_date`) and `plans_snapshot` per account. Complications and Tiles read them through the core, so no new file is needed.
- **Passive data (new):**
  - A `PassiveListenerService` receives daily steps, daily calories and heart rate from Health Services.
  - It keeps only today's latest values in one journal row, `passive_today`: `account_key`, `local_date`, steps, kcal, and latest bpm with its time. The row is replaced on each update and deleted at local midnight, on sign-out and on a binding drop.
  - None of these values is ever sent to the phone, put in a message or written to a log.
  - **Calories:** Health Services' daily calories may be total rather than active. The builder checks this. Active calories never mix with total calories. If only total is available, the Active calories complication uses the phone's `active_energy_kcal` and the watch's value is not shown.
- **Permissions (amend ADR-0015):** `ACTIVITY_RECOGNITION` and `BODY_SENSORS` are already present. New:
  - `BODY_SENSORS_BACKGROUND` for passive heart rate.
  - Whatever the passive client requires on the watch's API levels (the builder checks this).
  - They are requested from the Home screen once, with a short reason. Denial drops only that value.
- **Updates:**
  - Complications use `ComplicationDataSourceUpdateRequester`, called after each journal change that affects them, after passive data arrives (throttled to at most once per 10 minutes), and at local midnight via WorkManager.
  - Tiles use `TileService.getUpdater().requestUpdate`, with a freshness interval that reaches the next midnight.

## Shared rules (both watches)

States, the same as the phone widgets:

- **Not signed in, or no binding:** "Open BeyondRep" plus the logo; the tap opens the app.
- **Health not connected, or the value is missing:** "—", never 0.
- **Expired (past local midnight):** health values show "—". The week resets after the Sunday rollover.
- **Stale:** shows an "As of" time.
- **Workout running:** only Resume and the workout title. On the Apple Watch the file's session entry carries `started_at_utc`; a session older than 6 hours (the stage 5a stale limit) is treated as ended, and the watch app rewrites the file on every launch, so a killed app can't leave Resume up.
- **Week rollover:** once the local date is past the snapshot week's Saturday, week values (done, dots, minutes, volume, streak) show "—", the same rule as PR 2 and PR 3.

These rules live in a pure `WatchWidgetContent` in each watch core:

- In Swift, in `BeyondRepWatchCore`, compiled into the extension by reference.
- In Kotlin, in `:core`.

Their inputs are the stored values plus the clock and time zone. Their outputs are strings, numbers and links. Expected strings come from shared golden cases (below), so both watches agree. Wording parity with the phone widgets is checked by a tool test that compares the watch string tables with the Android and iOS widget string tables for shared keys (Dart does not run the cases). User-visible text says Energy; "readiness" stays an internal route name only, and the wording guards run on the watch strings.

**Privacy while locked:**

- **Apple Watch:** every health value uses `.privacySensitive()`, and the same `redactionReasons` checks as PR 3 hide health colours and shapes. Training values stay visible.
- **Wear OS** has no redaction API for complications. My call: health values show on the face, like the system's own heart rate and steps complications. They show nothing before first unlock, because the stored values are encrypted until then. This is a difference from ADR-0024 decision 6, and the ADR amendment states it. Say if you'd rather hide Wear health complications while the watch is locked. That would need a lock-state check on every update and would show "—" more often.

**Taps (watch screens):**

| Destination | Apple Watch | Wear OS |
| --- | --- | --- |
| Home | the Home page | the Home screen |
| Train | the Train page | the Train screen |
| Workout preview | the preview for today's plan id | the preview for today's plan id |
| Running workout | the workout | the workout |
| Detail screens | Readiness, Sleep and metric details (existing) | Readiness, Sleep and metric details (existing) |
| Recovery | **new small detail screen** listing the groups with load bars | **new small detail screen** listing the groups with load bars |

- **Apple Watch link format:** a `beyondrep-watch://` URL handled by `onOpenURL` in `RootView`, through an allowlist in the core.
- **Wear OS link format:** an explicit `PendingIntent` to `WearMainActivity` with a route extra, checked against the same allowlist in `:core`.
- **Why a new Recovery screen:** the plan requires any metric that needs a new watch detail screen to include it in scope. Weekly training opens Train, which already shows the week.

**Appearance:**

- The Performance V2 metric colours, the same as PR 2 and PR 3: energy mint, sleep purple, heart red, activity orange, training lime.
- **Apple Watch:** key values use `.widgetAccentable()` for tinted faces.
- **Wear OS:** monochrome-safe images, plus colour on `RANGED_VALUE` where the face allows it.
- Always-on and ambient modes use no animation and no seconds.

## Testing

- **Golden cases:**
  - New `contracts/watch_link/v1/cases/complications/*.json`: stored inputs (health, training, session, passive) plus `now` and `zone`, and the `expected` content per kind.
  - Swift (`swift test` in `BeyondRepWatchCore`, macOS CI), Kotlin (`:core:test`) and a Python reference all run them.
  - Expected strings match the phone widget strings for the same values.
- **Contract:** fixtures for `plans_snapshot.training` (valid and invalid), with Python, Dart, Swift and Kotlin agreeing. Tests for the link_revision bump. The Dart builder test checks that the watch `training` equals the widget snapshot's `training` for the same state.
- **Apple Watch:**
  - Storage write, protection, expiry and clear, as unit tests in the core.
  - Extension build plus `.appex` checks in the `ios-with-watch` CI.
  - A tool test that checks targets, entitlements, bundle ids and that no signing team is present.
- **Wear OS:**
  - `:core:test` for content, routes and `passive_today` expiry and clear.
  - `:app:assembleDebug` on CI, with Robolectric-free unit tests where practical.
- **Device checks in RELEASE.md (none run in this PR):**
  - Add each complication on several faces.
  - The Smart Stack.
  - Each Wear Tile.
  - Taps, cold and warm.
  - Midnight expiry.
  - Sign-out.
  - Locked watch.
  - Ambient mode.
  - Phone disconnected.
  - The passive permission prompt and a denial.
  - Battery over a day.

## Apple setup Adi does (after the code is done, before the next TestFlight build)

1. Enable App Groups on the App ID `in.beyondrep.app.watchkitapp` and tick `group.in.beyondrep.app`.
2. Create the App ID `in.beyondrep.app.watchkitapp.widgets` with the same group.
3. Regenerate `beyondrep_watch_app_store`. Create `beyondrep_watch_widgets_app_store` ("Apple Distribution").
4. Upload both to Codemagic with exactly those reference names.

The `codemagic.yaml` line ships in this PR, as you approved for PR 3.

Until steps 1 to 4 are done, a TestFlight build from main fails at archive code signing.

## Non-goals

- No change to how the watches record or sync workouts.
- No new scores on the watch.
- No Live Activities.
- No interactive complication buttons.
- No Wear OS watch face of our own.
- No phone widget changes.

## Risks

- **PR size:** both native implementations, contract changes and two new screens.
- **Builds only in CI:** Swift on macOS CI. On the Android side, `:core` runs locally and `:app` runs on CI.
- **Health Services passive data** differs between devices, and calories may be total only. Battery use is checked on Adi's watch.
- **Build level 3** means the phone and both watches must update together.
