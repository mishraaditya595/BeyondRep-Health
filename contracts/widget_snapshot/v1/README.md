# BeyondRep widget snapshot v1

**Source of truth:** [snapshot.schema.json](snapshot.schema.json). One JSON document the phone writes for home screen widgets and watch complications. Policy: [ADR-0024](../../../docs/adr/0024-widget-snapshot-on-device.md). Design: `docs/superpowers/specs/2026-12-04-widgets-foundation-design.md`.

The snapshot is a derived, on-device copy. It is never synced, never backed up and never sent to Supabase or telemetry. The phone rebuilds it from its own providers; nothing reads it back into the app.

## Rules

- `schema_version` is 1. Any other version is rejected, never read as v1.
- Unknown keys are rejected at every level.
- A missing value is an absent key, never `0` and never `null`.
- Times are UTC ISO-8601 with exactly three fractional digits and `Z`. Local dates are `YYYY-MM-DD`. Text length caps count Unicode code points, not UTF-16 units or bytes (Dart must count runes).
- `account_key` is the 64-hex HMAC of the user id that the watch link also uses. Phone and tablet widgets have no binding: their isolation comes from the app clearing the snapshot before another account publishes. Natives compare `account_key` only where a binding exists (the watches, PR 4) and never show it.
- The week starts on Sunday, as in the app.
- The serialized snapshot (compact UTF-8 JSON) is at most 8192 bytes. This is a defensive guard: the schema's own caps keep valid data well under it. The builder still trims `recovery` and `muscle_groups` first.
- `expires_at_utc` is the next local midnight in UTC. After it, natives show only the day-independent parts (next workout, and the week while it has not rolled over: after `week_start_local_date` + 7 days the week is shown as missing) and every health value as missing.
- `health` is present only while health is connected and readable. Absent means "not connected". `health.stale: true` marks stale energy or readiness. Health values are hidden when the device is locked (iOS: `.privacySensitive()`; Android: not shown on the lock screen).

## Cross-field rules

JSON Schema cannot express these; the Python test (`cross_field_errors`) and the Dart `fromJson` check them in code.

- `expires_at_utc` is after `generated_at_utc`.
- `training.week.week_start_local_date` is a Sunday, and `local_date` is on or after it and before it plus 7 days.
- `training.next_workout.position` is at most `round_length`.
- The compact UTF-8 size is at most 8192 bytes.

## Invalid fixtures

Each file in `fixtures/invalid/` breaks one rule, except `over_byte_cap`, which also breaks a title length cap because valid data cannot reach the byte cap. The test pins each fixture to the schema keyword and path (or cross-field message) listed here.

| Fixture | Rule broken | Checked by |
| --- | --- | --- |
| `schema_version_2` | `schema_version` must be 1 | schema |
| `unknown_top_key` | unknown keys rejected at the top level | schema |
| `unknown_health_key` | unknown keys rejected inside `health` | schema |
| `energy_score_101` | `health.energy.score` is 0 to 100 | schema |
| `steps_negative` | `health.activity.steps` is 0 to 200000 | schema |
| `recovery_nine_groups` | `training.recovery` has at most 8 items | schema |
| `day_counts_six` | `training.week.day_counts` has exactly 7 items | schema |
| `expires_before_generated` | `expires_at_utc` after `generated_at_utc` | cross-field |
| `health_without_connection` | `health.connection` is required | schema |
| `account_key_short` | `account_key` is 64 lowercase hex characters | schema |
| `null_value` | a value is absent, never `null` | schema |
| `over_byte_cap` | serialized size at most 8192 bytes (also breaks the title cap) | schema and cross-field |

Valid fixtures: `full` (energy score form), `energy_learning` (learning form), `watch_session` (watch-led active session), `no_program` (no `next_workout`, no `week.target`), `training_only` (no `health`), `variants` (`lb`, 12-hour clock, stale health, paused phone session, partial sleep, heart and activity objects).

## Keys

Top level: `schema_version`, `account_key`, `generated_at_utc`, `local_date`, `expires_at_utc`, `units` (`load`: `kg` or `lb`, used by `week.volume`), `locale_hints` (`uses_24h`), `training` (always), `health` (optional).

`training`: `active_session?` (`source` phone or watch, `kind` strength or activity, `title`, `started_at_utc`, `paused?`), `next_workout?` (`program_uuid`, `plan_uuid`, `program_title`, `workout_title`, `position`, `round_length`, `exercise_count`, `set_count`, `muscle_groups?` up to 4), `week` (`week_start_local_date`, `workouts_done`, `target?`, `day_counts` of 7, `training_minutes`, `volume?` only with loaded sets, `streak_weeks`), `recovery?` (up to 8 of `group`, `load_milli` 0 to 1000 where higher means more recent load, `recovered`; no third state), `latest_workout?`.

`health`: `connection` (`"connected"`), `stale?`, `energy?` (`score`, `band`, `headline`, `as_of_utc`, or `learning_days_left`), `sleep?`, `heart?`, `activity?`, `body?` (`weight_kg` with its own `measured_local_date`). Each present sub-object has at least one value; steps and kcal are never estimated.

## Tap destinations

URI form `beyondrep://open/<destination>[?id=<uuid>]`, used by both platforms (iOS `widgetURL`/`Link`, Android `PendingIntent` with the URI as data). Dart parses it with this allowlist and calls `GoRouter.go`. Any app can open a custom scheme, which is why only these are accepted.

| Destination | Route |
| --- | --- |
| `today` | `/today` |
| `train` | `/train` |
| `workout/next?id=<plan_uuid>` | `/today` (program card with Start) only if the plan is the active program's next routine; otherwise `/train` |
| `workout/active` | `/train/workout` for a phone session; the watch mirror route for a live watch-led session; otherwise `/train` |
| `progress` | `/progress` |
| `recovery` | `/progress` scrolled to the muscle map (or the page top) |
| `health`, `health/energy`, `health/sleep`, `health/heart`, `health/activity`, `health/body` | `/health`, `/health/readiness`, `/health/sleep`, `/health/heart`, `/health/activity`, `/health/body` |

Anything else, any extra query key or a malformed uuid opens `/today`. Signed out, every destination opens sign-in and then `/today`. A tap never starts a session. Health destinations without health access open their detail page, whose scaffold shows the connect message and goes back to `/health`.

## Storage

- Android: `noBackupFilesDir/widgets/snapshot.json`, written to a temp file and renamed atomically. `noBackupFilesDir` is excluded from Auto Backup and device transfer.
- iOS (PR 3, defined here only): the App Group container, `NSFileProtectionCompleteUntilFirstUserAuthentication`, excluded from backup (`isExcludedFromBackup`), then `WidgetCenter.shared.reloadAllTimelines()`.
- Sign-out, account switch and account deletion clear the file before any new snapshot is published.

Fixtures are fictional and synthetic.
