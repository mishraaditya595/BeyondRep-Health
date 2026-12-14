# Fresh steps and sleep on watch complications (plan)

Bug (owner, 2026-12-11): the steps and sleep complications show old values until the app is opened. Steps do not move; after waking up, Sleep shows nothing.

PR #180 (2026-12-09) already added a 15 minute background refresh task and HealthKit background delivery on the Apple Watch. This plan fixes what is still wrong after it.

## Root causes

1. **Steps: a stale phone count hides the watch's progress (both watches).** `HealthMerge.today` (Swift) and `ComplicationSnapshot.make` (Kotlin) show `max(phone steps, watch steps)`. The phone's count (iPhone or phone plus watch, from Health / Health Connect) is only sent when the phone app runs. The watch's own store counts only what the watch recorded (it lacks the phone's own steps, or gets them late), so it is usually lower. From the moment the phone app sends 6,400, the complication stays at 6,400 until the watch's own total passes it, which can take the rest of the day. Background refreshes run, but the number they publish does not change.
2. **Apple Watch: the background refresh chain can break.** `WatchAppDelegate.handle` asks for the next refresh only after the HealthKit read finishes. If the task expires first (the expiration handler completes it) or the app is suspended mid-read, no next refresh is ever requested, and only an app launch or a trip to the background asks again. The task can also be completed twice (expiration handler, then the normal path). After midnight every health value is blank until a background read republishes, so a broken chain shows as "Sleep empty after waking".
3. **Apple Watch: a WatchConnectivity wake does not re-read health.** When the phone sends anything, the watch app gets a `WKWatchConnectivityRefreshBackgroundTask`, but it only waits for the transfers; it does not re-read HealthKit, so a free wake-up is wasted.
4. **Wear OS: the passive steps update is dropped, not delayed.** `PassiveDataService` asks complications to update at most once per 10 minutes (`UpdateThrottle`). A batch inside the window is saved to the journal but the update request is dropped, and nothing asks later. When you stop walking, the face keeps the value of the last batch that got through, until the next batch more than 10 minutes later.
5. **Wear OS sleep (not fixed here).** Health Services has no sleep data, so the Wear OS Sleep, HRV and resting HR complications only ever show the phone's values, which change only when the phone app runs. Fixing that needs the phone to rebuild the snapshot in the background (ADR-0024 "option A"), an owner decision.

## Design

### Steps: phone count plus the watch's steps since the phone counted

New input: the watch's own step total for today **at the phone snapshot's `as_of_utc`** (the "baseline"). Merge for steps, when phone steps `P`, watch total `W` and a baseline `B` taken for that same `as_of_utc` are all known:

`steps = max(W, P + max(0, W - B))`

Otherwise (no baseline, or a baseline for another `as_of_utc`) the old rule stays: `max(P, W)`. Steps never go below the phone's count, and every step the watch records after the phone counted is added. Steps the phone saw after its `as_of` that the watch did not record are missed until the phone app runs again (acceptable; the old rule missed them too).

- Golden cases (`contracts/watch_link/v1/cases/complications/`), new optional `device.steps_baseline`: `{"phone_as_of_utc": RFC 3339, "steps": int}`. README schema line and merge rule updated.
  - `device_steps_since_phone.json`: copy of `device_steps_larger.json`; device `{"local_date": "2026-12-08", "steps": 5000, "steps_baseline": {"phone_as_of_utc": "2026-12-08T13:42:00Z", "steps": 4200}}`, phone steps 6400, phone `as_of_utc` 13:42Z. Expected steps 7,200 (`"short": "7,200"`, `"long": "7,200 steps"`, `"description": "7,200 steps"`). All other kinds as in `device_steps_larger.json`.
  - `device_steps_baseline_for_older_phone_count.json`: same, baseline `phone_as_of_utc` `2026-12-08T12:00:00Z` (not the phone's) → old rule, 6,400.
  - `device_steps_below_baseline.json`: device steps 4000, baseline 4200 (same as_of) → `max(4000, 6400 + 0)` = 6,400.
- Swift (`BeyondRepWatchCore`): `public struct StepsBaseline: Equatable { phoneAsOfUtc: String; steps: Int }`; `WatchHealth.stepsBaseline: StepsBaseline?` (init default nil); `HealthMerge.today` applies the rule, comparing `raw["as_of_utc"] as? String` with `phoneAsOfUtc` (exact string). `HeldWatchHealth.updated`: the baseline follows the steps field (a failed steps read keeps the held baseline when the held one is for the same date). `ComplicationCaseTests` reads `device.steps_baseline`. Unit tests in `Tests/BeyondRepWatchCoreTests` for the merge (rule applied, mismatch falls back, below-baseline clamps) and for `HeldWatchHealth`.
- Swift app: `HealthGlanceReader.read(now:timeZone:phoneAsOfUtc:)` — when `phoneAsOfUtc` parses (`WatchTimestamp.date`) to a date inside `[local midnight, now]`, it also runs the existing `stepCount(from: midnight, to: phoneAsOf)` and returns `StepsBaseline(phoneAsOfUtc:, steps:)` (rounded like steps; a 0 total is a valid baseline of 0; an error gives nil and adds nothing to `failed` beyond what steps already does). `AppModel.refreshWatchHealth` passes today's phone `as_of_utc` (from `healthBody(accountKey:now:)`). When a new phone health snapshot arrives (`receive(applicationContext:)`/`receive(userInfo:)` path that ends in `refresh()`), the held baseline is for an older `as_of`, so the merge falls back to max until the next read; trigger `Task { await refreshWatchHealth() }` after a received health snapshot so the baseline is taken at once.
- Kotlin (`apps/wear_os/core`): `data class StepsBaseline(val phoneAsOfUtc: String, val steps: Int)`; `PassiveToday` gets `val stepsBaseline: StepsBaseline? = null` (last, defaulted). `ComplicationSnapshot.make` applies the same rule. `ComplicationCaseTest.passive` reads `device.steps_baseline`. Journal: new table `passive_baseline(slot INTEGER PRIMARY KEY CHECK(slot = 1), account_key TEXT NOT NULL, local_date TEXT NOT NULL, phone_as_of_utc TEXT NOT NULL, steps INTEGER NOT NULL)` created with IF NOT EXISTS, `user_version` 6 (update the comment). When the journal stores a phone `health_snapshot` whose `local_date` is today's passive date for that account and whose `as_of_utc` differs from the stored baseline's, it records the current `passive_today.steps` (only when non-null) as the baseline for that `as_of_utc` in the same transaction; find the method that stores health (`PhoneInbox`/`WatchJournal`). `passiveToday()` returns it when account, date and row match; other dates are deleted like `passive_today`; sign-out/binding drop deletes it with the passive row. The watch records the baseline when the snapshot arrives, slightly after the phone's `as_of`; the few steps in between are not added (documented). JVM tests in `core/src/test` (journal + snapshot).

### Apple Watch background refresh

`BeyondRepWatchApp.swift`, `WatchAppDelegate.handle`:
- `WKApplicationRefreshBackgroundTask`: call `Self.scheduleRefresh()` **first**, then read, then complete. Complete each task exactly once: a small `@MainActor` once-guard (e.g. `final class TaskCompletion { private var done = false; func complete(_ task:) }`) used by both the expiration handler and the normal path.
- `WKWatchConnectivityRefreshBackgroundTask`: keep waiting for pending content, then also `await Self.model?.backgroundHealthRefresh()` before completing (same once-guard and expiration handler).
- Pins in `tool/test_watch_complication_writer.py` (`WatchComplicationBackgroundRefreshTest`): in the refresh branch `scheduleRefresh()` appears before `backgroundHealthRefresh()`; the connectivity branch calls `backgroundHealthRefresh()`; both branches set `expirationHandler`; completion goes through the once-guard.

### Wear OS trailing update

- Core `UpdateThrottle`: add `fun decide(nowMs: Long): Long?` — null means "request now" (and records `lastMs`), a number is the delay in ms until the window ends (`minIntervalMs - (nowMs - lastMs)`); `shouldRequest` stays as `decide(nowMs) == null`. Clock set back allows now. JVM tests in `UpdateThrottleTest`.
- App: new `ComplicationUpdateWorker` (CoroutineWorker, calls `ComplicationUpdates.requestAll`), `fun scheduleAfter(context, delayMs)` with `enqueueUniqueWork("beyondrep_complication_trailing", ExistingWorkPolicy.KEEP, ...)`. `PassiveDataService`: `saved == true` → `throttle.decide(now)?.let { ComplicationUpdateWorker.scheduleAfter(app, it) } ?: ComplicationUpdates.requestAll(app)`. A Python pin in `tool/test_wear_complications_config.py` (the app module only compiles on GitHub CI).

### Docs

- `contracts/watch_link/v1/README.md`: `device` schema gains `steps_baseline`; merge text; case list.
- `docs/RELEASE.md`: new section "Complications keep moving (device checks, none run)" with: Apple Watch steps move within about an hour with the phone app closed after it sent a higher count; Sleep fills in after waking without opening either app (system timing, expect delays); Wear OS steps catch up within about 10 minutes after you stop walking; Wear OS Sleep still needs the phone app (known limit).

## Not in this change

Phone-side background push of sleep, HRV and resting HR to the watch (ADR-0024 option A). Reading HealthKit in the watch widget extension (new entitlement on `in.beyondrep.app.watchkitapp.widgets`).

## Process

Owner rule: plan and review with Opus agents, implement with Sonnet agents under strict TDD (failing test first, see it fail, then code). Sonnet is not available in this environment, so implementation agents run on Opus with the same TDD rules. Swift runs only on macOS CI (`watchos_smoke.yml`); Kotlin core runs locally with `./gradlew :core:test -Pbeyondrep.coreOnly=true`; tool pins with `python3 -m unittest`.
