# Cross-device workout event protocol (watch -> phone -> Supabase)

**Status:** Adopted design, not implemented. See [ADR-0002](adr/0002-watch-workout-architecture.md), [ADR-0003](adr/0003-data-cloud-health.md), [ADR-0005](adr/0005-mandatory-auth-and-workout-sync.md), [Cloud Sync](CLOUD_SYNC.md).

## Two different durable transfers

```text
Apple Watch / Wear OS
  native workout engine (HealthKit / Health Services)
  watch-local session + sets + event outbox
             |
          retry, de-dup
             v
Flutter phone + ObjectBox
  inbox receipt + set state committed atomically
             |  ACK #1: phone DURABLY STORED event
             v
Supabase (signed-in only)
  workout aggregate snapshot + revision compare-and-set
             |  ACK #2: SERVER DURABLY STORED backup
             v
phone marks cloud outbox synchronized
```

ACK #1 never means the cloud has backed up data. Pairing/reachability isn't delivery. Watch never discards unacknowledged events, phone never acknowledges before ObjectBox commit, phone never drops cloud outbox because a request was merely sent.

## Portable v1 event envelope

```json
{
  "schema_version": 1,
  "event_id": "event-uuid",
  "workout_id": "workout-uuid",
  "session_id": "session-uuid",
  "origin_device_id": "installation-scoped-random-id",
  "sequence": 17,
  "type": "set_logged",
  "occurred_at_utc": "2026-10-23T11:05:00Z",
  "recorded_at_utc": "2026-10-23T11:05:01Z",
  "time_zone": "Asia/Kolkata",
  "payload": {
    "set_id": "set-uuid",
    "exercise_id": "exercise-uuid",
    "index": 2,
    "reps": 8,
    "load": 60,
    "unit": "kg"
  }
}
```

Other event types: `workout_started`, `workout_paused`, `workout_resumed`, `set_corrected`, `workout_completed`, `workout_abandoned`, `platform_workout_exported`. A correction references the original event and cannot silently overwrite history. Sanitize payloads before any operational logs/telemetry.

## Cloud workout payload (phone to Supabase, schema_version 1)

This is the JSON the phone sends to `sync_workout` and the server stores,
returns from `get_workout_changes` and includes in the account export. It is
separate from the portable watch event envelope above. Authority:
`northstar_private.validate_workout_v1`; extra keys are rejected.

Workout: `schema_version` (1), `workout_id`, `origin` (`northstar_phone` or
`beyondrep_watch`, case sensitive; anything else is rejected),
`status` (`completed`), `name`, `started_at_utc`, `completed_at_utc`,
`original_offset_minutes`, `exercises` (at most 120).

Exercise: `id`, `name`, `position`, `sets` (at most 300) are required.

Optional: `muscle` (logged group text), `equipment` (text),
`primary_muscles` and `secondary_muscles`.

- `primary_muscles` and `secondary_muscles` are arrays of the 17 muscle names
  `chest, shoulders, biceps, forearms, abs, obliques, quads, calves, traps,
  lats, lowerBack, triceps, glutes, hamstrings, adductors, neck, hipFlexors`
  (exact, case sensitive; the last three since
  `20261208130000_muscle_vocabulary_v2.sql`). At
  most 17 entries each, no duplicates, no muscle in both arrays, and
  `secondary_muscles` may be non-empty only when `primary_muscles` is.
- **Omission rule:** the phone sends both arrays only when the exercise
  snapshot has at least one primary muscle (a catalogue exercise). Workouts of
  custom exercises and workouts logged before muscles existed keep exactly the
  payload they always had, so older data and replays are unchanged.
- The two arrays add up to roughly 300 bytes per exercise at most, counted toward the 64 KiB payload limit that the outbox size check and the server already enforce.
- The restore parser applies the same rules and rejects the whole page with
  code `invalid_exercise_muscles`; the export passes the stored payload
  through unchanged.
- Deploy order: the migration `20261126010000_workout_exercise_muscles.sql`
  must be deployed before any app build that uploads the arrays. Older app
  builds reject unknown exercise keys when restoring, so update every install.

Activity (optional, ADR-0018): a completed phone activity carries one `activity`
object `{kind, indoor, distance_meters, distance_source, moving_seconds, effort}`
and an empty `exercises` array. `kind` is one of `walk, run, cycle, hike, swim,
football, cricket, basketball, tennis, badminton, other_sport`; the closed key
set, bounded distance (1 m to 1,000 km in the payload; 0.01 to 1,000 km typed in the app) and a moving time not longer than the
session are enforced by `validate_workout_v1`. `schema_version` stays 1. A
strength workout has no `activity` key. Restore and the export pass the object
through unchanged. No route, calories or heart rate is ever part of it.

`origin` is `northstar_phone` for a phone-recorded activity and
`beyondrep_watch` for one recorded on the Apple Watch (ADR-0023, PR #157).
`distance_source` is `gps`, `typed` or, for a natively measured wearable
activity, `platform_measured`; the migration pins which combinations are valid
for each origin. Deploy order: migration
`20261129120000_workout_activity.sql` before any build that uploads an
activity, and `20261202123000_watch_origin_activity.sql` before any
build that uploads a watch-origin activity or `platform_measured` distance
(both through the manual `supabase-database` job). An older app build rejects a
value it does not know: it reports `invalid_activity` and **pauses cloud
restore for that account** until it is updated, so phone and watch builds must
move together and a watch-origin activity must not be uploaded before the
migration is applied.

Rating and note (optional, ADR-0020): a completed workout may carry `feel`, an
integer 1 to 10, and `note`, a string of 1 to 500 characters after trimming
space, tab, newline, carriage return, form feed and vertical tab. `feel` is
never allowed with `activity` (an activity uses `activity.effort`), even as
`null`; a `note` is allowed on both. The phone omits unset keys and never sends
`null`. Bad values raise SQLSTATE 22023. `schema_version` stays 1 and `origin`
is unchanged. An edit is a new revision of the same `workout_id` and goes
through the normal expected-revision compare-and-set. Restore and the export
pass both keys through as stored; the progress RPC exposes neither. Deploy
order: migration `20261201100000_workout_feel_note.sql` (manual
`supabase-database` job) before any build that uploads `feel` or `note`; older
builds reject the unknown keys when restoring.

Set: `id`, `position`, `kind` (`working|warmup`), `status`
(`planned|completed|skipped`), `input_unit` (`kg|lb`) are required; optional
`reps`, `duration_seconds`, `distance_meters`, `load_grams`, `rpe`, `drops`,
`completed_at_utc`. A completed set needs `completed_at_utc` and `reps`,
`duration_seconds` or `distance_meters` (`completed set needs reps, duration
or distance and time`).
A non-training exercise (a catalogue `mobility` warm-up or stretch,
[ADR-0026](adr/0026-non-training-exercises.md)) is sent with no muscles (`muscle`
empty, no muscle arrays) and only timed `warmup` sets, so the server counts none of
it; the payload and contract are unchanged.

- When exercise equipment metadata is present, a completed rep set requires a
  positive `load_grams`, except when one equipment item is `Bodyweight`.
  Bodyweight reps may be recorded without added load; if added load is entered,
  only that external load contributes to loaded volume. Timed sets remain
  weightless.
- Legacy exercise snapshots without equipment metadata remain compatible; no
  missing historical load is reconstructed. The phone enforces the exercise
  definition's mode and equipment, and the server enforces the rule whenever
  equipment metadata is present. Deploy
  `20261210120000_require_recorded_load_for_weighted_sets.sql` through the
  manual `supabase-database` job before the next app release.

- `duration_seconds` (timed exercises such as plank) is an integer from 1 to
  86400. A set never carries both `reps` and `duration_seconds`; the server
  (`invalid set duration`, `set has both reps and duration`), the restore
  parser (code `invalid_set_duration`) and the phone's local check all reject
  it.
- **Omission rule:** the phone sends `duration_seconds` only when the set has
  seconds, so every rep set keeps exactly the payload and request hash it had
  before. `schema_version` stays 1. The export passes the stored payload
  through unchanged.
- `drops` (drop sets): an optional array of 1 to 5 objects with exactly
  `load_grams` (integer 0 to 100000000, in the set's `input_unit`) and `reps`
  (integer 1 to 10000), the lighter loads lifted straight after the main reps
  of the same set. Only a working set with `reps` may carry it; the server
  (`invalid drops`) and the restore parser (code `invalid_set_drops`) reject
  any other shape. The phone sends the key only when the set has drops, so
  other sets keep their payload; `schema_version` stays 1. A set that counts
  as loaded adds each drop's load times reps to the stored volume. Deploy
  order: migration `20261210100000_set_drops.sql` (manual `supabase-database`
  job) before any app build that uploads `drops`; older builds refuse the
  unknown key when restoring.
- A completed timed set counts as a completed working set. Loaded volume and
  loaded-set counts use only sets with `reps`, so a timed set with a
  `load_grams` (accepted for a later weighted-carry mode) adds no volume.
- Deploy order: the migration `20261126020000_workout_set_duration.sql` must
  be deployed before any app build that uploads `duration_seconds`. Older app
  builds reject the unknown set key when restoring (`unsupported_field`, the
  whole page is refused), so update every install.
- Deploy order: the migration `20261127090000_workout_origin_beyondrep_watch.sql`
  must be deployed before any app build that uploads `beyondrep_watch`. Older
  app builds reject the unknown origin when restoring
  (`invalid_workout_origin`, the whole page is refused). Older builds also
  fail the whole account JSON export and conflict review once any watch
  workout exists in the cloud, so update every install.
- `distance_meters` (carries, sleds, sprints; `distance_load` exercises) is an
  integer from 1 to 100000 (metres, no other unit). A set never carries both
  `reps` and `distance_meters`; `duration_seconds` may sit next to it (a
  timed sprint; the phone logger does not write that yet). The server rejects
  bad values (`invalid set distance`, `set has both reps and distance`). The
  restore parser (code `invalid_set_distance`) and the phone's local check
  come with the phone data-layer change; until then a phone build sends no
  `distance_meters`.
- **Omission rule:** the phone sends `distance_meters` only when the set has
  metres, so every other set keeps exactly the payload and request hash it had
  before. `schema_version` stays 1. The export passes the stored payload
  through unchanged.
- A completed distance set counts as a completed working set. It adds no
  volume and is not a loaded set, even with a `load_grams` (carry load,
  per hand or in total as the exercise's cue says), because volume and the weighted-set load rule use only
  sets with `reps`; so a carry or sled set on weighted equipment needs no
  load. It cannot carry `drops`, which need `reps`.
- Deploy order: the migration
  `20261215090000_distance_sets_and_carry_modes.sql` (manual
  `supabase-database` job) must be deployed before any app build that uploads
  `distance_meters`. Older app builds reject the unknown set key when
  restoring (`unsupported_field`, the whole page is refused) and pause
  workout restore for that account. A build that reads `distance_meters`
  lifts such a decode pause (`unsupported_field` or an `invalid_*` code)
  once, on its first restore after the update (decoder level 1 on the
  restore cursor), and asks for the same page again; a pause it records
  itself stays until the person taps "Retry restore" on the conflict review
  page. Update every TestFlight and Android install before using a second
  device.

## Cloud program payload (phone to Supabase, schema_version 1)

**Accepted on write only (ADR-0019):** the server validates a v1 upsert as v1, converts it with `northstar_private.program_v1_to_v2`, validates the result as v2 and stores v2; stored and returned payloads (feed, resolution lookup, export) are always v2, never v1. v1 is superseded by [schema_version 2](#cloud-program-payload-schema_version-2); from stage 4 the phone writes v2 only (a never-attempted outbox entry is encoded as v2; an entry already attempted as v1 is resent as v1 byte for byte under the same operation UUID) and its decoder also reads v1.

The JSON the phone sends to `sync_program` (ADR-0017); the server stores it as v2 and `get_program_changes` and the account export return v2. Authority: `northstar_private.validate_program_v1`. Additional keys are rejected at every level; the whole payload is at most 512 KiB (`octet_length(payload::text) <= 524288`). The account export carries each stored program payload as a JSON object without decoding it, under the top-level keys `programs`, `program_count` and `program_cloud_change_seq`, so a payload this app cannot read never fails the workout export. Sent as `action: upsert`; `action: delete` carries no payload and writes a tombstone.

| Level | Keys (all required, nullable ones are present as `null`) | Limits |
| --- | --- | --- |
| Program | `schema_version` (1), `program_id` (UUID), `name`, `description`, `source_id`, `source_release`, `first_day_weekday`, `days`, `workouts` | name 1-100, description up to 1000, `source_id` 1-100 chars, `source_release` 0-100000, `first_day_weekday` 1-7 |
| Day | `day_index`, `workout_id` (UUID or `null` for a rest day) | exactly 7 days, `day_index` 0-6 unique, a non-null `workout_id` must be in `workouts` |
| Workout | `workout_id` (UUID), `name`, `description`, `exercises` | 0-30 workouts (all-rest week = 0), name 1-100, description up to 1000, 1-100 exercises |
| Exercise row | `row_id` (UUID), `position`, `target_sets`, `target_reps_min`, `target_reps_max`, `target_duration_seconds`, `rest_seconds`, `notes`, `exercise` | sets 1-30, reps 1-1000 with max >= min, duration 1-3600 and never together with reps, rest 0-3600, notes up to 1000 |
| Exercise snapshot | `exercise_id` (UUID string or a `builtin.v1.*` or catalogue id, 1-128 chars), `name` (1-100), `muscle_group`, `equipment`, `movement_category` (each up to 64), `input_mode` (`reps_load`, `duration`, `duration_load` or `distance_load`; the last two since `20261215090000_distance_sets_and_carry_modes.sql`), `primary_muscles`, `secondary_muscles` (arrays of up to 12 strings of up to 64), `is_built_in` (boolean) | |

Not in the payload: the active flag, `activatedLocalDate`, sessions, done/missed marks, health data, local creation times. Responses use the same keys as `sync_workout` (`result` `applied|conflict`, `revision`, `change_seq`, `replay`, `processing`), plus `reason: deleted` on a write to a tombstone. Deploy order: migration `20261129090000_program_backup.sql` before any app build that uploads programs.

## Cloud program payload (schema_version 2)

The ordered-routine form the server stores and serves (ADR-0019). Sent by the phone from stage 4 (implemented in source) as `action: upsert`; a v1 upsert is converted to this form on write. Authority: `northstar_private.validate_program_v2` (workouts through the shared `validate_program_workouts`). The envelopes of `get_program_changes` and `get_program_for_resolution` stay at `schema_version` 1; the payload carries its own version. Additional keys are rejected at every level, and the payload is at most 512 KiB (`octet_length(payload::text) <= 524288`). Fixtures, invalid cases and v1 conversion cases: [`contracts/program_backup/v2/`](../contracts/program_backup/v2/README.md).

| Level | Keys (all required) | Limits |
| --- | --- | --- |
| Program | `schema_version` (2), `program_id` (UUID), `name`, `description`, `source_id`, `source_release`, `order`, `workouts` | name 1-100, description up to 1000, `source_id` 1-100 chars, `source_release` 0-100000 |
| Order | `order`: array of workout UUIDs | 0-30 lowercase hyphenated UUIDs, no duplicates; the set equals the set of `workouts[].workout_id` (empty only when `workouts` is empty) |
| Workout, exercise row, exercise snapshot | unchanged from v1 | see the v1 table |

Errors are SQLSTATE 22023: `unsupported program schema_version` (not 1 or 2), `invalid program order`, `order refers to an unknown workout`, `workout missing from order`. Conversion from v1: `order` is the non-null `days[].workout_id` by `day_index` with repeats dropped (first kept), then any workout no day uses in `workouts` order; `days` and `first_day_weekday` are dropped. The routine position is not in the payload. Deploy: migration `20261130100000_program_routine_v2.sql` through the manual `supabase-database` job; safe at any time because v1 writes are still accepted.

Input modes `duration_load` (load and time, for weighted holds) and `distance_load` (load and metres, for carries, sleds and sprints) are accepted in v1 and v2 by the shared `validate_program_workouts` from migration `20261215090000_distance_sets_and_carry_modes.sql`; any other mode (for example `timed` or the unused `reps`) raises `invalid exercise snapshot values`. The server's target rules do not change: a `duration_load` row may carry `target_duration_seconds`, and the phone writes a `distance_load` row with sets and rest only (no distance targets in plans). Fixture: `contracts/program_backup/v2/fixtures/valid/carry_and_sled_rows.json`; the phone keeps only the targets that fit a restored row's mode and drops the rest. Deploy the migration (manual `supabase-database` job) before any app build that uploads such a program. An older phone build cannot decode the new modes: its program restore reports `invalid_change` and pauses for that account. A build that decodes the new modes lifts such an `invalid_change` pause once, on its first restore after the update, and asks for the same position again; a pause it records itself stays until the person taps "Try again" on the Account page. A well-formed mode the phone does not know (lowercase letters and underscores) reads as `newer_schema`, which is lifted once per app session until an update decodes it. Update every install before these exercises reach a program.

## Watch link v1

Phone-to-watch and watch-to-phone messages (account binding, plans and health snapshots, live session state and commands, completed workouts, ACKs) are defined in `contracts/watch_link/v1`. Events inside them use `contracts/workout_sync/v2` (RPE, timed sets, catalogue exercise ids); `contracts/workout_sync/v1` stays as it was. The replay cases under `contracts/watch_link/v1/cases/replay` are the shared test for ordering, duplicates, gaps and corrections. See [ADR-0012](adr/0012-apple-watch-companion.md). Every message may carry the sender's build level, `link_revision` (absent means 1); a receiver reads it before strict decoding and asks the person to update whichever app is older, and a message it cannot decode stays unacknowledged as before. The phone also puts `deleted_workouts` (ids of watch-recorded activities deleted in the last 30 days, latest wins, never acked) in the context so a Wear OS watch can delete its local copies. The watch answers the phone's plans and health messages with an `ack` (ids and a result only); the phone shows "synced" only after hearing one (see the ADR-0012 amendment of 2026-11-27 and the [watch glance and sync status design](superpowers/specs/2026-11-27-watch-glance-redesign-and-sync-status-design.md)).

## Workout owner / platform writer matrix

| Origin | Owns detailed set journal | Phone ObjectBox | Health platform writer | Supabase coordinator |
| --- | --- | --- | --- | --- |
| BeyondRep phone session | Phone | Primary writer | Phone *if user opts in* | Phone |
| BeyondRep Apple Watch session | Watch during recording/disconnect | Idempotent receiver and durable backup | **Apple Watch HealthKit** only if watch saved HKWorkout; phone skips | Phone after watch transfer |
| BeyondRep Wear OS session | Watch during recording/disconnect | Idempotent receiver and durable backup | **One designated writer**, normally phone Health Connect | Phone after watch transfer |
| Imported third-party platform workout | Health platform | Optional local display reference, not BeyondRep set log | Already owned by third party; **never re-export** | **Not backed up** as BeyondRep log |

Origin is stable across reconnection; do not arbitrarily transfer active workout authority if two devices are open. Session ownership/lease, intentional takeover and revision conflicts must be specified in the implementation. A watch reset before ACK can destroy the only unsynced local copy; show pending backup state and do not promise restoration of those events.

## Live watch workout commands (stage 5a)

A phone command to a workout the watch owns carries a `command_id` (UUID) that never changes on a resend. The watch applies a `command_id` at most once per session, records the outcome durably in the same transaction as the resulting events, and reports it in the next `session_state` as `applied_command_ids` or `rejected_commands` (the last 20 of each). The journal table `applied_commands` is keyed by `(session_id, command_id)`; a session's rows are deleted when it is abandoned and when the phone acks its completed workout (a completed session keeps them until then, so a resent `finish` is a duplicate). When the phone resends a command the watch already applied (a duplicate), that id is listed in the next states even when it is older than the newest 20, so a retry of an old command is still confirmed. A `correct_set` (or `log_set`) for a set that was never logged becomes `set_logged` and starts the set's rest; for a logged set it becomes `set_corrected`. A planned set in `session_state` may carry the template's `rest_seconds`, which the phone offers on its rest button (90 s when absent). When a `completed_workout` is imported, the phone drops a live card with the same `started_at_utc` even if the `ended` state was lost. The phone resends a pending command every 5 s for at most 30 s, then shows it as not saved with a retry. A command with a wrong account key is ignored; one for another session is rejected as `unknown_session`. `session_state` is latest-wins and never queued. See `contracts/watch_link/v1/README.md`.

## Phone-owned workout and `workout_link` (stage 5b)

For a workout the phone owns, the phone sends `session_state` with `owner: phone` and applies the watch's `session_command` messages with the same rules as above, keyed by `command_id` and by effect (a repeated command that changes nothing is a no-op, also after a phone relaunch; `add_set` is the exception). The watch sends `join` right after its HealthKit session starts (without `session_id`, which it does not know yet), again once the first state names the session, and every 30 s while it has no state or only a stale one; the phone answers with its state at once, or with an `ended` state built from the stored workout when the session is no longer active (so a missed end is recovered). A repeated `add_set` command creates its set under a uuid derived from the command id, so a replay after a phone relaunch adds nothing. At finish the watch saves the one `HKWorkout` and queues a `workout_link` in its journal (resent with `transferUserInfo` until acked). The phone checks the account key, stores one receipt for the workout in one ObjectBox transaction and sends an `ack`; the ack for a link applies to the `workout_link` message id and removes it from the watch outbox. A link for an unknown or not yet completed workout gets no ack, so the watch resends it; a link for a deleted workout is acked `rejected` (`invalid`). The link carries no health values.

## Replay and consistency rules

1. Watch commits set/status and its outbox event in **one native device-local transaction**; no successful haptic/green check until saved.
2. Watch sends event UUID and per-session sequence. Receiver validates IDs, unit, schema version, owner/pairing and event shape; write domain update **and inbox dedupe receipt in one ObjectBox transaction**. For a completed watch workout the import is one ObjectBox transaction with the inbox receipt and the cloud outbox entry, then the `ack`.
3. Only then send an explicit ACK #1 for the accepted `event_id`. Retrying the same event must return the same receipt without duplicating a set.
4. Sequence gaps, clock drift, deleted set corrections and unsupported schema versions are handled explicitly; no wall-clock-only total ordering.
5. Phone's cloud outbox synchronizes **completed** workouts as stable revisioned aggregates under ADR-0005: BeyondRep phone workouts, and, after the phone's durable import, completed Apple Watch workouts with origin `beyondrep_watch` (ADR-0012). In-progress watch sessions, raw heart rate and the health snapshot are never backed up. Cloud operation UUID/revision is different from watch event UUID/sequence.
6. Server enforces authenticated conditional update, operation idempotency and owner isolation; ACK #2 is returned only after commit.
7. Account logout stops cloud transfers; no unknown account auto-association. Device reboot, backgrounding and network loss preserve pending queues.
8. Watch platform export receipt is transmitted with `platform_workout_exported`, and as `healthkit_workout_uuid` on `completed_workout`, so phone doesn't duplicate HealthKit `HKWorkout`. Android uses one elected writer. External record metadata never becomes a sync event of raw HR/SpO₂.
9. Never include raw watch sensor streams or platform health caches in Supabase workout DTO; they remain in health platforms.
10. Queue compaction requires durable receipt and documented retention; never discard only pending copy on timeout or UI shutdown.

## Failure and real-device test matrix

Watch off-phone for 90 minutes; reconnect and replay; both devices process-killed; timeout before/after phone commit; duplicate event and reordered correction; conflicting phone/watch set edit; stale local revision; day change/timezone drift; low storage and battery; watch re-pair/reset; platform workout saved but receipt lost; account switch; multi-phone restore, permission revocation and consent off. Confirm actual memory/battery/foreground-service behavior on watchOS and Wear OS hardware.

Transport candidates: native WatchConnectivity and Google Wearable Data Layer; any Flutter wrapper remains a **transport only**, never an end-to-end sync guarantee.

### Wear OS live activity (PR #158)

Android uses transient MessageClient on the live path, with account and unique nearby app-peer checks. Session state is latest-wins (activity 15 s active, 30 s paused; strength 30 s), separate from durable completed_workout and workout_health acknowledgements. The recording owner remains authoritative. Wear GPS routes are local only; no DataItem/Asset/ChannelClient route transmission, receipt or route-based re-pair recovery is enabled until the nearby-only transport guarantee is established (ADR-0023).
