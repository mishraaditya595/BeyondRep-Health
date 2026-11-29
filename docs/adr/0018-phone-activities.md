# ADR-0018 — Phone activities (walks, runs, rides, swims, sports)

**Status:** **Accepted** by the owner 2026-11-29. Stage 1 implemented in source, **not deployed, released or device-verified**.
**Builds on:** [ADR-0005](0005-mandatory-auth-and-workout-sync.md) (completed-workout backup), [ADR-0014](0014-save-workouts-to-health-platforms.md) (opt-in workout export to Apple Health / Health Connect). Design: [`docs/superpowers/specs/2026-11-29-phone-activity-tracking-design.md`](../superpowers/specs/2026-11-29-phone-activity-tracking-design.md).

## Context

The app records strength workouts only. The owner wants walks, runs, rides, swims and sports recorded from the phone, kept in history, backed up and visible in Apple Health / Health Connect, without inventing numbers the phone cannot measure.

## Decision

1. **An activity is a completed BeyondRep workout.** The session record gains an activity summary (kind, indoor flag, distance in metres, distance source, moving seconds, optional effort 1-10). It uses the same durable local write, outbox, history and restore path as a strength workout. A workout without an activity summary is a strength workout and is unchanged.
2. **Kinds:** walk, run, cycle, hike, swim, football, cricket, basketball, tennis, badminton, other sport. Stage 1 offers indoor walk, run and cycle, pool swim and the sports. Outdoor GPS activities and hike come in stage 2, the route view in stage 3, and the Apple Watch following a phone activity in stage 4 (Wear OS after its live-link stage). Activities are not part of programs: no program day holds one and finishing one never marks a day done.
3. **Backup scope (change to ADR-0005).** The summary of a completed phone activity is backed up like a completed workout. The cloud payload gains one optional `activity` object (`kind`, `indoor`, `distance_meters`, `distance_source`, `moving_seconds`, `effort`) with an empty `exercises` array; `schema_version` stays 1 and `origin` stays `northstar_phone`. Authority: `northstar_private.validate_workout_v1`, extended by migration `20261129120000_workout_activity.sql` (pgTAP in `supabase/tests/workout_activity.test.sql`). Restore and the JSON export carry `activity` as stored. Paused time bookkeeping stays on the phone. Deleting an activity clears its values locally and writes the usual tombstone.
4. **No fabricated measurements.** No calories, heart rate or pace without a distance; a missing distance shows "—", never "0 km". A typed distance is 0.01 to 1000 km in the UI, stored as integer metres.
5. **Routes are phone-only.** When GPS arrives (stage 2) the route stays on the phone and is never backed up, exported or sent to Health. Stage 1 has no location permission and no GPS.
6. **Health export.** With "Save workouts" on, an activity is written with its own Health type per kind, its start and end, and its distance when known; never calories or heart rate. iOS needs no new permission (distance is stored on the `HKWorkout`). Android adds `WRITE_DISTANCE`, asked once, in the foreground, the first time an activity with a distance is saved (existing users) or when "Save workouts" is turned on. If denied, the activity is saved without distance and a later grant does not add distance to activities already saved.
7. **Load.** Energy and training load use moving time and effort/10 (or the kind's default effort); the muscle map adds min(minutes, 120)/6 × weight per the kind's muscles. Missing values are never shown as zero.
8. **Watch.** Phone activities stay off the watch link in stage 1. Stage 4 adds following; it needs the contracts and its own review.

## Consequences

- Deploy order: the migration must be deployed (manual Codemagic `supabase-database` job, preview then apply) before any build that uploads an activity. An older build restoring an activity rejects the unknown key; nothing is released, so the owner updates both test devices.
- The server progress RPC counts an activity as a workout with zero volume.
- AGENTS.md data ownership, CLOUD_SYNC.md, SYNC_PROTOCOL.md and HEALTH_DATA.md are updated with this ADR.
- Routes, any new health values, calories or heart rate for phone activities, or an activity inside a program need a new ADR.
