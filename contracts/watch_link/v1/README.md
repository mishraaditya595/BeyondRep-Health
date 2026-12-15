# BeyondRep watch link v1

**Source of truth:** [message.schema.json](message.schema.json). Phone to Apple Watch and watch to phone messages. Workout events travel inside `workout_event` using [workout_sync/v2](../../workout_sync/v2/README.md). Design and policy: [ADR-0012](../../../docs/adr/0012-apple-watch-companion.md), [SYNC_PROTOCOL.md](../../../docs/SYNC_PROTOCOL.md).

Every message has `schema_version` 1 (other versions are rejected, never read as v1), `message_id`, `type`, `sent_at_utc`, the 64-hex `account_key` (an HMAC of the user id; the raw id and email never reach the watch) and a `body`. Unknown keys are rejected at every level.

`health_snapshot` and `workout_health` are the only messages that may carry health values; the CI test checks that no other valid fixture mentions them. `completed_workout.workout` is the cloud workout payload with `origin` `beyondrep_watch`; its field rules follow `docs/SYNC_PROTOCOL.md` "Cloud workout payload". The codecs (Dart, Swift) check only `origin` and a string `workout_id` of that object. **The stage-4 phone import must run the existing cloud-payload validator, including the reps-or-duration rule, before anything enters the outbox.** A delivered message is not an acknowledgment: durability is the explicit `ack`.

`completed_workout.healthkit_workout_uuid` is the receipt the phone stores to hide the watch's own HealthKit workout from outside workouts. `completed_workout.program_day` (optional, `plan_id`, `program_id`, `local_date`; the watch copies it from `plans_snapshot.today`) tells the phone which program day the workout fulfils: the phone records it only when that plan exists locally and belongs to that program, and imports the workout without it otherwise.

Fixtures are fictional and synthetic. `$id` values use the reserved `.invalid` domain only so the schema can reference the v2 schema; nothing is hosted there.

## Health snapshot extras (optional)

`health_snapshot` carries these optional fields, all additive (`schema_version` stays 1). Missing values are left out, never sent as 0. On Android two writers produce it: the app (`watch_snapshots.dart`) and, while the app is closed, the phone's background worker (`WatchHealthPatch.kt`, ADR-0024 amendment 2026-12-14), which sends a new `message_id`, a fresh `sent_at_utc` and `as_of_utc`, the app's `account_key` and `link_revision`, and a body with only the fields it read (on a new day: `steps`, `active_energy_kcal`, `sleep` without `score`, `week` with `asleep_minutes` and `steps`). The watch acks it like any snapshot; the app ignores an ack for an id it did not send. Fixtures: `valid/health_snapshot_full.json` and the `invalid/health_snapshot_*` files.

- `sleep.core_minutes`, `sleep.awake_minutes`: only when the night has stages.
- `resting_hr_usual_bpm`, `hrv_usual_ms`: the readiness baseline mean, only when a baseline exists.
- `readiness.factors`: 0 to 4 items `{input, status, tone}`. `input` is `sleep`, `hrv`, `resting_hr` or `training_load` and appears at most once; `status` is 1 to 24 code points written by the phone; `tone` is `good`, `neutral` or `caution`.
- `week`: 1 to 7 items, the local days ending on `local_date`, strictly ascending and none later than `local_date`. Each item has `local_date` and optional integer `asleep_minutes`, `sleep_score` (0 to 100), `resting_hr_bpm`, `hrv_ms`, `steps`.

JSON Schema cannot express the duplicate-factor and week-order rules, so the Python test (`cross_field_errors`), Dart and Swift check them in code.

**Old watch builds:** the watch decoder rejects unknown keys, so a watch still on a build from before these fields rejects the new snapshot and shows "—" until it updates. The phone and the watch ship in the same TestFlight build, which is acceptable for an internal build.

## Workout heart rate and calories (Wear OS stage 3b)

`workout_health` (watch to phone) carries the heart rate and total calories of one finished watch workout so the Android phone can write them to Health Connect (ADR-0015). Additive, `schema_version` stays 1. The watch sends it only after the phone acked the `completed_workout`. Fixtures: `valid/workout_health.json`, `valid/workout_health_minimal.json`, `invalid/workout_health_*`.

- Body: `workout_id`, `start_utc`, `end_utc` (end after start), `heart_rate` (0 to 600 items `{at_utc, bpm}`, `bpm` an integer 25 to 250, `at_utc` inside start..end and strictly increasing) and optional `total_kcal` (above 0, at most 10000). Missing values are left out, never 0.
- The watch reduces heart rate to one average per started minute of the workout (`at_utc` = the minute's start, `bpm` rounded half up); a minute without a valid sample is left out.
- JSON Schema cannot express the end-after-start, samples-inside and strictly-increasing rules; the Python test (`workout_health_errors`), Kotlin and Dart check them in code.
- `ack` gains reason `not_written`, allowed only with `rejected`: the phone will not write it (the save-workouts switch is off, the workout was deleted, Health Connect is missing or unsupported, or the phone is not Android). The watch deletes the series on any ack. A write failure, or a missing heart rate or calories permission while the switch is on, sends no ack, so the watch keeps the series (up to 7 days) and resends.

## Live session (stage 5a)

`session_state` and `session_command` carry a workout that runs on the watch to the phone and back. The watch owns the workout; the phone only sends commands. Neither message carries health values.

- `session_state.status` is `active`, `paused` or `ended`. `end_reason` (`completed` or `discarded`) is required with `ended` and not allowed otherwise. `paused_at_utc` is allowed only while paused and `paused_seconds` is the total of earlier pauses, so a phone can show elapsed time as now minus `started_at_utc` minus `paused_seconds` (minus the running pause).
- `applied_command_ids` (at most 20, newest last) lists commands the watch applied; a phone keeps a command pending until its id is there. `rejected_commands` (at most 20) gives a reason: `unknown_session`, `unknown_set`, `invalid_values` or `not_allowed`.
- `session_command.command` adds `add_set` (needs `exercise_id`, allowed for no other command). `log_set`, `correct_set` and `skip_set` require `set`. The watch applies a `command_id` at most once; resending it is not an error.
- Planned sets in `session_state` carry the template's targets (`reps`, `duration_seconds`, `load_grams`, `input_unit`) so a phone can prefill them, and the planned `rest_seconds` (1 to 3600) when the template has one; `status` says whether a set is logged.
- Golden cases for the watch's state builder are in `cases/session_state/`: `events` and `context` (`template`, `unit`, `account_key`, `message_id`, `sent_at_utc`, `applied_command_ids`, `rejected_commands`) in, the full `session_state` message as `expected`.

## Phone-owned workout (stage 5b)

A workout started on the phone is owned by the phone: `session_state.owner` is `phone`, built from the phone's ObjectBox workout, and the watch follows it. The watch sends `session_command` messages (same commands as 5a) and the phone echoes `applied_command_ids` and `rejected_commands`. Two watch-to-phone types are new, neither carries health values:

- `join` (optional `session_id`): a follower is attached; the phone sends its state at once (the watch just launched does not know the session yet and omits it). For a session that is no longer active the phone answers with an `ended` state built from the stored workout, so a watch that missed the end still finishes or discards. Fixtures: `valid/join.json`, `valid/join_any.json`.
- `workout_link` (`workout_id`, `healthkit_workout_uuid`): the watch saved the one `HKWorkout` for that phone workout. The phone stores the receipt in one transaction and acks it; a link for an unknown or unfinished workout gets no ack, so the watch resends it. Fixtures: `valid/workout_link.json`, `valid/join.json`, `valid/session_state_phone.json`.

## Session state cases

`cases/session_state/<name>.json` holds the golden input and output of the watch's state builder (`SessionStateBuilder.swift`): `description`, `events` (workout_sync v2 envelopes), `context` and `expected` (the full `session_state` message). Swift builds the message from `events` and `context` and must equal `expected`; `tool/test_watch_link_contract.py` has an independent reference builder that must produce the same, and Dart decodes `expected`. Rules:

- Replay `events` with the replay rules above. `status` is `active` or `paused`, or `ended` for a completed (`end_reason` `completed`) or abandoned (`discarded`) session. `owner`, `name` and `started_at_utc` come from `workout_started`; `last_sequence` is the highest sequence.
- A pause lasts until the next `workout_resumed`, `workout_completed` or `workout_abandoned`. `paused_seconds` is the whole seconds of the finished pauses and is left out when 0; `paused_at_utc` is the start of the running pause, only while `paused`.
- `rest_deadline_utc` is the deadline of the last `rest_started`, unless a later `rest_cleared`, `set_logged`, `workout_paused`, `workout_completed` or `workout_abandoned` ended it. The state may name a deadline that has passed; the phone compares it to its own clock.
- `exercises` follow the template in position order, sets in position order. A set the replay did not touch is `planned` with `input_unit` (the binding unit) and its targets as `reps`, `duration_seconds` and `load_grams` (a target of 0 or none is left out) and, when the template has one from 1 to 3600, `rest_seconds`. A completed set has its last values, its last `input_unit` and `kind` (`load_grams` left out when 0); a skipped set has `kind` and no values.
- `current_set_id` is the first planned set in that order, left out for an ended session or when none is left.
- `applied_command_ids` and `rejected_commands` come from the context (oldest first); the newest 20 are kept.

## Replay cases

`cases/replay/<name>.json` holds `events` (workout_sync v2 envelopes) and the `expected` result of replaying them. Swift (`WorkoutReplay.swift`) and an independent reference in `tool/test_watch_link_contract.py` must produce exactly that result; there is no Dart replay. Rules:

1. Drop events whose `event_id` was already seen (the first copy wins), then sort by `sequence`. Delivery order never matters.
2. `sequence` starts at 0. `gaps` lists every number from 0 to the highest sequence that is missing. Events after a gap are still applied; nothing is invented.
3. Status starts `active`; `workout_paused`, `workout_resumed`, `workout_completed` and `workout_abandoned` set it in sequence order.
4. `set_logged` and `set_corrected` replace that set's values (`reps`, `duration_seconds`, `load_grams`, `rpe`, `drops`; a correction that sends no `drops` clears them) and mark it `completed`; `set_skipped` clears the values and marks it `skipped`. The later event in sequence wins, so a log after a skip counts, and a correction of a correction ends at the last one.
5. `history` lists the id of every event that touched the set, in sequence order. Sets are listed in the order they first appear.
6. `completed_sets` counts completed **working** sets (with reps or seconds). `volume_grams` is the sum of `reps x load_grams` over completed **working** sets with reps and a load, plus `reps x load_grams` of each of the set's `drops` (counted only when the set itself has a load). Warm-up sets and timed sets add nothing. This follows `calculateWorkoutHistory` in `apps/mobile/lib/features/progress/domain/workout_history_models.dart`, which excludes warm-ups.

## Completed cases

`cases/completed/<name>.json` holds the golden input and output of the watch's completed-workout builder (`CompletedWorkoutBuilder.swift`):

- `events`: workout_sync v2 envelopes of one finished session.
- `context`: `template` (the session's exercises and planned sets in snake_case: `name`, `plan_id`, optional `program_day`, `exercises[]` with `exercise_id`, `name`, `kind`, `muscle`, `position`, `sets[]` with `set_id`, `position`, `kind`, `target_*`, `rest_seconds`), `unit` (`kg` or `lb`), `account_key`, optional `healthkit_workout_uuid`, `message_id` and `sent_at_utc`.
- `expected`: the full `completed_workout` message.

Rules: only exercises with at least one completed or skipped set appear, in template position order; sets are completed or skipped ones only, in position order. A completed set has `completed_at_utc` of its last event; `load_grams` is left out when 0 or absent; a skipped set has only `input_unit` from the binding unit. `primary_muscles` is added only when the template's muscle is one of the cloud payload's muscle names; `muscle` is always kept. `original_offset_minutes` is the offset of the event `time_zone` at the start instant. Swift builds the message from `events` and `context` and must equal `expected`; Python checks every `expected` against the schema and the events against workout_sync v2; Dart decodes `expected` and runs the phone's `parseWorkout`.

## Health cases

`cases/health/<name>.json` holds the golden cases for the day rules the watch uses when it reads its own sleep, resting heart rate and HRV from HealthKit (ADR-0012 decision 4, amendment 2026-11-27). Each case has `description`, `utc_offset_minutes`, `now`, raw `sleep` segments (`from`, `to`, `stage`, `source_key`), `hrv` and `resting_hr` samples (`from`, `to`, `value`) and `expected`. `expected` holds `asleep_minutes`, `hrv_ms` and `resting_hr_bpm` for the local date of `now`, rounded like `watch_snapshots.dart`; a key is left out when the value is missing, never 0. Dart (`apps/mobile/test/watch/health_derivation_cases_test.dart`) runs every case through the phone's `buildNights`, `hrvDailyOf` and `reduceDaily`, and Swift (`WatchHealthDerivation`) must give the same numbers. The Dart runner needs a device zone equal to `utc_offset_minutes`, so every case uses offset 0 (CI runs in UTC). Time-zone handling (a night dated by its local end date, the local date of `now`) is covered by Swift unit tests in `WatchHealthDerivationTests`, not by these cases. One deliberate difference: a night that adds up to 0 asleep minutes is missing on the watch (the key is left out), while the phone shows 0; the Swift unit tests pin this, the cases do not include it. Steps are not here: HealthKit sums them and the watch only turns 0 into missing.

## Health week cases

`cases/health_week/<name>.json` holds the golden cases for the week the watch reads for its Sleep detail screen (ADR-0012 decision 4, amendment 2026-12-14). Each case has `description`, `utc_offset_minutes`, `now`, raw `sleep` segments (as in the health cases) and `expected`. `expected.nights` maps each local date of the 7 days ending the date of `now` that has a night to its asleep minutes; `expected.stages` holds `deep_minutes`, `core_minutes`, `rem_minutes` and `awake_minutes` of last night (the night ending that date) only when it has deep or REM sleep, the keys of the snapshot's `sleep` object. Awake and in-bed segments count for a night when they overlap its asleep span padded by 60 minutes. Dart (`apps/mobile/test/watch/health_week_cases_test.dart`) runs every case through the phone's `buildNights` and Swift (`WatchHealthDerivation.week`) must give the same result. Every case uses offset 0, as in the health cases. Steps are not here; HealthKit sums each day.

## Cross-language strictness

All three implementations (Python `jsonschema`, Dart, Swift) must agree on every fixture. Rules they share: patterns match the whole string (a trailing newline is rejected; the Python tests use `re.fullmatch` for `pattern` because `re.search` lets `$` match before a final newline, see `tool/contract_validation.py`); `date-time` is checked as a real RFC 3339 date-time (`rfc3339-validator` in `tool/requirements-ci.txt`); `minLength`/`maxLength` count Unicode code points (Dart `runes.length`, Swift `unicodeScalars.count`).

The Kotlin core in `apps/wear_os/core` runs the same fixtures and cases (`:core:test`).

## Phone activity live state (ADR-0022)

An optional activity object distinguishes an activity from strength. Required kind and indoor flag; optional integer distance_meters (0..1000000), moving_seconds (0..9999999), pace_seconds_per_km (1..9999999), and numeric speed_meters_per_second (0..100). Unknown measurements are omitted (not zero or null). Pace/speed require positive known distance. Hike is outdoor only; swim is excluded. Exercises remains required and empty; current_set_id and rest_deadline_utc forbidden. Raw GPS and health values are forbidden. Only lifecycle commands are allowed for an activity (owner returns not_allowed for strength commands). Active states use 15-second cadence, immediate lifecycle/join/command replies, and latest-wins ordering; no durable live-state queue.

Paused activities retain the 30-second phone heartbeat (unchanged moving time) so the follower's 90-second stale cutoff does not disable controls during a normal pause. Active activity cadence remains 15 seconds.

### Standalone watch completed activity (PR 2)

A watch-owned completed_workout may carry the existing six-key activity object with empty exercises. Supported kinds are walk, run, cycle and outdoor hike only. Distance source is gps (outdoor only), typed or platform_measured (native wearable measurement); distance/source are either both null or both present. Moving seconds are bounded by elapsed time; effort nullable. No program_day, feel, coordinates, raw health samples or route metadata in this message. The phone's existing atomic import/outbox and account checks remain authoritative. Phone-origin platform_measured is invalid. Production writers require the forward database migration before upload.

## Build level (`link_revision`)

Every message may carry `link_revision`, a whole number from 1 to 1000: the `watch_link/v1` build level of the app that sent it. A message without it comes from a build before the field existed and counts as level 1. `schema_version` stays 1: the field is additive, and builds that know it send it on every message. The current level is in [link_revision.json](link_revision.json) (4), and `tool/test_watch_link_contract.py` checks that Dart (`watchLinkRevision`), Swift (`WatchMessage.linkRevision`) and Kotlin (`LINK_REVISION`) all send that number.

**Bump rule:** raise `current` in `link_revision.json` and the three constants together whenever a change adds a message type or a field an older build would reject (the decoders reject unknown keys), and update the fixtures that carry the level (`valid/account_binding_link_revision.json`, `valid/deleted_workouts*.json` and the `expected` messages in `cases/completed` and `cases/session_state`). A change that only relaxes a rule does not need a bump.

**Builds from before the field (one-time break):** a build that predates `link_revision` rejects every message that carries it, so it cannot talk to a newer build at all and sends nothing back. A newer receiver can only name the older app when that app sends it something: a new watch sees an old phone at once (the phone's context arrives), but a new phone sees an old watch only if the watch sends a workout or other message; otherwise the phone shows "Waiting for the watch" or "Not synced recently". From level 2 on, older builds keep decoding the field, so later bumps are detected both ways. Nothing is released, so this break only affects development and internal test builds.

**What a receiver does with it:** it reads the level before strict decoding (`watchLinkRevisionOf`, `WatchMessage.peekLinkRevision(_:)`, `WatchMessage.linkRevisionOf`), so even a message it cannot decode tells it whose app is older. Nothing else changes: a message that decodes is handled as before, and one that does not stays unacknowledged and is retried by its sender. When the peer's level is lower, the receiver asks the person to update the other device; when it is higher, to update this one. The level is kept in memory only. Fixtures: `valid/account_binding_link_revision.json`, `invalid/link_revision_*`.

## Deleted watch workouts (`deleted_workouts`, level 2)

`deleted_workouts` (phone to a Wear OS watch, in the context, latest wins; an iPhone does not send it) lists up to 100 unique `workout_ids` of watch-recorded activities the account deleted on the phone in the last 30 days, newest deletion first, with `generated_at_utc`. It carries ids only, never routes or health values. Wear OS deletes its local route for each id, and the summary row once the phone has acknowledged it (an unsent summary stays until its ack). The list may include strength workouts: a phone tombstone keeps no activity fields, and the watch only matches activities it recorded. The Apple Watch can decode it and would ignore it, because its routes follow the phone through route transfer. It is never acknowledged. Fixtures: `valid/deleted_workouts*.json`, `invalid/deleted_workouts_*`.

## Training for complications (level 3)

`plans_snapshot.body.training` (phone to either watch, in the context, latest wins) is an optional object that lets watch complications and tiles show Train, Next workout, Weekly training and Recovery without opening the phone. Fields: `local_date` (the phone's local date when it built the message) and `week` are required; `recovery`, `next_position` and `round_length` are optional. `week` and `recovery` copy the `widget_snapshot/v1` training bounds exactly: `week_start_local_date`, `workouts_done` (0 to 99), optional `target` (1 to 30), `day_counts` (exactly 7 values, 0 to 20), `training_minutes` (0 to 10080), optional `volume` (at least 1) and `streak_weeks` (0 to 520); `recovery` has 1 to 8 items of `group` (1 to 24 code points), `load_milli` (0 to 1000) and `recovered`. `next_position` and `round_length` (1 to 30) are the position of the Next workout in its program round and the round length.

Cross-field rules, which JSON Schema cannot express and every decoder checks: `next_position` and `round_length` are both present or both absent; `next_position` is at most `round_length`; `week_start_local_date` is a Sunday; `local_date` is between `week_start_local_date` and six days after it. A missing key means missing, never zero. The object carries no health values.

The phone builds it from the same code as the `widget_snapshot` training section (`buildWidgetWeek`, `buildWidgetRecovery`, `buildWidgetNextWorkout`), so the watch and the phone widgets agree. The Apple Watch and Wear OS decoders keep it in the raw body for the complication code. Builds before level 3 reject the key (the decoders reject unknown keys), like the other additive fields; the receiver's "update the other device" prompt covers it. Fixtures: `valid/plans_snapshot_training*.json`, `invalid/plans_snapshot_training_*`.

## Drop sets (level 4)

A completed working reps set in a `completed_workout` may carry `drops`: 1 to 5 items of `load_grams` (0 to 100000000) and `reps` (1 to 10000), lighter loads lifted straight after the main reps with no rest. Warm-up and timed sets never carry them. The same list is the optional `drops` of a `workout_sync/v2` `set_logged` or `set_corrected` event (see its README). Commands and session state do not carry drops, so a watch that follows a phone workout cannot log them. Cases: `replay/drops_replace_on_correction.json`, `completed/drops_on_a_corrected_set.json`.

## Phone-only exercises

No schema change: exercise `kind` stays `reps` or `duration`. The phone leaves exercises of input mode `duration_load` and `distance_load` (loaded holds, carries, sleds, sprints) out of every message it sends: their rows are not in `plans_snapshot.plans` (a workout left with no rows is not sent, and then is not `today`), they are not in `recent_exercises`, and a phone-owned `session_state` lists neither them nor their sets (`current_set_id` skips them). A `session_command` naming one of their sets or that exercise is rejected with `not_allowed`. See `docs/WEARABLES.md`.

## Complication cases

`cases/complications/*.json` are golden cases for what a watch complication or tile shows. The Apple Watch core (Swift), the Wear OS core (Kotlin) and the Python reference in `tool/test_watch_complication_cases.py` (`reference_content`) all produce the same `expected` content from the same `input`. A case file holds:

`{"description", "only"?: "apple"|"wear", "now": RFC 3339 UTC, "zone": IANA id, "uses_24h": bool, "input": {"binding"?: {"account_key", "unit"}, "health"?: health_snapshot body, "plans"?: plans_snapshot body, "device"?: {"local_date", "asleep_minutes"?, "resting_hr_bpm"?, "hrv_ms"?, "steps"?, "steps_baseline"?: {"phone_as_of_utc", "steps"}, "bpm"?, "bpm_at_utc"?}, "session"?: {"title", "started_at_utc"}}, "expected": {<kind>: Content}}`

`expected` has every one of the 10 kinds, in this order: `energy`, `next_workout`, `train`, `weekly`, `sleep`, `resting_hr`, `hrv`, `steps`, `active_kcal`, `recovery`. `Content` is `{"state": "ready"|"open_app", "short": str, "long": str, "description": str, "link": str, "gauge"?: {"value": int, "max": int}, "lines"?: [str], "dots"?: [int], "groups"?: [{"group", "load_milli", "recovered"}]}`. `short` feeds circular, corner and Wear `SHORT_TEXT`; `long` feeds inline and `LONG_TEXT`; `gauge` feeds the circular gauge and `RANGED_VALUE`; `lines` the Apple rectangular family; `dots` the Weekly rectangular; `groups` the Recovery rectangular (at most 3). `link` is one of `home`, `train`, `workout`, `today`, `energy`, `sleep`, `heart`, `hrv`, `steps`, `recovery`.

Rules (the reference implements exactly these):

- `today` is the local date of `now` in `zone`. Phone health counts only when `health.local_date == today`; device values only when `device.local_date == today`. Merge: the phone wins for sleep minutes, resting HR and HRV; steps (as `HealthMerge`) is `max(W, P + max(0, W − B))` when the phone's steps `P`, the device's steps `W` and `device.steps_baseline` `B` are all present and `steps_baseline.phone_as_of_utc` equals `health.as_of_utc` (exact string), otherwise the larger of phone and device. `steps_baseline.steps` is the watch's own step total for today at the time the phone counted (`health.as_of_utc`): adding what the watch recorded since then keeps the steps moving while the phone app is closed, and never shows less than the phone's count. How the watch gets `B` differs. Apple Watch asks HealthKit for its own total from local midnight to exactly `health.as_of_utc` on every read, so its baseline matches the phone's time. Wear OS takes it from the passive batches in its journal: the latest passive batch when the snapshot arrives, or, when the snapshot comes first (the usual morning order), the first passive batch after it. That batch can be a few minutes older (or, in the second case, newer) than `as_of_utc`. Wear steps in that gap are counted twice when the phone's count already includes the watch's steps (Health Connect merges them), and missed when it does not; the first batch after the snapshot can only miss steps, never count them twice. On both watches, steps the phone sees later that the watch did not record are missed until the phone sends again. `device.asleep_minutes`, `resting_hr_bpm` and `hrv_ms` are read only on Apple; `device.bpm` only on Wear (Tiles, not in any complication). Active kcal is the phone's `active_energy_kcal` only. A case whose result would differ between the watches carries `only`.
- No `binding`: every kind is `{"state":"open_app","short":"","long":"Open BeyondRep","description":"Open BeyondRep","link":"home"}`.
- A session is active when `now - started_at_utc < 6 h`.
- Numbers: `count` uses en-US grouping (`6,400`); sleep text is `"{h}h {m}m"`, and `"{m}m"` under an hour (as `GlanceState.sleepText`); time is `h:mm a` (en_US_POSIX, "8:42 AM") or `HH:mm` when `uses_24h`.
- A missing value has `short` "—" (U+2014), `long` "—", no `gauge`, `description` "`<Label>` not available", state `ready`. Missing is never 0. The same shape carries a different `long` where a rule below says so (`description` stays "`<Label>` not available").
- Kinds (Label in brackets):
  - `energy` [Energy]: from `health.readiness`. `short` "72"; `long` "Energy 72 · Good" (Good, Fair or Low); `gauge` 72/100; `lines` ["72", "Good", "As of 8:42 AM"] (`health.as_of_utc` in `zone`); link `energy`.
  - `next_workout` [Next workout]: session active: `short` "Resume", `long` "Resume · <title>", `lines` ["Resume", title], link `workout`. Otherwise `plans.today` dated today: `short` "2/4" (`training.next_position`/`round_length`; "—" without a position), `long` "<label> · 2 of 4" ("<label>" without), `lines` [label, "2 of 4", "6 exercises, 18 sets"] (counts from the `plans[]` entry with the same `plan_id`: exercises and the sum of sets, "1 exercise" and "1 set" in the singular; the line is left out when the plan is not listed, the position line when there is no position), link `today`. `today` for another date: missing with `long` "Open BeyondRep to update", link `home`. No `today` but `training.round_length` (a program is active whose Next workout did not reach the watch, for example when the plans budget dropped it): missing with `long` "—", link `train`. No `today` and no round length: missing with `long` "Choose a program in BeyondRep", link `train`.
  - `train` [Train]: session active: `short` "Resume", `long` "Resume · <title>", link `workout`; otherwise `short` "Train", `long` "Train", link `train`.
  - `weekly` [Weekly training]: `plans.training.week` while local today is not after `week_start_local_date` plus 6 days: `short` "3/4" ("3" without `target`), `long` "3 of 4 this week" ("3 this week"), `gauge` 3/4 (none without target), `dots` = `day_counts`, link `train`. Rolled over or absent: missing, link `train`.
  - `sleep` [Sleep]: `short` "7h 15m", `long` "Slept 7h 15m", `lines` ["7h 15m", "Sleep score 82"] (second line only with the phone's `sleep.score`), link `sleep`.
  - `resting_hr` [Resting HR]: "54" / "Resting 54 bpm", link `heart`. `hrv` [HRV]: "62" / "HRV 62 ms", link `hrv`. `steps` [Steps]: "6,400" / "6,400 steps", link `steps`. `active_kcal` [Active kcal]: "320" / "320 kcal", link `home`.
  - `recovery` [Muscle recovery]: `training.recovery` when `training.local_date == today`: `short` "4/6" (recovered of all groups), `long` "4 of 6 recovered", `gauge` 4/6, `groups` the first 3 as stored, `lines` [first 3 group names..., "Estimated recovery"], link `recovery`. Otherwise missing, with `long` "No muscle groups yet" when training is for today but has no recovery, "—" otherwise.
  - `description` equals `long` for ready content with a value; open-app and missing content use the descriptions above.

Cases: `signed_out`, `full_day`, `twenty_four_hour`, `expired_after_midnight`, `week_rollover`, `session_running`, `session_older_than_six_hours`, `zone_change_hides_health`, `device_steps_larger`, `device_steps_since_phone` (the phone's count plus the watch's steps since its baseline), `device_steps_baseline_for_older_phone_count` (a baseline for another `as_of_utc`: the larger wins), `device_steps_below_baseline` (never below the phone's count), `watch_fills_phone_gaps` (Apple only), `no_program`, `next_workout_not_sent`, `boundaries` (Saturday still in the week, a session exactly 6 h old, 45 min of sleep, the Low band, a PM time, singular counts). Health and plans parts are validated as `health_snapshot` and `plans_snapshot` bodies, including the cross-field rules.
