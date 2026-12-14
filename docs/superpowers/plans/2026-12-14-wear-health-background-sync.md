# Wear OS sleep and steps detail without opening the phone app (plan)

Bug (owner, 2026-12-14): on Wear OS, the watch app's Sleep and Steps detail screens are empty until the phone app has been opened that day. Owner decision (project thread, 2026-12-14): build the phone background sync ("Start Wear OS task", in answer to ADR-0024 option A for Wear OS). The Apple Watch side was fixed in PR #202 by reading the watch's own HealthKit week.

## Root cause

`DetailModel.make` (Wear core) needs today's `health_snapshot`; the watch purges health rows at local midnight. Health Services has no sleep and no step history, so every value on these screens comes from the phone. The phone builds `health_snapshot` only in Dart (`buildHealthSnapshot`), only while its app runs, and Dart's `updateContext` also deletes the item when its overview is not from today. So from midnight until the phone app runs, the watch has no snapshot and shows "No data".

## Design

Phone only (Android, `apps/mobile/android`). No contract change: every value written already exists in `watch_link/v1` `health_snapshot`, and `readiness`, `sleep.score`, heart values and usuals are optional.

1. **`WatchSleepNights` (pure Kotlin port of `sleep_nights.dart`).** `buildNights` (sessions joined by gaps up to 60 min, awake/in-bed attached to the first session within 60 min, main-sleep candidates only, longest per source and date, best source per date), `sessionsWithoutStagesAsSleep`, and the Health Connect stage mapping the `health` 14.0.0 plugin and `platform_health_reader.dart` use: session span = in bed; stage 1 awake, 2 asleep (unspecified), 4 light, 5 deep, 6 rem; 0, 3 and 7 dropped. Source key = data origin package. Minutes are floored like Dart's `Duration.inMinutes`. Runs every `cases/health_week` case and the sleep part of every `cases/health` case.
2. **`WatchHealthPatch` (pure, org.json).** Input: the current `health_snapshot` message JSON (the Data Layer item Dart wrote), the readings (today's steps and active energy, nights, daily steps; null = not read or missing), now, zone, a new message id. Output: the new message JSON and whether it is urgent, or null to write nothing.
   - Same local date as today: replace `steps`, `active_energy_kcal` and the week's today `steps` with the fresh reading; add `sleep` (asleep minutes, stages when deep + REM > 0, never a score) only when the message has none; fill a week day's missing `asleep_minutes` or `steps`. Everything Dart wrote (energy, sleep score, heart, usuals) stays.
   - Earlier local date: a new snapshot for today with only what the phone can read natively: `steps`, `active_energy_kcal`, `sleep`, `week` (asleep minutes, steps). The old day's energy, heart and score are dropped (they were for another day).
   - Later local date than now, not a v1 `health_snapshot`, no change, or an empty result: null.
   - `as_of_utc` = when the reads started; `sent_at_utc` = now (milliseconds); `account_key` and `link_revision` copied. A missing value is left out, never 0. Urgent when the date rolled over or sleep changed; steps alone are not urgent.
3. **`WatchHealthWorker` (WorkManager, 15 minutes, unique, KEEP).** Reads the phone's own `/beyondrep/context/health_snapshot` item. Nothing without that item (signed out, health disconnected in the app, no watch), without Health Connect, or without `READ_HEALTH_DATA_IN_BACKGROUND`. Each run: one aggregate for today's steps and active energy (as the widget worker). Sleep sessions (from 18:00 the evening before the first of the 7 days, as the app reads) and daily steps of the 6 past days only while today's message has no sleep (a new day never has) and the last such read is at least 60 minutes old (a time and the item's message id in a file in `noBackupFilesDir`, no value; a read is due at once when the phone app has replaced the item since). Then, under `WatchContextLock`, it re-reads the item and writes only if Dart has not replaced it meanwhile (same `message_id`). Nothing is logged.
4. **`WearLinkBridge`.** `updateContext` runs under the same `WatchContextLock`. It schedules the worker when it writes or keeps a `health_snapshot`, and cancels it when none is left. New optional `keep` argument: a type in `keep` that is not in the map keeps its existing item when that item's `account_key` equals the new `account_binding`'s; otherwise it is deleted as before. Pure helper `ContextKeep` decides.
5. **Dart (`watch_sync_controller.dart`, `watch_link.dart`).** On Android, when health is connected for the signed-in account but there is no snapshot for today, the context is sent with `keep: {'health_snapshot'}` (channel method `updateContextKeeping`, Android only), so the background item survives the app running in the background past midnight. iOS and a disconnected account are unchanged (the item is deleted).
6. **Docs.** ADR-0024 amendment 2026-12-14, `HEALTH_DATA.md`, `WEARABLES.md`, `contracts/watch_link/v1/README.md` (who writes the snapshot), `RELEASE.md` device checks.

## Data ownership and privacy

Health values go only where they already go: Health Connect to the phone's Data Layer item to the watch journal's `health` row (today only, purged at midnight). Nothing new is stored on the phone besides a read timestamp. No cloud, telemetry, log or backup flow. Background read permission is the one already requested for widgets; the Play Console health declaration must now also name sleep for the watch.

## Tests

- Kotlin unit (`apps/mobile/android/app/src/test`): `WatchSleepNightsTest` (golden cases, stage mapping, sessions without stages), `WatchHealthPatchTest`, `ContextKeepTest`. Run locally in a scratch JVM project with the same sources; the Android module runs on CI only.
- Dart: `watch_link_test.dart` (keep calls `updateContextKeeping`), `watch_sync_controller_test.dart` (connected and stale keeps on Android; disconnected and iOS do not).
- Not run: the worker and bridge on a device, Doze timing, battery.

## Deferred

Resting heart rate, HRV, the sleep score and energy in the background (Dart-only code); Apple Watch (fixed by reading its own data, #202).
