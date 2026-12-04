# Widgets and complications, PR 1: shared foundation (design)

Issue: [#83](https://github.com/mishraaditya595/BeyondRep-Health/issues/83). Plan of record: the four-PR breakdown in [issue comment 7403333230](https://github.com/mishraaditya595/BeyondRep-Health/issues/83#issuecomment-7403333230). Policy: [ADR-0024](../../adr/0024-widget-snapshot-on-device.md). Mockups (concept only): branch `design/issue-83-widget-mockups`, `docs/design/issue-83/`.

Status: design, awaiting owner approval. Nothing here is implemented.

## Intent

BeyondRep should be visible without opening it: home screen widgets on Android, iPhone and iPad, iOS Lock Screen accessories, Apple Watch complications and Smart Stack, and Wear OS complications and Tiles. The owner chose a hybrid training-plus-health product direction and a **shared data contract with native rendering**: the phone computes every number once, in Dart, with the existing domain code; each platform only draws a stored snapshot.

PR 1 builds what the three native PRs consume: the contract, the Dart snapshot builder, the publisher that keeps the snapshot fresh and account-safe, the native store on Android (and the interface on iOS), and the tap destinations. It ships no visible widget.

## Owner decisions this design rests on

1. Hybrid health and training content; shared contract plus native rendering; Lock Screen and Wear Tiles in scope (issue comment 7401191691).
2. Four PRs; PR 1 is the foundation; no scope reduction and no separate hardening PR (issue comment 7403333230).
3. **2026-12-04, decision card in the project thread:** widgets may keep a small display-only copy of health and energy values on the device, per account, expired at local midnight, deleted on sign-out or revoked access, and hidden while the device is locked. Recorded as ADR-0024.

Defaults proposed to the owner on 2026-12-04:

- No rest-day state. Programs are ordered routines without weekdays (UX simplify), so nothing confirms a rest day. "Next workout" is always the next routine in order.
- The weekly target is the active program's routine length (number of workouts in one round). Without an active program the week shows only the count.
- Personal Records is left out of the catalogue (the app has no personal-records feature, only a best set per finished workout); a separate issue will propose it.
- Confirmed by the owner 2026-12-04: no rest-day state, program routine length as the weekly target, Personal Records left out, no "planned" wording, four PRs only.
- Wear OS health complications (owner, 2026-12-04): the Wear app reads what it can itself from Wear Health Services passive monitoring (daily steps, daily calories, heart rate), which adds watch permissions in PR 4 and amends ADR-0015. Values Health Services does not offer passively (resting heart rate, HRV, sleep) and phone-computed scores (energy, recovery) still come from the phone's `health_snapshot`.
- No "planned" wording on any surface (plan wording guard); "18 sets", "1 workout left".

## Goals

- One versioned, language-neutral contract, `contracts/widget_snapshot/v1`, with JSON Schema, README, valid and invalid synthetic fixtures, and a Python CI test, like the existing contracts.
- A pure Dart builder that turns existing provider values into the snapshot. No scoring is re-implemented: energy comes from `currentEnergy`, muscle recovery from `MuscleRecovery`, the week from the Today/Progress helpers, the next workout from `programRoutineProvider`.
- A publisher that writes the snapshot whenever its inputs change, clears it on sign-out and account change, and drops health sections when health access is revoked.
- A native store on Android, written atomically in app-private, non-backed-up storage, and the same method-channel interface on iOS (the App Group store arrives in PR 3).
- A fixed list of tap destinations, parsed and validated in Dart, that never starts or creates a workout.
- Tests for snapshot content, account isolation, expiry, missing data, offline, the destinations and the contract fixtures.

## Non-goals (PR 1)

- No widget, complication or Tile UI (PRs 2 to 4).
- No Glance, WidgetKit, App Group, widget extension, new App ID, provisioning profile or `codemagic.yaml` change.
- No `watch_link/v1` change. The watches already receive `plans_snapshot` and `health_snapshot`; PR 4 adds what is missing (see "Watch data" below), as optional fields.
- No backend, migration, Supabase or telemetry change. No new Flutter dependency.

## Anti-goals

- A widget showing another account's data, or any data after sign-out.
- A missing value drawn as 0, or yesterday's health value shown as today's.
- A tap that starts, creates or duplicates a workout.
- Health values in Supabase, sync, export, logs, crash reports or OS backups.

## Approaches considered (for the bridge)

The overall architecture was chosen by the owner. The open "how" was how Dart hands the snapshot to native code.

1. **`home_widget` plugin** (common Flutter bridge). Saves keys in SharedPreferences and App Group UserDefaults and triggers widget updates. Trade-off: a new dependency (needs approval), key-value storage instead of one atomic document, and its backing store is harder to keep out of backups and to wipe as a whole.
2. **Own method channel plus one JSON file** (chosen, builder's call). Dart sends the whole snapshot as one JSON string; native writes it with write-to-temp then rename. The repository already uses this pattern for every platform bridge (`beyondrep/watch_link`, `beyondrep/health_weight`, and others). No dependency, one atomic file, easy to wipe and exclude from backup.
3. **Native widgets query ObjectBox and Health directly.** Rejected: duplicates domain logic in Kotlin and Swift, which the owner ruled out, and widget extensions cannot read HealthKit while the device is locked.

## Contract: `widget_snapshot/v1`

Location `contracts/widget_snapshot/v1/` with `README.md`, `snapshot.schema.json`, `fixtures/valid/*.json`, `fixtures/invalid/*.json`. Python test `tool/test_widget_snapshot_contract.py` (validates every fixture with the schema plus the cross-field rules in code, like `test_watch_link_contract.py`). Dart parses every valid fixture and rejects every invalid one in a unit test; PRs 2 to 4 add the same fixture test in Kotlin and Swift.

Rules shared with the other contracts: `schema_version` is 1 and other versions are rejected; unknown keys are rejected at every level; times are UTC ISO-8601 with milliseconds; local dates are `YYYY-MM-DD`; text fields have code-point caps; a missing value is an absent key, never 0 or null-as-zero.

Top level:

| Key | Meaning |
| --- | --- |
| `schema_version` | 1 |
| `account_key` | 64-hex HMAC of the user id, the same key the watch link uses. Phone and tablet widgets have no binding: isolation comes from the app clearing the snapshot before another account publishes. Native code compares it with a stored binding only where one exists (watches, PR 4); it is never shown. |
| `generated_at_utc` | When the phone built it. |
| `local_date` | The phone's local day the snapshot describes. |
| `expires_at_utc` | The next local midnight in UTC. After it, natives show the day-independent parts only (next workout, week if the week has not rolled over) and every health and energy value as missing. |
| `units` | `{ "load": "kg"\|"lb" }` for volume; health units are fixed per field. |
| `locale_hints` | `{ "uses_24h": bool }` so natives format times like the app. The week always starts on Sunday, as in the app (`progress_overview.dart` `_weekStart`); no locale week is introduced. |
| `training` | Always present for a signed-in account (below). |
| `health` | Present only while health is connected and readable (below). Absent means "not connected" and natives say so. |

`training`:

- `active_session` (optional): `{ source: "phone"|"watch", kind: "strength"|"activity", title, started_at_utc, paused (optional bool) }`. Present while a phone session (`activeWorkoutProvider`) or a live watch-led session (`phoneLiveSessionProvider`) is in progress, so widgets switch to "Resume". `paused` is left out when the source does not report it. (Builder's call.)
- `next_workout` (optional): `{ program_title, workout_title, plan_uuid, program_uuid, position, round_length, exercise_count, set_count, muscle_groups[≤4] }`. Absent without an active program.
- `week`: `{ week_start_local_date, workouts_done, target (optional: routine length), day_counts[7], training_minutes, volume (optional, in `units.load`, absent when no loaded sets), streak_weeks }`.
- `recovery` (optional): up to 8 `{ group, load_milli (0..1000, higher means more recent training load, as `MuscleRecovery.groups`), recovered: bool }`. `recovered` uses the app's only threshold (`recoveredBelow` = 0.1). The contract carries no third state: natives shade by `load_milli` as the app's muscle map does and say "Estimated recovery". A "partially recovered" band, as in the mockups, needs an owner-approved threshold first and would be an additive field. Absent when no workout in the window. (Builder's call, flagged to the owner.)
- `latest_workout` (optional): `{ title, finished_local_date, duration_minutes, set_count }`, for the Activity/Training tiles.

`health` (each item optional; a value is present only when measured for `local_date`, except weight which carries its own date):

- `connection`: `"connected"`; and `stale: true` when `HealthOverviewController` reports stale energy or readiness (`hasStaleEnergy`/`hasStaleReadiness`).
- `energy`: `{ score 0..100, band: "good"|"fair"|"low", headline (≤24 code points, from the app's energy wording), as_of_utc }`, or `{ learning_days_left }` while the baseline is building.
- `sleep`: `{ asleep_minutes, score (optional), deep_minutes, rem_minutes, core_minutes (all optional) }`.
- `heart`: `{ resting_bpm, hrv_ms }` (each optional).
- `activity`: `{ steps, active_kcal }` (each optional; never estimated).
- `body`: `{ weight_kg, measured_local_date }`.

Size cap: the JSON must stay under 8 KB (Android RemoteViews and WidgetKit timeline budgets); the builder trims `recovery` and `muscle_groups` first and a test checks the cap.

Every value is computed by existing Dart code. The builder only selects, rounds and caps.

## Dart side

New feature folder `apps/mobile/lib/features/widgets/`:

- `domain/widget_snapshot.dart`: immutable model plus `toJson`/`fromJson` with the same validation as the schema.
- `application/widget_snapshot_builder.dart`: a pure function `buildWidgetSnapshot({accountKey, localNow, nowUtc, history, routine, activeSession, recovery, overview, healthConnected, unit, ...})`, in the style of `watch_snapshots.dart`. No provider, store or platform access.
- `application/widget_publisher.dart`: `WidgetPublisher`, modelled on `WatchSyncController`. It listens to `completedWorkoutHistoryProvider`, `programRoutineProvider`, `activeWorkoutProvider`, `phoneLiveSessionProvider`, `muscleRecoveryProvider`, `healthOverviewProvider`, `localNowProvider` and the auth controller; coalesces changes (one publish per event loop turn, at most one per 2 seconds), skips a publish when the JSON is unchanged, and calls the store. Kept alive by a host widget in the signed-in scope, as `WatchSyncHost` is.
- `data/widget_store.dart`: `WidgetStore` interface (`publish(String json)`, `clear()`, `reload()`), the `MethodChannel('beyondrep/widgets')` implementation, and an in-memory fake for tests. A `MissingPluginException` (iOS until PR 3) is caught once and the store becomes a no-op.
- `application/widget_destination.dart`: the destination parser (below).

Account and privacy behaviour:

- Sign-out, account switch and account deletion call `clear()` before the new binding publishes anything. Because the signed-in subtree (and `WatchSyncHost`) is disposed on sign-out, the clear is called from the same sign-out and account-deletion path the watch wipe uses (`watch_wipe_retrier.dart`, `announceWatchAccountDeleted`), not from the publisher. `clear()` is idempotent and is also called once at every app start while signed out and whenever the publisher starts for an account other than the one it last saw in memory, so a failed clear is retried on the next start without any stored flag. The account key is `watchAccountKey(userId)`; the load unit is `watchLoadUnit(sessions)`, as for the watch.
- Health revoked or disconnected: the next snapshot omits `health`. While the health overview is loading or a whole read failed, the publisher does not publish (the file keeps the earlier same-day values, which still expire at midnight). Nothing is read back from the file and no health value is kept in Dart beyond the existing providers. A series that failed is simply absent.
- Nothing is logged except error types, never values (as `programRoutineProvider` does).
- Offline changes nothing: every input is local.

## Native store (Android in PR 1, iOS in PR 3)

Android (`apps/mobile/android`, Kotlin, in `MainActivity`'s channel setup like the other bridges):

- `publish`: write `noBackupFilesDir/widgets/snapshot.json` via a temp file and atomic rename; then ask every BeyondRep widget provider to update (none exist until PR 2, so this is a broadcast with no receiver).
- `clear`: delete the file and update widgets.
- `noBackupFilesDir` is excluded from Auto Backup and device transfer by definition; `allowBackup` is already false. A tool test checks the path stays in `noBackupFilesDir`.
- The Kotlin reader that parses the file and applies expiry is built in PR 2 with its JVM tests.

iOS (PR 3): the same channel writes to the App Group container with `NSFileProtectionCompleteUntilFirstUserAuthentication`, excluded from backup (`isExcludedFromBackup`), then calls `WidgetCenter.shared.reloadAllTimelines()`. Locked-screen hiding uses `.privacySensitive()` on health views. PR 1 defines this in the README only.

## Freshness

- Phone app running: publish on every relevant change, at local midnight (`localNowProvider`), and on resume.
- Phone app not running: widgets read the last snapshot and apply `expires_at_utc` themselves. Health values expire at local midnight. Training values that depend on the day (week counts after the week rolls over, "today") are recomputed natively only by date comparison, never by business logic: after `week_start_local_date + 7`, the week block is shown as missing.
- No background polling, WorkManager job or background health read is added. Refresh is best effort and OS-managed, as the owner's plan states.

## Tap destinations

URI form `beyondrep://open/<destination>[?id=<uuid>]`, used by both platforms (iOS `widgetURL`/`Link`, Android `PendingIntent` with the URI as data). PR 1 registers the scheme (an intent filter on `MainActivity`, Info.plist `CFBundleURLTypes`) and delivers the URI to Dart over `beyondrep/widgets` (launch intent, `onNewIntent`, and on iOS `application(_:open:)`), so destinations can be tested end to end with `adb shell am start -d` or `xcrun simctl openurl` before any widget exists. Dart parses it with the allowlist and calls `GoRouter.go`. A URI that arrives while signed out is dropped; the auth gate shows sign-in and then `/today`. Any app can open a custom scheme, which is why only the allowlist below is accepted.

Allowed destinations and their go_router target:

| Destination | Route |
| --- | --- |
| `today` | `/today` |
| `train` | `/train` |
| `workout/next?id=<plan_uuid>` | `/today`, whose program card shows that routine with its Start button, only if the plan is the active program's next routine; otherwise `/train`. The app has no separate routine preview page, and PR 1 does not add one. |
| `workout/active` | `/train/workout` if `activeWorkoutProvider` has a phone session; the watch mirror route if a watch-led session is live; otherwise `/train` |
| `progress` | `/progress` |
| `recovery` | `/progress` scrolled to the muscle map (existing anchor, or the page top if none) |
| `health`, `health/energy`, `health/sleep`, `health/heart`, `health/activity`, `health/body` | `/health`, `/health/readiness`, `/health/sleep`, `/health/heart`, `/health/activity`, `/health/body` |

Rules: anything else, any extra query key, or a malformed uuid opens `/today`. Signed out, every destination opens sign-in and then `/today` (the deep link is not replayed into another account). A tap never starts a session; "Start" on a widget opens the preview where the person presses Start. Health destinations without health access open their detail page, whose scaffold shows the connect message and goes back to `/health`.

## Watch data (specified here, built in PR 4)

Already on the watches today (`watch_link/v1`): next workout and routine list (`plans_snapshot`), energy, sleep, resting HR, HRV, steps, active energy and 7 days (`health_snapshot`), cleared at midnight and sign-out (ADR-0012 decision 4, ADR-0015). Missing for the agreed watch catalogue: weekly training and muscle recovery. PR 4 adds them as optional keys (`plans_snapshot.week`, `health_snapshot.recovery` or a training block), following the "additive, old watch rejects unknown keys" rule in the watch link README, with fixtures and the link revision bump that PR #159 introduced. The Apple Watch can also read its own health values (existing watch-native reads); the phone's value wins for scores, the watch's own reading may fill raw metrics the phone lacks.

## Docs in PR 1

ADR-0024; a pointer line in ADR-0008, ADR-0009, ADR-0013 and `HEALTH_DATA.md` ("amended by ADR-0024 for the widget snapshot"); `contracts/widget_snapshot/v1/README.md`; `docs/REPOSITORY_LAYOUT.md` and any `tool/test_repository_layout.py` list that enumerates contract folders; `docs/PRIVACY_POLICY_INPUTS.md` line; `docs/ROADMAP.md` status; `docs/RELEASE.md` device checks for the deep links.

## Testing (PR 1)

- Contract: Python schema plus cross-field test; Dart fixture round-trip. The Android app module has no JVM unit tests today, so the Kotlin reader and its fixture test move to PR 2 together with the Gradle test setup; PR 1's Kotlin is only the channel and the atomic file write, checked by a tool test (path in `noBackupFilesDir`, temp-then-rename).
- Builder: next workout with and without a program; active session; week target with and without a program; volume absent without loaded sets; recovery states; energy present, learning and absent; every health value missing (absent, never 0); stale health only for the same day; size cap trimming; `expires_at_utc` across a DST change.
- Publisher: publishes on input change; one publish for a burst; unchanged JSON not re-sent; sign-out clears; account switch clears before publishing the new account; health revoked drops `health`; missing plugin becomes a no-op; failures are swallowed and logged by type only.
- Destinations: every allowed value, unknown values, extra query keys, a plan of another program, `workout/active` without a session, signed out.
- Guards: the wording guards run on any new user-visible strings (there should be none in PR 1).

## Constraints and risks

- **Locked device:** iOS hides health values on the Lock Screen and in locked widgets via `.privacySensitive()`; Android home widgets are not shown on a locked phone by default. Watch faces are always visible; Apple Watch redacts sensitive complications when wrist-down and locked, Wear OS has no equivalent, so PR 4 must decide which Wear complications show health values (owner decision in PR 4's design).
- **Staleness:** without background health reads, energy and sleep update only after the app opens that day. The widget says "Open BeyondRep to update" instead of showing yesterday's values.
- **Apple signing (PR 3/4):** two new App IDs (iPhone widget extension, watch widget extension), an App Group on the app and the extensions, two App Store profiles and an owner-approved `codemagic.yaml` change. GitHub CI does not build the iPhone app; only the owner's Codemagic job proves the iOS packaging.
- **Size of PRs 2 and 4** is large compared with the repository's "small PRs" rule; the owner chose this split.

## Left to the builder

File-level structure inside the folders above, the coalescing implementation, Kotlin package names, the exact `recovery` thresholds (reuse the muscle map's), and the size-cap trimming order beyond "recovery, then muscle groups".
